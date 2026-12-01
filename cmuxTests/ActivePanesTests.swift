import CoreGraphics
import Foundation
import SwiftUI
import Testing

#if canImport(cmux_DEV)
@testable import cmux_DEV
#elseif canImport(cmux)
@testable import cmux
#endif

/// The ACTIVE view: panes that need input, run or are unread, from every
/// workspace, in one temporary grid that moves nothing.
@Suite("Active panes", .serialized)
struct ActivePanesTests {
    private func row(_ id: UUID, workspace: UUID = UUID(), status: PaneMenuEntry.Status = .running, isUnread: Bool = false) -> SidebarPaneRow {
        SidebarPaneRow(
            id: id, workspaceId: workspace, workspaceTitle: "ws", title: "t", color: .red, status: status,
            lastActionAt: nil, isFocused: false, layoutIndex: 0, isUnread: isUnread
        )
    }

    // MARK: - Grid

    @Test("the grid is even: equal rows, equal widths inside a row, no overlap, all the space used")
    func gridFillsTheSpaceEvenly() throws {
        let size = CGSize(width: 1840, height: 1234)
        let spacing: CGFloat = 6
        for count in 1...20 {
            let frames = ActivePanesGridMath.frames(count: count, size: size, spacing: spacing)
            #expect(frames.count == count)
            let rows = Dictionary(grouping: frames, by: \.minY).values.map { $0.sorted { $0.minX < $1.minX } }
            #expect(Set(frames.map { ($0.height * 100).rounded() }).count == 1, "\(count) panes: rows share one height")
            for row in rows {
                #expect(Set(row.map { ($0.width * 100).rounded() }).count == 1, "\(count) panes: a row shares one width")
                let last = try #require(row.last)
                #expect(abs(last.maxX - size.width) < 0.01)
            }
            #expect(abs((frames.map(\.maxY).max() ?? 0) - size.height) < 0.01)
            let rowCounts = rows.map(\.count)
            #expect((rowCounts.max() ?? 0) - (rowCounts.min() ?? 0) <= 1, "\(count) panes: rows differ by one at most")
            for (index, frame) in frames.enumerated() {
                for other in frames.dropFirst(index + 1) {
                    #expect(!frame.insetBy(dx: 0.01, dy: 0.01).intersects(other))
                }
            }
        }
        #expect(ActivePanesGridMath.frames(count: 0, size: size, spacing: spacing).isEmpty)
    }

    @Test("the grid picks a readable shape for the window")
    func gridColumns() {
        let wide = CGSize(width: 1840, height: 1234)
        #expect(ActivePanesGridMath.columns(count: 1, size: wide) == 1)
        #expect(ActivePanesGridMath.columns(count: 2, size: wide) == 2)
        #expect(ActivePanesGridMath.columns(count: 4, size: wide) == 2)
        #expect(ActivePanesGridMath.columns(count: 6, size: wide) == 3)
        #expect(ActivePanesGridMath.columns(count: 9, size: wide) == 3)
        let tall = CGSize(width: 600, height: 1200)
        #expect(ActivePanesGridMath.columns(count: 2, size: tall) == 1, "stacked when the window is tall")
        #expect(ActivePanesGridMath.columns(count: 3, size: .zero) == 1)
    }

    // MARK: - Tiles

    @MainActor
    @Test("tiles join the sections; they keep their place and new ones go last")
    func tilesKeepTheirPlace() {
        let a = UUID(), b = UUID(), c = UUID(), d = UUID(), e = UUID()
        var snapshot = SidebarPanesSnapshot()
        snapshot.needsInput = [row(a, status: .needsInput)]
        snapshot.running = [row(b)]
        snapshot.unread = [row(c, status: .idle, isUnread: true)]
        snapshot.background = [row(e, status: .background)]
        let first = ActivePanesModel.tiles(from: snapshot, keeping: [])
        #expect(first.map(\.id) == [a, b, c, e])
        #expect(first.map(\.kind) == [.needsInput, .running, .unread, .background])
        snapshot.background = []

        // a is answered and runs, b finished unseen, c was read, d starts.
        snapshot.needsInput = []
        snapshot.running = [row(d), row(a)]
        snapshot.unread = [row(b, status: .idle, isUnread: true)]
        let second = ActivePanesModel.tiles(from: snapshot, keeping: first)
        #expect(second.map(\.id) == [a, b, d], "a and b stay put, c is gone, d goes last")
        #expect(second.map(\.kind) == [.running, .unread, .running], "labels follow the status")
    }

    @Test("a pane that finishes under your eyes in ACTIVE stays, unread, until you leave it")
    func finishingInsideActive() {
        func unread(_ was: Bool, _ previous: PaneMenuEntry.Status, _ current: PaneMenuEntry.Status, from wasSeen: Bool, to isAttended: Bool) -> Bool {
            PaneUnreadTracker.isUnread(
                wasUnread: was, previous: previous, current: current,
                wasSeen: wasSeen, isAttended: isAttended, isFocused: isAttended, isActiveTile: true
            )
        }
        #expect(unread(false, .running, .idle, from: true, to: true))
        #expect(unread(true, .idle, .idle, from: true, to: true), "still there while you read it")
        #expect(!unread(true, .idle, .idle, from: true, to: false), "read when you leave it")
        #expect(!unread(true, .idle, .running, from: true, to: true), "prompting it moves it to Running")
        #expect(!unread(false, .idle, .idle, from: true, to: true), "nothing finished")
        #expect(
            !PaneUnreadTracker.isUnread(wasUnread: false, previous: .running, current: .idle, wasSeen: false, isAttended: true, isFocused: true),
            "outside ACTIVE, seeing it finish is reading it"
        )
    }

    // MARK: - Opening, focusing, leaving

    /// Two workspaces: the first has two panes, the second one. Pane 0 of the
    /// first and the pane of the second are running.
    @MainActor
    private func makeFixture() throws -> (manager: TabManager, first: Workspace, second: Workspace, idle: UUID, running: UUID, other: UUID) {
        let manager = TabManager()
        let first = try #require(manager.selectedWorkspace)
        let running = try #require(first.focusedPanelId)
        let paneId = try #require(first.bonsplitController.focusedPaneId)
        let idle = try #require(first.splitPaneWithNewTerminal(
            targetPane: paneId, orientation: .horizontal, insertFirst: false, workingDirectory: nil, initialInput: nil
        )).id
        let second = manager.addWorkspace(select: false)
        let other = try #require(second.focusedPanelId)
        first.setAgentLifecycle(key: "claude_code", panelId: running, lifecycle: .running)
        second.setAgentLifecycle(key: "claude_code", panelId: other, lifecycle: .running)
        manager.selectWorkspace(first)
        first.focusPanel(idle)
        return (manager, first, second, idle, running, other)
    }

    @MainActor
    @Test("opening shows the tiles of every workspace and hides everything else")
    func presentShowsTiles() throws {
        let f = try makeFixture()
        let layoutBefore = f.first.orderedPanelIds
        f.manager.activePanes.present()
        #expect(f.manager.isShowingActivePanes)
        #expect(Set(f.manager.activePanes.tiles.map(\.id)) == [f.running, f.other])
        #expect(f.first.activeTilePanelIds == [f.running])
        #expect(f.second.activeTilePanelIds == [f.other])
        #expect(f.manager.activePanes.focusedTileId == nil, "the focused pane is not a tile")
        #expect(f.manager.activePanes.attendedPanelId(focusedPanelId: f.idle) == nil, "an off-screen pane is not being read")

        f.manager.activePanes.toggle()
        #expect(!f.manager.isShowingActivePanes)
        #expect(f.first.activeTilePanelIds == nil)
        #expect(f.second.activeTilePanelIds == nil)
        #expect(f.manager.selectedTabId == f.first.id)
        #expect(f.first.orderedPanelIds == layoutBefore)
        #expect(f.manager.activePanes.attendedPanelId(focusedPanelId: f.idle) == f.idle)
    }

    @MainActor
    @Test("typing in a tile focuses its pane without leaving ACTIVE, and closing takes you back")
    func focusingATileStays() throws {
        let f = try makeFixture()
        f.manager.activePanes.present()
        f.manager.activePanes.focusTile(f.other)
        #expect(f.manager.isShowingActivePanes, "you are not taken to the pane's home")
        #expect(f.manager.activePanes.focusedTileId == f.other)
        #expect(f.manager.selectedTabId == f.second.id)
        #expect(f.manager.activePanes.attendedPanelId(focusedPanelId: f.other) == f.other)

        f.manager.activePanes.focusTile(f.running)
        #expect(f.manager.isShowingActivePanes)
        #expect(f.manager.activePanes.focusedTileId == f.running)
        #expect(f.first.focusedPanelId == f.running)

        f.manager.activePanes.focusTile(f.other)
        f.manager.activePanes.toggle()
        #expect(f.manager.selectedTabId == f.first.id, "back where you opened it")
    }

    @MainActor
    @Test("going to a workspace or a pane on purpose closes ACTIVE and stays there")
    func navigationCloses() throws {
        let f = try makeFixture()
        f.manager.activePanes.present()
        f.manager.selectWorkspace(f.second)
        #expect(!f.manager.isShowingActivePanes)
        #expect(f.manager.selectedTabId == f.second.id)

        f.manager.activePanes.present()
        f.manager.selectWorkspace(f.second)
        #expect(!f.manager.isShowingActivePanes, "also when that workspace is already the selected one")

        f.manager.activePanes.present()
        #expect(f.manager.focusPane(panelId: f.running, workspaceId: f.first.id))
        #expect(!f.manager.isShowingActivePanes)
        #expect(f.manager.selectedTabId == f.first.id)
        #expect(f.first.focusedPanelId == f.running)
    }

    @MainActor
    @Test("a pane shortcut that lands outside the grid closes it; a status change does not")
    func focusMovingOutsideCloses() throws {
        let f = try makeFixture()
        let model = f.manager.activePanes
        func snapshot() -> SidebarPanesSnapshot {
            SidebarPanesSnapshot.build(workspaces: f.manager.tabs, selectedWorkspaceId: f.manager.selectedTabId)
        }
        model.present()
        model.focusTile(f.running)
        f.second.setAgentLifecycle(key: "claude_code", panelId: f.other, lifecycle: .idle)
        model.update(snapshot())
        #expect(model.isPresented)
        #expect(model.tiles.map(\.id) == [f.running], "done and read: it leaves the grid")
        #expect(f.second.activeTilePanelIds == [])

        f.first.focusPanel(f.idle)
        model.update(snapshot())
        #expect(!model.isPresented)
        #expect(f.first.focusedPanelId == f.idle)
    }

    @MainActor
    @Test("a pane of another workspace never takes the keyboard from the tile you type in")
    func otherWorkspacesDoNotStealTheKeyboard() throws {
        let f = try makeFixture()
        f.first.setAgentLifecycle(key: "claude_code", panelId: f.idle, lifecycle: .running)
        f.manager.activePanes.present()
        f.manager.activePanes.focusTile(f.other)

        // What a workspace does by itself when one of its panes closes.
        f.first.focusPanel(f.running)
        #expect(f.manager.selectedTabId == f.second.id)
        #expect(f.manager.activePanes.focusedTileId == f.other)
        #expect(f.first.focusedPanelId == f.running, "its own layout still moves on")
        #expect(f.first.terminalPanel(for: f.running)?.hostedView.debugPortalActive == false)

        f.manager.activePanes.focusTile(f.running)
        #expect(f.manager.selectedTabId == f.first.id, "choosing it yourself works")
        #expect(f.first.terminalPanel(for: f.running)?.hostedView.debugPortalActive == true)
    }

    @MainActor
    @Test("split, close and arrange do nothing while ACTIVE is open")
    func layoutCommandsAreOff() throws {
        let f = try makeFixture()
        f.manager.activePanes.present()
        f.manager.activePanes.focusTile(f.running)
        let panes = f.first.orderedPanelIds
        #expect(f.manager.createSplit(direction: .right) == nil)
        #expect(f.manager.createBrowserSplit(direction: .right) == nil)
        #expect(!f.manager.arrangePanes(rows: 2))
        f.manager.newSurface()
        f.manager.closeCurrentPanelWithConfirmation()
        f.manager.closeCurrentWorkspaceWithConfirmation()
        #expect(f.first.orderedPanelIds == panes)
        #expect(f.manager.tabs.count == 2)
        #expect(!f.first.bonsplitController.isSplitZoomed)

        f.manager.activePanes.dismiss(returning: true)
        #expect(f.manager.createSplit(direction: .right) != nil, "and work again after")
    }

    @MainActor
    @Test("a row of the Active card opens ACTIVE in that tile, not the pane's home")
    func activeCardRowOpensTile() throws {
        let f = try makeFixture()
        #expect(f.manager.activePanes.presentFocusing(f.other))
        #expect(f.manager.isShowingActivePanes)
        #expect(f.manager.activePanes.focusedTileId == f.other)
        f.manager.activePanes.dismiss(returning: true)
        #expect(f.manager.selectedTabId == f.first.id, "closing goes back where you were")

        #expect(!f.manager.activePanes.presentFocusing(f.idle), "an idle pane is not a tile")
        #expect(!f.manager.isShowingActivePanes, "and ACTIVE does not stay open for it")
        #expect(f.manager.selectedTabId == f.first.id)
    }

    @MainActor
    @Test("zoom fills the grid with the tile you are in, and again brings the grid back")
    func zoomInsideActive() throws {
        let f = try makeFixture()
        f.manager.activePanes.present()
        #expect(!f.manager.toggleFocusedSplitZoom(), "no tile focused: nothing to zoom")

        f.manager.activePanes.focusTile(f.running)
        #expect(f.manager.toggleFocusedSplitZoom())
        #expect(f.manager.activePanes.zoomedTileId == f.running)
        #expect(f.manager.activePanes.visibleTiles.map(\.id) == [f.running])
        #expect(f.first.activeTilePanelIds == [f.running])
        #expect(f.second.activeTilePanelIds == [], "the other tile leaves the screen")
        #expect(f.manager.isShowingActivePanes)
        #expect(!f.first.bonsplitController.isSplitZoomed, "the home layout is untouched")

        #expect(f.manager.toggleFocusedSplitZoom())
        #expect(f.manager.activePanes.zoomedTileId == nil)
        #expect(Set(f.manager.activePanes.visibleTiles.map(\.id)) == [f.running, f.other])
        #expect(f.second.activeTilePanelIds == [f.other])

        f.manager.toggleFocusedSplitZoom()
        f.manager.activePanes.dismiss(returning: true)
        #expect(f.manager.activePanes.zoomedTileId == nil, "closing ACTIVE drops the zoom")
        #expect(!f.first.bonsplitController.isSplitZoomed)
    }
}
