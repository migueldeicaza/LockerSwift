import Fluent

public struct CreateTags: AsyncMigration {
    public init() {}

    public func prepare(on database: Database) async throws {
        try await database.schema("tags")
            .id()
            .field("workspace_id", .uuid, .required, .references("workspaces", "id", onDelete: .cascade))
            .field("name", .string, .required)
            .field("slug", .string, .required)
            .field("color", .string)
            .field("created_at", .datetime, .required)
            .field("updated_at", .datetime, .required)
            .unique(on: "workspace_id", "name")
            .unique(on: "workspace_id", "slug")
            .create()

        try await database.schema("file_tags")
            .id()
            .field("file_id", .uuid, .required, .references("files", "id", onDelete: .cascade))
            .field("tag_id", .uuid, .required, .references("tags", "id", onDelete: .cascade))
            .field("created_at", .datetime, .required)
            .unique(on: "file_id", "tag_id")
            .create()
    }

    public func revert(on database: Database) async throws {
        try await database.schema("file_tags").delete()
        try await database.schema("tags").delete()
    }
}
