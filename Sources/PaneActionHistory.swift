import AppKit
import CmuxWorkspaces
import Foundation

/// One pane in the action-ordered history: where the user last sent a
/// message or ran a command, most recent first.
struct PaneActionHistoryEntry: Identifiable, Equatable {
    /// The panel id.
    let id: UUID
    let workspaceId: UUID
    let workspaceTitle: String
    /// `folder — title`, as the tab chip shows it.
    let title: String
    let lastActionAt: Date
}

/// Focus Back / Focus Forward and the Recent Actions lists walk this history
/// instead of the focus history: focusing a pane by accident never enters
/// it, only acting in it does (see `Workspace.notePaneAction`).
enum PaneActionHistory {
    enum Direction {
        case back
        case forward
    }

    /// A key press that sends a message or runs a command: Return or keypad
    /// Enter with no Shift, Option, Control or Command. Shift+Return and
    /// Option+Return add a new line in Claude Code, so they are typing, not
    /// an action. Called on every keystroke: two compares, no allocation.
    static func keySendsMessage(keyCode: UInt16, modifierFlags: NSEvent.ModifierFlags) -> Bool {
        guard keyCode == 36 || keyCode == 76 else { return false }
        return modifierFlags.isDisjoint(with: [.shift, .option, .control, .command])
    }

    @MainActor
    static func entries(workspaces: [Workspace]) -> [PaneActionHistoryEntry] {
        var entries: [PaneActionHistoryEntry] = []
        for workspace in workspaces {
            for panelId in workspace.orderedPanelIds {
                guard let panel = workspace.panels[panelId], let lastActionAt = workspace.panelLastFocusedAt[panelId] else { continue }
                entries.append(PaneActionHistoryEntry(
                    id: panelId,
                    workspaceId: workspace.id,
                    workspaceTitle: workspace.title,
                    title: workspace.paneListTitle(panelId: panelId, fallback: panel.displayTitle),
                    lastActionAt: lastActionAt
                ))
            }
        }
        return entries.sorted { lhs, rhs in
            if lhs.lastActionAt != rhs.lastActionAt { return lhs.lastActionAt > rhs.lastActionAt }
            return lhs.id.uuidString < rhs.id.uuidString
        }
    }

    /// Index of the pane to focus next. `walkPanelId` is the pane the last
    /// Back/Forward step landed on. While focus is still there, Back goes to
    /// the next older action and Forward to the next newer one. Any other
    /// focus (a click, the sidebar, a new pane) restarts the walk: Back goes
    /// to the most recent action (the one after it when you are standing on
    /// it), and Forward has nowhere to go.
    static func targetIndex(
        entries: [PaneActionHistoryEntry],
        focusedPanelId: UUID?,
        walkPanelId: UUID?,
        direction: Direction
    ) -> Int? {
        guard !entries.isEmpty else { return nil }
        let focusedIndex = focusedPanelId.flatMap { id in entries.firstIndex { $0.id == id } }
        let isWalking = focusedPanelId != nil && focusedPanelId == walkPanelId
        let current = isWalking || focusedIndex == 0 ? focusedIndex : nil
        switch direction {
        case .back:
            guard let current else { return 0 }
            return current + 1 < entries.count ? current + 1 : nil
        case .forward:
            guard let current, current > 0 else { return nil }
            return current - 1
        }
    }
}

extension Workspace {
    /// Menu/list title for a pane: the project folder, then the pane title.
    /// A terminal's default title says nothing next to the folder, so it is
    /// left out; without a folder it is all there is to show.
    func paneListTitle(panelId: UUID, fallback: String) -> String {
        let title = displayTitleForMenus(panelId: panelId, fallback: fallback)
        guard let folder = projectSegment(forPanelId: panelId) else { return title }
        if title == TerminalPanel.defaultTitle { return folder }
        return title.hasPrefix(folder) ? title : "\(folder) — \(title)"
    }

    /// Focuses a panel and, when the workspace is zoomed on another pane,
    /// moves the zoom to the target so the focused pane is the visible one.
    func focusPanelFollowingZoom(_ panelId: UUID, trigger: FocusPanelTrigger = .standard) {
        guard panels[panelId] != nil else { return }
        guard layoutMode != .canvas, let targetPaneId = paneId(forPanelId: panelId) else {
            focusPanel(panelId, trigger: trigger)
            return
        }
        let wasZoomed = bonsplitController.isSplitZoomed
        let zoomMoves = wasZoomed && bonsplitController.zoomedPaneId != targetPaneId
        if zoomMoves {
            _ = bonsplitController.clearPaneZoom()
        }
        focusPanel(panelId, trigger: trigger)
        if zoomMoves {
            _ = bonsplitController.togglePaneZoom(inPane: targetPaneId)
        }
    }
}

extension TabManager {
    /// Panes of this window ordered by the user's last action.
    var paneActionHistoryEntries: [PaneActionHistoryEntry] {
        PaneActionHistory.entries(workspaces: tabs)
    }

    var canNavigateActionHistoryBack: Bool {
        actionHistoryTargetIndex(entries: paneActionHistoryEntries, direction: .back) != nil
    }

    var canNavigateActionHistoryForward: Bool {
        actionHistoryTargetIndex(entries: paneActionHistoryEntries, direction: .forward) != nil
    }

    private func actionHistoryTargetIndex(entries: [PaneActionHistoryEntry], direction: PaneActionHistory.Direction) -> Int? {
        PaneActionHistory.targetIndex(
            entries: entries,
            focusedPanelId: selectedWorkspace?.focusedPanelId,
            walkPanelId: paneActionHistoryWalkPanelId,
            direction: direction
        )
    }

    /// Shared path for Cmd+[ / Cmd+], the History menu and the palette.
    @discardableResult
    func navigateActionHistory(_ direction: PaneActionHistory.Direction) -> Bool {
        let entries = paneActionHistoryEntries
        guard let index = actionHistoryTargetIndex(entries: entries, direction: direction) else { return false }
        let target = entries[index]
        guard focusPane(panelId: target.id, workspaceId: target.workspaceId) else { return false }
        paneActionHistoryWalkPanelId = target.id
        return true
    }

    /// Brings a pane of this window to the front: selects its workspace and
    /// focuses it, zoom following.
    @discardableResult
    func focusPane(panelId: UUID, workspaceId: UUID) -> Bool {
        guard let workspace = tabs.first(where: { $0.id == workspaceId }), workspace.panels[panelId] != nil else { return false }
        activePanes.leaveForNavigation()
        if selectedTabId != workspace.id {
            // Switching workspace restores its last focused pane a moment
            // later; make that the pane you asked for.
            rememberFocusedSurface(tabId: workspace.id, surfaceId: panelId)
            selectTab(workspace)
        }
        workspace.focusPanelFollowingZoom(panelId)
        return true
    }
}

extension AppDelegate {
    /// Brings a pane to the front wherever it lives: its window, then its
    /// workspace, then the pane. One path for the Panes menu, the sidebar
    /// rows, the palette and the action history.
    @discardableResult
    func focusPane(panelId: UUID, workspaceId: UUID) -> Bool {
        for context in mainWindowContexts.values {
            guard let workspace = context.tabManager.tabs.first(where: { $0.id == workspaceId }),
                  workspace.panels[panelId] != nil else { continue }
            if let window = mainWindow(for: context.windowId) {
                window.makeKeyAndOrderFront(nil)
            }
            return context.tabManager.focusPane(panelId: panelId, workspaceId: workspaceId)
        }
        return false
    }
}

/// Localized rows for the History menu and the palette.
enum PaneActionHistoryFormatter {
    static func title(for entry: PaneActionHistoryEntry) -> String {
        let fallbackWorkspaceTitle = String(localized: "menu.history.untitledWorkspace", defaultValue: "Untitled Workspace")
        let workspaceTitle = entry.workspaceTitle.isEmpty ? fallbackWorkspaceTitle : entry.workspaceTitle
        guard !entry.title.isEmpty, entry.title != workspaceTitle else { return workspaceTitle }
        return String.localizedStringWithFormat(
            String(localized: "menu.history.focusedItemTitleFormat", defaultValue: "%1$@ - %2$@"),
            entry.title,
            workspaceTitle
        )
    }

    static func subtitle(for entry: PaneActionHistoryEntry, now: Date = Date()) -> String {
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .short
        return String.localizedStringWithFormat(
            String(localized: "historyPane.lastActionFormat", defaultValue: "Last action %@"),
            formatter.localizedString(for: entry.lastActionAt, relativeTo: now)
        )
    }

    static func menuTitle(for entry: PaneActionHistoryEntry) -> String {
        HistoryMenuLineFormatter.titleWithSubtitle(title: title(for: entry), subtitle: subtitle(for: entry))
    }
}
