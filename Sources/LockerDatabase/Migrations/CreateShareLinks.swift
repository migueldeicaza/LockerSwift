import Fluent

public struct CreateShareLinks: AsyncMigration {
    public init() {}

    public func prepare(on database: Database) async throws {
        try await database.schema("share_links")
            .id()
            .field("workspace_id", .uuid, .required, .references("workspaces", "id", onDelete: .cascade))
            .field("user_id", .string, .required, .references("users", "id", onDelete: .cascade))
            .field("file_id", .uuid, .references("files", "id", onDelete: .cascade))
            .field("folder_id", .uuid, .references("folders", "id", onDelete: .cascade))
            .field("token", .string, .required)
            .field("access", .string, .required)
            .field("has_password", .bool, .required)
            .field("password_hash", .string)
            .field("expires_at", .datetime)
            .field("max_downloads", .int32)
            .field("download_count", .int32, .required)
            .field("is_active", .bool, .required)
            .field("last_accessed_at", .datetime)
            .field("created_at", .datetime, .required)
            .field("updated_at", .datetime, .required)
            .unique(on: "token")
            .create()
    }

    public func revert(on database: Database) async throws {
        try await database.schema("share_links").delete()
    }
}

public struct CreateUploadLinks: AsyncMigration {
    public init() {}

    public func prepare(on database: Database) async throws {
        try await database.schema("upload_links")
            .id()
            .field("workspace_id", .uuid, .required, .references("workspaces", "id", onDelete: .cascade))
            .field("user_id", .string, .required, .references("users", "id", onDelete: .cascade))
            .field("folder_id", .uuid, .references("folders", "id", onDelete: .setNull))
            .field("token", .string, .required)
            .field("name", .string, .required)
            .field("max_files", .int32)
            .field("max_file_size", .int64)
            .field("allowed_mime_types", .json)
            .field("files_uploaded", .int32, .required)
            .field("has_password", .bool, .required)
            .field("password_hash", .string)
            .field("expires_at", .datetime)
            .field("is_active", .bool, .required)
            .field("created_at", .datetime, .required)
            .field("updated_at", .datetime, .required)
            .unique(on: "token")
            .create()
    }

    public func revert(on database: Database) async throws {
        try await database.schema("upload_links").delete()
    }
}
