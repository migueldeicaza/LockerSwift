import Fluent
import Foundation

/// A configured storage backend attached to a workspace.
/// Workspaces can have multiple stores with one designated as primary.
public final class Store: Model, @unchecked Sendable {
    public static let schema = "stores"

    @ID(key: .id)
    public var id: UUID?

    @Field(key: "workspace_id")
    public var workspaceId: UUID

    @Field(key: "name")
    public var name: String

    /// Storage provider type: s3, r2, local
    @Field(key: "provider")
    public var provider: String

    @Field(key: "bucket")
    public var bucket: String

    @OptionalField(key: "region")
    public var region: String?

    @OptionalField(key: "endpoint")
    public var endpoint: String?

    @OptionalField(key: "base_path")
    public var basePath: String?

    /// Whether this is the primary store for new uploads
    @Field(key: "is_primary")
    public var isPrimary: Bool

    /// Whether blobs should be replicated to this store
    @Field(key: "is_syncable")
    public var isSyncable: Bool

    @Field(key: "status")
    public var status: String

    @Timestamp(key: "created_at", on: .create)
    public var createdAt: Date?

    @Timestamp(key: "updated_at", on: .update)
    public var updatedAt: Date?

    public init() {}

    public init(
        id: UUID? = nil,
        workspaceId: UUID,
        name: String,
        provider: String,
        bucket: String,
        region: String? = nil,
        endpoint: String? = nil,
        basePath: String? = nil,
        isPrimary: Bool = false,
        isSyncable: Bool = false,
        status: String = "active"
    ) {
        self.id = id
        self.workspaceId = workspaceId
        self.name = name
        self.provider = provider
        self.bucket = bucket
        self.region = region
        self.endpoint = endpoint
        self.basePath = basePath
        self.isPrimary = isPrimary
        self.isSyncable = isSyncable
        self.status = status
    }
}
