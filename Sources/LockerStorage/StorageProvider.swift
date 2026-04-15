import Foundation

public protocol StorageProvider: Sendable {
    func upload(path: String, data: Data, contentType: String, metadata: [String: String]?) async throws -> (url: String, path: String)
    func download(path: String) async throws -> (data: Data, contentType: String, size: Int)
    func getSignedUrl(path: String, expiresIn: Int) async throws -> String
    func delete(path: String) async throws
    func exists(path: String) async throws -> Bool

    var supportsPresignedUpload: Bool { get }
}

// Default implementations for optional multipart methods
extension StorageProvider {
    public var supportsPresignedUpload: Bool { false }
}
