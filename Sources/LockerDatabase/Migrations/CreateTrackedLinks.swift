import Fluent

public struct CreateTrackedLinks: AsyncMigration {
    public init() {}

    public func prepare(on database: Database) async throws {
        try await database.schema("tracked_links")
            .id()
            .field("workspace_id", .uuid, .required, .references("workspaces", "id", onDelete: .cascade))
            .field("user_id", .string, .required, .references("users", "id", onDelete: .cascade))
            .field("file_id", .uuid, .references("files", "id", onDelete: .cascade))
            .field("folder_id", .uuid, .references("folders", "id", onDelete: .cascade))
            .field("token", .string, .required)
            .field("name", .string, .required)
            .field("description", .string)
            .field("access", .string, .required)
            .field("has_password", .bool, .required)
            .field("password_hash", .string)
            .field("require_email", .bool, .required)
            .field("expires_at", .datetime)
            .field("valid_from", .datetime)
            .field("valid_until", .datetime)
            .field("max_views", .int32)
            .field("view_count", .int32, .required)
            .field("download_count", .int32, .required)
            .field("is_active", .bool, .required)
            .field("last_accessed_at", .datetime)
            .field("created_at", .datetime, .required)
            .field("updated_at", .datetime, .required)
            .unique(on: "token")
            .create()

        try await database.schema("tracked_link_events")
            .id()
            .field("tracked_link_id", .uuid, .required, .references("tracked_links", "id", onDelete: .cascade))
            .field("event_type", .string, .required)
            .field("timestamp", .datetime, .required)
            .field("visitor_id", .string)
            .field("email", .string)
            .field("ip_address", .string)
            .field("country", .string)
            .field("country_code", .string)
            .field("region", .string)
            .field("city", .string)
            .field("user_agent", .string)
            .field("browser", .string)
            .field("browser_version", .string)
            .field("os", .string)
            .field("os_version", .string)
            .field("device_type", .string)
            .field("referrer", .string)
            .field("utm_source", .string)
            .field("utm_medium", .string)
            .field("utm_campaign", .string)
            .field("language", .string)
            .field("duration_seconds", .int32)
            .create()
    }

    public func revert(on database: Database) async throws {
        try await database.schema("tracked_link_events").delete()
        try await database.schema("tracked_links").delete()
    }
}
