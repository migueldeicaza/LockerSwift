import Fluent
import Foundation

public final class ShareLink: Model, @unchecked Sendable {
    public static let schema = "share_links"

    @ID(key: .id)
    public var id: UUID?

    @Field(key: "workspace_id")
    public var workspaceId: UUID

    @Field(key: "user_id")
    public var userId: String

    @OptionalField(key: "file_id")
    public var fileId: UUID?

    @OptionalField(key: "folder_id")
    public var folderId: UUID?

    @Field(key: "token")
    public var token: String

    @Field(key: "access")
    public var access: String

    @Field(key: "has_password")
    public var hasPassword: Bool

    @OptionalField(key: "password_hash")
    public var passwordHash: String?

    @OptionalField(key: "expires_at")
    public var expiresAt: Date?

    @OptionalField(key: "max_downloads")
    public var maxDownloads: Int?

    @Field(key: "download_count")
    public var downloadCount: Int

    @Field(key: "is_active")
    public var isActive: Bool

    @OptionalField(key: "last_accessed_at")
    public var lastAccessedAt: Date?

    @Timestamp(key: "created_at", on: .create)
    public var createdAt: Date?

    @Timestamp(key: "updated_at", on: .update)
    public var updatedAt: Date?

    public init() {}

    public init(
        id: UUID? = nil,
        workspaceId: UUID,
        userId: String,
        fileId: UUID? = nil,
        folderId: UUID? = nil,
        token: String,
        access: String = "view",
        hasPassword: Bool = false,
        passwordHash: String? = nil,
        expiresAt: Date? = nil,
        maxDownloads: Int? = nil
    ) {
        self.id = id
        self.workspaceId = workspaceId
        self.userId = userId
        self.fileId = fileId
        self.folderId = folderId
        self.token = token
        self.access = access
        self.hasPassword = hasPassword
        self.passwordHash = passwordHash
        self.expiresAt = expiresAt
        self.maxDownloads = maxDownloads
        self.downloadCount = 0
        self.isActive = true
    }
}
