import AppKit
import CmuxWorkspaces
import SwiftUI

extension cmuxApp {
    @CommandsBuilder
    var historyCommands: some Commands {
        CommandMenu(String(localized: "menu.history.title", defaultValue: "History")) {
            let historyTabManager = activeTabManager
            let recentActions = recentActionsMenuEntries(manager: historyTabManager)

            splitCommandButton(title: String(localized: "menu.history.focusBack", defaultValue: "Focus Back"), shortcut: menuShortcut(for: .focusHistoryBack)) {
                historyTabManager.navigateBack()
            }
            .disabled(!canNavigateFocusHistoryBack)

            splitCommandButton(title: String(localized: "menu.history.focusForward", defaultValue: "Focus Forward"), shortcut: menuShortcut(for: .focusHistoryForward)) {
                historyTabManager.navigateForward()
            }
            .disabled(!canNavigateFocusHistoryForward)

            Divider()

            recentActionsMenuSection(
                manager: historyTabManager,
                entries: recentActions
            )

            Divider()

            splitCommandButton(title: String(localized: "menu.file.restorePreviousAppLaunch", defaultValue: "Restore Previous Launch"), shortcut: menuShortcut(for: .reopenPreviousSession)) {
                if AppDelegate.shared?.reopenPreviousSession() != true {
                    NSSound.beep()
                }
            }

            Button(String(localized: "menu.file.restoreLayoutFromBackup", defaultValue: "Restore Layout From Backup…")) {
                _ = AppDelegate.shared?.restoreLayoutFromBackup()
            }
        }
    }

    @ViewBuilder
    private func recentActionsMenuSection(
        manager: TabManager,
        entries: [PaneActionHistoryEntry]
    ) -> some View {
        Button(historyMenuSectionTitle(
            title: String(localized: "menu.history.recentActions", defaultValue: "Recent Actions"),
            subtitle: String(localized: "menu.history.recentActions.subtitle", defaultValue: "Panes by your last message or command")
        )) {}
            .disabled(true)

        if entries.isEmpty {
            Button(String(localized: "menu.history.noActionHistory", defaultValue: "No Actions Yet")) {}
                .disabled(true)
        } else {
            ForEach(entries) { entry in
                Button(PaneActionHistoryFormatter.menuTitle(for: entry)) {
                    if !manager.focusPane(panelId: entry.id, workspaceId: entry.workspaceId) {
                        NSSound.beep()
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func recentlyClosedMenuSection(
        manager: TabManager,
        snapshot: ClosedItemHistoryMenuSnapshot
    ) -> some View {
        Button(historyMenuSectionTitle(
            title: String(localized: "menu.history.recentlyClosed", defaultValue: "Recently Closed"),
            subtitle: String(localized: "menu.history.recentlyClosed.subtitle", defaultValue: "Tabs, workspaces, and windows")
        )) {}
            .disabled(true)

        if snapshot.items.isEmpty {
            Button(String(localized: "menu.history.recentlyClosed.empty", defaultValue: "No Recently Closed Items")) {}
                .disabled(true)
        } else {
            ForEach(snapshot.items) { item in
                Button(item.menuTitle) {
                    if AppDelegate.shared?.reopenClosedHistoryItem(
                        id: item.id,
                        preferredTabManager: manager
                    ) != true {
                        NSSound.beep()
                    }
                }
            }
        }
    }

    private var canNavigateFocusHistoryBack: Bool {
        let _ = focusHistoryMenuInvalidator.revision
        let manager = activeTabManager
        return manager.canNavigateBack
    }

    private var canNavigateFocusHistoryForward: Bool {
        let _ = focusHistoryMenuInvalidator.revision
        let manager = activeTabManager
        return manager.canNavigateForward
    }

    private var recentlyClosedMenuSnapshot: ClosedItemHistoryMenuSnapshot {
        let _ = closedItemHistoryStore.revision
        return closedItemHistoryStore.menuSnapshot(maxItemCount: 10)
    }

    private func historyMenuSectionTitle(title: String, subtitle: String) -> String {
        HistoryMenuLineFormatter.titleWithSubtitle(title: title, subtitle: subtitle)
    }

    private func recentActionsMenuEntries(manager: TabManager) -> [PaneActionHistoryEntry] {
        let _ = focusHistoryMenuInvalidator.revision
        return Array(manager.paneActionHistoryEntries.prefix(30))
    }

}


// MARK: - Arrange menu (grid layouts)

extension cmuxApp {
    @CommandsBuilder
    var arrangeCommands: some Commands {
        CommandMenu(String(localized: "menu.arrange.title", defaultValue: "Arrange")) {
            let manager = activeTabManager
            ForEach(1...4, id: \.self) { columns in
                Button(String(localized: "command.arrangePanesColumns.title", defaultValue: "Arrange Panes in \(columns) Columns")) {
                    if !manager.arrangePanes(columns: columns) { NSSound.beep() }
                }
            }
            Divider()
            ForEach(1...4, id: \.self) { rows in
                Button(String(localized: "command.arrangePanesRows.title", defaultValue: "Arrange Panes in \(rows) Rows")) {
                    if !manager.arrangePanes(rows: rows) { NSSound.beep() }
                }
            }
            Divider()
            equalizeSplitsCommandButton()
        }
    }
}

// MARK: - Panes menu (every pane, every workspace, with agent status)

/// One row of the Panes menu: a pane across any window/workspace plus the
/// agent status cmux knows about it.
struct PaneMenuEntry: Identifiable, Equatable {
    enum Status: Equatable {
        case needsInput
        case running
        /// The turn ended and left a background task or wakeup running.
        case background
        case idle
        case none

        var glyph: String {
            switch self {
            case .needsInput: return "🔔"
            case .running: return "⚡"
            case .background: return "⏳"
            case .idle: return "💤"
            case .none: return "·"
            }
        }
    }

    let id: UUID
    let workspaceId: UUID
    let workspaceTitle: String
    let title: String
    let status: Status
    let statusText: String?
    /// Finished while you were elsewhere and not looked at since (Tnux).
    var isUnread: Bool = false

    /// Shown in the Unread section: done, not running and not waiting.
    var showsAsUnread: Bool {
        isUnread && status != .needsInput && status != .running
    }

    var menuTitle: String {
        var line = "\(showsAsUnread ? "🔵" : status.glyph) \(title)"
        if let statusText, !statusText.isEmpty { line += "  — \(statusText)" }
        return line
    }

    /// Classifies a pane from the sidebar status values its agent hooks set.
    static func status(from statusValues: [String], hasAgent: Bool) -> Status {
        let needsInput = FeedCoordinator.needsInputStatusValue.lowercased()
        for value in statusValues {
            let lowered = value.lowercased()
            if lowered == needsInput || lowered.contains("needs input") || lowered.contains("waiting") {
                return .needsInput
            }
        }
        if statusValues.contains(where: { $0.lowercased().contains("running") }) {
            return .running
        }
        return hasAgent ? .idle : .none
    }
}

extension cmuxApp {
    @MainActor
    private func paneMenuEntries() -> [PaneMenuEntry] {
        guard let delegate = AppDelegate.shared else { return [] }
        var entries: [PaneMenuEntry] = []
        for context in delegate.mainWindowContexts.values {
            for workspace in context.tabManager.tabs {
                for panelId in workspace.orderedPanelIds {
                    guard let panel = workspace.panels[panelId] else { continue }
                    let paneStatus = workspace.paneAgentStatus(forPanelId: panelId)
                    entries.append(PaneMenuEntry(
                        id: panelId,
                        workspaceId: workspace.id,
                        workspaceTitle: workspace.title,
                        title: workspace.paneListTitle(panelId: panelId, fallback: panel.displayTitle),
                        status: paneStatus.status,
                        statusText: paneStatus.text,
                        isUnread: PaneUnreadTracker.shared.isUnread(panelId)
                    ))
                }
            }
        }
        return entries
    }

    @MainActor
    private func focusPaneMenuEntry(_ entry: PaneMenuEntry) {
        if AppDelegate.shared?.focusPane(panelId: entry.id, workspaceId: entry.workspaceId) != true {
            NSSound.beep()
        }
    }

    @CommandsBuilder
    var panesCommands: some Commands {
        CommandMenu(String(localized: "menu.panes.title", defaultValue: "Panes")) {
            let entries = paneMenuEntries()
            let preferences = sidebarPanesPreferences
            let workspaceIds = activeTabManager.tabs.map(\.id)
            Button(activeTabManager.isShowingActivePanes ? ActivePanesStrings.close : ActivePanesStrings.open) {
                activeTabManager.activePanes.toggle()
            }
            Divider()
            Button(preferences.allExpanded(workspaceIds) ? SidebarPanesStrings.collapseAll : SidebarPanesStrings.expandAll) {
                preferences.toggleAll(workspaceIds)
            }
            .disabled(preferences.viewAll)
            Button(preferences.viewAll ? SidebarPanesStrings.viewByWorkspace : SidebarPanesStrings.viewAll) {
                preferences.viewAll.toggle()
            }
            Button(preferences.sort == .lastPrompted ? SidebarPanesStrings.sortLayout : SidebarPanesStrings.sortLastPrompted) {
                preferences.sort = preferences.sort == .lastPrompted ? .layout : .lastPrompted
            }
            Divider()
            let needsInput = entries.filter { $0.status == .needsInput }
            let running = entries.filter { $0.status == .running }
            if entries.isEmpty {
                Button(String(localized: "menu.panes.empty", defaultValue: "No Panes")) {}.disabled(true)
            }
            if !needsInput.isEmpty {
                Button(String(localized: "menu.panes.needsInput", defaultValue: "Needs Input")) {}.disabled(true)
                ForEach(needsInput) { entry in
                    Button("    " + entry.menuTitle) { focusPaneMenuEntry(entry) }
                }
                Divider()
            }
            if !running.isEmpty {
                Button(String(localized: "menu.panes.running", defaultValue: "Running")) {}.disabled(true)
                ForEach(running) { entry in
                    Button("    " + entry.menuTitle) { focusPaneMenuEntry(entry) }
                }
                Divider()
            }
            let unread = entries.filter(\.showsAsUnread)
            if !unread.isEmpty {
                Button(SidebarPanesStrings.unread) {}.disabled(true)
                ForEach(unread) { entry in
                    Button("    " + entry.menuTitle) { focusPaneMenuEntry(entry) }
                }
                Button("    " + SidebarPanesStrings.markAllRead) {
                    PaneUnreadTracker.shared.markAllRead()
                }
                Divider()
            }
            let background = entries.filter { $0.status == .background && !$0.showsAsUnread }
            if !background.isEmpty {
                Button(SidebarPanesStrings.background) {}.disabled(true)
                ForEach(background) { entry in
                    Button("    " + entry.menuTitle) { focusPaneMenuEntry(entry) }
                }
                Divider()
            }
            let byWorkspace = Dictionary(grouping: entries, by: \.workspaceId)
            ForEach(Array(byWorkspace.keys).sorted { a, b in
                (entries.firstIndex { $0.workspaceId == a } ?? 0) < (entries.firstIndex { $0.workspaceId == b } ?? 0)
            }, id: \.self) { workspaceId in
                let group = byWorkspace[workspaceId] ?? []
                Menu("\(group.first?.workspaceTitle ?? "") (\(group.count))") {
                    ForEach(group) { entry in
                        Button(entry.menuTitle) { focusPaneMenuEntry(entry) }
                    }
                }
            }
        }
    }
}
