import Fluent

public struct CreateKnowledgeBases: AsyncMigration {
    public init() {}

    public func prepare(on database: Database) async throws {
        try await database.schema("knowledge_bases")
            .id()
            .field("workspace_id", .uuid, .required, .references("workspaces", "id", onDelete: .cascade))
            .field("created_by_id", .string)
            .field("name", .string, .required)
            .field("description", .string)
            .field("schema_prompt", .string, .required)
            .field("model", .string)
            .field("status", .string, .required)
            .field("last_ingested_at", .datetime)
            .field("last_linted_at", .datetime)
            .field("wiki_storage_path", .string, .required)
            .field("created_at", .datetime, .required)
            .field("updated_at", .datetime, .required)
            .create()

        try await database.schema("kb_tags")
            .id()
            .field("knowledge_base_id", .uuid, .required, .references("knowledge_bases", "id", onDelete: .cascade))
            .field("tag_id", .uuid, .required, .references("tags", "id", onDelete: .cascade))
            .field("created_at", .datetime, .required)
            .unique(on: "knowledge_base_id", "tag_id")
            .create()

        try await database.schema("kb_conversations")
            .id()
            .field("knowledge_base_id", .uuid, .required, .references("knowledge_bases", "id", onDelete: .cascade))
            .field("user_id", .string, .required, .references("users", "id", onDelete: .cascade))
            .field("title", .string)
            .field("created_at", .datetime, .required)
            .field("updated_at", .datetime, .required)
            .create()

        try await database.schema("kb_messages")
            .field("id", .string, .identifier(auto: false))
            .field("conversation_id", .uuid, .required, .references("kb_conversations", "id", onDelete: .cascade))
            .field("role", .string, .required)
            .field("parts", .json, .required)
            .field("metadata", .json)
            .field("created_at", .datetime, .required)
            .create()

        try await database.schema("kb_file_ingestions")
            .id()
            .field("knowledge_base_id", .uuid, .required, .references("knowledge_bases", "id", onDelete: .cascade))
            .field("file_id", .uuid, .required, .references("files", "id", onDelete: .cascade))
            .field("status", .string, .required)
            .field("ingested_at", .datetime)
            .field("created_at", .datetime, .required)
            .unique(on: "knowledge_base_id", "file_id")
            .create()
    }

    public func revert(on database: Database) async throws {
        try await database.schema("kb_file_ingestions").delete()
        try await database.schema("kb_messages").delete()
        try await database.schema("kb_conversations").delete()
        try await database.schema("kb_tags").delete()
        try await database.schema("knowledge_bases").delete()
    }
}
