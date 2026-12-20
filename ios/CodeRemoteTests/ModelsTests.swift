import XCTest
@testable import CodeRemote

final class ModelsTests: XCTestCase {
    func payloadString(_ payload: PairingPayload) -> String {
        let data = try! JSONEncoder().encode(payload)
        let encoded = data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
        return "coderemote://pair?d=\(encoded)"
    }

    func testParsePairingURI() throws {
        let payload = PairingPayload(
            v: 1,
            url: "wss://abc-def.trycloudflare.com/ws",
            code: "ABCD-EFGH",
            machine: "my-mac",
            workspace: "code-remote"
        )
        let parsed = try PairingPayload.parse(payloadString(payload))
        XCTAssertEqual(parsed, payload)
    }

    func testParseRawBase64Token() throws {
        let payload = PairingPayload(
            v: 1,
            url: "ws://127.0.0.1:47800/ws",
            code: "WXYZ-2345",
            machine: "sim",
            workspace: "proj"
        )
        let uri = payloadString(payload)
        let raw = String(uri.split(separator: "d=").last ?? "")
        let parsed = try PairingPayload.parse(raw)
        XCTAssertEqual(parsed.code, "WXYZ-2345")
        XCTAssertEqual(parsed.url, "ws://127.0.0.1:47800/ws")
    }

    func testParseRejectsGarbage() {
        XCTAssertThrowsError(try PairingPayload.parse("not a pairing code"))
        XCTAssertThrowsError(try PairingPayload.parse(""))
        XCTAssertThrowsError(try PairingPayload.parse("coderemote://pair?d=abcd"))
    }

    func testMachineCodableRoundtrip() throws {
        let machine = Machine(
            deviceId: "dev-1",
            name: "Mac",
            url: "wss://example.trycloudflare.com/ws",
            workspace: "proj",
            token: "secret",
            lastConnectedAt: 1234
        )
        let data = try JSONEncoder().encode([machine])
        let decoded = try JSONDecoder().decode([Machine].self, from: data)
        XCTAssertEqual(decoded, [machine])
        XCTAssertEqual(decoded[0].displayName, "Mac")
    }

    func testTerminalHistoryDecoding() {
        let json: [String: Any] = [
            "sessionId": "t1",
            "title": "zsh",
            "cwd": "/tmp/project",
            "shell": "/bin/zsh",
            "createdAt": 1000,
            "closedAt": 2000,
            "exitCode": 0,
            "reason": "exited",
        ]
        let info = JSONHelper.decode(TerminalHistoryInfo.self, from: json)
        XCTAssertNotNil(info)
        XCTAssertEqual(info?.displayTitle, "zsh")
        XCTAssertEqual(info?.directoryName, "project")
        XCTAssertEqual(info?.reasonLabel, "已退出（0）")
    }

    func testSessionListDecoding() throws {
        let json: [String: Any] = [
            "claudeActive": [
                ["sessionId": "s1", "kind": "claude", "cwd": "/tmp/p", "title": "p", "status": "idle", "managed": true, "source": "host"],
            ],
            "terminal": [
                ["sessionId": "t1", "kind": "terminal", "cwd": "/tmp/p", "title": "zsh", "alive": true, "createdAt": 1, "cols": 80, "rows": 24],
            ],
            "claudeHistory": [
                ["sessionId": "s2", "cwd": "/tmp/p", "title": "old chat", "lastModified": 1700000000000],
            ],
        ]
        let decoded = JSONHelper.decode(SessionListData.self, from: json)
        XCTAssertNotNil(decoded)
        XCTAssertEqual(decoded?.claudeActive.first?.sessionId, "s1")
        XCTAssertEqual(decoded?.terminal.first?.cols, 80)
        XCTAssertEqual(decoded?.claudeHistory.first?.title, "old chat")
    }
}
