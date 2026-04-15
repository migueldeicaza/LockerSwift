import Fluent
import Foundation

public final class S3ApiKey: Model, @unchecked Sendable {
    public static let schema = "s3_api_keys"

    @ID(key: .id)
    public var id: UUID?

    @Field(key: "workspace_id")
    public var workspaceId: UUID

    @Field(key: "user_id")
    public var userId: String

    @Field(key: "access_key_id")
    public var accessKeyId: String

    @Field(key: "encrypted_secret")
    public var encryptedSecret: String

    @Field(key: "name")
    public var name: String

    @Field(key: "permissions")
    public var permissions: String

    @Field(key: "is_active")
    public var isActive: Bool

    @OptionalField(key: "last_used_at")
    public var lastUsedAt: Date?

    @OptionalField(key: "expires_at")
    public var expiresAt: Date?

    @Timestamp(key: "created_at", on: .create)
    public var createdAt: Date?

    public init() {}

    public init(
        id: UUID? = nil,
        workspaceId: UUID,
        userId: String,
        accessKeyId: String,
        encryptedSecret: String,
        name: String,
        permissions: String = "readwrite"
    ) {
        self.id = id
        self.workspaceId = workspaceId
        self.userId = userId
        self.accessKeyId = accessKeyId
        self.encryptedSecret = encryptedSecret
        self.name = name
        self.permissions = permissions
        self.isActive = true
    }
}
