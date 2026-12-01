import CmuxSettings
import SwiftUI

/// **Tnux Colors** section: one picker per Tnux color (panes, dividers,
/// sidebar, statuses). A color you have not picked shows the one derived from
/// the terminal theme and keeps following it; Reset goes back to that.
@MainActor
public struct TnuxColorsSection: View {
    private let hostActions: SettingsHostActions

    @State private var storedHexByKey: [TnuxColorKey: String] = [:]
    /// Bumped on every external change so the pickers reconcile.
    @State private var revision = 0

    public init(hostActions: SettingsHostActions) {
        self.hostActions = hostActions
    }

    public var body: some View {
        Group {
            SettingsSectionHeader(String(localized: "settings.section.tnuxColors", defaultValue: "Tnux Colors"), section: .tnuxColors)
            SettingsCard {
                ForEach(Array(TnuxColorKey.allCases.enumerated()), id: \.element) { index, key in
                    if index > 0 {
                        SettingsCardDivider()
                    }
                    row(key)
                }
                SettingsCardDivider()
                SettingsCardNote(
                    String(localized: "settings.tnuxColors.note", defaultValue: "Colors you have not picked follow your terminal theme.")
                )
            }
        }
        .onAppear(perform: reload)
        .onReceive(NotificationCenter.default.publisher(for: TnuxColorKey.didChangeNotification)) { _ in
            reload()
        }
    }

    private func reload() {
        storedHexByKey = Dictionary(uniqueKeysWithValues: TnuxColorKey.allCases.compactMap { key in
            key.storedHex().map { (key, $0) }
        })
        revision += 1
    }

    @ViewBuilder
    private func row(_ key: TnuxColorKey) -> some View {
        let stored = storedHexByKey[key]
        let defaultHex = hostActions.tnuxColorDefaultHex(key)
        SettingsCardRow(configurationReview: .settingsOnly, key.title, subtitle: key.subtitle) {
            HStack(spacing: 8) {
                if stored != nil {
                    Button(String(localized: "settings.tnuxColors.reset", defaultValue: "Reset")) {
                        key.setHex(nil)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
                HexColorPicker(
                    storedHex: stored ?? defaultHex ?? "",
                    fallback: defaultHex.flatMap { Color(cmuxHex: $0) } ?? .gray,
                    reconcileRevision: revision
                ) { hex in
                    key.setHex(hex)
                }
                Text(stored ?? String(localized: "settings.tnuxColors.default", defaultValue: "Default"))
                    .cmuxFont(size: 12, weight: .medium, design: .monospaced)
                    .foregroundStyle(.secondary)
                    .frame(width: 76, alignment: .trailing)
            }
        }
        .accessibilityIdentifier("SettingsTnuxColor.\(key.rawValue)")
    }
}

extension TnuxColorKey {
    var title: String {
        switch self {
        case .paneBackground:
            return String(localized: "settings.tnuxColors.paneBackground", defaultValue: "Pane Background")
        case .divider:
            return String(localized: "settings.tnuxColors.divider", defaultValue: "Divider")
        case .activePaneBackground:
            return String(localized: "settings.tnuxColors.activePaneBackground", defaultValue: "Focused Pane Background")
        case .sidebarBackground:
            return String(localized: "settings.tnuxColors.sidebarBackground", defaultValue: "Sidebar Background")
        case .workspaceBackground:
            return String(localized: "settings.tnuxColors.workspaceBackground", defaultValue: "Workspace Card")
        case .workspaceActiveBackground:
            return String(localized: "settings.tnuxColors.workspaceActiveBackground", defaultValue: "Selected Workspace Card")
        case .paneActiveBackground:
            return String(localized: "settings.tnuxColors.paneActiveBackground", defaultValue: "Focused Pane Row")
        case .workspaceTitle:
            return String(localized: "settings.tnuxColors.workspaceTitle", defaultValue: "Workspace Title")
        case .paneTitle:
            return String(localized: "settings.tnuxColors.paneTitle", defaultValue: "Pane Title")
        case .needsInput:
            return String(localized: "settings.tnuxColors.needsInput", defaultValue: "Needs Input")
        case .running:
            return String(localized: "settings.tnuxColors.running", defaultValue: "Running")
        case .unread:
            return String(localized: "settings.tnuxColors.unread", defaultValue: "Unread")
        case .inBackground:
            return String(localized: "settings.tnuxColors.inBackground", defaultValue: "In Background")
        }
    }

    var subtitle: String {
        switch self {
        case .paneBackground:
            return String(localized: "settings.tnuxColors.paneBackground.subtitle", defaultValue: "Every terminal's background. Replaces the theme's.")
        case .divider:
            return String(localized: "settings.tnuxColors.divider.subtitle", defaultValue: "The lines between panes.")
        case .activePaneBackground:
            return String(localized: "settings.tnuxColors.activePaneBackground.subtitle", defaultValue: "The pane you are typing in, tab strip included.")
        case .sidebarBackground:
            return String(localized: "settings.tnuxColors.sidebarBackground.subtitle", defaultValue: "Behind the workspace cards.")
        case .workspaceBackground:
            return String(localized: "settings.tnuxColors.workspaceBackground.subtitle", defaultValue: "Every workspace card, and the Active card.")
        case .workspaceActiveBackground:
            return String(localized: "settings.tnuxColors.workspaceActiveBackground.subtitle", defaultValue: "The card of the workspace on screen.")
        case .paneActiveBackground:
            return String(localized: "settings.tnuxColors.paneActiveBackground.subtitle", defaultValue: "The focused pane's row in the sidebar.")
        case .workspaceTitle:
            return String(localized: "settings.tnuxColors.workspaceTitle.subtitle", defaultValue: "Workspace names in the sidebar.")
        case .paneTitle:
            return String(localized: "settings.tnuxColors.paneTitle.subtitle", defaultValue: "Pane names in the sidebar.")
        case .needsInput, .running, .unread, .inBackground:
            return String(localized: "settings.tnuxColors.status.subtitle", defaultValue: "Its icon, its count and its label in ACTIVE.")
        }
    }
}
