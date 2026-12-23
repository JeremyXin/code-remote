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
}
