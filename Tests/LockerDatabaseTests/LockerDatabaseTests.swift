import XCTest
@testable import LockerDatabase

final class LockerDatabaseTests: XCTestCase {
    func testUserModel() {
        let user = User(id: "test-id", email: "test@example.com", name: "Test User")
        XCTAssertEqual(user.id, "test-id")
        XCTAssertEqual(user.email, "test@example.com")
        XCTAssertEqual(user.name, "Test User")
        XCTAssertEqual(user.storageUsed, 0)
        XCTAssertEqual(user.storageLimit, 5_368_709_120)
    }
}
