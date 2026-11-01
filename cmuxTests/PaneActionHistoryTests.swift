import Foundation
import Testing

#if canImport(cmux_DEV)
@testable import cmux_DEV
#elseif canImport(cmux)
@testable import cmux
#endif

/// Focus Back / Forward and Recent Actions walk panes by the user's last
/// action, never by focus.
@Suite("Pane action history")
struct PaneActionHistoryTests {
    private func entry(_ id: UUID, _ secondsAgo: TimeInterval, now: Date = Date()) -> PaneActionHistoryEntry {
        PaneActionHistoryEntry(id: id, workspaceId: UUID(), workspaceTitle: "ws", title: "t", lastActionAt: now.addingTimeInterval(-secondsAgo))
    }

    @Test("while walking, back goes to older actions and forward to newer")
    func targetIndexWhileWalking() {
        let a = UUID(), b = UUID(), c = UUID()
        let entries = [entry(a, 10), entry(b, 100), entry(c, 1000)]
        func index(_ focused: UUID, _ direction: PaneActionHistory.Direction) -> Int? {
            PaneActionHistory.targetIndex(entries: entries, focusedPanelId: focused, walkPanelId: focused, direction: direction)
        }
        #expect(index(a, .back) == 1)
        #expect(index(b, .back) == 2)
        #expect(index(c, .back) == nil, "nothing older")
        #expect(index(c, .forward) == 1)
        #expect(index(b, .forward) == 0)
        #expect(index(a, .forward) == nil, "already at the newest")
        #expect(PaneActionHistory.targetIndex(entries: [], focusedPanelId: a, walkPanelId: a, direction: .back) == nil)
    }

    @Test("a pane reached by clicking restarts the walk at the newest action")
    func targetIndexAfterClick() {
        let a = UUID(), b = UUID(), c = UUID(), d = UUID(), stranger = UUID()
        let entries = [entry(a, 10), entry(b, 100), entry(c, 1000), entry(d, 10000)]
        func index(_ focused: UUID?, walk: UUID?, _ direction: PaneActionHistory.Direction) -> Int? {
            PaneActionHistory.targetIndex(entries: entries, focusedPanelId: focused, walkPanelId: walk, direction: direction)
        }
        // Clicked into c (written to long ago): back goes to the last pane
        // written to, not to the pane older than c.
        #expect(index(c, walk: nil, .back) == 0)
        #expect(index(c, walk: b, .back) == 0, "the walk was on b; clicking c restarts it")
        #expect(index(stranger, walk: nil, .back) == 0, "a pane never written to jumps to the last action")
        #expect(index(nil, walk: nil, .back) == 0)
        // Standing on the newest pane: back skips it.
        #expect(index(a, walk: nil, .back) == 1)
        // Forward only moves inside a walk.
        #expect(index(c, walk: nil, .forward) == nil)
        #expect(index(stranger, walk: nil, .forward) == nil)
    }

    @MainActor
    @Test("Cmd+[ from a clicked pane goes to the last pane written to, then keeps walking older")
    func navigateFromClickedPane() throws {
        let manager = TabManager()
        let workspace = try #require(manager.selectedWorkspace)
        let first = try #require(workspace.orderedPanelIds.first)
        let paneId = try #require(workspace.bonsplitController.focusedPaneId)
        func split() throws -> UUID {
            try #require(workspace.splitPaneWithNewTerminal(
                targetPane: paneId, orientation: .horizontal, insertFirst: false, workingDirectory: nil, initialInput: nil
            )).id
        }
        let second = try split(), third = try split(), fourth = try split()
        let now = Date()
        workspace.panelLastFocusedAt[first] = now
        workspace.panelLastFocusedAt[second] = now.addingTimeInterval(-60)
        workspace.panelLastFocusedAt[third] = now.addingTimeInterval(-3600)
        workspace.panelLastFocusedAt[fourth] = now.addingTimeInterval(-86400)

        workspace.focusPanel(third)
        #expect(manager.navigateBack())
        #expect(workspace.focusedPanelId == first, "back from a clicked pane lands on the newest action")
        #expect(manager.navigateBack())
        #expect(workspace.focusedPanelId == second)
        #expect(manager.navigateBack())
        #expect(workspace.focusedPanelId == third)
        #expect(manager.navigateForward())
        #expect(workspace.focusedPanelId == second)

        workspace.focusPanel(fourth)
        #expect(!manager.canNavigateForward, "a click ends the walk")
        #expect(manager.navigateBack())
        #expect(workspace.focusedPanelId == first)
    }

    @MainActor
    @Test("entries are ordered by last action and skip panes without one; focus alone changes nothing")
    func entriesFromWorkspace() throws {
        let workspace = Workspace()
        let first = try #require(workspace.orderedPanelIds.first)
        let paneId = try #require(workspace.bonsplitController.focusedPaneId)
        let second = try #require(workspace.splitPaneWithNewTerminal(
            targetPane: paneId, orientation: .horizontal, insertFirst: false, workingDirectory: nil, initialInput: nil
        )).id
        let third = try #require(workspace.splitPaneWithNewTerminal(
            targetPane: paneId, orientation: .horizontal, insertFirst: false, workingDirectory: nil, initialInput: nil
        )).id
        let now = Date()
        workspace.panelLastFocusedAt[first] = now.addingTimeInterval(-3600)
        workspace.panelLastFocusedAt[second] = now
        workspace.panelLastFocusedAt[third] = nil

        var entries = PaneActionHistory.entries(workspaces: [workspace])
        #expect(entries.map(\.id) == [second, first])
        #expect(entries.allSatisfy { $0.workspaceId == workspace.id })

        workspace.focusPanel(third)
        entries = PaneActionHistory.entries(workspaces: [workspace])
        #expect(entries.map(\.id) == [second, first], "focusing a pane is not an action")

        workspace.notePaneAction(panelId: first, at: now.addingTimeInterval(60))
        entries = PaneActionHistory.entries(workspaces: [workspace])
        #expect(entries.map(\.id) == [first, second], "acting moves the pane to the top")
    }

    @MainActor
    @Test("menu rows read pane first, then workspace, with the last action time")
    func formatter() {
        let entry = PaneActionHistoryEntry(id: UUID(), workspaceId: UUID(), workspaceTitle: "Proyectos", title: "golf — Scoring", lastActionAt: Date().addingTimeInterval(-90))
        let title = PaneActionHistoryFormatter.menuTitle(for: entry)
        #expect(title.hasPrefix("golf — Scoring - Proyectos"))
        #expect(title.contains("\n"))
    }
}
