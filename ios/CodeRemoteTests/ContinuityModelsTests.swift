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

    func testTerminalKindDecodingAndLegacyFallback() throws {
        func makeTerminal(_ json: String) throws -> TerminalInfo {
            let data = try XCTUnwrap(json.data(using: .utf8))
            return try JSONDecoder().decode(TerminalInfo.self, from: data)
        }
        let shell = try makeTerminal("""
        {"sessionId":"t1","cwd":"/tmp/a","title":"zsh","alive":true,"createdAt":1,"cols":80,"rows":24,"terminalKind":"shell"}
        """)
        XCTAssertFalse(shell.isClaudeTakeover)
        XCTAssertNil(shell.claudeTakeoverTitle)

        let attach = try makeTerminal("""
        {"sessionId":"t2","cwd":"/tmp/a","title":"Claude · bg-task","alive":true,"createdAt":1,"cols":80,"rows":24,"terminalKind":"claude-attach","claudeSessionId":"s1"}
        """)
        XCTAssertTrue(attach.isClaudeTakeover)
        XCTAssertEqual(attach.claudeTakeoverTitle, "bg-task")
        XCTAssertEqual(attach.claudeSessionId, "s1")

        let resume = try makeTerminal("""
        {"sessionId":"t3","cwd":"/tmp/a","title":"custom","alive":true,"createdAt":1,"cols":80,"rows":24,"terminalKind":"claude-resume"}
        """)
        XCTAssertTrue(resume.isClaudeTakeover)
        XCTAssertEqual(resume.claudeTakeoverTitle, "custom")

        // Old host without terminalKind falls back to the legacy title prefix.
        let legacy = try makeTerminal("""
        {"sessionId":"t4","cwd":"/tmp/a","title":"Claude · old-task","alive":true,"createdAt":1,"cols":80,"rows":24}
        """)
        XCTAssertTrue(legacy.isClaudeTakeover)
        XCTAssertEqual(legacy.claudeTakeoverTitle, "old-task")

        let makeHistory: (String) throws -> TerminalHistoryInfo = { json in
            let data = try XCTUnwrap(json.data(using: .utf8))
            return try JSONDecoder().decode(TerminalHistoryInfo.self, from: data)
        }
        let historyTakeover = try makeHistory("""
        {"sessionId":"h1","title":"Claude · task","cwd":"/tmp/a","shell":"/bin/zsh","createdAt":1,"closedAt":2,"reason":"closed","terminalKind":"claude-attach"}
        """)
        XCTAssertTrue(historyTakeover.wasClaudeTakeover)
        let historyShell = try makeHistory("""
        {"sessionId":"h2","title":"zsh","cwd":"/tmp/a","shell":"/bin/zsh","createdAt":1,"closedAt":2,"reason":"closed","terminalKind":"shell"}
        """)
        XCTAssertFalse(historyShell.wasClaudeTakeover)
        let historyLegacy = try makeHistory("""
        {"sessionId":"h3","title":"Claude · legacy","cwd":"/tmp/a","shell":"/bin/zsh","createdAt":1,"closedAt":2,"reason":"exited"}
        """)
        XCTAssertTrue(historyLegacy.wasClaudeTakeover)
    }

    func testHistoryWindowSplitAndSessionListMetaDecoding() throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let dayMs = 86_400_000.0
        let nowMs = now.timeIntervalSince1970 * 1000
        let sessions = [
            ClaudeHistorySession(sessionId: "recent-1", cwd: "/a", title: "recent", lastModified: nowMs - 1000),
            ClaudeHistorySession(sessionId: "recent-2", cwd: "/a", title: "recent 2", lastModified: nowMs - 6 * dayMs),
            ClaudeHistorySession(sessionId: "old-1", cwd: "/b", title: "old 1", lastModified: nowMs - 8 * dayMs),
            ClaudeHistorySession(sessionId: "old-2", cwd: "/c", title: "old 2", lastModified: nowMs - 30 * dayMs),
        ]
        let split = ClaudeHistoryWindow.split(sessions, now: now, windowDays: 7)
        XCTAssertEqual(split.recent.map(\.sessionId), ["recent-1", "recent-2"])
        XCTAssertEqual(split.older.map(\.sessionId), ["old-1", "old-2"])

        let merged = ClaudeHistoryWindow.mergeUnique(split.older, [sessions[3], sessions[0]])
        XCTAssertEqual(merged.map(\.sessionId), ["recent-1", "old-1", "old-2"])

        let json: [String: Any] = [
            "claudeActive": [],
            "terminal": [],
            "claudeHistory": [],
            "claudeHistoryMeta": ["windowDays": 7, "hasOlder": true, "olderCount": 12],
        ]
        let decoded = JSONHelper.decode(SessionListData.self, from: json)
        XCTAssertEqual(decoded?.claudeHistoryMeta?.windowDays, 7)
        XCTAssertEqual(decoded?.claudeHistoryMeta?.hasOlder, true)
        XCTAssertEqual(decoded?.claudeHistoryMeta?.olderCount, 12)

        let legacy = JSONHelper.decode(
            SessionListData.self,
            from: ["claudeActive": [], "terminal": [], "claudeHistory": []]
        )
        XCTAssertNil(legacy?.claudeHistoryMeta)
    }

    @MainActor
    func testHistoryListRequestsForwardScopeWindowAndCursor() async throws {
        let model = AppModel(autoConnect: false)
        var received: [[String: Any]] = []
        model.historyListFetcher = { params in
            received.append(params)
            return [
                "sessions": [
                    ["sessionId": "h1", "cwd": "/tmp/a", "title": "old flink", "lastModified": 1234],
                ],
                "hasMore": true,
                "nextBeforeLastModified": 1234,
                "totalMatched": 2,
            ]
        }
        let older = try await model.fetchOlderHistory(windowDays: 7, beforeLastModified: 9999, limit: 20)
        XCTAssertEqual(older.sessions.map(\.sessionId), ["h1"])
        XCTAssertTrue(older.hasMore)
        XCTAssertEqual(older.nextBeforeLastModified, 1234)
        XCTAssertEqual(received.count, 1)
        XCTAssertEqual(received[0]["scope"] as? String, "older")
        XCTAssertEqual(received[0]["windowDays"] as? Int, 7)
        XCTAssertEqual(received[0]["beforeLastModified"] as? Double, 9999)
        XCTAssertEqual(received[0]["limit"] as? Int, 20)

        let searched = try await model.searchHistory(
            query: "flink",
            windowDays: 7,
            beforeLastModified: 8888,
            beforeSessionId: "s-cursor",
            limit: 10
        )
        XCTAssertEqual(searched.totalMatched, 2)
        XCTAssertEqual(received.count, 2)
        XCTAssertEqual(received[1]["scope"] as? String, "all")
        XCTAssertEqual(received[1]["query"] as? String, "flink")
        XCTAssertEqual(received[1]["beforeLastModified"] as? Double, 8888)
        XCTAssertEqual(received[1]["beforeSessionId"] as? String, "s-cursor")
    }

    @MainActor
    func testHistorySearchControllerDebouncesAndIgnoresStaleResponse() async throws {
        let controller = ClaudeHistorySearchController()
        controller.debounceNanoseconds = 20_000_000
        var calls: [String] = []
        let fetcher: ClaudeHistorySearchController.Fetcher = { query, beforeLast, beforeId, limit in
            calls.append("\(query)|\(beforeLast.map { String($0) } ?? "nil")|\(beforeId ?? "nil")|\(limit)")
            if query == "slow" {
                try? await Task.sleep(nanoseconds: 250_000_000)
                return ClaudeHistoryListResponse(
                    sessions: [ClaudeHistorySession(sessionId: "slow-hit", cwd: "/a", title: "slow hit", lastModified: 10)],
                    hasMore: false,
                    nextBeforeLastModified: nil,
                    nextBeforeSessionId: nil,
                    totalMatched: 1
                )
            }
            return ClaudeHistoryListResponse(
                sessions: [ClaudeHistorySession(sessionId: "fast-hit", cwd: "/a", title: "fast hit", lastModified: 20)],
                hasMore: false,
                nextBeforeLastModified: nil,
                nextBeforeSessionId: nil,
                totalMatched: 1
            )
        }

        controller.schedule(query: "slow", activeIds: [], fetcher: fetcher)
        try await waitUntil { calls.count == 1 }
        XCTAssertTrue(controller.isLoading, "first search should be in flight")

        controller.schedule(query: "fast", activeIds: [], fetcher: fetcher)
        try await waitUntil { controller.isSettled(for: "fast") }
        XCTAssertFalse(controller.isLoading)
        XCTAssertEqual(controller.results.map(\.sessionId), ["fast-hit"])
        XCTAssertTrue(controller.isSettled(for: "fast"))
        XCTAssertFalse(controller.isSettled(for: "slow"))

        // The canceled slow request must not overwrite the newer query's results when it unwinds.
        try await Task.sleep(nanoseconds: 250_000_000)
        XCTAssertEqual(controller.results.map(\.sessionId), ["fast-hit"])
        XCTAssertEqual(controller.totalMatched, 1)
        XCTAssertEqual(calls, ["slow|nil|nil|50", "fast|nil|nil|50"])
    }

    @MainActor
    func testHistorySearchControllerCancelResetsLoadingAndAllowsReschedule() async throws {
        let controller = ClaudeHistorySearchController()
        controller.debounceNanoseconds = 0
        let entered = expectation(description: "first fetch entered")
        var calls = 0
        var gate: CheckedContinuation<Void, Never>?
        let fetcher: ClaudeHistorySearchController.Fetcher = { _, _, _, _ in
            calls += 1
            if calls == 1 {
                entered.fulfill()
                await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                    gate = continuation
                }
            }
            return ClaudeHistoryListResponse(
                sessions: [ClaudeHistorySession(sessionId: "h1", cwd: "/a", title: "flink", lastModified: 1)],
                hasMore: false,
                nextBeforeLastModified: nil,
                nextBeforeSessionId: nil,
                totalMatched: 1
            )
        }

        controller.schedule(query: "flink", activeIds: [], fetcher: fetcher)
        await fulfillment(of: [entered], timeout: 2)
        XCTAssertTrue(controller.isLoading)
        controller.cancel()
        XCTAssertFalse(controller.isLoading)
        XCTAssertFalse(controller.isSettled(for: "flink"))
        gate?.resume()
        try await Task.sleep(nanoseconds: 50_000_000)
        XCTAssertTrue(controller.results.isEmpty, "canceled request must not publish results")

        controller.schedule(query: "flink", activeIds: [], fetcher: fetcher)
        try await waitUntil { controller.isSettled(for: "flink") }
        XCTAssertEqual(controller.results.map(\.sessionId), ["h1"])
        XCTAssertEqual(calls, 2)
    }

    @MainActor
    func testHistorySearchControllerDegradesThenRetries() async throws {
        let controller = ClaudeHistorySearchController()
        controller.debounceNanoseconds = 0
        var calls = 0
        let fetcher: ClaudeHistorySearchController.Fetcher = { _, _, _, _ in
            calls += 1
            if calls == 1 { throw URLError(.notConnectedToInternet) }
            return ClaudeHistoryListResponse(
                sessions: [ClaudeHistorySession(sessionId: "h1", cwd: "/a", title: "flink", lastModified: 1)],
                hasMore: false,
                nextBeforeLastModified: nil,
                nextBeforeSessionId: nil,
                totalMatched: 2
            )
        }

        controller.schedule(query: "flink", activeIds: [], fetcher: fetcher)
        try await waitUntil { controller.isSettled(for: "flink") }
        XCTAssertTrue(controller.isDegraded)
        XCTAssertFalse(controller.isLoading)
        XCTAssertTrue(controller.results.isEmpty)
        XCTAssertNil(controller.totalMatched)

        controller.retry()
        try await waitUntil { !controller.isDegraded && controller.isSettled(for: "flink") }
        XCTAssertEqual(controller.results.map(\.sessionId), ["h1"])
        XCTAssertEqual(controller.totalMatched, 2)
        XCTAssertEqual(calls, 2)
    }

    @MainActor
    func testHistorySearchControllerLoadMoreMergesAndForwardsCursor() async throws {
        let controller = ClaudeHistorySearchController()
        controller.debounceNanoseconds = 0
        var received: [[String: String]] = []
        let fetcher: ClaudeHistorySearchController.Fetcher = { query, beforeLast, beforeId, limit in
            received.append([
                "query": query,
                "beforeLast": beforeLast.map { String($0) } ?? "nil",
                "beforeId": beforeId ?? "nil",
                "limit": String(limit),
            ])
            if beforeLast == nil {
                return ClaudeHistoryListResponse(
                    sessions: [
                        ClaudeHistorySession(sessionId: "s1", cwd: "/a", title: "flink 1", lastModified: 30),
                        ClaudeHistorySession(sessionId: "s2", cwd: "/a", title: "flink 2", lastModified: 20),
                    ],
                    hasMore: true,
                    nextBeforeLastModified: 20,
                    nextBeforeSessionId: "s2",
                    totalMatched: 3
                )
            }
            return ClaudeHistoryListResponse(
                sessions: [
                    ClaudeHistorySession(sessionId: "active-1", cwd: "/a", title: "active session", lastModified: 15),
                    ClaudeHistorySession(sessionId: "s2", cwd: "/a", title: "flink 2", lastModified: 20),
                    ClaudeHistorySession(sessionId: "s3", cwd: "/a", title: "flink 3", lastModified: 10),
                ],
                hasMore: false,
                nextBeforeLastModified: nil,
                nextBeforeSessionId: nil,
                totalMatched: 3
            )
        }

        controller.schedule(query: "flink", activeIds: ["active-1"], fetcher: fetcher)
        try await waitUntil { controller.isSettled(for: "flink") }
        XCTAssertTrue(controller.hasMore)
        XCTAssertEqual(controller.results.map(\.sessionId), ["s1", "s2"])
        XCTAssertEqual(controller.totalMatched, 3)

        controller.loadMore()
        try await waitUntil { !controller.isLoadingMore && !controller.hasMore }
        XCTAssertEqual(received.count, 2)
        XCTAssertEqual(received[0]["beforeId"], "nil")
        XCTAssertEqual(received[1]["beforeLast"], "20.0")
        XCTAssertEqual(received[1]["beforeId"], "s2")
        XCTAssertEqual(received[1]["limit"], "50")
        XCTAssertEqual(controller.results.map(\.sessionId), ["s1", "s2", "s3"])
        XCTAssertEqual(controller.totalMatched, 3)
        XCTAssertNil(controller.loadMoreError)
        XCTAssertTrue(controller.isSettled(for: "flink"))
    }

    @MainActor
    func testHistorySearchControllerLoadMoreFailureKeepsResultsForRetry() async throws {
        let controller = ClaudeHistorySearchController()
        controller.debounceNanoseconds = 0
        var calls = 0
        let fetcher: ClaudeHistorySearchController.Fetcher = { _, beforeLast, _, _ in
            calls += 1
            if beforeLast != nil && calls == 2 { throw URLError(.timedOut) }
            if beforeLast == nil {
                return ClaudeHistoryListResponse(
                    sessions: [ClaudeHistorySession(sessionId: "s1", cwd: "/a", title: "flink", lastModified: 20)],
                    hasMore: true,
                    nextBeforeLastModified: 20,
                    nextBeforeSessionId: "s1",
                    totalMatched: 2
                )
            }
            return ClaudeHistoryListResponse(
                sessions: [ClaudeHistorySession(sessionId: "s2", cwd: "/a", title: "flink 2", lastModified: 10)],
                hasMore: false,
                nextBeforeLastModified: nil,
                nextBeforeSessionId: nil,
                totalMatched: 2
            )
        }

        controller.schedule(query: "flink", activeIds: [], fetcher: fetcher)
        try await waitUntil { controller.isSettled(for: "flink") }
        controller.loadMore()
        try await waitUntil { controller.loadMoreError != nil && !controller.isLoadingMore }
        XCTAssertEqual(controller.results.map(\.sessionId), ["s1"])
        XCTAssertTrue(controller.hasMore)
        XCTAssertFalse(controller.isDegraded)

        controller.loadMore()
        try await waitUntil { controller.results.count == 2 && !controller.isLoadingMore }
        XCTAssertEqual(controller.results.map(\.sessionId), ["s1", "s2"])
        XCTAssertNil(controller.loadMoreError)
        XCTAssertFalse(controller.hasMore)
    }

    @MainActor
    private func waitUntil(
        timeoutNanoseconds: UInt64 = 2_000_000_000,
        _ condition: @MainActor () -> Bool,
        file: StaticString = #filePath,
        line: UInt = #line
    ) async throws {
        let deadline = DispatchTime.now().uptimeNanoseconds + timeoutNanoseconds
        while !condition() {
            if DispatchTime.now().uptimeNanoseconds >= deadline {
                XCTFail("condition not met before timeout", file: file, line: line)
                return
            }
            try await Task.sleep(nanoseconds: 5_000_000)
        }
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
