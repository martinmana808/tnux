import AppKit
import Foundation
import CmuxCore
import CmuxSettings
import Testing

#if canImport(cmux_DEV)
@testable import cmux_DEV
#elseif canImport(cmux)
@testable import cmux
#endif

/// Behavior coverage for the focused-pane color scheme and tab aging markers.
@Suite("Pane focus scheme and aging")
struct PaneFocusSchemeTests {
    @Test("activation darkens the theme background and only touches the background")
    func activationSequenceShape() {
        let theme = NSColor(calibratedRed: 0x20 / 255, green: 0x20 / 255, blue: 0x20 / 255, alpha: 1)
        let text = String(decoding: PaneFocusColorScheme.activationSequence(themeBackground: theme), as: UTF8.self)
        #expect(text == "\u{1B}]11;#131313\u{07}", "0x20 scaled by 0.6 is 0x13; no foreground or palette changes")
        #expect(PaneFocusColorScheme.hex(PaneFocusColorScheme.darkened(.white)) == "999999")
    }

    @Test("sidebar cards sit a little darker than the sidebar, far lighter than the focused pane")
    func cardBackgroundIsQuiet() {
        // The user's theme background, as measured on screen.
        let theme = NSColor(calibratedRed: 0x29 / 255, green: 0x2C / 255, blue: 0x33 / 255, alpha: 1)
        let card = PaneFocusColorScheme.cardBackground(themeBackground: theme)
        #expect(PaneFocusColorScheme.hex(card) == "24272D", "each channel scaled by 0.88")
        #expect(PaneFocusColorScheme.hex(PaneFocusColorScheme.darkened(theme)) == "191A1F", "the focused pane, for reference")
    }

    private func isolatedDefaults() throws -> (UserDefaults, String) {
        let suite = "TnuxColorsTests-\(UUID().uuidString)"
        return (try #require(UserDefaults(suiteName: suite)), suite)
    }

    @Test("with nothing picked every Tnux color follows the theme")
    func tnuxPaletteDefaults() throws {
        let (defaults, suite) = try isolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }
        let theme = NSColor(calibratedRed: 0x29 / 255, green: 0x2C / 255, blue: 0x33 / 255, alpha: 1)
        let palette = TnuxPalette.resolve(themeBackground: theme, defaults: defaults)
        #expect(PaneFocusColorScheme.hex(palette.focusedPane) == "191A1F")
        #expect(PaneFocusColorScheme.hex(palette.workspaceCard) == "24272D")
        #expect(palette.selectedWorkspaceCard == palette.workspaceCard, "no special fill for the selected workspace")
        #expect(palette.focusedPaneRow == palette.focusedPane, "the focused row matches the focused pane")
        #expect(palette.divider == nil && palette.sidebarBackground == nil)
        #expect(palette.workspaceTitle == nil && palette.paneTitle == nil)
        #expect(palette.status == .standard)
        #expect(TnuxPalette.defaultHex(for: .workspaceBackground, themeBackground: theme) == "#24272D")
        #expect(TnuxPalette.defaultHex(for: .activePaneBackground, themeBackground: theme) == "#191A1F")
    }

    @Test("every Tnux color has a default the settings can show, system colors included")
    func tnuxDefaultsAreHex() {
        let theme = NSColor(calibratedRed: 0x29 / 255, green: 0x2C / 255, blue: 0x33 / 255, alpha: 1)
        for key in TnuxColorKey.allCases {
            let hex = TnuxPalette.defaultHex(for: key, themeBackground: theme)
            #expect(TnuxColorKey.normalizedHex(hex) == hex, "\(key): \(hex)")
        }
        #expect(PaneFocusColorScheme.hex(.systemOrange).count == 6, "a catalog color converts instead of raising")
    }

    @Test("picked colors win, and colors that follow another follow the pick")
    func tnuxPalettePicks() throws {
        let (defaults, suite) = try isolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }
        let theme = NSColor(calibratedRed: 0x29 / 255, green: 0x2C / 255, blue: 0x33 / 255, alpha: 1)
        TnuxColorKey.activePaneBackground.setHex("102030", in: defaults)
        TnuxColorKey.workspaceBackground.setHex("#aabbcc", in: defaults)
        TnuxColorKey.running.setHex("#00FF00", in: defaults)
        #expect(TnuxColorKey.workspaceBackground.storedHex(in: defaults) == "#AABBCC")

        let palette = TnuxPalette.resolve(themeBackground: theme, defaults: defaults)
        #expect(PaneFocusColorScheme.hex(palette.focusedPane) == "102030")
        #expect(PaneFocusColorScheme.hex(palette.focusedPaneRow) == "102030", "the focused row follows the focused pane")
        #expect(PaneFocusColorScheme.hex(palette.selectedWorkspaceCard) == "AABBCC", "the selected card follows the card")
        #expect(PaneFocusColorScheme.hex(palette.status.running) == "00FF00")
        #expect(palette.status.needsInput == SidebarStatusColors.standard.needsInput)
        let sequence = String(decoding: PaneFocusColorScheme.activationSequence(themeBackground: theme, defaults: defaults), as: UTF8.self)
        #expect(sequence == "\u{1B}]11;#102030\u{07}", "the focused terminal gets the picked color")

        TnuxColorKey.activePaneBackground.setHex(nil, in: defaults)
        #expect(TnuxColorKey.activePaneBackground.storedHex(in: defaults) == nil)
        #expect(PaneFocusColorScheme.hex(TnuxPalette.resolve(themeBackground: theme, defaults: defaults).focusedPane) == "191A1F", "Reset goes back to the theme")
        TnuxColorKey.divider.setHex("not a color", in: defaults)
        #expect(TnuxColorKey.divider.storedHex(in: defaults) == nil)
    }

    @Test("deactivation resets only the background")
    func deactivationSequenceShape() {
        #expect(String(decoding: PaneFocusColorScheme.deactivationSequence, as: UTF8.self) == "\u{1B}]111\u{07}")
    }

    @MainActor
    @Test("focus toggles the scheme but does not count as an action; Enter does")
    func actionsNotFocusDriveTheGauge() throws {
        let workspace = Workspace(workingDirectory: "/tmp")
        let panel = try #require(workspace.focusedTerminalPanel)

        workspace.applyPaneFocusScheme(panelId: panel.id, active: true)
        #expect(workspace.paneFocusSchemeActivePanelIds.contains(panel.id))
        #expect(workspace.panelLastFocusedAt[panel.id] == nil, "focus alone leaves the gauge untouched")

        let first = Date(timeIntervalSince1970: 1_790_000_000)
        workspace.notePaneAction(panelId: panel.id, at: first)
        #expect(workspace.panelLastFocusedAt[panel.id] == first)
        let second = first.addingTimeInterval(5)
        workspace.notePaneAction(panelId: panel.id, at: second)
        #expect(workspace.panelLastFocusedAt[panel.id] == second, "rapid actions still move the stamp")

        workspace.applyPaneFocusScheme(panelId: panel.id, active: false)
        #expect(!workspace.paneFocusSchemeActivePanelIds.contains(panel.id))
        #expect(workspace.panelLastFocusedAt[panel.id] == second, "losing focus keeps the last action")
        workspace.notePaneAction(panelId: UUID(), at: second)
    }

    @MainActor
    @Test("a pane moved out while focused drops the focused look")
    func detachClearsFocusScheme() throws {
        let workspace = Workspace(workingDirectory: "/tmp")
        let panel = try #require(workspace.focusedTerminalPanel)
        workspace.applyPaneFocusScheme(panelId: panel.id, active: true)
        #expect(workspace.paneFocusSchemeActivePanelIds.contains(panel.id))
        let detached = try #require(workspace.detachSurface(panelId: panel.id))
        #expect(detached.panelId == panel.id)
        #expect(!workspace.paneFocusSchemeActivePanelIds.contains(panel.id))
    }

    @MainActor
    @Test("last-focus time round-trips through the session snapshot")
    func lastFocusedAtRoundTrips() throws {
        let workspace = Workspace(workingDirectory: "/tmp")
        let panel = try #require(workspace.focusedTerminalPanel)
        let focusedAt = Date(timeIntervalSince1970: 1_790_000_000)
        workspace.panelLastFocusedAt[panel.id] = focusedAt

        let snapshot = workspace.sessionSnapshot(includeScrollback: false)
        let panelSnapshot = try #require(snapshot.panels.first { $0.id == panel.id })
        #expect(panelSnapshot.lastFocusedAt == focusedAt.timeIntervalSince1970)

        let restored = Workspace()
        let restoredIds = restored.restoreSessionSnapshot(snapshot)
        let restoredId = try #require(restoredIds[panel.id])
        #expect(restored.panelLastFocusedAt[restoredId] == focusedAt)
    }
}
