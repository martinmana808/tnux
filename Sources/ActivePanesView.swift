import AppKit
import Bonsplit
import CmuxAppKitSupportUI
import CmuxFoundation
import CmuxWorkspaces
import SwiftUI

/// The ACTIVE view: every pane that needs input, is running or is unread, in
/// an even grid, live and typable. See `ActivePanesModel`.
///
/// Hosted in its own AppKit view, like the panes of a split: laying out a
/// terminal makes AppKit ask its hosting view for a size, and inside the
/// window's own SwiftUI graph that re-enters an update in progress.
struct ActivePanesView: NSViewRepresentable {
    let model: ActivePanesModel
    let tabManager: TabManager
    let windowAppearance: WindowAppearanceSnapshot
    /// The right sidebar has the keyboard: no tile looks focused.
    let rightSidebarOwnsInputFocus: Bool

    func makeNSView(context: Context) -> ActivePanesHostingView {
        let view = ActivePanesHostingView(rootView: rootView(context: context))
        view.sizingOptions = []
        view.safeAreaRegions = []
        return view
    }

    func updateNSView(_ nsView: ActivePanesHostingView, context: Context) {
        nsView.rootView = rootView(context: context)
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: ActivePanesHostingView, context: Context) -> CGSize? {
        proposal.replacingUnspecifiedDimensions()
    }

    private func rootView(context: Context) -> AnyView {
        AnyView(
            ActivePanesContent(
                model: model,
                tabManager: tabManager,
                windowAppearance: windowAppearance,
                rightSidebarOwnsInputFocus: rightSidebarOwnsInputFocus
            )
            .environment(\.self, context.environment)
        )
    }
}

/// Dragging over a tile never moves the window.
final class ActivePanesHostingView: NSHostingView<AnyView> {
    override var mouseDownCanMoveWindow: Bool { false }
}

private struct ActivePanesContent: View {
    @ObservedObject var model: ActivePanesModel
    let tabManager: TabManager
    let windowAppearance: WindowAppearanceSnapshot
    let rightSidebarOwnsInputFocus: Bool

    @State private var config = WorkspaceContentView.resolveGhosttyAppearanceConfig(reason: "activePanes.initial")
    @ObservedObject private var tnuxColors = TnuxColorsObserver.shared
    @Environment(\.colorScheme) private var colorScheme

    private static let spacing: CGFloat = 6
    private static let portalPriority = 2

    var body: some View {
        let appearance = PanelAppearance.fromConfig(config)
        Group {
            if model.tiles.isEmpty {
                emptyState(foreground: Color(nsColor: appearance.foregroundColor))
            } else {
                ActivePanesGrid(spacing: Self.spacing) {
                    ForEach(model.visibleTiles) { tile in
                        tileView(tile, appearance: appearance)
                    }
                }
                .padding(Self.spacing)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(nsColor: appearance.contentBackgroundColor))
        .accessibilityIdentifier("ActivePanesView")
        .onReceive(NotificationCenter.default.publisher(for: .ghosttyConfigDidReload)) { _ in
            refreshAppearance(reason: "ghosttyConfigDidReload")
        }
        .onReceive(NotificationCenter.default.publisher(for: .ghosttyDefaultBackgroundDidChange)) { _ in
            refreshAppearance(reason: "ghosttyDefaultBackgroundDidChange")
        }
        .onChange(of: colorScheme) { _, _ in
            refreshAppearance(reason: "colorScheme")
        }
    }

    private func refreshAppearance(reason: String) {
        config = WorkspaceContentView.resolveGhosttyAppearanceConfig(reason: "activePanes.\(reason)")
    }

    private func emptyState(foreground: Color) -> some View {
        VStack(spacing: 8) {
            CmuxSystemSymbolImage(magnified: "checkmark.circle", pointSize: 30, weight: .regular)
                .foregroundStyle(foreground.opacity(0.6))
            Text(ActivePanesStrings.emptyTitle)
                .cmuxFont(.headline)
                .foregroundStyle(foreground)
            Text(ActivePanesStrings.emptyDetail)
                .cmuxFont(.subheadline)
                .foregroundStyle(foreground.opacity(0.6))
        }
    }

    @ViewBuilder
    private func tileView(_ tile: ActivePaneTile, appearance: PanelAppearance) -> some View {
        if let workspace = tabManager.tabs.first(where: { $0.id == tile.workspaceId }),
           let panel = workspace.panels[tile.id] {
            let isFocused = model.focusedTileId == tile.id && !rightSidebarOwnsInputFocus
            VStack(spacing: 0) {
                ActivePaneTileHeader(
                    tile: tile,
                    isFocused: isFocused,
                    foreground: Color(nsColor: appearance.foregroundColor),
                    status: tnuxColors.palette.status
                ) {
                    model.focusTile(tile.id)
                }
                PanelContentView(
                    panel: panel,
                    workspaceId: workspace.id,
                    // Its own pane identity, so the terminal's portal changes
                    // hands between the grid and home at once.
                    paneId: PaneID(id: tile.id),
                    isFocused: isFocused,
                    isSelectedInPane: true,
                    isVisibleInUI: true,
                    portalPriority: Self.portalPriority,
                    isSplit: model.visibleTiles.count > 1,
                    appearance: appearance,
                    windowAppearance: windowAppearance,
                    customSidebarTabManager: tabManager,
                    hasUnreadNotification: false,
                    terminalAgentContext: WorkspaceContentView.terminalAgentContext(panel: panel, workspace: workspace),
                    onFocus: { model.focusTile(tile.id, trigger: .terminalFirstResponder) },
                    onRequestPanelFocus: { model.focusTile(tile.id) },
                    onResumeAgentHibernation: { workspace.resumeAgentHibernation(panelId: tile.id, focus: true) },
                    onAutoResumeAgentHibernation: { workspace.resumeAgentHibernation(panelId: tile.id, focus: false) },
                    onTriggerFlash: { workspace.triggerDebugFlash(panelId: tile.id) }
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .clipped()
        }
    }
}

/// Places its subviews in the even grid, in order.
struct ActivePanesGrid: Layout {
    let spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout Void) -> CGSize {
        proposal.replacingUnspecifiedDimensions()
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout Void) {
        let frames = ActivePanesGridMath.frames(count: subviews.count, size: bounds.size, spacing: spacing)
        for (subview, frame) in zip(subviews, frames) {
            subview.place(
                at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY),
                anchor: .topLeading,
                proposal: ProposedViewSize(frame.size)
            )
        }
    }
}

/// A tile's strip: its status label, its title and where it lives. The
/// focused tile's strip takes the pane's color, like a focused tab strip.
private struct ActivePaneTileHeader: View {
    let tile: ActivePaneTile
    let isFocused: Bool
    /// The terminal's text color: the strip sits on the terminal background,
    /// which does not follow the window's light or dark appearance.
    let foreground: Color
    let status: SidebarStatusColors
    let onFocus: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            ActivePaneStatusLabel(kind: tile.kind, status: status)
            Text(tile.title)
                .cmuxFont(size: 12, weight: .semibold)
                .foregroundStyle(isFocused ? Color.black : foreground)
                .lineLimit(1)
                .truncationMode(.tail)
            Spacer(minLength: 4)
            Text(tile.workspaceTitle)
                .cmuxFont(size: 11, weight: .regular)
                .foregroundStyle(isFocused ? Color.black.opacity(0.65) : foreground.opacity(0.6))
                .lineLimit(1)
                .layoutPriority(-1)
        }
        .padding(.horizontal, 6)
        .frame(height: 28)
        .frame(maxWidth: .infinity)
        .background(isFocused ? tile.color : foreground.opacity(0.08))
        .contentShape(Rectangle())
        .onTapGesture(perform: onFocus)
        .safeHelp(tile.title)
        .accessibilityIdentifier("activePaneTile.\(tile.id.uuidString)")
    }
}

/// Orange Needs input, yellow Running, blue Unread, gray In Background: the
/// sidebar's colors.
struct ActivePaneStatusLabel: View {
    let kind: ActivePaneTile.Kind
    var status: SidebarStatusColors = .standard

    var body: some View {
        HStack(spacing: 4) {
            CmuxSystemSymbolImage(magnified: symbol, pointSize: 9, weight: .bold)
            Text(title)
                .cmuxFont(size: 10.5, weight: .bold)
                .textCase(.uppercase)
        }
        // Dark text on a light fill (yellow, orange), light on a dark one.
        .foregroundStyle(fillColor.isLightColor ? Color.black : Color.white)
        .padding(.horizontal, 7)
        .padding(.vertical, 3)
        .background(Capsule().fill(fill))
        .fixedSize()
    }

    private var title: String {
        switch kind {
        case .needsInput: return SidebarPanesStrings.needsInput
        case .running: return SidebarPanesStrings.running
        case .unread: return SidebarPanesStrings.unread
        case .background: return SidebarPanesStrings.background
        }
    }

    private var symbol: String {
        switch kind {
        case .needsInput: return "bell.fill"
        case .running: return "bolt.fill"
        case .unread: return "circle.fill"
        case .background: return "hourglass"
        }
    }

    private var fill: Color { Color(nsColor: fillColor) }

    private var fillColor: NSColor {
        switch kind {
        case .needsInput: return status.needsInput
        case .running: return status.running
        case .unread: return status.unread
        case .background: return status.background
        }
    }
}

/// Tnux ACTIVE as the first card of the sidebar, shaped like a workspace
/// card. Its header opens and closes the grid; inside, every pane that is
/// running, needs input, is unread or works in the background, grouped in
/// that order with no headings: each row's icon says which. Selected
/// (filled) while the grid is open. Values and closures only (snapshot
/// boundary rule).
struct SidebarActivePanesCard: View, Equatable {
    struct Model: Equatable {
        var needsInput: [SidebarPaneRow]
        var unread: [SidebarPaneRow]
        var running: [SidebarPaneRow]
        var background: [SidebarPaneRow]
        /// The grid is open.
        var isOn: Bool
        var isCollapsed: Bool
        /// The card's fill: a workspace card's, or the selected one's while
        /// the grid is open.
        var cardFill: NSColor
        /// The rows' focused fill, title and status colors.
        var rowColors: SidebarPaneRowColors
        /// Nil: primary text.
        var titleColor: NSColor?
        var now: Date

        /// Running, then needs input, unread, background.
        var rows: [SidebarPaneRow] {
            running + needsInput + unread + background
        }

        var hasRows: Bool {
            !needsInput.isEmpty || !unread.isEmpty || !running.isEmpty || !background.isEmpty
        }
    }

    struct Actions {
        let toggleGrid: () -> Void
        let toggleCollapsed: () -> Void
        let rows: SidebarPaneRowActions
    }

    let state: Model
    let fontScale: CGFloat
    let actions: Actions

    nonisolated static func == (lhs: SidebarActivePanesCard, rhs: SidebarActivePanesCard) -> Bool {
        lhs.state == rhs.state && lhs.fontScale == rhs.fontScale
    }

    @State private var isHeaderHovered = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: SidebarPaneMetrics.cardCornerRadius, style: .continuous)
        VStack(alignment: .leading, spacing: 0) {
            header
            if !state.isCollapsed, state.hasRows {
                VStack(alignment: .leading, spacing: 1) {
                    ForEach(state.rows) { row in
                        SidebarPaneRowView(
                            row: row,
                            showsWorkspace: true,
                            fontScale: fontScale,
                            now: state.now,
                            actions: actions.rows,
                            colors: state.rowColors,
                            horizontalPadding: SidebarPaneMetrics.cardRowContentHorizontalPadding
                        )
                        .equatable()
                    }
                }
                .padding(.horizontal, SidebarPaneMetrics.cardContentInset)
                .padding(.bottom, 5)
            }
        }
        .background {
            shape
                .fill(Color(nsColor: state.cardFill))
                .overlay(shape.fill(Color.primary.opacity(isHeaderHovered ? SidebarPaneMetrics.cardHoverOpacity : 0)))
                .allowsHitTesting(false)
        }
        .padding(.horizontal, SidebarWorkspaceListMetrics.rowOuterHorizontalPadding)
        .padding(.bottom, SidebarPaneMetrics.cardSpacing + 4)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityIdentifier("sidebarActivePanes")
    }

    private var header: some View {
        HStack(spacing: 6) {
            Button(action: actions.toggleGrid) {
                HStack(spacing: 7) {
                    Text(ActivePanesStrings.title)
                        .cmuxFont(size: 12.5 * fontScale, weight: .semibold)
                        .foregroundStyle(state.titleColor.map { Color(nsColor: $0) } ?? Color.primary)
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    let status = state.rowColors.status
                    count(state.running.count, symbol: "bolt.fill", color: Color(nsColor: status.running))
                    count(state.needsInput.count, symbol: "bell.fill", color: Color(nsColor: status.needsInput))
                    count(state.unread.count, symbol: "circle.fill", color: Color(nsColor: status.unread))
                    count(state.background.count, symbol: "hourglass", color: Color(nsColor: status.background))
                }
                .frame(minHeight: 16)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .safeHelp(state.isOn ? ActivePanesStrings.close : ActivePanesStrings.open)
            .accessibilityLabel(state.isOn ? ActivePanesStrings.close : ActivePanesStrings.open)
            if state.hasRows {
                let label = state.isCollapsed
                    ? String(localized: "sidebar.panes.showPanes", defaultValue: "Show panes")
                    : String(localized: "sidebar.panes.hidePanes", defaultValue: "Hide panes")
                Button(action: actions.toggleCollapsed) {
                    CmuxSystemSymbolImage(
                        magnified: state.isCollapsed ? "chevron.right" : "chevron.down",
                        pointSize: 9 * fontScale,
                        weight: .semibold
                    )
                    .foregroundStyle(Color.secondary)
                    .frame(width: 12)
                    .frame(minHeight: 16)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .safeHelp(label)
                .accessibilityLabel(label)
            }
        }
        .padding(.horizontal, SidebarWorkspaceListMetrics.rowContentHorizontalPadding)
        .padding(.vertical, 8)
        .contentShape(Rectangle())
        .onHover { isHeaderHovered = $0 }
    }

    @ViewBuilder
    private func count(_ value: Int, symbol: String, color: Color) -> some View {
        if value > 0 {
            HStack(spacing: 3) {
                CmuxSystemSymbolImage(magnified: symbol, pointSize: 8, weight: .semibold)
                    .foregroundStyle(color)
                Text(verbatim: "\(value)")
                    .cmuxFont(size: 10.5 * fontScale, weight: .medium)
                    .monospacedDigit()
                    .foregroundStyle(Color.secondary)
            }
        }
    }
}

/// Shared strings for the sidebar card, the Panes menu and the palette.
enum ActivePanesStrings {
    static var title: String { String(localized: "activePanes.title", defaultValue: "Active") }
    static var open: String { String(localized: "activePanes.open", defaultValue: "Show Active Panes") }
    static var close: String { String(localized: "activePanes.close", defaultValue: "Close Active Panes") }
    static var emptyTitle: String { String(localized: "activePanes.empty.title", defaultValue: "Nothing active") }
    static var emptyDetail: String {
        String(localized: "activePanes.empty.detail", defaultValue: "Panes that need input, are running, are unread or left something in the background show up here.")
    }
}
