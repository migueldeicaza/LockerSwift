import Foundation
import Crypto

public struct LocalStorageAdapter: StorageProvider, Sendable {
    public let supportsPresignedUpload = false
    private let baseDir: String
    private let signingSecret: String

    public init(
        baseDir: String? = nil,
        signingSecret: String? = nil
    ) {
        self.baseDir = baseDir ?? ProcessInfo.processInfo.environment["LOCAL_BLOB_DIR"] ?? "./local-blobs"
        self.signingSecret = signingSecret ?? ProcessInfo.processInfo.environment["LOCAL_FILE_SIGNING_SECRET"] ?? "locker-dev-secret"
    }

    // MARK: - Path Safety

    private func resolvedBasePath() -> URL {
        URL(fileURLWithPath: baseDir).standardizedFileURL
    }

    private func resolvePath(_ filePath: String) throws -> URL {
        let base = resolvedBasePath()
        let resolved = base.appendingPathComponent(filePath).standardizedFileURL

        guard resolved.path.hasPrefix(base.path) else {
            throw StorageError.invalidPath("Path traversal detected")
        }
        return resolved
    }

    // MARK: - StorageProvider

    public func upload(path: String, data: Data, contentType: String, metadata: [String: String]?) async throws -> (url: String, path: String) {
        let fullPath = try resolvePath(path)

        // Create parent directories
        let dir = fullPath.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)

        // Write file
        try data.write(to: fullPath)

        let url = try await getSignedUrl(path: path, expiresIn: 3600)
        return (url: url, path: path)
    }

    public func download(path: String) async throws -> (data: Data, contentType: String, size: Int) {
        let fullPath = try resolvePath(path)

        guard FileManager.default.fileExists(atPath: fullPath.path) else {
            throw StorageError.fileNotFound(path)
        }

        let data = try Data(contentsOf: fullPath)
        return (data: data, contentType: "application/octet-stream", size: data.count)
    }

    public func getSignedUrl(path: String, expiresIn: Int) async throws -> String {
        let ttl = max(1, expiresIn)
        let expiresAt = Int(Date().timeIntervalSince1970) + ttl
        let signature = createSignature(path: path, expiresAt: expiresAt)
        let encodedPath = path.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? path
        return "/api/files/serve/\(encodedPath)?exp=\(expiresAt)&sig=\(signature)"
    }

    public func delete(path: String) async throws {
        let fullPath = try resolvePath(path)
        if FileManager.default.fileExists(atPath: fullPath.path) {
            try FileManager.default.removeItem(at: fullPath)
        }
    }

    public func exists(path: String) async throws -> Bool {
        let fullPath = try resolvePath(path)
        return FileManager.default.fileExists(atPath: fullPath.path)
    }

    // MARK: - File Serving

    /// Read raw file data for the serve endpoint
    public func readFile(at path: String) throws -> (data: Data, size: Int) {
        let fullPath = try resolvePath(path)
        guard FileManager.default.fileExists(atPath: fullPath.path) else {
            throw StorageError.fileNotFound(path)
        }
        let data = try Data(contentsOf: fullPath)
        return (data: data, size: data.count)
    }

    /// Verify a signed URL signature
    public func verifySignature(path: String, expiresAt: Int, signature: String) -> Bool {
        let now = Int(Date().timeIntervalSince1970)
        guard expiresAt > now else { return false }
        let expected = createSignature(path: path, expiresAt: expiresAt)
        return signature == expected
    }

    // MARK: - Signing

    private func createSignature(path: String, expiresAt: Int) -> String {
        let message = "\(path):\(expiresAt)"
        let key = SymmetricKey(data: Data(signingSecret.utf8))
        let mac = HMAC<SHA256>.authenticationCode(for: Data(message.utf8), using: key)
        return Data(mac).map { String(format: "%02x", $0) }.joined()
    }
}

// MARK: - Errors

public enum StorageError: Error {
    case invalidPath(String)
    case fileNotFound(String)
    case uploadFailed(String)
}
