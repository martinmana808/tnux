import Foundation

/// Tnux's own colors (Settings > Tnux Colors). Each one is an optional
/// `#RRGGBB` override kept in `UserDefaults`; without one the app derives the
/// color from the terminal theme's background, as it always has.
///
/// Writers go through ``setHex(_:in:)`` so the app hears about the change
/// (``didChangeNotification``) and repaints terminals, dividers and the
/// sidebar at once.
public enum TnuxColorKey: String, CaseIterable, Identifiable, Sendable {
    /// Every pane's terminal background (overrides the theme's).
    case paneBackground
    /// The lines between panes.
    case divider
    /// The focused pane's background (and its tab strip).
    case activePaneBackground
    /// The sidebar's background.
    case sidebarBackground
    /// Every workspace card in the sidebar (and the Active card).
    case workspaceBackground
    /// The selected workspace's card.
    case workspaceActiveBackground
    /// The focused pane's row in the sidebar.
    case paneActiveBackground
    /// Workspace names in the sidebar.
    case workspaceTitle
    /// Pane names in the sidebar.
    case paneTitle
    /// Needs input: icons, counts and the ACTIVE label.
    case needsInput
    /// Running: icons, counts and the ACTIVE label.
    case running
    /// Unread: the dot, counts and the ACTIVE label.
    case unread
    /// In Background: icons, counts and the ACTIVE label.
    case inBackground

    public var id: String { rawValue }

    /// The `UserDefaults` key holding the override.
    public var defaultsKey: String { "tnux.colors.\(rawValue)" }

    /// Posted on the main thread after any override changes. `userInfo["key"]`
    /// is the changed key's raw value.
    public static let didChangeNotification = Notification.Name("tnux.colors.didChange")

    /// The stored override as `#RRGGBB`, or nil when the default applies.
    public func storedHex(in defaults: UserDefaults = .standard) -> String? {
        defaults.string(forKey: defaultsKey).flatMap(Self.normalizedHex)
    }

    /// Stores an override (`nil` goes back to the default) and announces it.
    public func setHex(_ hex: String?, in defaults: UserDefaults = .standard) {
        if let normalized = hex.flatMap(Self.normalizedHex) {
            guard defaults.string(forKey: defaultsKey) != normalized else { return }
            defaults.set(normalized, forKey: defaultsKey)
        } else {
            guard defaults.object(forKey: defaultsKey) != nil else { return }
            defaults.removeObject(forKey: defaultsKey)
        }
        NotificationCenter.default.post(name: Self.didChangeNotification, object: nil, userInfo: ["key": rawValue])
    }

    /// `#RRGGBB` in upper case, from `RRGGBB` or `#rrggbb`; nil for anything else.
    public static func normalizedHex(_ value: String) -> String? {
        var digits = value.trimmingCharacters(in: .whitespacesAndNewlines)
        if digits.hasPrefix("#") { digits.removeFirst() }
        guard digits.count == 6, digits.allSatisfy(\.isHexDigit) else { return nil }
        return "#" + digits.uppercased()
    }
}
