import XCTest
@testable import CodeRemote

final class TerminalScrollTests: XCTestCase {
    func testNormalHistoryPayload() {
        let state = TerminalHistoryState(payload: [
            "type": "history",
            "active": true,
            "mode": "normal",
            "linesFromBottom": 42,
            "scrolling": true,
            "edge": "none"
        ])
        XCTAssertTrue(state.active)
        XCTAssertEqual(state.mode, .normal)
        XCTAssertEqual(state.linesFromBottom, 42)
        XCTAssertTrue(state.scrolling)
        XCTAssertEqual(state.edge, .none)
        XCTAssertEqual(state.hudText, "历史 · 距最新 42 行")
        XCTAssertEqual(state.hudAccessibilityLabel, "正在浏览历史，距离最新还有 42 行")
    }

    func testTUIHistoryPayload() {
        let state = TerminalHistoryState(payload: [
            "active": true,
            "mode": "tui",
            "linesFromBottom": 0,
            "scrolling": true,
            "edge": "none"
        ])
        XCTAssertEqual(state.mode, .tui)
        XCTAssertEqual(state.hudText, "正在浏览历史")
        XCTAssertEqual(state.hudAccessibilityLabel, "正在浏览终端历史")
    }

    func testTUIHUDIsVisibleWhileDraggingBeforeConfirmation() {
        let state = TerminalHistoryState(payload: [
            "active": false,
            "mode": "tui",
            "linesFromBottom": 0,
            "scrolling": true,
            "edge": "none"
        ])
        XCTAssertEqual(state.hudText, "正在浏览历史")
        XCTAssertEqual(state.hudAccessibilityLabel, "正在浏览终端历史")
    }

    func testHUDIsHiddenWhenNotScrolling() {
        let state = TerminalHistoryState(payload: [
            "active": true,
            "mode": "tui",
            "scrolling": false,
            "edge": "none"
        ])
        XCTAssertNil(state.hudText)
    }

    func testNormalHUDIsHiddenAtBottom() {
        let state = TerminalHistoryState(payload: [
            "active": false,
            "mode": "normal",
            "linesFromBottom": 0,
            "scrolling": true,
            "edge": "none"
        ])
        XCTAssertNil(state.hudText)
    }

    func testEdgeMessages() {
        let cases: [(String, String, String)] = [
            ("top", "已到最早内容", "已到达最早的历史内容"),
            ("empty", "暂无更早历史", "当前没有更早的历史内容"),
            ("offline", "已断线，暂无法滚动会话历史", "连接已断开，暂无法滚动会话历史"),
            ("exited", "会话已退出，无法继续滚动", "会话已退出，无法继续滚动会话历史")
        ]
        for (edge, text, label) in cases {
            let state = TerminalHistoryState(payload: [
                "active": false,
                "mode": "tui",
                "scrolling": true,
                "edge": edge
            ])
            XCTAssertEqual(state.hudText, text, "edge \(edge)")
            XCTAssertEqual(state.hudAccessibilityLabel, label, "edge \(edge)")
        }
    }

    func testUnknownFieldsFallBackSafely() {
        let state = TerminalHistoryState(payload: [
            "mode": "mystery",
            "edge": "mystery",
            "active": NSNumber(value: 1),
            "linesFromBottom": NSNumber(value: 7),
            "scrolling": NSNumber(value: 1)
        ])
        XCTAssertEqual(state.mode, .normal)
        XCTAssertEqual(state.edge, .none)
        XCTAssertTrue(state.active)
        XCTAssertEqual(state.linesFromBottom, 7)
        XCTAssertTrue(state.scrolling)
    }

    func testAltKeysModeRawValue() {
        let state = TerminalHistoryState(payload: ["mode": "alt-keys", "active": true, "scrolling": true])
        XCTAssertEqual(state.mode, .altKeys)
        XCTAssertEqual(state.hudText, "正在浏览历史")
    }

    func testJSStringLiteralRoundTrip() throws {
        let values = ["hello", "line\nbreak", "return\r", "中文输入", "\u{1b}[5~", "\"quoted\"", "back\\slash"]
        for value in values {
            let literal = TerminalController.jsStringLiteral(value)
            let data = Data("[\(literal)]".utf8)
            let decoded = try JSONDecoder().decode([String].self, from: data)
            XCTAssertEqual(decoded.first, value, "value: \(value.debugDescription)")
        }
    }
}
