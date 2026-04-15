import Fluent

public struct CreateFileBlobs: AsyncMigration {
    public init() {}

    public func prepare(on database: Database) async throws {
        // Create the file_blobs table for content-addressed deduplication
        try await database.schema("file_blobs")
            .id()
            .field("content_hash", .string, .required)
            .field("size", .int64, .required)
            .field("storage_path", .string, .required)
            .field("storage_provider", .string, .required)
            .field("storage_config_id", .uuid)
            .field("reference_count", .int, .required)
            .field("created_at", .datetime, .required)
            .unique(on: "content_hash")
            .create()

        // Add optional blob_id foreign key to files table
        try await database.schema("files")
            .field("blob_id", .uuid, .references("file_blobs", "id", onDelete: .setNull))
            .update()
    }

    public func revert(on database: Database) async throws {
        // Remove blob_id column from files
        try await database.schema("files")
            .deleteField("blob_id")
            .update()

        try await database.schema("file_blobs").delete()
    }
}
