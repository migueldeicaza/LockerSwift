import Fluent

public struct CreateS3ApiKeys: AsyncMigration {
    public init() {}

    public func prepare(on database: Database) async throws {
        try await database.schema("s3_api_keys")
            .id()
            .field("workspace_id", .uuid, .required, .references("workspaces", "id", onDelete: .cascade))
            .field("user_id", .string, .required, .references("users", "id", onDelete: .cascade))
            .field("access_key_id", .string, .required)
            .field("encrypted_secret", .string, .required)
            .field("name", .string, .required)
            .field("permissions", .string, .required)
            .field("is_active", .bool, .required)
            .field("last_used_at", .datetime)
            .field("expires_at", .datetime)
            .field("created_at", .datetime, .required)
            .unique(on: "access_key_id")
            .create()
    }

    public func revert(on database: Database) async throws {
        try await database.schema("s3_api_keys").delete()
    }
}

public struct CreateS3Multipart: AsyncMigration {
    public init() {}

    public func prepare(on database: Database) async throws {
        try await database.schema("s3_multipart_uploads")
            .id()
            .field("workspace_id", .uuid, .required, .references("workspaces", "id", onDelete: .cascade))
            .field("upload_id", .string, .required)
            .field("s3_key", .string, .required)
            .field("storage_path", .string, .required)
            .field("content_type", .string, .required)
            .field("user_id", .string, .required)
            .field("status", .string, .required)
            .field("created_at", .datetime, .required)
            .unique(on: "upload_id")
            .create()

        try await database.schema("s3_multipart_parts")
            .id()
            .field("upload_id", .string, .required)
            .field("part_number", .int32, .required)
            .field("storage_path", .string, .required)
            .field("size", .int64, .required)
            .field("etag", .string, .required)
            .field("created_at", .datetime, .required)
            .unique(on: "upload_id", "part_number")
            .create()
    }

    public func revert(on database: Database) async throws {
        try await database.schema("s3_multipart_parts").delete()
        try await database.schema("s3_multipart_uploads").delete()
    }
}
