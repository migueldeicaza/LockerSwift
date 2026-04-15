import Fluent

public struct CreateAssistantConversations: AsyncMigration {
    public init() {}

    public func prepare(on database: Database) async throws {
        try await database.schema("assistant_conversations")
            .id()
            .field("workspace_id", .uuid, .required, .references("workspaces", "id", onDelete: .cascade))
            .field("user_id", .string, .required, .references("users", "id", onDelete: .cascade))
            .field("title", .string, .required)
            .field("created_at", .datetime, .required)
            .field("updated_at", .datetime, .required)
            .create()

        try await database.schema("assistant_messages")
            .id()
            .field("conversation_id", .uuid, .required, .references("assistant_conversations", "id", onDelete: .cascade))
            .field("role", .string, .required)
            .field("content", .string, .required)
            .field("tool_calls", .string)
            .field("tool_results", .string)
            .field("model", .string)
            .field("created_at", .datetime, .required)
            .create()
    }

    public func revert(on database: Database) async throws {
        try await database.schema("assistant_messages").delete()
        try await database.schema("assistant_conversations").delete()
    }
}
