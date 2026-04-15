import Fluent
import Foundation

public final class FileModel: Model, @unchecked Sendable {
    public static let schema = "files"

    @ID(key: .id)
    public var id: UUID?

    @Field(key: "workspace_id")
    public var workspaceId: UUID

    @Field(key: "user_id")
    public var userId: String

    @OptionalField(key: "folder_id")
    public var folderId: UUID?

    @Field(key: "name")
    public var name: String

    @Field(key: "mime_type")
    public var mimeType: String

    @Field(key: "size")
    public var size: Int64

    @Field(key: "storage_path")
    public var storagePath: String

    @Field(key: "storage_provider")
    public var storageProvider: String

    @Field(key: "status")
    public var status: String

    @OptionalField(key: "thumbnail_path")
    public var thumbnailPath: String?

    @OptionalField(key: "checksum")
    public var checksum: String?

    @OptionalField(key: "storage_config_id")
    public var storageConfigId: UUID?

    @OptionalField(key: "s3_key")
    public var s3Key: String?

    /// Reference to a deduplicated blob (nil for legacy files pre-dedup)
    @OptionalField(key: "blob_id")
    public var blobId: UUID?

    @Timestamp(key: "created_at", on: .create)
    public var createdAt: Date?

    @Timestamp(key: "updated_at", on: .update)
    public var updatedAt: Date?

    public init() {}

    public init(
        id: UUID? = nil,
        workspaceId: UUID,
        userId: String,
        folderId: UUID? = nil,
        name: String,
        mimeType: String,
        size: Int64,
        storagePath: String,
        storageProvider: String = "local",
        status: String = "ready",
        storageConfigId: UUID? = nil
    ) {
        self.id = id
        self.workspaceId = workspaceId
        self.userId = userId
        self.folderId = folderId
        self.name = name
        self.mimeType = mimeType
        self.size = size
        self.storagePath = storagePath
        self.storageProvider = storageProvider
        self.status = status
        self.storageConfigId = storageConfigId
    }
}
