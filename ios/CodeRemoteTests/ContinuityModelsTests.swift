import XCTest
@testable import CodeRemote

final class ContinuityModelsTests: XCTestCase {
    func testClaudeActiveSessionDecodesLegacyAndAgentFields() throws {
        let legacy = """
        {"sessionId":"s1","cwd":"/tmp/a","title":"old","status":"idle","managed":false,"source":"cli"}
        """.data(using: .utf8)!
        let old = try JSONDecoder().decode(ClaudeActiveSession.self, from: legacy)
        XCTAssertFalse(old.isBackground)
        XCTAssertNil(old.agentId)
        XCTAssertEqual(old.sourceLabel, "CLI")

        let background = """
        {"sessionId":"s2","cwd":"/tmp/b","title":"bg","status":"blocked","managed":false,"source":"cli","agentId":"abc123","agentKind":"background","pid":123}
        """.data(using: .utf8)!
        let bg = try JSONDecoder().decode(ClaudeActiveSession.self, from: background)
        XCTAssertTrue(bg.isBackground)
        XCTAssertEqual(bg.agentId, "abc123")
        XCTAssertEqual(bg.pid, 123)
        XCTAssertEqual(bg.sourceLabel, "后台")

        let interactive = """
        {"sessionId":"s3","cwd":"/tmp/c","title":"cli","status":"idle","managed":false,"source":"cli","agentKind":"interactive","pid":456}
        """.data(using: .utf8)!
        let cli = try JSONDecoder().decode(ClaudeActiveSession.self, from: interactive)
        XCTAssertFalse(cli.isBackground)
        XCTAssertEqual(cli.sourceLabel, "终端")

        let managed = """
        {"sessionId":"s4","cwd":"/tmp/d","title":"app","status":"running","managed":true,"source":"host","forkedFromSessionId":"s1"}
        """.data(using: .utf8)!
        let app = try JSONDecoder().decode(ClaudeActiveSession.self, from: managed)
        XCTAssertEqual(app.sourceLabel, "应用")
        XCTAssertEqual(app.forkedFromSessionId, "s1")
        XCTAssertTrue(app.isWorking)
        XCTAssertTrue(bg.isWorking)
        XCTAssertFalse(cli.isWorking)
        XCTAssertFalse(old.isWorking)
        XCTAssertNil(old.phase)

        // Real `claude agents --json` emits "waiting"; it must count as active + waiting even from an old host.
        let waiting = try JSONDecoder().decode(ClaudeActiveSession.self, from: """
        {"sessionId":"s5","cwd":"/tmp/e","title":"wait","status":"waiting","managed":false,"source":"cli","agentKind":"interactive"}
        """.data(using: .utf8)!)
        XCTAssertEqual(waiting.sessionPhase, .waiting)
        XCTAssertTrue(waiting.isWaiting)
        XCTAssertTrue(waiting.isWorking)

        // New hosts send an explicit phase; it overrides raw status derivation.
        let phased = try JSONDecoder().decode(ClaudeActiveSession.self, from: """
        {"sessionId":"s6","cwd":"/tmp/f","title":"phased","status":"idle","phase":"waiting","managed":false,"source":"cli"}
        """.data(using: .utf8)!)
        XCTAssertEqual(phased.sessionPhase, .waiting)
        XCTAssertTrue(phased.isWaiting)
        XCTAssertTrue(phased.isWorking)

        let ended = try JSONDecoder().decode(ClaudeActiveSession.self, from: """
        {"sessionId":"s7","cwd":"/tmp/g","title":"gone","status":"exited","phase":"ended","managed":true,"source":"host"}
        """.data(using: .utf8)!)
        XCTAssertEqual(ended.sessionPhase, .ended)
        XCTAssertFalse(ended.isWorking)
        XCTAssertFalse(ended.isWaiting)
    }

    func testSessionKindBadgesAndBackgroundGuidance() throws {
        let bg = try JSONDecoder().decode(ClaudeActiveSession.self, from: """
        {"sessionId":"b1","cwd":"/tmp/a","title":"bg","status":"idle","managed":false,"source":"cli","agentId":"abc123","agentKind":"background"}
        """.data(using: .utf8)!)
        XCTAssertEqual(bg.kind, .background)
        XCTAssertEqual(bg.kindBadgeLabel, "后台会话")
        XCTAssertFalse(bg.requiresBackgroundConversion)

        let interactive = try JSONDecoder().decode(ClaudeActiveSession.self, from: """
        {"sessionId":"i1","cwd":"/tmp/b","title":"cli","status":"idle","managed":false,"source":"cli","agentKind":"interactive"}
        """.data(using: .utf8)!)
        XCTAssertEqual(interactive.kind, .interactive)
        XCTAssertEqual(interactive.kindBadgeLabel, "终端交互")
        XCTAssertTrue(interactive.requiresBackgroundConversion)

        let managed = try JSONDecoder().decode(ClaudeActiveSession.self, from: """
        {"sessionId":"m1","cwd":"/tmp/c","title":"app","status":"running","managed":true,"source":"host"}
        """.data(using: .utf8)!)
        XCTAssertEqual(managed.kind, .managed)
        XCTAssertEqual(managed.kindBadgeLabel, "应用托管")
        XCTAssertFalse(managed.requiresBackgroundConversion)

        let legacy = try JSONDecoder().decode(ClaudeActiveSession.self, from: """
        {"sessionId":"l1","cwd":"/tmp/d","title":"old","status":"idle","managed":false,"source":"cli"}
        """.data(using: .utf8)!)
        XCTAssertEqual(legacy.kind, .unknown)
        XCTAssertNil(legacy.kindBadgeLabel)
        XCTAssertTrue(legacy.requiresBackgroundConversion)

        XCTAssertEqual(
            ClaudeTerminalGuidance.backgroundResumeCommand(sessionId: "abc-123"),
            "claude --bg --resume 'abc-123'"
        )
        XCTAssertEqual(
            ClaudeTerminalGuidance.backgroundResumeCommand(sessionId: "a'b"),
            "claude --bg --resume 'a'\\''b'"
        )
    }

    func testHarnessMetaMessagesAreFilteredFromDialogue() {
        XCTAssertTrue(SessionDialogueFilter.isHarnessMeta("<task-notification>\n<task-id>abc</task-id>\n</task-notification>"))
        XCTAssertTrue(SessionDialogueFilter.isHarnessMeta("<system-reminder>\nRead\n</system-reminder>"))
        XCTAssertTrue(SessionDialogueFilter.isHarnessMeta("<local-command-caveat>The command below...</local-command-caveat>"))
        XCTAssertTrue(SessionDialogueFilter.isHarnessMeta("This session is being continued from a previous conversation that ran out of context.\n\n<system-reminder>...</system-reminder>"))
        XCTAssertFalse(SessionDialogueFilter.isHarnessMeta("帮我看一下 <task-notification> 这个标签是什么"))
        XCTAssertFalse(SessionDialogueFilter.isHarnessMeta("继续"))
        XCTAssertFalse(SessionDialogueFilter.isHarnessMeta("<task-notification> 未闭合的普通文字"))
    }

    func testWorkspaceBrowseResponseDecodes() throws {
        let json = """
        {"path":"/Users/me/project","parent":"/Users/me","home":"/Users/me","entries":[{"name":"Sources","path":"/Users/me/project/Sources"},{"name":"Tests","path":"/Users/me/project/Tests"}]}
        """.data(using: .utf8)!
        let response = try JSONDecoder().decode(WorkspaceBrowseResponse.self, from: json)
        XCTAssertEqual(response.path, "/Users/me/project")
        XCTAssertEqual(response.parent, "/Users/me")
        XCTAssertEqual(response.entries.map(\.name), ["Sources", "Tests"])
    }

    func testIdleSessionOrderingUsesLastActivityDescending() throws {
        func make(_ json: String) throws -> ClaudeActiveSession {
            let data = try XCTUnwrap(json.data(using: .utf8))
            return try JSONDecoder().decode(ClaudeActiveSession.self, from: data)
        }
        let older = try make("""
        {"sessionId":"s-old","cwd":"/tmp/a","title":"old","status":"idle","managed":false,"source":"cli","startedAt":1000}
        """)
        let newer = try make("""
        {"sessionId":"s-new","cwd":"/tmp/a","title":"new","status":"idle","managed":false,"source":"cli","startedAt":1000,"lastActivityAt":5000}
        """)
        let fallback = try make("""
        {"sessionId":"s-mid","cwd":"/tmp/a","title":"mid","status":"idle","managed":false,"source":"cli","startedAt":4000}
        """)
        let noTimes = try make("""
        {"sessionId":"s-none","cwd":"/tmp/a","title":"none","status":"idle","managed":false,"source":"cli"}
        """)
        let tieA = try make("""
        {"sessionId":"s-tie-a","cwd":"/tmp/a","title":"tieA","status":"idle","managed":false,"source":"cli","lastActivityAt":5000}
        """)
        let tieB = try make("""
        {"sessionId":"s-tie-b","cwd":"/tmp/a","title":"tieB","status":"idle","managed":false,"source":"cli","lastActivityAt":5000}
        """)

        XCTAssertEqual(newer.activityTimestamp, 5000)
        XCTAssertEqual(fallback.activityTimestamp, 4000)
        XCTAssertEqual(older.activityTimestamp, 1000)
        XCTAssertEqual(noTimes.activityTimestamp, 0)

        let sorted = [older, noTimes, tieB, fallback, newer, tieA].sortedByRecentActivity()
        XCTAssertEqual(
            sorted.map(\.sessionId),
            ["s-new", "s-tie-a", "s-tie-b", "s-mid", "s-old", "s-none"]
        )

        // Waiting sessions stay pinned first (including legacy status waiting/blocked without phase),
        // then everything else by newest activity; ties break by sessionId.
        let waitingOld = try make("""
        {"sessionId":"s-wait-old","cwd":"/tmp/a","title":"waitOld","status":"waiting","managed":false,"source":"cli","lastActivityAt":2000}
        """)
        let waitingNew = try make("""
        {"sessionId":"s-wait-new","cwd":"/tmp/a","title":"waitNew","status":"idle","phase":"waiting","managed":false,"source":"cli","lastActivityAt":6000}
        """)
        let blocked = try make("""
        {"sessionId":"s-blocked","cwd":"/tmp/a","title":"blocked","status":"blocked","managed":false,"source":"cli","lastActivityAt":1000}
        """)
        let working = try make("""
        {"sessionId":"s-working","cwd":"/tmp/a","title":"working","status":"running","managed":false,"source":"cli","lastActivityAt":9000}
        """)
        let waitingSorted = [older, working, waitingOld, newer, blocked, waitingNew].sortedByWaitingThenRecentActivity()
        XCTAssertEqual(
            waitingSorted.map(\.sessionId),
            ["s-wait-new", "s-wait-old", "s-blocked", "s-working", "s-new", "s-old"]
        )
    }

    func testStatusPresentationLabelsCoverWaitingAndUnknownStatuses() throws {
        XCTAssertEqual(ClaudeStatusPresentation.label(for: "waiting"), "等待确认")
        XCTAssertEqual(ClaudeStatusPresentation.label(for: "blocked"), "等待确认")
        XCTAssertEqual(ClaudeStatusPresentation.label(for: "running"), "运行中")
        XCTAssertEqual(ClaudeStatusPresentation.label(for: "busy"), "运行中")
        XCTAssertEqual(ClaudeStatusPresentation.label(for: "exited"), "已结束")
        XCTAssertEqual(ClaudeStatusPresentation.label(for: "error"), "出错")
        XCTAssertEqual(ClaudeStatusPresentation.label(for: "custom-state"), "custom-state")

        // Session rows follow phase even when raw status disagrees (protocol contract).
        let phased = try JSONDecoder().decode(ClaudeActiveSession.self, from: """
        {"sessionId":"p1","cwd":"/tmp/a","title":"phased","status":"idle","phase":"waiting","managed":false,"source":"cli"}
        """.data(using: .utf8)!)
        XCTAssertEqual(ClaudeStatusPresentation.label(for: phased), "等待确认")
        XCTAssertEqual(ClaudeStatusPresentation.tone(for: phased), .waiting)

        let endedError = try JSONDecoder().decode(ClaudeActiveSession.self, from: """
        {"sessionId":"p2","cwd":"/tmp/a","title":"err","status":"error","phase":"ended","managed":true,"source":"host"}
        """.data(using: .utf8)!)
        XCTAssertEqual(ClaudeStatusPresentation.label(for: endedError), "出错")
        XCTAssertEqual(ClaudeStatusPresentation.tone(for: endedError), .error)
    }

    func testChatInputPolicyBlocksSendingAfterSessionEnds() {
        XCTAssertFalse(ClaudeChatInputPolicy.canSend(status: "exited", inputText: "hi", isPreparing: false, isReadOnlyExternal: false))
        XCTAssertFalse(ClaudeChatInputPolicy.canSend(status: "error", inputText: "hi", isPreparing: false, isReadOnlyExternal: false))
        XCTAssertFalse(ClaudeChatInputPolicy.canSend(status: "idle", inputText: "   ", isPreparing: false, isReadOnlyExternal: false))
        XCTAssertTrue(ClaudeChatInputPolicy.canSend(status: "idle", inputText: "hi", isPreparing: false, isReadOnlyExternal: false))
        XCTAssertEqual(ClaudeChatInputPolicy.endedMessage, "会话已结束，请返回历史会话重新打开。")
        XCTAssertEqual(
            HostError.server(code: "session_closed", message: "会话已结束或已关闭").userFacingMessage,
            "会话已结束，请返回历史会话重新打开。"
        )
        let closed = ClaudeChatInputPolicy.requestFailure(
            status: "idle",
            error: HostError.server(code: "session_closed", message: "会话已结束或已关闭")
        )
        XCTAssertEqual(closed.status, "exited")
        XCTAssertEqual(closed.message, ClaudeChatInputPolicy.endedMessage)
        let timeout = ClaudeChatInputPolicy.requestFailure(status: "idle", error: HostError.timeout)
        XCTAssertEqual(timeout.status, "idle")
        XCTAssertEqual(timeout.message, "请求超时，请稍后重试。")
    }

    @MainActor
    func testScenePhaseActiveTriggersRefresh() async {
        let model = AppModel(autoConnect: false)
        model.state = .connected
        var calls = 0
        model.sessionListFetcher = {
            calls += 1
            return ["claudeActive": [], "terminal": [], "claudeHistory": []]
        }
        await model.handleScenePhaseActive()
        XCTAssertEqual(calls, 1)
    }

    @MainActor
    func testRefreshSessionsCoalescesUpdatesArrivingWhileInFlight() async {
        let model = AppModel(autoConnect: false)
        model.state = .connected
        var calls = 0
        var resumeFirst: (() -> Void)?
        let firstPayload: [String: Any] = [
            "claudeActive": [
                ["sessionId": "first", "cwd": "/tmp/a", "title": "first", "status": "idle", "managed": true, "source": "host"],
            ],
            "terminal": [],
            "claudeHistory": [],
        ]
        let secondPayload: [String: Any] = [
            "claudeActive": [
                ["sessionId": "second", "cwd": "/tmp/b", "title": "second", "status": "waiting", "phase": "waiting", "managed": false, "source": "cli"],
            ],
            "terminal": [],
            "claudeHistory": [],
        ]
        model.sessionListFetcher = {
            calls += 1
            if calls == 1 {
                await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                    resumeFirst = { continuation.resume() }
                }
                return firstPayload
            }
            return secondPayload
        }

        let firstRefresh = Task { await model.refreshSessions() }
        for _ in 0..<100 where resumeFirst == nil {
            await Task.yield()
        }
        guard let resumeFirst else {
            XCTFail("first refresh fetch did not start")
            return
        }
        // Bursts arriving during an in-flight fetch collapse into one queued fetch that finishes first.
        await model.refreshSessions()
        await model.refreshSessions()
        await model.refreshSessions()
        resumeFirst()
        let finished = expectation(description: "refresh finished")
        Task { @MainActor in
            await firstRefresh.value
            finished.fulfill()
        }
        await fulfillment(of: [finished], timeout: 5)

        XCTAssertEqual(calls, 2)
        XCTAssertEqual(model.sessionList?.claudeActive.map(\.sessionId), ["second"])
        XCTAssertEqual(model.sessionList?.claudeActive.first?.sessionPhase, .waiting)
        XCTAssertFalse(model.isRefreshing)
    }

    @MainActor
    func testRefreshSessionsSkipsWhenDisconnected() async {
        let model = AppModel(autoConnect: false)
        var calls = 0
        model.sessionListFetcher = {
            calls += 1
            return [:]
        }
        await model.refreshSessions()
        XCTAssertEqual(calls, 0)
        XCTAssertNil(model.sessionList)
    }
}
