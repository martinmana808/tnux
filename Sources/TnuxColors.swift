import AppKit
import CmuxAppKitSupportUI
import CmuxFoundation
import CmuxSettings
import Combine
import SwiftUI

/// Needs input, Running, Unread and In Background: their icons, counts and
/// ACTIVE labels.
struct SidebarStatusColors: Equatable {
    var needsInput: NSColor
    var running: NSColor
    var unread: NSColor
    var background: NSColor

    static let standard = SidebarStatusColors(
        needsInput: .systemOrange,
        running: .systemYellow,
        unread: .systemBlue,
        background: .systemGray
    )
}

/// Every Tnux color, resolved: the one picked in Settings > Tnux Colors, or
/// the one derived from the terminal theme's background. The pane background
/// itself is not here: a picked one replaces the theme's background in the
/// terminal config, so `themeBackground` already carries it.
struct TnuxPalette: Equatable {
    /// The focused pane's terminal and tab strip.
    var focusedPane: NSColor
    /// The lines between panes; nil keeps the theme-derived line.
    var divider: NSColor?
    /// Painted over the sidebar; nil keeps the sidebar's own background.
    var sidebarBackground: NSColor?
    var workspaceCard: NSColor
    var selectedWorkspaceCard: NSColor
    var focusedPaneRow: NSColor
    /// Nil keeps the system's primary text color.
    var workspaceTitle: NSColor?
    var paneTitle: NSColor?
    var status: SidebarStatusColors

    /// The picked color for `key`, or nil.
    nonisolated static func picked(_ key: TnuxColorKey, defaults: UserDefaults = .standard) -> NSColor? {
        key.storedHex(in: defaults).flatMap { NSColor(hex: $0) }
    }

    static func resolve(themeBackground: NSColor, defaults: UserDefaults = .standard) -> TnuxPalette {
        func picked(_ key: TnuxColorKey) -> NSColor? { Self.picked(key, defaults: defaults) }
        let focusedPane = PaneFocusColorScheme.focusedBackground(themeBackground: themeBackground, defaults: defaults)
        let card = picked(.workspaceBackground) ?? PaneFocusColorScheme.cardBackground(themeBackground: themeBackground)
        let standard = SidebarStatusColors.standard
        return TnuxPalette(
            focusedPane: focusedPane,
            divider: picked(.divider),
            sidebarBackground: picked(.sidebarBackground),
            workspaceCard: card,
            selectedWorkspaceCard: picked(.workspaceActiveBackground) ?? card,
            focusedPaneRow: picked(.paneActiveBackground) ?? focusedPane,
            workspaceTitle: picked(.workspaceTitle),
            paneTitle: picked(.paneTitle),
            status: SidebarStatusColors(
                needsInput: picked(.needsInput) ?? standard.needsInput,
                running: picked(.running) ?? standard.running,
                unread: picked(.unread) ?? standard.unread,
                background: picked(.inBackground) ?? standard.background
            )
        )
    }

    /// What `key` looks like when nothing is picked, as `#RRGGBB`, for the
    /// Settings pickers. Text and translucent lines are flattened onto what
    /// they sit on.
    static func defaultHex(for key: TnuxColorKey, themeBackground: NSColor) -> String {
        let card = PaneFocusColorScheme.cardBackground(themeBackground: themeBackground)
        let text: NSColor = themeBackground.isLightColor ? .black : .white
        let standard = SidebarStatusColors.standard
        let color: NSColor
        switch key {
        case .paneBackground, .sidebarBackground:
            color = themeBackground
        case .divider:
            let line = WindowChromeColorResolver().separatorColor(forChromeBackground: themeBackground)
            color = flatten(line, onto: themeBackground)
        case .activePaneBackground, .paneActiveBackground:
            color = PaneFocusColorScheme.darkened(themeBackground)
        case .workspaceBackground, .workspaceActiveBackground:
            color = card
        case .workspaceTitle:
            color = text
        case .paneTitle:
            color = flatten(text.withAlphaComponent(0.85), onto: card)
        case .needsInput:
            color = standard.needsInput
        case .running:
            color = standard.running
        case .unread:
            color = standard.unread
        case .inBackground:
            color = standard.background
        }
        return "#" + PaneFocusColorScheme.hex(color)
    }

    private static func flatten(_ color: NSColor, onto base: NSColor) -> NSColor {
        guard let top = color.usingColorSpace(.sRGB), let bottom = base.usingColorSpace(.sRGB) else { return base }
        return bottom.blended(withFraction: top.alphaComponent, of: top.withAlphaComponent(1)) ?? base
    }
}

/// The current palette for SwiftUI: recomputed when a Tnux color or the
/// terminal theme changes. Held by the sidebar container (above its lazy
/// list); rows get the resolved values.
@MainActor
final class TnuxColorsObserver: ObservableObject {
    static let shared = TnuxColorsObserver()

    @Published private(set) var palette: TnuxPalette

    private var observers: [NSObjectProtocol] = []

    private init() {
        palette = TnuxPalette.resolve(themeBackground: GhosttyApp.shared.defaultBackgroundColor)
        for name in [TnuxColorKey.didChangeNotification, .ghosttyDefaultBackgroundDidChange, .ghosttyConfigDidReload] {
            observers.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.refresh() }
            })
        }
    }

    func refresh() {
        let next = TnuxPalette.resolve(themeBackground: GhosttyApp.shared.defaultBackgroundColor)
        if next != palette { palette = next }
    }
}

/// Paints the sidebar in the picked sidebar color; clear otherwise.
struct TnuxSidebarBackground: View {
    @ObservedObject private var colors = TnuxColorsObserver.shared

    var body: some View {
        if let color = colors.palette.sidebarBackground {
            Color(nsColor: color).ignoresSafeArea()
        } else {
            Color.clear
        }
    }
}

/// Repaints what SwiftUI does not redraw by itself when a Tnux color changes:
/// the terminals (a new pane background reloads the terminal config), the
/// dividers and tab strips, and the focused panes' darker background.
/// Coalesced, since dragging in the color panel sends a stream of changes.
@MainActor
final class TnuxColorsApplier {
    static let shared = TnuxColorsApplier()

    private var observer: NSObjectProtocol?
    private var pending: DispatchWorkItem?
    private var reloadsTerminalConfig = false

    func start() {
        guard observer == nil else { return }
        observer = NotificationCenter.default.addObserver(
            forName: TnuxColorKey.didChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            let key = notification.userInfo?["key"] as? String
            MainActor.assumeIsolated {
                self?.schedule(reloadsTerminalConfig: key == TnuxColorKey.paneBackground.rawValue)
            }
        }
    }

    private func schedule(reloadsTerminalConfig: Bool) {
        self.reloadsTerminalConfig = self.reloadsTerminalConfig || reloadsTerminalConfig
        pending?.cancel()
        let item = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated { self?.apply() }
        }
        pending = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12, execute: item)
    }

    private func apply() {
        pending = nil
        if reloadsTerminalConfig {
            reloadsTerminalConfig = false
            GhosttyApp.shared.reloadConfiguration(source: "tnux.colors.paneBackground")
        }
        TnuxColorsObserver.shared.refresh()
        AppDelegate.shared?.reapplyTnuxColors()
    }
}

extension AppDelegate {
    /// Every window: dividers and tab strips, then the focused panes.
    func reapplyTnuxColors() {
        for context in mainWindowContexts.values {
            context.tabManager.applyWindowBackdropModeForAllTabs(reason: "tnux.colors")
            for workspace in context.tabManager.tabs {
                workspace.reapplyPaneFocusScheme()
            }
        }
    }
}
