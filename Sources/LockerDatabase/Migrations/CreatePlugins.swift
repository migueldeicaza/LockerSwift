import Fluent

public struct CreatePlugins: AsyncMigration {
    public init() {}

    public func prepare(on database: Database) async throws {
        try await database.schema("plugin_registry_entries")
            .id()
            .field("workspace_id", .uuid, .required, .references("workspaces", "id", onDelete: .cascade))
            .field("created_by_id", .string)
            .field("slug", .string, .required)
            .field("manifest", .json, .required)
            .field("source", .string, .required)
            .field("is_active", .bool, .required)
            .field("created_at", .datetime, .required)
            .field("updated_at", .datetime, .required)
            .unique(on: "workspace_id", "slug")
            .create()

        try await database.schema("workspace_plugins")
            .id()
            .field("workspace_id", .uuid, .required, .references("workspaces", "id", onDelete: .cascade))
            .field("installed_by_id", .string)
            .field("plugin_slug", .string, .required)
            .field("source", .string, .required)
            .field("manifest", .json, .required)
            .field("granted_permissions", .json, .required)
            .field("config", .json, .required)
            .field("status", .string, .required)
            .field("created_at", .datetime, .required)
            .field("updated_at", .datetime, .required)
            .unique(on: "workspace_id", "plugin_slug")
            .create()

        try await database.schema("workspace_plugin_secrets")
            .id()
            .field("workspace_plugin_id", .uuid, .required, .references("workspace_plugins", "id", onDelete: .cascade))
            .field("key", .string, .required)
            .field("encrypted_value", .string, .required)
            .field("created_at", .datetime, .required)
            .field("updated_at", .datetime, .required)
            .unique(on: "workspace_plugin_id", "key")
            .create()

        try await database.schema("plugin_invocation_logs")
            .id()
            .field("workspace_plugin_id", .uuid, .required, .references("workspace_plugins", "id", onDelete: .cascade))
            .field("actor_user_id", .string)
            .field("action_id", .string, .required)
            .field("target_type", .string)
            .field("target_id", .uuid)
            .field("status", .string, .required)
            .field("details", .json)
            .field("created_at", .datetime, .required)
            .create()

        try await database.schema("file_transcriptions")
            .id()
            .field("file_id", .uuid, .required, .references("files", "id", onDelete: .cascade))
            .field("workspace_id", .uuid, .required, .references("workspaces", "id", onDelete: .cascade))
            .field("plugin_slug", .string, .required)
            .field("content", .string, .required)
            .field("status", .string, .required)
            .field("error_message", .string)
            .field("created_at", .datetime, .required)
            .field("updated_at", .datetime, .required)
            .unique(on: "file_id", "plugin_slug")
            .create()
    }

    public func revert(on database: Database) async throws {
        try await database.schema("file_transcriptions").delete()
        try await database.schema("plugin_invocation_logs").delete()
        try await database.schema("workspace_plugin_secrets").delete()
        try await database.schema("workspace_plugins").delete()
        try await database.schema("plugin_registry_entries").delete()
    }
}
