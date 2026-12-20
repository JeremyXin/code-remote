import XCTest
@testable import CodeRemote

final class TerminalShortcutTests: XCTestCase {
    private func control(_ ch: Character) -> String? {
        TerminalWebView.Coordinator.controlCharacter(for: ch.unicodeScalars.first!)
    }

    func testControlLetters() {
        XCTAssertEqual(control("c"), "\u{03}")
        XCTAssertEqual(control("d"), "\u{04}")
        XCTAssertEqual(control("z"), "\u{1a}")
        XCTAssertEqual(control("A"), "\u{01}")
        XCTAssertEqual(control("z"), "\u{1a}")
    }

    func testControlPunctuation() {
        XCTAssertEqual(control("@"), "\u{00}")
        XCTAssertEqual(control("["), "\u{1b}")
        XCTAssertEqual(control("\\"), "\u{1c}")
        XCTAssertEqual(control("]"), "\u{1d}")
        XCTAssertEqual(control("^"), "\u{1e}")
        XCTAssertEqual(control("_"), "\u{1f}")
        XCTAssertEqual(control("?"), "\u{7f}")
    }

    func testUnmappedCharactersPassThrough() {
        XCTAssertNil(control("1"))
        XCTAssertNil(control(" "))
        XCTAssertNil(control("中"))
    }
}
