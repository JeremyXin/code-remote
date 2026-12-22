import UIKit
import XCTest
@testable import CodeRemote

final class ThemeTypographyTests: XCTestCase {
    func testBundledGeistFontsLoad() {
        for name in Theme.bundledFontNames {
            XCTAssertNotNil(
                UIFont(name: name, size: 15),
                "Expected bundled font '\(name)' to be registered in Info.plist UIAppFonts and copied into bundle resources"
            )
        }
    }
}
