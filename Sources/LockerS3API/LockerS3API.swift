import Foundation
import Crypto
import Vapor
import Fluent
import LockerCore
import LockerDatabase

// MARK: - SigV4 Verification Result

public struct SigV4Result: Sendable {
    public let workspaceId: UUID
    public let workspaceSlug: String
    public let keyId: UUID
    public let userId: String
    public let permissions: String
}

// MARK: - SigV4 Verification

public func verifySignatureV4(req: Request) async throws -> SigV4Result? {
    guard let authHeader = req.headers.first(name: .authorization),
          authHeader.hasPrefix("AWS4-HMAC-SHA256")
    else { return nil }

    // Parse: AWS4-HMAC-SHA256 Credential=LKAK.../date/region/s3/aws4_request, SignedHeaders=..., Signature=...
    guard let credRange = authHeader.range(of: #"Credential=([^/]+)/(\d{8})/([^/]+)/s3/aws4_request"#, options: .regularExpression),
          let headersRange = authHeader.range(of: #"SignedHeaders=([^,]+)"#, options: .regularExpression),
          let sigRange = authHeader.range(of: #"Signature=([a-f0-9]+)"#, options: .regularExpression)
    else { return nil }

    let credString = String(authHeader[credRange])
    let headersString = String(authHeader[headersRange])
    let sigString = String(authHeader[sigRange])

    // Extract components
    let credParts = credString.replacingOccurrences(of: "Credential=", with: "").split(separator: "/")
    guard credParts.count >= 4 else { return nil }
    let accessKeyId = String(credParts[0])
    let dateStamp = String(credParts[1])
    let region = String(credParts[2])

    let signedHeaderNames = headersString
        .replacingOccurrences(of: "SignedHeaders=", with: "")
        .split(separator: ";")
        .map(String.init)

    let providedSignature = sigString.replacingOccurrences(of: "Signature=", with: "")

    // Look up API key
    guard let keyRecord = try await S3ApiKey.query(on: req.db)
        .filter(\.$accessKeyId == accessKeyId)
        .first()
    else { return nil }

    guard keyRecord.isActive else { return nil }
    if let expiresAt = keyRecord.expiresAt, expiresAt < Date() { return nil }

    // Get workspace slug
    guard let workspace = try await Workspace.find(keyRecord.workspaceId, on: req.db) else { return nil }

    // Decrypt secret
    let encryptionSecret = Environment.get("S3_API_KEY_ENCRYPTION_SECRET") ?? "locker-dev-encryption-secret"
    let secretKey: String
    do {
        secretKey = try EncryptionService.decrypt(keyRecord.encryptedSecret, secret: encryptionSecret)
    } catch {
        return nil
    }

    // Build canonical request
    let url = req.url
    let method = req.method.string
    let canonicalUri = url.path

    // Canonical query string (sorted)
    var queryPairs: [(String, String)] = []
    if let queryString = url.query {
        for pair in queryString.split(separator: "&") {
            let kv = pair.split(separator: "=", maxSplits: 1)
            let k = String(kv[0])
            let v = kv.count > 1 ? String(kv[1]) : ""
            queryPairs.append((k, v))
        }
    }
    queryPairs.sort { $0.0 < $1.0 }
    let canonicalQueryString = queryPairs
        .map { pair -> String in
            let k = pair.0.addingPercentEncoding(withAllowedCharacters: CharacterSet.urlQueryAllowed) ?? pair.0
            let v = pair.1.addingPercentEncoding(withAllowedCharacters: CharacterSet.urlQueryAllowed) ?? pair.1
            return "\(k)=\(v)"
        }
        .joined(separator: "&")

    // Canonical headers
    var canonicalHeaders = ""
    for name in signedHeaderNames {
        let value = req.headers.first(name: HTTPHeaders.Name(name))?.trimmingCharacters(in: .whitespaces) ?? ""
        canonicalHeaders += "\(name):\(value)\n"
    }

    // Payload hash
    let payloadHash = req.headers.first(name: "x-amz-content-sha256") ?? sha256Hex(Data())

    let signedHeadersList = signedHeaderNames.joined(separator: ";")
    let canonicalRequest = [
        method, canonicalUri, canonicalQueryString,
        canonicalHeaders, signedHeadersList,
        payloadHash,
    ].joined(separator: "\n")

    // String to sign
    let amzDate = req.headers.first(name: "x-amz-date") ?? ""
    let scope = "\(dateStamp)/\(region)/s3/aws4_request"
    let stringToSign = [
        "AWS4-HMAC-SHA256", amzDate, scope, sha256Hex(Data(canonicalRequest.utf8)),
    ].joined(separator: "\n")

    // Derive signing key
    let kDate = hmacSHA256(key: Data("AWS4\(secretKey)".utf8), data: Data(dateStamp.utf8))
    let kRegion = hmacSHA256(key: kDate, data: Data(region.utf8))
    let kService = hmacSHA256(key: kRegion, data: Data("s3".utf8))
    let kSigning = hmacSHA256(key: kService, data: Data("aws4_request".utf8))

    let expectedSignature = hmacSHA256(key: kSigning, data: Data(stringToSign.utf8))
        .map { String(format: "%02x", $0) }.joined()

    // Constant-time comparison
    guard expectedSignature.count == providedSignature.count else { return nil }
    var mismatch: UInt8 = 0
    for (a, b) in zip(expectedSignature.utf8, providedSignature.utf8) {
        mismatch |= a ^ b
    }
    guard mismatch == 0 else { return nil }

    // Update last_used_at (fire-and-forget)
    keyRecord.lastUsedAt = Date()
    try? await keyRecord.save(on: req.db)

    return SigV4Result(
        workspaceId: keyRecord.workspaceId,
        workspaceSlug: workspace.slug,
        keyId: keyRecord.id!,
        userId: keyRecord.userId,
        permissions: keyRecord.permissions
    )
}

// MARK: - Key Generation

public func generateS3AccessKeyId() -> String {
    let chars = "ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789"
    var result = "LKAK"
    for _ in 0..<20 {
        result.append(chars.randomElement()!)
    }
    return result
}

public func generateS3SecretKey() -> String {
    let bytes = (0..<40).map { _ in UInt8.random(in: 0...255) }
    return Data(bytes).base64EncodedString()
        .replacingOccurrences(of: "+", with: "-")
        .replacingOccurrences(of: "/", with: "_")
        .replacingOccurrences(of: "=", with: "")
}

// MARK: - Crypto Helpers

private func hmacSHA256(key: Data, data: Data) -> Data {
    let symmetricKey = SymmetricKey(data: key)
    let mac = HMAC<SHA256>.authenticationCode(for: data, using: symmetricKey)
    return Data(mac)
}

private func sha256Hex(_ data: Data) -> String {
    SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
}

// MARK: - S3 XML Builders

public func s3ErrorXML(code: String, message: String, resource: String = "") -> String {
    """
    <?xml version="1.0" encoding="UTF-8"?>
    <Error>
        <Code>\(code)</Code>
        <Message>\(message)</Message>
        <Resource>\(resource)</Resource>
    </Error>
    """
}

public struct S3Object {
    public let key: String
    public let lastModified: Date
    public let size: Int64
    public let etag: String

    public init(key: String, lastModified: Date, size: Int64, etag: String = "") {
        self.key = key
        self.lastModified = lastModified
        self.size = size
        self.etag = etag
    }
}

public func listObjectsV2XML(bucket: String, prefix: String, objects: [S3Object], isTruncated: Bool = false) -> String {
    let iso8601 = ISO8601DateFormatter()
    var xml = """
    <?xml version="1.0" encoding="UTF-8"?>
    <ListBucketResult xmlns="http://s3.amazonaws.com/doc/2006-03-01/">
        <Name>\(bucket)</Name>
        <Prefix>\(prefix)</Prefix>
        <IsTruncated>\(isTruncated)</IsTruncated>
        <MaxKeys>1000</MaxKeys>
        <KeyCount>\(objects.count)</KeyCount>
    """

    for obj in objects {
        xml += """

            <Contents>
                <Key>\(obj.key)</Key>
                <LastModified>\(iso8601.string(from: obj.lastModified))</LastModified>
                <Size>\(obj.size)</Size>
                <ETag>"\(obj.etag)"</ETag>
                <StorageClass>STANDARD</StorageClass>
            </Contents>
        """
    }

    xml += "\n</ListBucketResult>"
    return xml
}
