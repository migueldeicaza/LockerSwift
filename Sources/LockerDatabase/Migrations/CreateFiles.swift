import Fluent

public struct CreateFolders: AsyncMigration {
    public init() {}

    public func prepare(on database: Database) async throws {
        try await database.schema("folders")
            .id()
            .field("workspace_id", .uuid, .required, .references("workspaces", "id", onDelete: .cascade))
            .field("user_id", .string, .required, .references("users", "id", onDelete: .cascade))
            .field("parent_id", .uuid)
            .field("name", .string, .required)
            .field("color", .string)
            .field("created_at", .datetime, .required)
            .field("updated_at", .datetime, .required)
            .create()
    }

    public func revert(on database: Database) async throws {
        try await database.schema("folders").delete()
    }
}

public struct CreateFiles: AsyncMigration {
    public init() {}

    public func prepare(on database: Database) async throws {
        try await database.schema("files")
            .id()
            .field("workspace_id", .uuid, .required, .references("workspaces", "id", onDelete: .cascade))
            .field("user_id", .string, .required, .references("users", "id", onDelete: .cascade))
            .field("folder_id", .uuid, .references("folders", "id", onDelete: .setNull))
            .field("name", .string, .required)
            .field("mime_type", .string, .required)
            .field("size", .int64, .required)
            .field("storage_path", .string, .required)
            .field("storage_provider", .string, .required)
            .field("status", .string, .required)
            .field("thumbnail_path", .string)
            .field("checksum", .string)
            .field("storage_config_id", .uuid)
            .field("s3_key", .string)
            .field("created_at", .datetime, .required)
            .field("updated_at", .datetime, .required)
            .create()
    }

    public func revert(on database: Database) async throws {
        try await database.schema("files").delete()
    }
}
