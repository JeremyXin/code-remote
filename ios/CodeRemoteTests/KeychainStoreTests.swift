import XCTest
@testable import CodeRemote

final class KeychainStoreTests: XCTestCase {
    func testSaveLoadDeleteRoundtrip() {
        let account = "unit-test-\(UUID().uuidString)"
        let payload = Data("token-abc".utf8)
        KeychainStore.save(payload, account: account)
        XCTAssertEqual(KeychainStore.load(account: account), payload)
        KeychainStore.delete(account: account)
        XCTAssertNil(KeychainStore.load(account: account))
    }
}
