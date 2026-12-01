import AppKit
import Combine
import Foundation
import SwiftUI

/// One pane row in the sidebar: an immutable snapshot (CLAUDE.md snapshot
/// boundary rule), never a live store reference.
struct SidebarPaneRow: Identifiable, Equatable {
    /// The panel id.
    let id: UUID
    let workspaceId: UUID
    let workspaceTitle: String
    /// `folder — title`, or just the folder when the title is the default one.
    let title: String
    let color: Color
    let status: PaneMenuEntry.Status
    let lastActionAt: Date?
    let isFocused: Bool
    /// Position in the workspace's on-screen order.
    let layoutIndex: Int
    /// Finished while you were elsewhere and not looked at since.
    var isUnread: Bool = false

    /// Unread only counts once the pane is done: a pane that needs input or
    /// is running again sits in those sections instead.
    var showsAsUnread: Bool {
        isUnread && status != .needsInput && status != .running
    }
}

/// Everything the sidebar's pane rows need, rebuilt as a value whenever a
/// pane's title, status, focus or age changes, never per keystroke.
struct SidebarPanesSnapshot: Equatable {
    var needsInput: [SidebarPaneRow] = []
    var running: [SidebarPaneRow] = []
    /// The turn ended and left something running: a build, a dev server.
    var background: [SidebarPaneRow] = []
    /// Done while you were away: go read what happened.
    var unread: [SidebarPaneRow] = []
    var rowsByWorkspace: [UUID: [SidebarPaneRow]] = [:]
    /// The focused pane of each workspace that has one (Arc-style peek).
    var focusedRowByWorkspace: [UUID: SidebarPaneRow] = [:]
    var allRows: [SidebarPaneRow] = []
    /// Workspaces in sidebar order (for Expand All).
    var workspaceIds: [UUID] = []
    /// "Now" for the gauges, rounded to the minute so rebuilds within a
    /// minute compare equal and do not re-render the rows.
    var builtAt: Date = .distantPast

    static let empty = SidebarPanesSnapshot()

    @MainActor
    static func build(
        workspaces: [Workspace],
        selectedWorkspaceId: UUID?,
        unreadPanelIds: Set<UUID> = [],
        now: Date = Date()
    ) -> SidebarPanesSnapshot {
        var snapshot = SidebarPanesSnapshot()
        snapshot.workspaceIds = workspaces.map(\.id)
        snapshot.builtAt = Date(timeIntervalSinceReferenceDate: (now.timeIntervalSinceReferenceDate / 60).rounded(.down) * 60)
        for workspace in workspaces {
            let focusedPanelId = workspace.focusedPanelId
            var rows: [SidebarPaneRow] = []
            for (index, panelId) in workspace.orderedPanelIds.enumerated() {
                guard let panel = workspace.panels[panelId] else { continue }
                let row = SidebarPaneRow(
                    id: panelId,
                    workspaceId: workspace.id,
                    workspaceTitle: workspace.title,
                    title: workspace.paneListTitle(panelId: panelId, fallback: panel.displayTitle),
                    color: Color(nsColor: workspace.paneIdentityColor(forPanelId: panelId)),
                    status: workspace.paneAgentStatus(forPanelId: panelId).status,
                    lastActionAt: workspace.panelLastFocusedAt[panelId],
                    isFocused: panelId == focusedPanelId && workspace.id == selectedWorkspaceId,
                    layoutIndex: index,
                    isUnread: unreadPanelIds.contains(panelId)
                )
                rows.append(row)
                if panelId == focusedPanelId {
                    snapshot.focusedRowByWorkspace[workspace.id] = row
                }
            }
            snapshot.rowsByWorkspace[workspace.id] = rows
            snapshot.allRows.append(contentsOf: rows)
        }
        snapshot.needsInput = snapshot.allRows.filter { $0.status == .needsInput }
        snapshot.running = snapshot.allRows.filter { $0.status == .running }
        snapshot.background = snapshot.allRows.filter { $0.status == .background && !$0.showsAsUnread }
        snapshot.unread = snapshot.allRows.filter(\.showsAsUnread)
        return snapshot
    }

    /// Rows for a workspace in the chosen order.
    func rows(for workspaceId: UUID, sort: SidebarPanesPreferences.Sort) -> [SidebarPaneRow] {
        Self.sorted(rowsByWorkspace[workspaceId] ?? [], by: sort)
    }

    func allRows(sort: SidebarPanesPreferences.Sort) -> [SidebarPaneRow] {
        Self.sorted(allRows, by: sort)
    }

    static func sorted(_ rows: [SidebarPaneRow], by sort: SidebarPanesPreferences.Sort) -> [SidebarPaneRow] {
        switch sort {
        case .layout:
            return rows
        case .lastPrompted:
            // Unknown ages sink to the bottom; ties keep layout order.
            return rows.enumerated().sorted { lhs, rhs in
                switch (lhs.element.lastActionAt, rhs.element.lastActionAt) {
                case let (l?, r?) where l != r: return l > r
                case (nil, .some): return false
                case (.some, nil): return true
                default: return lhs.offset < rhs.offset
                }
            }.map(\.element)
        }
    }
}

/// Persisted sidebar choices: which workspaces are expanded, the flat
/// "view all" mode and the row sort. Shared by the sidebar, the Panes menu
/// and the command palette.
@MainActor
final class SidebarPanesPreferences: ObservableObject {
    enum Sort: String, CaseIterable {
        case layout
        case lastPrompted
    }

    static let shared = SidebarPanesPreferences()
    static let expandedKey = "tnux.sidebar.expandedWorkspaceIds"
    static let viewAllKey = "tnux.sidebar.viewAllPanes"
    static let sortKey = "tnux.sidebar.paneSort"
    static let activeCollapsedKey = "tnux.sidebar.activeCollapsed"

    private let defaults: UserDefaults

    @Published var expandedWorkspaceIds: Set<UUID> {
        didSet { defaults.set(expandedWorkspaceIds.map(\.uuidString).sorted(), forKey: Self.expandedKey) }
    }
    @Published var viewAll: Bool {
        didSet { defaults.set(viewAll, forKey: Self.viewAllKey) }
    }
    @Published var sort: Sort {
        didSet { defaults.set(sort.rawValue, forKey: Self.sortKey) }
    }
    /// The ACTIVE card shows only its header.
    @Published var activeCollapsed: Bool {
        didSet { defaults.set(activeCollapsed, forKey: Self.activeCollapsedKey) }
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        expandedWorkspaceIds = Set((defaults.stringArray(forKey: Self.expandedKey) ?? []).compactMap(UUID.init(uuidString:)))
        viewAll = defaults.bool(forKey: Self.viewAllKey)
        // Most recent action first, like the workspaces: the fullest gauge on top.
        sort = defaults.string(forKey: Self.sortKey).flatMap(Sort.init(rawValue:)) ?? .lastPrompted
        activeCollapsed = defaults.bool(forKey: Self.activeCollapsedKey)
    }

    func isExpanded(_ workspaceId: UUID) -> Bool {
        expandedWorkspaceIds.contains(workspaceId)
    }

    func toggle(_ workspaceId: UUID) {
        if expandedWorkspaceIds.contains(workspaceId) {
            expandedWorkspaceIds.remove(workspaceId)
        } else {
            expandedWorkspaceIds.insert(workspaceId)
        }
    }

    func allExpanded(_ workspaceIds: [UUID]) -> Bool {
        !workspaceIds.isEmpty && workspaceIds.allSatisfy { expandedWorkspaceIds.contains($0) }
    }

    func expandAll(_ workspaceIds: [UUID]) {
        expandedWorkspaceIds.formUnion(workspaceIds)
    }

    func collapseAll() {
        expandedWorkspaceIds = []
    }

    /// Expand All when any workspace is collapsed, Collapse All otherwise.
    func toggleAll(_ workspaceIds: [UUID]) {
        if allExpanded(workspaceIds) { collapseAll() } else { expandAll(workspaceIds) }
    }
}

/// Owns the sidebar's pane snapshot for one window. Recomputes, coalesced,
/// when any workspace or the tab manager publishes a change, and once a
/// minute so the age gauges step at 05:00.
@MainActor
final class SidebarPanesModel: ObservableObject {
    @Published private(set) var snapshot: SidebarPanesSnapshot = .empty

    private weak var tabManager: TabManager?
    private let unreadTracker: PaneUnreadTracker
    private var cancellables: Set<AnyCancellable> = []
    private var workspaceCancellables: [UUID: AnyCancellable] = [:]
    /// Agent lifecycle and per-pane status live outside `objectWillChange`
    /// (the runtime observation model and the sidebar metadata model), so
    /// they get their own subscriptions or the rows lag behind hooks.
    private var workspaceStatusCancellables: [UUID: [AnyCancellable]] = [:]

    init(unreadTracker: PaneUnreadTracker = .shared) {
        self.unreadTracker = unreadTracker
    }
    private var refreshPending = false
    private var tick: AnyCancellable?

    func attach(_ tabManager: TabManager) {
        guard self.tabManager !== tabManager else { return }
        self.tabManager = tabManager
        cancellables.removeAll()
        tabManager.objectWillChange
            .sink { [weak self] _ in self?.scheduleRefresh() }
            .store(in: &cancellables)
        NotificationCenter.default.publisher(for: .tabManagerFocusHistoryRevisionDidChange)
            .sink { [weak self] _ in self?.scheduleRefresh() }
            .store(in: &cancellables)
        NotificationCenter.default.publisher(for: .ghosttyDidSetTitle)
            .sink { [weak self] _ in self?.scheduleRefresh() }
            .store(in: &cancellables)
        // Whether you are looking at a pane decides Unread: the app and the
        // window must be in front and the screen unlocked.
        for name in [
            NSApplication.didBecomeActiveNotification,
            NSApplication.didResignActiveNotification,
            NSWindow.didBecomeKeyNotification,
            NSWindow.didResignKeyNotification,
        ] {
            NotificationCenter.default.publisher(for: name)
                .sink { [weak self] _ in self?.scheduleRefresh() }
                .store(in: &cancellables)
        }
        for name in ["com.apple.screenIsLocked", "com.apple.screenIsUnlocked"] {
            DistributedNotificationCenter.default().publisher(for: Notification.Name(name))
                .receive(on: RunLoop.main)
                .sink { [weak self] _ in self?.scheduleRefresh() }
                .store(in: &cancellables)
        }
        unreadTracker.$unreadPanelIds
            .dropFirst()
            .removeDuplicates()
            .sink { [weak self] _ in self?.scheduleRefresh() }
            .store(in: &cancellables)
        tick = Timer.publish(every: 60, tolerance: 5, on: .main, in: .common)
            .autoconnect()
            .sink { [weak self] _ in self?.refreshNow() }
        refreshNow()
    }

    func scheduleRefresh() {
        guard !refreshPending else { return }
        refreshPending = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { [weak self] in
            self?.refreshPending = false
            self?.refreshNow()
        }
    }

    func refreshNow() {
        guard let tabManager else { return }
        observeWorkspaces(tabManager.tabs)
        var next = SidebarPanesSnapshot.build(
            workspaces: tabManager.tabs,
            selectedWorkspaceId: tabManager.selectedTabId,
            unreadPanelIds: unreadTracker.unreadPanelIds
        )
        let activePanes = tabManager.activePanes
        let focusedPanelId = activePanes.attendedPanelId(focusedPanelId: next.allRows.first(where: \.isFocused)?.id)
        let attendedPanelId = Self.isAttending(window: tabManager.window) ? focusedPanelId : nil
        if unreadTracker.observe(next.allRows.map {
            PaneUnreadTracker.Observation(
                panelId: $0.id,
                status: $0.status,
                isAttended: $0.id == attendedPanelId,
                isFocused: $0.id == focusedPanelId,
                isActiveTile: activePanes.showsTile($0.id)
            )
        }) {
            next = SidebarPanesSnapshot.build(
                workspaces: tabManager.tabs,
                selectedWorkspaceId: tabManager.selectedTabId,
                unreadPanelIds: unreadTracker.unreadPanelIds
            )
        }
        if next != snapshot {
            snapshot = next
        }
    }

    /// You can see this window's focused pane: the app is in front, this is
    /// the key window, and the screen is not locked.
    static func isAttending(window: NSWindow?) -> Bool {
        guard NSApp.isActive, window?.isKeyWindow == true else { return false }
        let session = CGSessionCopyCurrentDictionary() as? [String: Any]
        return session?["CGSSessionScreenIsLocked"] as? Bool != true
    }

    private func observeWorkspaces(_ workspaces: [Workspace]) {
        let ids = Set(workspaces.map(\.id))
        for id in workspaceCancellables.keys where !ids.contains(id) {
            workspaceCancellables[id] = nil
            workspaceStatusCancellables[id] = nil
        }
        for workspace in workspaces where workspaceCancellables[workspace.id] == nil {
            workspaceCancellables[workspace.id] = workspace.objectWillChange
                .sink { [weak self] _ in self?.scheduleRefresh() }
            let statusChanges = workspace.sidebarMetadata.statusEntriesPublisher
                .dropFirst()
                .sink { [weak self] _ in self?.scheduleRefresh() }
            let runtimeChanges = workspace.sidebarAgentRuntimeObservation.changes()
            let runtimeTask = Task { @MainActor [weak self] in
                for await _ in runtimeChanges {
                    self?.scheduleRefresh()
                }
            }
            // Cancelling the task ends the stream when the workspace goes
            // away or this model is released.
            workspaceStatusCancellables[workspace.id] = [statusChanges, AnyCancellable { runtimeTask.cancel() }]
        }
    }
}

/// Tnux "Unread": a pane whose agent finished (it was running or waiting,
/// and now it is neither) while you were not looking at it (another pane,
/// another app, screen locked). Focusing it keeps it unread so it does not
/// vanish while you read; it is read once you have looked at it and then go
/// to another pane, prompt it, or mark it read. Going to another app or
/// window and coming back is not leaving it. Persisted, so an app restart
/// does not forget what is waiting for you.
@MainActor
final class PaneUnreadTracker: ObservableObject {
    struct Observation: Equatable {
        let panelId: UUID
        let status: PaneMenuEntry.Status
        /// The pane is on screen in front of you right now.
        let isAttended: Bool
        /// The pane is its window's focused pane (or the ACTIVE tile you are
        /// in), even while the app is in the background.
        let isFocused: Bool
        /// The pane is a tile of the open ACTIVE view.
        let isActiveTile: Bool

        init(panelId: UUID, status: PaneMenuEntry.Status, isAttended: Bool, isFocused: Bool? = nil, isActiveTile: Bool = false) {
            self.panelId = panelId
            self.status = status
            self.isAttended = isAttended
            self.isFocused = isFocused ?? isAttended
            self.isActiveTile = isActiveTile
        }
    }

    static let shared = PaneUnreadTracker()
    static let defaultsKey = "tnux.sidebar.unreadPanelIds"

    @Published private(set) var unreadPanelIds: Set<UUID> {
        didSet {
            guard unreadPanelIds != oldValue else { return }
            defaults.set(unreadPanelIds.map(\.uuidString).sorted(), forKey: Self.defaultsKey)
        }
    }
    private var lastStatusByPanelId: [UUID: PaneMenuEntry.Status] = [:]
    /// Unread panes you have looked at since they turned unread.
    private var seenPanelIds: Set<UUID> = []
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        unreadPanelIds = Set((defaults.stringArray(forKey: Self.defaultsKey) ?? []).compactMap(UUID.init(uuidString:)))
    }

    func isUnread(_ panelId: UUID) -> Bool {
        unreadPanelIds.contains(panelId)
    }

    func markRead(_ panelId: UUID) {
        unreadPanelIds.remove(panelId)
    }

    func markAllRead() {
        unreadPanelIds = []
    }

    /// Whether a pane is unread after one observation. `wasSeen`: you have
    /// looked at it since it turned unread.
    nonisolated static func isUnread(
        wasUnread: Bool,
        previous: PaneMenuEntry.Status?,
        current: PaneMenuEntry.Status,
        wasSeen: Bool,
        isAttended: Bool,
        isFocused: Bool,
        isActiveTile: Bool = false
    ) -> Bool {
        let wasWorking = previous == .running || previous == .needsInput
        let isDone = current == .idle || current == .background || current == .none
        // In ACTIVE a pane with no status leaves the grid, so one that
        // finishes under your eyes stays, as unread, until you leave it.
        if isAttended { return isDone && (wasUnread || (isActiveTile && wasWorking)) }
        if wasWorking && isDone { return true }
        // Read once you looked at it and then went to another pane. Another
        // app or window, or a locked screen, keeps it focused: still unread.
        return wasUnread && !(wasSeen && !isFocused)
    }

    /// Feeds one window's rows. Returns whether the unread set changed.
    @discardableResult
    func observe(_ observations: [Observation]) -> Bool {
        var next = unreadPanelIds
        for observation in observations {
            let unread = Self.isUnread(
                wasUnread: next.contains(observation.panelId),
                previous: lastStatusByPanelId[observation.panelId],
                current: observation.status,
                wasSeen: seenPanelIds.contains(observation.panelId),
                isAttended: observation.isAttended,
                isFocused: observation.isFocused,
                isActiveTile: observation.isActiveTile
            )
            if unread { next.insert(observation.panelId) } else { next.remove(observation.panelId) }
            if !unread {
                seenPanelIds.remove(observation.panelId)
            } else if observation.isAttended {
                seenPanelIds.insert(observation.panelId)
            }
            lastStatusByPanelId[observation.panelId] = observation.status
        }
        guard next != unreadPanelIds else { return false }
        unreadPanelIds = next
        return true
    }
}
