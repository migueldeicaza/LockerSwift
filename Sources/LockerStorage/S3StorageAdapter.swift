import Foundation
import SotoS3

/// Configuration for S3-compatible storage (AWS S3, Cloudflare R2, MinIO, etc.)
public struct S3StorageConfig: Sendable {
    public let accessKeyId: String
    public let secretAccessKey: String
    public let region: String
    public let bucket: String
    public let endpoint: String?

    public init(
        accessKeyId: String,
        secretAccessKey: String,
        region: String = "us-east-1",
        bucket: String,
        endpoint: String? = nil
    ) {
        self.accessKeyId = accessKeyId
        self.secretAccessKey = secretAccessKey
        self.region = region
        self.bucket = bucket
        self.endpoint = endpoint
    }

    /// Create config from environment variables for AWS S3
    public static func fromS3Environment() -> S3StorageConfig? {
        guard let accessKey = env("AWS_ACCESS_KEY_ID"),
              let secretKey = env("AWS_SECRET_ACCESS_KEY")
        else { return nil }

        return S3StorageConfig(
            accessKeyId: accessKey,
            secretAccessKey: secretKey,
            region: env("AWS_REGION") ?? "us-east-1",
            bucket: env("S3_BUCKET") ?? "locker",
            endpoint: env("S3_ENDPOINT")
        )
    }

    /// Create config from environment variables for Cloudflare R2
    public static func fromR2Environment() -> S3StorageConfig? {
        guard let accountId = env("R2_ACCOUNT_ID"),
              let accessKey = env("R2_ACCESS_KEY_ID"),
              let secretKey = env("R2_SECRET_ACCESS_KEY")
        else { return nil }

        return S3StorageConfig(
            accessKeyId: accessKey,
            secretAccessKey: secretKey,
            region: "auto",
            bucket: env("R2_BUCKET") ?? "locker",
            endpoint: "https://\(accountId).r2.cloudflarestorage.com"
        )
    }
}

/// S3-compatible storage adapter using Soto. Works with AWS S3, Cloudflare R2,
/// MinIO, and any S3-compatible service.
public final class S3StorageAdapter: StorageProvider, @unchecked Sendable {
    public let supportsPresignedUpload = true

    private let client: AWSClient
    private let s3: S3
    private let bucket: String
    private let region: String
    private let endpoint: String?

    public init(config: S3StorageConfig) {
        self.client = AWSClient(
            credentialProvider: .static(
                accessKeyId: config.accessKeyId,
                secretAccessKey: config.secretAccessKey
            )
        )
        self.region = config.region
        self.endpoint = config.endpoint

        if let endpoint = config.endpoint {
            self.s3 = S3(
                client: self.client,
                region: .init(rawValue: config.region),
                endpoint: endpoint
            )
        } else {
            self.s3 = S3(
                client: self.client,
                region: .init(rawValue: config.region)
            )
        }
        self.bucket = config.bucket
    }

    deinit {
        try? client.syncShutdown()
    }

    // MARK: - StorageProvider

    public func upload(path: String, data: Data, contentType: String, metadata: [String: String]?) async throws -> (url: String, path: String) {
        let putRequest = S3.PutObjectRequest(
            body: .init(bytes: data),
            bucket: bucket,
            contentType: contentType,
            key: path,
            metadata: metadata
        )

        _ = try await s3.putObject(putRequest)

        let url = try await getSignedUrl(path: path, expiresIn: 3600)
        return (url: url, path: path)
    }

    public func download(path: String) async throws -> (data: Data, contentType: String, size: Int) {
        let getRequest = S3.GetObjectRequest(
            bucket: bucket,
            key: path
        )

        let response = try await s3.getObject(getRequest)
        let body = response.body
        let buffer = try await body.collect(upTo: .max)
        let data = Data(buffer: buffer)

        return (
            data: data,
            contentType: response.contentType ?? "application/octet-stream",
            size: Int(response.contentLength ?? 0)
        )
    }

    public func getSignedUrl(path: String, expiresIn: Int) async throws -> String {
        let s3URL = buildObjectURL(key: path)
        let signedURL = try await s3.signURL(
            url: s3URL,
            httpMethod: .GET,
            expires: .seconds(Int64(expiresIn))
        )
        return signedURL.absoluteString
    }

    public func delete(path: String) async throws {
        let deleteRequest = S3.DeleteObjectRequest(
            bucket: bucket,
            key: path
        )
        _ = try await s3.deleteObject(deleteRequest)
    }

    public func exists(path: String) async throws -> Bool {
        do {
            let headRequest = S3.HeadObjectRequest(
                bucket: bucket,
                key: path
            )
            _ = try await s3.headObject(headRequest)
            return true
        } catch {
            return false
        }
    }

    // MARK: - Multipart Upload

    public func createMultipartUpload(path: String, contentType: String) async throws -> String {
        let request = S3.CreateMultipartUploadRequest(
            bucket: bucket,
            contentType: contentType,
            key: path
        )
        let response = try await s3.createMultipartUpload(request)
        guard let uploadId = response.uploadId else {
            throw StorageError.uploadFailed("No upload ID returned")
        }
        return uploadId
    }

    public func getMultipartPartUrl(path: String, uploadId: String, partNumber: Int, expiresIn: Int = 3600) async throws -> String {
        var s3URL = buildObjectURL(key: path)
        s3URL.append(queryItems: [
            URLQueryItem(name: "partNumber", value: String(partNumber)),
            URLQueryItem(name: "uploadId", value: uploadId),
        ])
        let signedURL = try await s3.signURL(
            url: s3URL,
            httpMethod: .PUT,
            expires: .seconds(Int64(expiresIn))
        )
        return signedURL.absoluteString
    }

    public func completeMultipartUpload(path: String, uploadId: String, parts: [(partNumber: Int, etag: String)]) async throws {
        let sortedParts = parts.sorted { $0.partNumber < $1.partNumber }
        let completedParts = sortedParts.map { part in
            S3.CompletedPart(eTag: part.etag, partNumber: part.partNumber)
        }

        let request = S3.CompleteMultipartUploadRequest(
            bucket: bucket,
            key: path,
            multipartUpload: S3.CompletedMultipartUpload(parts: completedParts),
            uploadId: uploadId
        )
        _ = try await s3.completeMultipartUpload(request)
    }

    public func abortMultipartUpload(path: String, uploadId: String) async throws {
        let request = S3.AbortMultipartUploadRequest(
            bucket: bucket,
            key: path,
            uploadId: uploadId
        )
        _ = try await s3.abortMultipartUpload(request)
    }

    // MARK: - Helpers

    private func buildObjectURL(key: String) -> URL {
        let encodedKey = key.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? key
        if let endpoint = endpoint {
            return URL(string: "\(endpoint)/\(bucket)/\(encodedKey)")!
        } else {
            return URL(string: "https://\(bucket).s3.\(region).amazonaws.com/\(encodedKey)")!
        }
    }
}

// MARK: - Environment Helper

private func env(_ key: String) -> String? {
    ProcessInfo.processInfo.environment[key]
}
