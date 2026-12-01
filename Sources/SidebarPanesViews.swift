import AppKit
import Bonsplit
import SwiftUI

/// Row actions handed to pane rows as closures, never the store itself.
struct SidebarPaneRowActions {
    let select: (SidebarPaneRow) -> Void
    var markRead: (SidebarPaneRow) -> Void = { _ in }
}

/// One pane row: a status glyph prefix (in the Active card and the flat
/// list; workspace cards stay plain), `folder — title`, and a small age gauge
/// in the pane's identity color with the tab chip's semantics (full = acted
/// on today). No leading dot, so the title starts close to the workspace
/// title above it.
struct SidebarPaneRowView: View, Equatable {
    let row: SidebarPaneRow
    let showsWorkspace: Bool
    let fontScale: CGFloat
    let now: Date
    let actions: SidebarPaneRowActions
    /// Fill of the focused row (the focused pane's own background unless
    /// one is picked), title and status colors: Settings > Tnux Colors.
    let colors: SidebarPaneRowColors
    var horizontalPadding: CGFloat = SidebarPaneMetrics.rowContentHorizontalPadding
    /// The needs input / running / unread / background glyph before the title.
    var showsStatus: Bool = true

    nonisolated static func == (lhs: SidebarPaneRowView, rhs: SidebarPaneRowView) -> Bool {
        lhs.row == rhs.row && lhs.showsWorkspace == rhs.showsWorkspace && lhs.fontScale == rhs.fontScale && lhs.now == rhs.now
            && lhs.horizontalPadding == rhs.horizontalPadding && lhs.showsStatus == rhs.showsStatus
            && lhs.colors == rhs.colors
    }

    @State private var isHovered = false

    var body: some View {
        let fill = row.lastActionAt.map { BonsplitPaneAge.fill(since: $0, now: now) } ?? 0
        Button {
            actions.select(row)
        } label: {
            HStack(spacing: 6) {
                if showsStatus {
                    statusGlyph
                }
                titleLabel
                Spacer(minLength: 4)
                SidebarPaneAgeGauge(color: row.color, fill: fill)
                    .frame(width: SidebarPaneMetrics.gaugeSize.width, height: SidebarPaneMetrics.gaugeSize.height)
            }
            .padding(.vertical, 3)
            .padding(.horizontal, horizontalPadding)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(row.isFocused ? Color(nsColor: colors.focusedFill) : (isHovered ? Color.primary.opacity(0.06) : Color.clear))
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .contextMenu {
            if row.showsAsUnread {
                Button(SidebarPanesStrings.markRead) { actions.markRead(row) }
            }
        }
        .safeHelp(tooltip)
        .accessibilityIdentifier("sidebarPane.\(row.id.uuidString)")
    }

    private var tooltip: String {
        let age = BonsplitPaneAge.tooltip(lastActionAt: row.lastActionAt, now: now)
        if row.showsAsUnread {
            return SidebarPanesStrings.unreadTooltip + "\n" + age
        }
        if row.status == .background {
            return SidebarPanesStrings.backgroundTooltip + "\n" + age
        }
        return age
    }

    /// Bright like the workspace titles; the focused row is semibold on the
    /// focused pane's background. Unread shows as the blue dot, not as weight.
    private var title: some View {
        Text(row.title)
            .cmuxFont(size: 11.5 * fontScale, weight: row.isFocused ? .semibold : .regular)
            .foregroundStyle(titleColor)
            .lineLimit(1)
            .truncationMode(.tail)
    }

    private var titleColor: Color {
        if let picked = colors.title { return Color(nsColor: picked) }
        return row.isFocused ? Color.primary : Color.primary.opacity(0.85)
    }

    /// In the Active card and the flat list the workspace name follows the
    /// title in muted text, only when both fit; a squeezed name is noise.
    @ViewBuilder
    private var titleLabel: some View {
        if showsWorkspace, !row.workspaceTitle.isEmpty {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 5) {
                    title.fixedSize()
                    Text(row.workspaceTitle)
                        .cmuxFont(size: 11 * fontScale, weight: .regular)
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                        .fixedSize()
                }
                title
            }
        } else {
            title
        }
    }

    @ViewBuilder
    private var statusGlyph: some View {
        switch row.status {
        case .needsInput:
            CmuxSystemSymbolImage(magnified: "bell.fill", pointSize: 9, weight: .semibold)
                .foregroundStyle(Color(nsColor: colors.status.needsInput))
                .frame(width: 12, height: 12)
        case .running:
            CmuxSystemSymbolImage(magnified: "bolt.fill", pointSize: 9, weight: .semibold)
                .foregroundStyle(Color(nsColor: colors.status.running))
                .frame(width: 12, height: 12)
        case .background, .idle, .none:
            if row.isUnread {
                SidebarPaneUnreadDot(diameter: 7, color: colors.status.unread)
                    .frame(width: 12, height: 12)
            } else if row.status == .background {
                CmuxSystemSymbolImage(magnified: "hourglass", pointSize: 9, weight: .semibold)
                    .foregroundStyle(Color(nsColor: colors.status.background))
                    .frame(width: 12, height: 12)
            }
        }
    }
}

/// Unread: the pane finished while you were away. Blue, like unread mail.
struct SidebarPaneUnreadDot: View {
    let diameter: CGFloat
    var color: NSColor = SidebarStatusColors.standard.unread

    var body: some View {
        Circle()
            .fill(Color(nsColor: color))
            .frame(width: diameter, height: diameter)
            .accessibilityLabel(SidebarPanesStrings.unread)
    }
}

enum SidebarPaneMetrics {
    static let rowContentHorizontalPadding: CGFloat = 8
    /// The age gauge capsule at the end of a pane row.
    static let gaugeSize = CGSize(width: 28, height: 9)
    /// Workspace cards: the header and its pane rows inside one border.
    static let cardCornerRadius: CGFloat = 8
    /// Pane rows inside a card: their highlight sits this far in from the
    /// card border, and their text still lines up with the header title.
    static let cardContentInset: CGFloat = 4
    static let cardRowContentHorizontalPadding: CGFloat = SidebarWorkspaceListMetrics.rowContentHorizontalPadding - cardContentInset
    /// Space between one workspace card and the next.
    static let cardSpacing: CGFloat = 6
    /// Hovering a card's header lights the whole card by this much.
    static let cardHoverOpacity = 0.04
}

/// The card around a workspace's header and its pane rows: one fill
/// (`PaneFocusColorScheme.cardBackground`), no outline; hovering the header
/// lights the whole card. The selected workspace looks like the others.
/// Values only (snapshot boundary rule).
struct SidebarWorkspaceCard<Header: View, Rows: View>: View {
    let fill: NSColor
    @ViewBuilder let header: Header
    @ViewBuilder let rows: Rows

    @State private var isHeaderHovered = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: SidebarPaneMetrics.cardCornerRadius, style: .continuous)
        VStack(alignment: .leading, spacing: 0) {
            header
                .onHover { isHeaderHovered = $0 }
            rows
        }
        .background {
            shape
                .fill(Color(nsColor: fill))
                .overlay(shape.fill(Color.primary.opacity(isHeaderHovered ? SidebarPaneMetrics.cardHoverOpacity : 0)))
                .padding(.horizontal, SidebarWorkspaceListMetrics.rowOuterHorizontalPadding)
                .allowsHitTesting(false)
        }
    }
}

/// Bell / bolt / unread dot in front of a collapsed workspace's title when
/// one of its hidden panes needs input, is running, or finished unseen.
struct SidebarPaneStatusPrefix: View {
    let hasNeedsInput: Bool
    let hasRunning: Bool
    var hasUnread: Bool = false
    let pointSize: CGFloat
    var status: SidebarStatusColors = .standard

    var body: some View {
        HStack(spacing: 3) {
            if hasNeedsInput {
                CmuxSystemSymbolImage(magnified: "bell.fill", pointSize: pointSize, weight: .semibold)
                    .foregroundColor(Color(nsColor: status.needsInput))
            }
            if hasRunning {
                CmuxSystemSymbolImage(magnified: "bolt.fill", pointSize: pointSize, weight: .semibold)
                    .foregroundColor(Color(nsColor: status.running))
            }
            if hasUnread {
                SidebarPaneUnreadDot(diameter: pointSize * 0.7, color: status.unread)
            }
        }
        .frame(minHeight: pointSize * 1.6)
    }
}

/// A capsule whose colored fill shrinks from the right as the pane ages.
struct SidebarPaneAgeGauge: View {
    let color: Color
    let fill: Double

    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .leading) {
                Capsule().strokeBorder(color, lineWidth: 1.5)
                Capsule().fill(color)
                    .frame(width: max(0, geometry.size.width * CGFloat(min(1, max(0, fill)))))
            }
        }
    }
}

/// Uppercase block title in the sidebar ("Needs input", "Running", "Workspaces").
struct SidebarBlockTitle: View {
    let title: String
    let fontScale: CGFloat

    var body: some View {
        Text(title)
            .cmuxFont(size: 10.5 * fontScale, weight: .semibold)
            .foregroundStyle(.tertiary)
            .textCase(.uppercase)
            .lineLimit(1)
    }
}

/// Header of the workspace list: its title and the always-visible
/// Expand all / Collapse all, View all and Sort controls. Values and
/// closures only (snapshot boundary rule): it sits inside the LazyVStack.
struct SidebarWorkspacesHeader: View {
    struct Model: Equatable {
        var allExpanded: Bool
        var anyExpanded: Bool
        var viewAll: Bool
        var sortsByLastPrompted: Bool
    }

    struct Actions {
        let expandAll: () -> Void
        let collapseAll: () -> Void
        let toggleViewAll: () -> Void
        let toggleSort: () -> Void
    }

    let state: Model
    let fontScale: CGFloat
    let actions: Actions

    var body: some View {
        HStack(spacing: 2) {
            SidebarBlockTitle(
                title: state.viewAll
                    ? String(localized: "menu.panes.title", defaultValue: "Panes")
                    : String(localized: "sidebar.panes.workspacesHeader", defaultValue: "Workspaces"),
                fontScale: fontScale
            )
            Spacer(minLength: 4)
            control(symbol: "rectangle.expand.vertical", label: SidebarPanesStrings.expandAll, isOn: false, action: actions.expandAll)
                .disabled(state.viewAll || state.allExpanded)
            control(symbol: "rectangle.compress.vertical", label: SidebarPanesStrings.collapseAll, isOn: false, action: actions.collapseAll)
                .disabled(state.viewAll || !state.anyExpanded)
            control(
                symbol: "list.bullet",
                label: state.viewAll ? SidebarPanesStrings.viewByWorkspace : SidebarPanesStrings.viewAll,
                isOn: state.viewAll,
                action: actions.toggleViewAll
            )
            control(
                symbol: "clock.arrow.circlepath",
                label: state.sortsByLastPrompted ? SidebarPanesStrings.sortLayout : SidebarPanesStrings.sortLastPrompted,
                isOn: state.sortsByLastPrompted,
                action: actions.toggleSort
            )
        }
        .padding(.leading, SidebarWorkspaceListMetrics.rowOuterHorizontalPadding + SidebarPaneMetrics.rowContentHorizontalPadding)
        .padding(.trailing, SidebarWorkspaceListMetrics.rowOuterHorizontalPadding + 2)
        .padding(.bottom, 2)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func control(symbol: String, label: String, isOn: Bool, action: @escaping () -> Void) -> some View {
        SidebarHeaderControl(symbol: symbol, label: label, isOn: isOn, action: action)
    }
}

private struct SidebarHeaderControl: View {
    let symbol: String
    let label: String
    let isOn: Bool
    let action: () -> Void

    @Environment(\.isEnabled) private var isEnabled
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            CmuxSystemSymbolImage(magnified: symbol, pointSize: 10.5, weight: .medium)
                .foregroundStyle(isOn ? cmuxAccentColor() : Color(nsColor: .secondaryLabelColor))
                .opacity(isEnabled ? 1 : 0.35)
                .frame(width: 20, height: 20, alignment: .center)
                .background(
                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .fill(isHovered && isEnabled ? Color.primary.opacity(0.08) : Color.clear)
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .safeHelp(label)
        .accessibilityLabel(label)
    }
}

/// What a workspace card header shows at its trailing edge.
struct SidebarWorkspacePaneListAccessory: Equatable {
    let isExpanded: Bool
    let paneCount: Int
    let hasNeedsInput: Bool
    let hasRunning: Bool
    var hasUnread: Bool = false
    /// Pane rows sit below the header (expanded, or the collapsed peek).
    let showsRowsBelow: Bool
    /// Settings > Tnux Colors: the workspace title (nil: primary text) and
    /// the status icons before a collapsed title.
    var titleColor: NSColor? = nil
    var status: SidebarStatusColors = .standard
}

/// What a pane row paints with, resolved from Settings > Tnux Colors.
struct SidebarPaneRowColors: Equatable {
    var focusedFill: NSColor
    /// Nil: primary text.
    var title: NSColor?
    var status: SidebarStatusColors
}

/// The pane list toggle inside a workspace card header: `5 ›` when
/// collapsed, `5 ⌄` when open, so the control keeps its shape.
struct SidebarWorkspacePaneListToggle: View {
    let accessory: SidebarWorkspacePaneListAccessory
    let color: Color
    let countFont: Font
    let symbolPointSize: CGFloat
    let toggle: () -> Void

    var body: some View {
        let label = accessory.isExpanded
            ? String(localized: "sidebar.panes.hidePanes", defaultValue: "Hide panes")
            : String(localized: "sidebar.panes.showPanes", defaultValue: "Show panes")
        Button(action: toggle) {
            HStack(spacing: 5) {
                Text(verbatim: "\(accessory.paneCount)")
                    .font(countFont)
                    .monospacedDigit()
                    .foregroundColor(color)
                CmuxSystemSymbolImage(
                    magnified: accessory.isExpanded ? "chevron.down" : "chevron.right",
                    pointSize: symbolPointSize,
                    weight: .semibold
                )
                .foregroundColor(color)
                .frame(width: 12)
            }
            .frame(minHeight: 16)
            .padding(.leading, 4)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .fixedSize()
        .safeHelp(label)
        .accessibilityLabel(label)
        .accessibilityIdentifier("sidebarWorkspacePaneToggle")
    }
}

/// Pane rows inside a workspace card: all of them when expanded, or just
/// the focused one as an Arc-style peek when collapsed.
struct SidebarWorkspacePaneRows: View {
    let rows: [SidebarPaneRow]
    let fontScale: CGFloat
    let now: Date
    let actions: SidebarPaneRowActions
    let colors: SidebarPaneRowColors

    var body: some View {
        if !rows.isEmpty {
            VStack(alignment: .leading, spacing: 1) {
                ForEach(rows) { row in
                    SidebarPaneRowView(
                        row: row,
                        showsWorkspace: false,
                        fontScale: fontScale,
                        now: now,
                        actions: actions,
                        colors: colors,
                        horizontalPadding: SidebarPaneMetrics.cardRowContentHorizontalPadding,
                        showsStatus: false
                    )
                    .equatable()
                }
            }
            .padding(.horizontal, SidebarPaneMetrics.cardContentInset)
            .padding(.vertical, 4)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// Shared strings for the sidebar controls, the Panes menu and the palette.
enum SidebarPanesStrings {
    static var expandAll: String { String(localized: "sidebar.panes.expandAll", defaultValue: "Expand All Workspaces") }
    static var collapseAll: String { String(localized: "sidebar.panes.collapseAll", defaultValue: "Collapse All Workspaces") }
    static var viewAll: String { String(localized: "sidebar.panes.viewAll", defaultValue: "View All Panes") }
    static var viewByWorkspace: String { String(localized: "sidebar.panes.viewByWorkspace", defaultValue: "View Panes by Workspace") }
    static var sortLayout: String { String(localized: "sidebar.panes.sort.layout", defaultValue: "Sort Panes by Layout") }
    static var sortLastPrompted: String { String(localized: "sidebar.panes.sort.lastPrompted", defaultValue: "Sort Panes by Last Prompted") }
    static var needsInput: String { String(localized: "menu.panes.needsInput", defaultValue: "Needs Input") }
    static var running: String { String(localized: "menu.panes.running", defaultValue: "Running") }
    static var unread: String { String(localized: "sidebar.panes.unread", defaultValue: "Unread") }
    static var background: String { String(localized: "sidebar.panes.background", defaultValue: "In Background") }
    static var backgroundTooltip: String {
        String(localized: "sidebar.panes.background.tooltip", defaultValue: "Claude is waiting on its own background work, not on you.")
    }
    static var markRead: String { String(localized: "sidebar.panes.markRead", defaultValue: "Mark as Read") }
    static var markAllRead: String { String(localized: "sidebar.panes.markAllRead", defaultValue: "Mark All Panes Read") }
    static var unreadTooltip: String {
        String(localized: "sidebar.panes.unread.tooltip", defaultValue: "Finished while you were away")
    }
}
