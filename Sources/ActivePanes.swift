import AppKit
import CmuxWorkspaces
import Combine
import Foundation
import SwiftUI

/// One pane on screen in the ACTIVE view: an immutable snapshot.
struct ActivePaneTile: Identifiable, Equatable {
    enum Kind: Equatable {
        case needsInput
        case running
        case unread
        case background
    }

    /// The panel id.
    let id: UUID
    let workspaceId: UUID
    let workspaceTitle: String
    let title: String
    let color: Color
    let kind: Kind

    init(row: SidebarPaneRow, kind: Kind) {
        id = row.id
        workspaceId = row.workspaceId
        workspaceTitle = row.workspaceTitle
        title = row.title
        color = row.color
        self.kind = kind
    }
}

/// Tnux ACTIVE view: every pane that needs input, is running, is unread or
/// left something running in the background, from all the window's
/// workspaces, side by side in one temporary grid.
///
/// Nothing moves: the grid borrows the panes' views and gives them back, and
/// no split tree is touched. A pane is a tile for as long as it has one of
/// those statuses. Focusing a tile also makes its pane the focused one at
/// home, so typing, the outline and the unread rules need no second model.
@MainActor
final class ActivePanesModel: ObservableObject {
    private struct Focus: Equatable {
        let workspaceId: UUID
        let panelId: UUID
    }

    @Published private(set) var isPresented = false
    @Published private(set) var tiles: [ActivePaneTile] = []
    @Published private(set) var focusedTileId: UUID?
    /// The tile zoomed to fill the grid (Toggle Pane Zoom), like a zoomed
    /// pane in a workspace. Only the grid changes; no split tree is touched.
    @Published private(set) var zoomedTileId: UUID?

    /// The tiles on screen: only the zoomed one while a tile is zoomed.
    var visibleTiles: [ActivePaneTile] {
        guard let zoomedTileId, let zoomed = tiles.first(where: { $0.id == zoomedTileId }) else { return tiles }
        return [zoomed]
    }

    private weak var tabManager: TabManager?
    private let unreadTracker: PaneUnreadTracker
    /// Feeds the grid while it is open; the sidebar may be hidden.
    private var panesModel: SidebarPanesModel?
    private var snapshotSubscription: AnyCancellable?
    private var returnWorkspaceId: UUID?
    private var lastFocus: Focus?
    private var isFocusingTile = false

    init(tabManager: TabManager, unreadTracker: PaneUnreadTracker = .shared) {
        self.tabManager = tabManager
        self.unreadTracker = unreadTracker
    }

    // MARK: - Open and close

    func toggle() {
        if isPresented {
            dismiss(returning: true)
        } else {
            present()
        }
    }

    func present() {
        guard !isPresented, let tabManager else { return }
        returnWorkspaceId = tabManager.selectedTabId
        lastFocus = currentFocus
        tiles = Self.tiles(from: buildSnapshot(), keeping: [])
        isPresented = true
        tabManager.setShowingActivePanes(true)
        refreshFocusedTile()
        applyTilesToWorkspaces()

        let panesModel = SidebarPanesModel(unreadTracker: unreadTracker)
        self.panesModel = panesModel
        panesModel.attach(tabManager)
        snapshotSubscription = panesModel.$snapshot
            .dropFirst()
            .sink { [weak self] in self?.update($0) }
    }

    /// `returning` goes back to the workspace you opened ACTIVE from; without
    /// it you stay wherever the navigation that closed ACTIVE took you.
    func dismiss(returning: Bool) {
        guard isPresented, let tabManager else { return }
        isPresented = false
        snapshotSubscription = nil
        panesModel = nil
        tiles = []
        focusedTileId = nil
        zoomedTileId = nil
        lastFocus = nil
        for workspace in tabManager.tabs {
            workspace.setPortalRenderingEnabled(false, reason: "activePanes.dismiss")
            workspace.setActiveTilePanelIds(nil)
        }
        tabManager.setShowingActivePanes(false)
        if returning,
           let returnWorkspaceId,
           returnWorkspaceId != tabManager.selectedTabId,
           let workspace = tabManager.tabs.first(where: { $0.id == returnWorkspaceId }) {
            tabManager.selectWorkspace(workspace)
        }
        returnWorkspaceId = nil
        tabManager.selectedWorkspace?.setPortalRenderingEnabled(true, reason: "activePanes.dismiss")
    }

    /// A row of the sidebar's Active card: opens ACTIVE (when closed) with
    /// you in that pane's tile, instead of taking you to the pane's home.
    /// False when the pane is not a tile; ACTIVE is then left as it was.
    @discardableResult
    func presentFocusing(_ panelId: UUID) -> Bool {
        let wasPresented = isPresented
        present()
        guard showsTile(panelId) else {
            if !wasPresented { dismiss(returning: true) }
            return false
        }
        focusTile(panelId)
        return focusedTileId == panelId
    }

    /// Going somewhere on purpose (a workspace, a pane row, a notification)
    /// closes ACTIVE. Focusing one of its own tiles does not.
    func leaveForNavigation() {
        guard isPresented, !isFocusingTile else { return }
        dismiss(returning: false)
    }

    // MARK: - Focus

    /// Lets you type in a tile without leaving the grid.
    func focusTile(_ panelId: UUID, trigger: FocusPanelTrigger = .standard) {
        guard isPresented,
              let tile = tiles.first(where: { $0.id == panelId }),
              let tabManager else { return }
        isFocusingTile = true
        defer { isFocusingTile = false }
        guard tabManager.focusPaneInPlace(panelId: panelId, workspaceId: tile.workspaceId, trigger: trigger) else { return }
        lastFocus = currentFocus
        refreshFocusedTile()
        // The tile you left sits in another workspace that stays on screen,
        // so it has to drop the focused look too.
        for workspace in tabManager.tabs where workspace.activeTilePanelIds?.isEmpty == false {
            workspace.reconcileTerminalPortalVisibilityForCurrentRenderedLayout()
        }
    }

    /// The pane you are looking at and typing in, given the window's focused
    /// pane. While ACTIVE is open a focused pane outside it is off screen.
    func attendedPanelId(focusedPanelId: UUID?) -> UUID? {
        guard isPresented else { return focusedPanelId }
        return focusedPanelId.flatMap { showsTile($0) ? $0 : nil }
    }

    /// Only the workspace of the tile you are in may move the keyboard.
    func allowsProgrammaticFocus(workspaceId: UUID) -> Bool {
        !isPresented || tabManager?.selectedTabId == workspaceId
    }

    func showsTile(_ panelId: UUID) -> Bool {
        isPresented && tiles.contains { $0.id == panelId }
    }

    // MARK: - Zoom

    /// Zooms the tile you are in to fill the grid, or brings the grid back.
    @discardableResult
    func toggleZoom() -> Bool {
        guard isPresented else { return false }
        if zoomedTileId != nil {
            zoomedTileId = nil
        } else {
            guard let focusedTileId else { return false }
            zoomedTileId = focusedTileId
        }
        applyTilesToWorkspaces()
        return true
    }

    // MARK: - Content

    func update(_ snapshot: SidebarPanesSnapshot) {
        guard isPresented else { return }
        let next = Self.tiles(from: snapshot, keeping: tiles)
        if next != tiles {
            let panesChanged = next.map(\.id) != tiles.map(\.id)
            tiles = next
            // A zoomed tile that left the grid takes the zoom with it.
            if let zoomedTileId, !tiles.contains(where: { $0.id == zoomedTileId }) {
                self.zoomedTileId = nil
            }
            if panesChanged { applyTilesToWorkspaces() }
        }
        closeIfFocusMovedOutside()
        refreshFocusedTile()
    }

    /// Tiles keep their place while they stay; new ones go last. Nothing jumps
    /// under your cursor because another pane changed status.
    static func tiles(from snapshot: SidebarPanesSnapshot, keeping current: [ActivePaneTile]) -> [ActivePaneTile] {
        let candidates = snapshot.needsInput.map { ActivePaneTile(row: $0, kind: .needsInput) }
            + snapshot.running.map { ActivePaneTile(row: $0, kind: .running) }
            + snapshot.unread.map { ActivePaneTile(row: $0, kind: .unread) }
            + snapshot.background.map { ActivePaneTile(row: $0, kind: .background) }
        let candidateById = Dictionary(candidates.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let currentIds = Set(current.map(\.id))
        return current.compactMap { candidateById[$0.id] } + candidates.filter { !currentIds.contains($0.id) }
    }

    private func buildSnapshot() -> SidebarPanesSnapshot {
        guard let tabManager else { return .empty }
        return SidebarPanesSnapshot.build(
            workspaces: tabManager.tabs,
            selectedWorkspaceId: tabManager.selectedTabId,
            unreadPanelIds: unreadTracker.unreadPanelIds
        )
    }

    private var currentFocus: Focus? {
        guard let workspace = tabManager?.selectedWorkspace, let panelId = workspace.focusedPanelId else { return nil }
        return Focus(workspaceId: workspace.id, panelId: panelId)
    }

    private func refreshFocusedTile() {
        let next = currentFocus.flatMap { showsTile($0.panelId) ? $0.panelId : nil }
        if next != focusedTileId { focusedTileId = next }
        // Focus moved to another tile (a pane shortcut): the zoom follows it,
        // like a zoomed pane hands its zoom to the pane you move to.
        if let zoomedTileId, let next, next != zoomedTileId {
            self.zoomedTileId = next
            applyTilesToWorkspaces()
        }
    }

    /// Pane shortcuts move the focus inside the home workspace. When that
    /// lands on a pane that is not a tile, follow it. A pane that closed hands
    /// its focus to a neighbour by itself: that is not going anywhere.
    private func closeIfFocusMovedOutside() {
        let focus = currentFocus
        let previous = lastFocus
        lastFocus = focus
        guard let focus, let previous, focus != previous, !showsTile(focus.panelId) else { return }
        let previousStillExists = tabManager?.tabs
            .first { $0.id == previous.workspaceId }?.panels[previous.panelId] != nil
        guard previousStillExists else { return }
        dismiss(returning: false)
    }

    private func applyTilesToWorkspaces() {
        guard let tabManager else { return }
        let tileIdsByWorkspace = Dictionary(grouping: visibleTiles, by: \.workspaceId).mapValues { Set($0.map(\.id)) }
        for workspace in tabManager.tabs {
            let tileIds = tileIdsByWorkspace[workspace.id] ?? []
            workspace.setActiveTilePanelIds(tileIds)
            workspace.setPortalRenderingEnabled(!tileIds.isEmpty, reason: "activePanes")
            guard !tileIds.isEmpty else { continue }
            workspace.reconcileTerminalPortalVisibilityForCurrentRenderedLayout()
            workspace.reconcileBrowserPortalVisibilityForCurrentRenderedLayout(reason: "activePanes")
            workspace.scheduleTerminalGeometryReconcile()
        }
    }
}

/// Even grid for the ACTIVE view: rows of equal height, and equal widths
/// inside each row.
enum ActivePanesGridMath {
    /// A terminal reads best a little wider than tall.
    private static let idealAspectRatio = 1.2
    /// How much worse a shape must be before uneven rows win over it.
    private static let unevenRowsPenalty = 0.7

    static func columns(count: Int, size: CGSize) -> Int {
        guard count > 1, size.width > 0, size.height > 0 else { return 1 }
        func cost(_ columns: Int) -> Double {
            let rows = (count + columns - 1) / columns
            let aspectRatio = (size.width / CGFloat(columns)) / (size.height / CGFloat(rows))
            return abs(log(Double(aspectRatio) / idealAspectRatio)) + (count % columns == 0 ? 0 : unevenRowsPenalty)
        }
        return (1...count).min { cost($0) < cost($1) } ?? 1
    }

    static func frames(count: Int, size: CGSize, spacing: CGFloat) -> [CGRect] {
        guard count > 0 else { return [] }
        let columns = columns(count: count, size: size)
        let rowSizes = PaneGridArrangement.groupSizes(count: count, groups: (count + columns - 1) / columns)
        let rowHeight = max(0, (size.height - spacing * CGFloat(rowSizes.count - 1)) / CGFloat(rowSizes.count))
        var frames: [CGRect] = []
        for (row, tilesInRow) in rowSizes.enumerated() {
            let width = max(0, (size.width - spacing * CGFloat(tilesInRow - 1)) / CGFloat(tilesInRow))
            for column in 0..<tilesInRow {
                frames.append(CGRect(
                    x: CGFloat(column) * (width + spacing),
                    y: CGFloat(row) * (rowHeight + spacing),
                    width: width,
                    height: rowHeight
                ))
            }
        }
        return frames
    }
}
