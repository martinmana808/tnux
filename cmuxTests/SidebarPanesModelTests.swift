import CmuxSidebar
import Foundation
import Testing

#if canImport(cmux_DEV)
@testable import cmux_DEV
#elseif canImport(cmux)
@testable import cmux
#endif

/// The sidebar's pane rows: a value snapshot per window, plus the persisted
/// expand/view-all/sort choices shared with the menu and the palette.
@Suite("Sidebar panes")
struct SidebarPanesModelTests {
    @MainActor
    private func makeWorkspace(panes: Int) throws -> (Workspace, [UUID]) {
        let workspace = Workspace()
        var created = [try #require(workspace.orderedPanelIds.first)]
        for _ in 1..<panes {
            let paneId = try #require(workspace.bonsplitController.focusedPaneId)
            let panel = try #require(workspace.splitPaneWithNewTerminal(
                targetPane: paneId, orientation: .horizontal, insertFirst: false, workingDirectory: nil, initialInput: nil
            ))
            created.append(panel.id)
        }
        return (workspace, created)
    }

    @MainActor
    @Test("snapshot lists every pane in layout order and knows the focused one")
    func snapshotRows() throws {
        let (workspace, panels) = try makeWorkspace(panes: 3)
        workspace.focusPanel(panels[1])
        let now = Date()
        workspace.panelLastFocusedAt[panels[0]] = now.addingTimeInterval(-86_400 * 3)
        workspace.panelLastFocusedAt[panels[2]] = now

        let snapshot = SidebarPanesSnapshot.build(workspaces: [workspace], selectedWorkspaceId: workspace.id, now: now)
        #expect(snapshot.rows(for: workspace.id, sort: .layout).map(\.id) == panels)
        #expect(snapshot.focusedRowByWorkspace[workspace.id]?.id == panels[1])
        #expect(snapshot.rows(for: workspace.id, sort: .layout).map(\.isFocused) == [false, true, false])
        #expect(snapshot.rows(for: workspace.id, sort: .lastPrompted).map(\.id) == [panels[2], panels[0], panels[1]], "unknown age sinks to the bottom")
        #expect(snapshot.allRows.count == 3)
        #expect(snapshot.workspaceIds == [workspace.id])
        #expect(snapshot.builtAt <= now && now.timeIntervalSince(snapshot.builtAt) < 60, "rounded down to the minute")

        let unselected = SidebarPanesSnapshot.build(workspaces: [workspace], selectedWorkspaceId: nil, now: now)
        #expect(unselected.rows(for: workspace.id, sort: .layout).allSatisfy { !$0.isFocused }, "only the selected workspace's pane counts as focused")
        #expect(unselected.focusedRowByWorkspace[workspace.id]?.id == panels[1], "but the peek row is still known")
    }

    @MainActor
    @Test("the default Terminal title is dropped after the folder; a real title stays")
    func defaultTerminalTitleIsDropped() throws {
        let (workspace, panels) = try makeWorkspace(panes: 3)
        workspace.panelDirectories[panels[0]] = "/tmp/phlook"
        workspace.panelDirectories[panels[1]] = "/tmp/miofi"
        _ = workspace.setPanelCustomTitle(panelId: panels[1], title: "FINALCUT")
        workspace.panelDirectories.removeValue(forKey: panels[2])

        let titles = SidebarPanesSnapshot.build(workspaces: [workspace], selectedWorkspaceId: workspace.id)
            .rows(for: workspace.id, sort: .layout).map(\.title)
        #expect(titles[0] == "phlook", "folder alone says everything")
        #expect(titles[1] == "miofi — FINALCUT", "a name you gave stays")
        #expect(titles[2] == "Terminal", "with no folder there is nothing else to show")
    }

    @MainActor
    @Test("snapshots built within the same minute compare equal")
    func snapshotEquality() {
        // 1_000_020 and 1_000_050 share the minute starting at 1_000_020; 1_000_080 starts the next one.
        let a = SidebarPanesSnapshot.build(workspaces: [], selectedWorkspaceId: nil, now: Date(timeIntervalSinceReferenceDate: 1_000_020))
        let b = SidebarPanesSnapshot.build(workspaces: [], selectedWorkspaceId: nil, now: Date(timeIntervalSinceReferenceDate: 1_000_050))
        let c = SidebarPanesSnapshot.build(workspaces: [], selectedWorkspaceId: nil, now: Date(timeIntervalSinceReferenceDate: 1_000_080))
        #expect(a == b)
        #expect(a != c)
    }

    @MainActor
    @Test("preferences persist expanded workspaces, view all and sort")
    func preferences() throws {
        let suite = "SidebarPanesModelTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let a = UUID(), b = UUID()

        let preferences = SidebarPanesPreferences(defaults: defaults)
        #expect(preferences.expandedWorkspaceIds.isEmpty, "collapsed by default")
        #expect(preferences.viewAll == false)
        #expect(preferences.sort == .lastPrompted, "panes sort by last action by default")

        preferences.toggle(a)
        #expect(preferences.isExpanded(a))
        #expect(!preferences.allExpanded([a, b]))
        preferences.toggleAll([a, b])
        #expect(preferences.allExpanded([a, b]), "toggle all expands when any is collapsed")
        preferences.toggleAll([a, b])
        #expect(preferences.expandedWorkspaceIds.isEmpty, "and collapses when all are expanded")
        preferences.expandAll([b])
        preferences.viewAll = true
        preferences.sort = .layout

        let reloaded = SidebarPanesPreferences(defaults: defaults)
        #expect(reloaded.expandedWorkspaceIds == [b])
        #expect(reloaded.viewAll)
        #expect(reloaded.sort == .layout)
    }

    @MainActor
    @Test("jumping to a pane hidden by split zoom leaves zoom; the zoomed pane keeps it")
    func exitSplitZoomIfHiding() throws {
        let (workspace, panels) = try makeWorkspace(panes: 2)
        let zoomedPane = try #require(workspace.paneId(forPanelId: panels[0]))
        #expect(workspace.bonsplitController.togglePaneZoom(inPane: zoomedPane))
        #expect(workspace.bonsplitController.isSplitZoomed)

        #expect(!workspace.exitSplitZoomIfHiding(panelId: panels[0]), "the zoomed pane is already showing")
        #expect(workspace.bonsplitController.zoomedPaneId == zoomedPane)

        #expect(workspace.exitSplitZoomIfHiding(panelId: panels[1]))
        #expect(!workspace.bonsplitController.isSplitZoomed)
        #expect(!workspace.exitSplitZoomIfHiding(panelId: panels[1]), "nothing to leave when not zoomed")
    }

    // MARK: - Per-pane agent status (Tnux)

    /// What `set_status claude_code <value> --panel=<id>` does to a workspace.
    @MainActor
    private func report(_ value: String, panel: UUID, in workspace: Workspace, pid: pid_t? = nil) {
        let entry = SidebarStatusEntry(key: "claude_code", value: value, icon: nil, color: nil)
        workspace.setPanelStatusEntry(entry, panelId: panel)
        workspace.statusEntries["claude_code"] = entry
        if let pid {
            workspace.recordAgentPID(key: "claude_code", pid: pid, panelId: panel, refreshPorts: false)
        }
    }

    @MainActor
    @Test("two Claude panes in one workspace keep their own status")
    func perPaneStatusDoesNotLeak() throws {
        let (workspace, panels) = try makeWorkspace(panes: 3)
        // Pane 0 is mid-turn, pane 1 finished last (so it wrote the shared
        // workspace entry and owns the shared PID key), pane 2 has no agent.
        report("Running", panel: panels[0], in: workspace, pid: 101)
        workspace.setAgentLifecycle(key: "claude_code", panelId: panels[0], lifecycle: .running)
        report("Idle", panel: panels[1], in: workspace, pid: 102)
        workspace.setAgentLifecycle(key: "claude_code", panelId: panels[1], lifecycle: .idle)

        let snapshot = SidebarPanesSnapshot.build(workspaces: [workspace], selectedWorkspaceId: workspace.id)
        let status = Dictionary(uniqueKeysWithValues: snapshot.allRows.map { ($0.id, $0.status) })
        #expect(status[panels[0]] == .running, "the shared entry says Idle and pane 1 owns the PID key, but pane 0 is still running")
        #expect(status[panels[1]] == .idle)
        #expect(status[panels[2]] == PaneMenuEntry.Status.none, "a plain shell borrows nothing from its neighbours")
        #expect(snapshot.running.map(\.id) == [panels[0]])
    }

    @MainActor
    @Test("needs input is per pane, and a finished turn with background work reads Idle")
    func perPaneNeedsInputAndBackgroundIdle() throws {
        let (workspace, panels) = try makeWorkspace(panes: 2)
        // Pane 0 asked a question (AskUserQuestion sets the lifecycle first).
        workspace.setAgentLifecycle(key: "claude_code", panelId: panels[0], lifecycle: .needsInput)
        report("Needs input", panel: panels[0], in: workspace)
        // Pane 1's turn ended with a dev server still running: the lifecycle
        // stays running (hibernation must leave it alone), the status is Idle,
        // and together they read as In Background.
        workspace.setAgentLifecycle(key: "claude_code", panelId: panels[1], lifecycle: .running)
        report("Idle", panel: panels[1], in: workspace)

        let snapshot = SidebarPanesSnapshot.build(workspaces: [workspace], selectedWorkspaceId: workspace.id)
        #expect(snapshot.needsInput.map(\.id) == [panels[0]])
        #expect(snapshot.running.isEmpty, "a turn that ended is not Running, even with background work")
        #expect(workspace.paneAgentStatus(forPanelId: panels[1]).status == .background)
        #expect(snapshot.background.map(\.id) == [panels[1]])

        // Unread wins: what it said last is still waiting for you.
        let unread = SidebarPanesSnapshot.build(
            workspaces: [workspace], selectedWorkspaceId: workspace.id, unreadPanelIds: [panels[1]]
        )
        #expect(unread.unread.map(\.id) == [panels[1]])
        #expect(unread.background.isEmpty, "never in two sections at once")

        // The work ends and the next turn's Stop says so.
        workspace.setAgentLifecycle(key: "claude_code", panelId: panels[1], lifecycle: .idle)
        #expect(workspace.paneAgentStatus(forPanelId: panels[1]).status == .idle)
    }

    @MainActor
    @Test("a pane whose agent ended clears even when another pane owns the shared key")
    func clearAgentPIDForNonOwnerPane() throws {
        let (workspace, panels) = try makeWorkspace(panes: 2)
        report("Running", panel: panels[0], in: workspace, pid: 101)
        workspace.setAgentLifecycle(key: "claude_code", panelId: panels[0], lifecycle: .running)
        report("Running", panel: panels[1], in: workspace, pid: 102)
        workspace.setAgentLifecycle(key: "claude_code", panelId: panels[1], lifecycle: .running)

        // SessionEnd for pane 0: `clear_agent_pid claude_code --panel=<0> --clear-status`.
        #expect(workspace.clearAgentPID(key: "claude_code", panelId: panels[0], clearStatus: true))
        #expect(workspace.paneAgentStatus(forPanelId: panels[0]).status == PaneMenuEntry.Status.none)
        #expect(workspace.paneAgentStatus(forPanelId: panels[1]).status == .running, "the owner keeps running")
    }

    @MainActor
    @Test("clear_status and panel close drop the per-pane status")
    func perPaneStatusCleanup() throws {
        let (workspace, panels) = try makeWorkspace(panes: 2)
        report("Running", panel: panels[0], in: workspace)
        report("Running", panel: panels[1], in: workspace)
        #expect(workspace.clearPanelStatusEntry(key: "claude_code", panelId: nil))
        #expect(workspace.panelStatusEntriesByPanelId.isEmpty)

        report("Running", panel: panels[1], in: workspace)
        let panel = try #require(workspace.panels[panels[1]])
        _ = workspace.discardClosedPanelLifecycleState(
            panelId: panels[1], paneId: nil, panel: panel, origin: "test", closePanel: false,
            publishSurfaceClosedEvent: false, clearSurfaceNotifications: false, requestTransferredRemoteCleanup: false
        )
        #expect(workspace.panelStatusEntriesByPanelId[panels[1]] == nil)
    }

    // MARK: - Unread (Tnux)

    @Test("a pane turns unread when it finishes while you look elsewhere; leaving it reads it, not arriving")
    func unreadTransitions() {
        func unread(_ was: Bool, _ previous: PaneMenuEntry.Status?, _ current: PaneMenuEntry.Status, from wasSeen: Bool = false, to isAttended: Bool = false, focused: Bool? = nil) -> Bool {
            PaneUnreadTracker.isUnread(
                wasUnread: was, previous: previous, current: current, wasSeen: wasSeen, isAttended: isAttended, isFocused: focused ?? isAttended
            )
        }
        #expect(unread(false, .running, .idle))
        #expect(unread(false, .needsInput, .idle))
        #expect(unread(false, .running, PaneMenuEntry.Status.none), "the agent exited mid-turn")
        #expect(unread(false, .running, .background), "the turn ended and left something running")
        let afterBackground = unread(false, PaneMenuEntry.Status.background, PaneMenuEntry.Status.idle)
        #expect(afterBackground == false, "the background work ending is not a new message")
        #expect(!unread(false, .running, .idle, from: true, to: true), "you saw it finish")
        #expect(unread(false, .running, .idle, from: true, to: false), "it finished as you left")
        #expect(!unread(false, .running, .needsInput), "waiting on you is Needs input, not Unread")
        #expect(!unread(false, nil, .idle), "first sight (launch) is not a finish")
        #expect(!unread(false, .idle, .idle))
        #expect(unread(true, .idle, .running), "stays flagged while you stay away")

        #expect(unread(true, .idle, .idle, from: false, to: true), "focusing it does not read it")
        #expect(unread(true, .idle, .idle, from: true, to: true), "nor does staying on it")
        #expect(!unread(true, .idle, .idle, from: true, to: false), "leaving it does")
        #expect(unread(true, .idle, .idle, from: true, to: false, focused: true), "another app or window is not leaving it")
        #expect(unread(true, .idle, .idle, from: false, to: false, focused: false), "focus moving off a pane you never saw does not read it")
        #expect(!unread(true, .idle, .running, from: true, to: true), "prompting it moves it to Running")
        #expect(!unread(true, .idle, .needsInput, from: true, to: true))
    }

    @MainActor
    @Test("the tracker marks, persists and clears unread panes")
    func unreadTracker() throws {
        let suite = "SidebarPanesUnreadTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let a = UUID(), b = UUID()
        let tracker = PaneUnreadTracker(defaults: defaults)
        typealias O = PaneUnreadTracker.Observation

        #expect(!tracker.observe([O(panelId: a, status: .running, isAttended: false), O(panelId: b, status: .running, isAttended: true)]))
        #expect(tracker.observe([O(panelId: a, status: .idle, isAttended: false), O(panelId: b, status: .idle, isAttended: true)]))
        #expect(tracker.unreadPanelIds == [a], "a finished behind your back; b finished in front of you")
        #expect(PaneUnreadTracker(defaults: defaults).unreadPanelIds == [a], "survives a restart")

        #expect(!tracker.observe([O(panelId: a, status: .idle, isAttended: false)]), "nothing changes while you stay away")
        #expect(!tracker.observe([O(panelId: a, status: .idle, isAttended: true)]), "focusing it keeps it unread")
        #expect(tracker.observe([O(panelId: a, status: .idle, isAttended: false)]))
        #expect(tracker.unreadPanelIds.isEmpty, "leaving it reads it")

        // Focused on an unread pane, you switch to another app and come back.
        tracker.observe([O(panelId: a, status: .running, isAttended: false)])
        tracker.observe([O(panelId: a, status: .idle, isAttended: false)])
        #expect(tracker.unreadPanelIds == [a])
        #expect(!tracker.observe([O(panelId: a, status: .idle, isAttended: true)]), "you look at it")
        #expect(!tracker.observe([O(panelId: a, status: .idle, isAttended: false, isFocused: true)]), "another app: still unread")
        #expect(!tracker.observe([O(panelId: a, status: .idle, isAttended: true)]), "back: still unread")
        #expect(tracker.observe([O(panelId: a, status: .idle, isAttended: false, isFocused: false)]), "another pane reads it")
        #expect(tracker.unreadPanelIds.isEmpty)

        // A pane you looked at while it ran, then left, turns unread when it
        // finishes and stays so: having seen it before does not count.
        tracker.observe([O(panelId: a, status: .running, isAttended: true)])
        tracker.observe([O(panelId: a, status: .running, isAttended: false, isFocused: false)])
        tracker.observe([O(panelId: a, status: .idle, isAttended: false, isFocused: false)])
        #expect(!tracker.observe([O(panelId: a, status: .idle, isAttended: false, isFocused: false)]))
        #expect(tracker.unreadPanelIds == [a])
        tracker.markRead(a)

        tracker.observe([O(panelId: a, status: .running, isAttended: false), O(panelId: b, status: .running, isAttended: false)])
        tracker.observe([O(panelId: a, status: .idle, isAttended: false), O(panelId: b, status: .idle, isAttended: false)])
        #expect(tracker.unreadPanelIds == [a, b])
        tracker.markRead(a)
        #expect(tracker.unreadPanelIds == [b])
        tracker.markAllRead()
        #expect(tracker.unreadPanelIds.isEmpty)
        #expect(PaneUnreadTracker(defaults: defaults).unreadPanelIds.isEmpty)
    }

    @MainActor
    @Test("the Unread section lists finished unread panes only")
    func unreadSection() throws {
        let (workspace, panels) = try makeWorkspace(panes: 3)
        report("Idle", panel: panels[0], in: workspace)
        report("Running", panel: panels[1], in: workspace)
        let snapshot = SidebarPanesSnapshot.build(
            workspaces: [workspace],
            selectedWorkspaceId: workspace.id,
            unreadPanelIds: [panels[0], panels[1]]
        )
        #expect(snapshot.unread.map(\.id) == [panels[0]], "a running pane shows under Running, not Unread")
        #expect(snapshot.running.map(\.id) == [panels[1]])
        #expect(snapshot.allRows.first { $0.id == panels[1] }?.isUnread == true, "but keeps its flag for when it finishes")
    }

    @MainActor
    @Test("a pane that owns the agent key but has not reported does not borrow another pane's Running")
    func unreportedOwnerDoesNotBorrowSharedStatus() throws {
        let (workspace, panels) = try makeWorkspace(panes: 2)
        // Pane 0 is mid-turn and wrote the shared workspace entry. Pane 1 then
        // took the shared PID key (a pane moved in, or one whose hooks went to
        // another workspace) without reporting a status of its own.
        report("Running", panel: panels[0], in: workspace, pid: 101)
        workspace.setAgentLifecycle(key: "claude_code", panelId: panels[0], lifecycle: .running)
        workspace.recordAgentPID(key: "claude_code", pid: 102, panelId: panels[1], refreshPorts: false)

        let snapshot = SidebarPanesSnapshot.build(workspaces: [workspace], selectedWorkspaceId: workspace.id)
        let status = Dictionary(uniqueKeysWithValues: snapshot.allRows.map { ($0.id, $0.status) })
        #expect(status[panels[0]] == .running)
        #expect(status[panels[1]] == .idle, "an agent with no state of its own is idle, not the neighbour's Running")
        #expect(snapshot.running.map(\.id) == [panels[0]])
    }

    @MainActor
    @Test("a pane moved to another workspace carries its own status and lifecycle, not the shared entry")
    func movedPaneCarriesOwnState() throws {
        let (workspace, panels) = try makeWorkspace(panes: 2)
        report("Idle", panel: panels[1], in: workspace, pid: 102)
        workspace.setAgentLifecycle(key: "claude_code", panelId: panels[1], lifecycle: .idle)
        // Pane 0 speaks last: the shared entry now says Running, pane 1 still
        // owns the PID key.
        report("Running", panel: panels[0], in: workspace)
        workspace.setAgentLifecycle(key: "claude_code", panelId: panels[0], lifecycle: .running)

        let runtime = try #require(workspace.agentRuntimeState(forPanelId: panels[1]))
        #expect(runtime.statusEntries["claude_code"]?.value == "Idle", "the shared entry is pane 0's")
        #expect(runtime.panelStatusEntries["claude_code"]?.value == "Idle")
        #expect(runtime.lifecycles["claude_code"] == .idle)
        #expect(runtime.agentPIDs["claude_code"] == 102)
    }
}

/// Tnux: Claude hooks follow a pane moved to another workspace.
@Suite(.serialized)
struct ClaudeHookMovedPaneTests {
    private let oldWorkspaceId = "11111111-1111-1111-1111-111111111111"
    private let newWorkspaceId = "55555555-5555-5555-5555-555555555555"
    private let oldWorkspaceFocusedSurfaceId = "66666666-6666-6666-6666-666666666666"

    /// The session started in the old workspace (record and the agent's
    /// CMUX_WORKSPACE_ID say so); the pane then moved to the new workspace.
    private func runHook(
        _ subcommand: String,
        name: String,
        stdin: String,
        recordedSurfaceId: String? = nil,
        paneSlotHeldByForeignSession: Bool = false
    ) throws -> (snapshot: [String], recordedWorkspaceId: String?, recordedSurfaceId: String?, surfaceSlots: [String]) {
        let harness = ClaudeHookSurfaceResolutionSwiftTests()
        let context = try harness.makeClaudeHookContext(name: name)
        #expect(context.workspaceId == oldWorkspaceId)
        let storeURL = context.root.appendingPathComponent("claude-hook-sessions.json")
        let now = Date().timeIntervalSince1970
        let recordedSurface = recordedSurfaceId ?? context.surfaceId
        var sessions: [String: Any] = [
            "moved-session": [
                "sessionId": "moved-session",
                "workspaceId": oldWorkspaceId,
                "surfaceId": recordedSurface,
                "cwd": "/tmp/x",
                "startedAt": now,
                "updatedAt": now,
            ],
        ]
        if paneSlotHeldByForeignSession {
            // That session was once misrouted here; its record was corrected
            // to its own pane, the slot it took was not.
            sessions["foreign-session"] = [
                "sessionId": "foreign-session",
                "workspaceId": oldWorkspaceId,
                "surfaceId": oldWorkspaceFocusedSurfaceId,
                "cwd": "/tmp/y",
                "startedAt": now,
                "updatedAt": now,
            ]
        }
        let store: [String: Any] = [
            "version": 1,
            "sessions": sessions,
            "activeSessionsBySurface": [
                recordedSurface: [
                    "sessionId": paneSlotHeldByForeignSession ? "foreign-session" : "moved-session",
                    "updatedAt": now,
                ],
            ],
        ]
        try JSONSerialization.data(withJSONObject: store).write(to: storeURL)
        let ttyName = "ttys-\(name)"
        let handled = harness.startClaudeSurfaceResolutionServer(
            context: context,
            surfaces: [],
            ttyName: ttyName,
            ttySurfaceId: context.surfaceId,
            ttyWorkspaceId: newWorkspaceId,
            surfacesByWorkspace: [
                oldWorkspaceId: [(oldWorkspaceFocusedSurfaceId, "surface:1", true)],
                newWorkspaceId: [(context.surfaceId, "surface:2", true)],
            ]
        )
        let environment = harness.claudeHookEnvironment(
            context: context,
            surfaceId: context.surfaceId,
            ttyName: ttyName,
            storeURL: storeURL
        )
        let result = harness.runProcess(
            executablePath: context.cliPath,
            arguments: ["hooks", "claude", subcommand],
            environment: environment,
            standardInput: stdin,
            timeout: 5
        )
        #expect(handled.wait(timeout: .now() + 5) == .success)
        harness.assertSuccessfulHook(result)
        let snapshot = context.state.snapshot()
        var recordedWorkspace: String?
        var recordedSurfaceAfter: String?
        var surfaceSlots: [String] = []
        if let data = try? Data(contentsOf: storeURL),
           let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            if let sessions = object["sessions"] as? [String: Any],
               let record = sessions["moved-session"] as? [String: Any] {
                recordedWorkspace = record["workspaceId"] as? String
                recordedSurfaceAfter = record["surfaceId"] as? String
            }
            surfaceSlots = ((object["activeSessionsBySurface"] as? [String: Any]) ?? [:]).keys.sorted()
        }
        context.cleanup()
        return (snapshot, recordedWorkspace, recordedSurfaceAfter, surfaceSlots)
    }

    private func statusLines(_ snapshot: [String]) -> [String] {
        snapshot.filter { $0.hasPrefix("set_status claude_code ") }
    }

    @Test func promptSubmitAfterMoveMarksTheMovedPaneRunning() throws {
        let (snapshot, recorded, _, _) = try runHook(
            "prompt-submit",
            name: "moved-prompt",
            stdin: #"{"session_id":"moved-session","cwd":"/tmp/x","hook_event_name":"UserPromptSubmit","prompt":"hi"}"#
        )
        let lines = statusLines(snapshot)
        #expect(lines.contains { $0.hasPrefix("set_status claude_code Running ") && $0.contains("--tab=\(newWorkspaceId)") && $0.contains("--panel=22222222-2222-2222-2222-222222222222") },
                "Running must reach the pane in its new workspace; saw \(snapshot)")
        #expect(!snapshot.contains { ($0.hasPrefix("set_") || $0.hasPrefix("clear_") || $0.hasPrefix("notify")) && $0.contains(oldWorkspaceId) },
                "nothing may land in the old workspace or its focused pane; saw \(snapshot)")
        #expect(recorded == newWorkspaceId, "the session record follows the pane")
    }

    @Test func slotLeftBehindByAnotherSessionDoesNotSilenceThePane() throws {
        let (snapshot, _, _, slots) = try runHook(
            "prompt-submit",
            name: "foreign-slot",
            stdin: #"{"session_id":"moved-session","cwd":"/tmp/x","hook_event_name":"UserPromptSubmit","prompt":"hi"}"#,
            paneSlotHeldByForeignSession: true
        )
        let ownSurfaceId = "22222222-2222-2222-2222-222222222222"
        #expect(statusLines(snapshot).contains { $0.hasPrefix("set_status claude_code Running ") && $0.contains("--panel=\(ownSurfaceId)") },
                "a session that lives in another pane cannot make this one's hooks stale; saw \(snapshot)")
        #expect(slots == [ownSurfaceId])
    }

    @Test func stopAfterMoveMarksTheMovedPaneIdle() throws {
        let (snapshot, _, _, _) = try runHook(
            "stop",
            name: "moved-stop",
            stdin: #"{"session_id":"moved-session","cwd":"/tmp/x","hook_event_name":"Stop","last_assistant_message":"ok","background_tasks":[],"session_crons":[]}"#
        )
        let lines = statusLines(snapshot)
        #expect(lines.contains { $0.hasPrefix("set_status claude_code Idle ") && $0.contains("--tab=\(newWorkspaceId)") && $0.contains("--panel=22222222-2222-2222-2222-222222222222") },
                "Idle must reach the pane in its new workspace; saw \(snapshot)")
        #expect(!snapshot.contains { $0.contains(oldWorkspaceFocusedSurfaceId) },
                "the old workspace's focused pane must not be touched; saw \(snapshot)")
    }

    @Test func recordPointingAtAnotherPaneIsCorrectedByLaunchSurfaceAndBinding() throws {
        // An earlier misrouted hook saved the old workspace's focused pane
        // into the record. The launch surface (CMUX_SURFACE_ID) and the tty
        // binding agree on the real pane, so the hook goes there and the
        // record and its pane slot move with it.
        let (snapshot, workspace, surface, slots) = try runHook(
            "stop",
            name: "moved-wrong",
            stdin: #"{"session_id":"moved-session","cwd":"/tmp/x","hook_event_name":"Stop","last_assistant_message":"ok","background_tasks":[],"session_crons":[]}"#,
            recordedSurfaceId: oldWorkspaceFocusedSurfaceId
        )
        let ownSurfaceId = "22222222-2222-2222-2222-222222222222"
        #expect(statusLines(snapshot).contains { $0.hasPrefix("set_status claude_code Idle ") && $0.contains("--tab=\(newWorkspaceId)") && $0.contains("--panel=\(ownSurfaceId)") },
                "Idle must reach the real pane; saw \(snapshot)")
        #expect(!snapshot.contains { $0.contains(oldWorkspaceFocusedSurfaceId) && !$0.hasPrefix("{") },
                "the wrongly recorded pane must not be touched; saw \(snapshot)")
        #expect(workspace == newWorkspaceId)
        #expect(surface == ownSurfaceId)
        #expect(slots == [ownSurfaceId], "the pane slot leaves the wrongly recorded pane")
    }
}
