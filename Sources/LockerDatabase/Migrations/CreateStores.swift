import Fluent

public struct CreateStores: AsyncMigration {
    public init() {}

    public func prepare(on database: Database) async throws {
        // Stores — configured storage backends per workspace
        try await database.schema("stores")
            .id()
            .field("workspace_id", .uuid, .required, .references("workspaces", "id", onDelete: .cascade))
            .field("name", .string, .required)
            .field("provider", .string, .required)
            .field("bucket", .string, .required)
            .field("region", .string)
            .field("endpoint", .string)
            .field("base_path", .string)
            .field("is_primary", .bool, .required)
            .field("is_syncable", .bool, .required)
            .field("status", .string, .required)
            .field("created_at", .datetime, .required)
            .field("updated_at", .datetime, .required)
            .create()

        // Store secrets — encrypted S3/R2 credentials
        try await database.schema("store_secrets")
            .id()
            .field("store_id", .uuid, .required, .references("stores", "id", onDelete: .cascade))
            .field("access_key_id", .string, .required)
            .field("encrypted_secret_key", .string, .required)
            .field("created_at", .datetime, .required)
            .unique(on: "store_id")
            .create()

        // Blob locations — tracks which blobs exist in which stores
        try await database.schema("blob_locations")
            .id()
            .field("blob_id", .uuid, .required, .references("file_blobs", "id", onDelete: .cascade))
            .field("store_id", .uuid, .required, .references("stores", "id", onDelete: .cascade))
            .field("storage_path", .string, .required)
            .field("verified_at", .datetime)
            .field("created_at", .datetime, .required)
            .unique(on: "blob_id", "store_id")
            .create()

        // Replication runs — sync history between stores
        try await database.schema("replication_runs")
            .id()
            .field("workspace_id", .uuid, .required, .references("workspaces", "id", onDelete: .cascade))
            .field("source_store_id", .uuid, .required, .references("stores", "id", onDelete: .cascade))
            .field("target_store_id", .uuid, .required, .references("stores", "id", onDelete: .cascade))
            .field("status", .string, .required)
            .field("files_total", .int, .required)
            .field("files_synced", .int, .required)
            .field("errors", .int, .required)
            .field("started_at", .datetime)
            .field("completed_at", .datetime)
            .field("created_at", .datetime, .required)
            .create()
    }

    public func revert(on database: Database) async throws {
        try await database.schema("replication_runs").delete()
        try await database.schema("blob_locations").delete()
        try await database.schema("store_secrets").delete()
        try await database.schema("stores").delete()
    }
}
