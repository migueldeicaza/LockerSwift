import XCTest
@testable import LockerCore

final class LockerCoreTests: XCTestCase {
    func testSlugGeneration() {
        XCTAssertEqual(generateSlug(from: "My Workspace"), "my-workspace")
        XCTAssertEqual(generateSlug(from: "  Hello World  "), "hello-world")
        XCTAssertEqual(generateSlug(from: "Special!@#Characters"), "specialcharacters")
        XCTAssertEqual(generateSlug(from: ""), "workspace")
    }

    func testFileCategory() {
        XCTAssertEqual(getFileCategory("image/png"), .image)
        XCTAssertEqual(getFileCategory("application/pdf"), .document)
        XCTAssertEqual(getFileCategory("video/mp4"), .video)
        XCTAssertEqual(getFileCategory("audio/mpeg"), .audio)
        XCTAssertEqual(getFileCategory("application/zip"), .archive)
        XCTAssertEqual(getFileCategory("application/octet-stream"), .other)
    }

    func testTextIndexable() {
        XCTAssertTrue(isTextIndexable("text/plain"))
        XCTAssertTrue(isTextIndexable("text/html"))
        XCTAssertTrue(isTextIndexable("application/json"))
        XCTAssertFalse(isTextIndexable("image/png"))
        XCTAssertFalse(isTextIndexable("application/pdf"))
    }

    func testEncryptionRoundTrip() throws {
        let secret = "test-encryption-key-32-chars!!"
        let plaintext = "{\"accessKeyId\":\"AKIA123\",\"secretAccessKey\":\"secret\"}"

        let encrypted = try EncryptionService.encrypt(plaintext, secret: secret)
        XCTAssertNotEqual(encrypted, plaintext)
        XCTAssertTrue(encrypted.contains(":")) // iv:tag:ciphertext format

        let decrypted = try EncryptionService.decrypt(encrypted, secret: secret)
        XCTAssertEqual(decrypted, plaintext)
    }

    func testEncryptionWrongKey() throws {
        let encrypted = try EncryptionService.encrypt("hello", secret: "key1")
        XCTAssertThrowsError(try EncryptionService.decrypt(encrypted, secret: "key2"))
    }
}
