import Fluent
import Foundation

/// Content-addressed blob storage for file deduplication.
/// Multiple FileModel records can reference the same FileBlob when their content is identical.
public final class FileBlob: Model, @unchecked Sendable {
    public static let schema = "file_blobs"

    @ID(key: .id)
    public var id: UUID?

    /// SHA-256 hash of the file content (hex-encoded, unique)
    @Field(key: "content_hash")
    public var contentHash: String

    /// File size in bytes
    @Field(key: "size")
    public var size: Int64

    /// Path in the storage backend
    @Field(key: "storage_path")
    public var storagePath: String

    /// Storage provider name (local, s3, r2)
    @Field(key: "storage_provider")
    public var storageProvider: String

    /// Optional BYOB storage config reference
    @OptionalField(key: "storage_config_id")
    public var storageConfigId: UUID?

    /// Number of FileModel records referencing this blob
    @Field(key: "reference_count")
    public var referenceCount: Int

    @Timestamp(key: "created_at", on: .create)
    public var createdAt: Date?

    public init() {}

    public init(
        id: UUID? = nil,
        contentHash: String,
        size: Int64,
        storagePath: String,
        storageProvider: String,
        storageConfigId: UUID? = nil,
        referenceCount: Int = 1
    ) {
        self.id = id
        self.contentHash = contentHash
        self.size = size
        self.storagePath = storagePath
        self.storageProvider = storageProvider
        self.storageConfigId = storageConfigId
        self.referenceCount = referenceCount
    }
}
