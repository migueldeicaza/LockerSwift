import Fluent
import Foundation

public final class UploadLink: Model, @unchecked Sendable {
    public static let schema = "upload_links"

    @ID(key: .id)
    public var id: UUID?

    @Field(key: "workspace_id")
    public var workspaceId: UUID

    @Field(key: "user_id")
    public var userId: String

    @OptionalField(key: "folder_id")
    public var folderId: UUID?

    @Field(key: "token")
    public var token: String

    @Field(key: "name")
    public var name: String

    @OptionalField(key: "max_files")
    public var maxFiles: Int?

    @OptionalField(key: "max_file_size")
    public var maxFileSize: Int64?

    @OptionalField(key: "allowed_mime_types")
    public var allowedMimeTypes: [String]?

    @Field(key: "files_uploaded")
    public var filesUploaded: Int

    @Field(key: "has_password")
    public var hasPassword: Bool

    @OptionalField(key: "password_hash")
    public var passwordHash: String?

    @OptionalField(key: "expires_at")
    public var expiresAt: Date?

    @Field(key: "is_active")
    public var isActive: Bool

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
        token: String,
        name: String,
        maxFiles: Int? = nil,
        maxFileSize: Int64? = nil,
        allowedMimeTypes: [String]? = nil,
        hasPassword: Bool = false,
        passwordHash: String? = nil,
        expiresAt: Date? = nil
    ) {
        self.id = id
        self.workspaceId = workspaceId
        self.userId = userId
        self.folderId = folderId
        self.token = token
        self.name = name
        self.maxFiles = maxFiles
        self.maxFileSize = maxFileSize
        self.allowedMimeTypes = allowedMimeTypes
        self.filesUploaded = 0
        self.hasPassword = hasPassword
        self.passwordHash = passwordHash
        self.expiresAt = expiresAt
        self.isActive = true
    }
}
