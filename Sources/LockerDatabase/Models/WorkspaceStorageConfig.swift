import Fluent
import Foundation

public final class WorkspaceStorageConfig: Model, @unchecked Sendable {
    public static let schema = "workspace_storage_configs"

    @ID(key: .id)
    public var id: UUID?

    @Field(key: "workspace_id")
    public var workspaceId: UUID

    @Field(key: "provider")
    public var provider: String

    @Field(key: "bucket")
    public var bucket: String

    @OptionalField(key: "region")
    public var region: String?

    @OptionalField(key: "endpoint")
    public var endpoint: String?

    @Field(key: "encrypted_credentials")
    public var encryptedCredentials: String

    @Field(key: "is_active")
    public var isActive: Bool

    @OptionalField(key: "last_tested_at")
    public var lastTestedAt: Date?

    @Timestamp(key: "created_at", on: .create)
    public var createdAt: Date?

    @Timestamp(key: "updated_at", on: .update)
    public var updatedAt: Date?

    public init() {}

    public init(
        id: UUID? = nil,
        workspaceId: UUID,
        provider: String,
        bucket: String,
        region: String? = nil,
        endpoint: String? = nil,
        encryptedCredentials: String,
        isActive: Bool = true
    ) {
        self.id = id
        self.workspaceId = workspaceId
        self.provider = provider
        self.bucket = bucket
        self.region = region
        self.endpoint = endpoint
        self.encryptedCredentials = encryptedCredentials
        self.isActive = isActive
    }
}
