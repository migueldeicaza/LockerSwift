import Fluent

public struct CreateNotifications: AsyncMigration {
    public init() {}

    public func prepare(on database: Database) async throws {
        try await database.schema("notifications")
            .id()
            .field("user_id", .string, .required, .references("users", "id", onDelete: .cascade))
            .field("type", .string, .required)
            .field("title", .string, .required)
            .field("body", .string)
            .field("action_url", .string)
            .field("metadata", .json)
            .field("read", .bool, .required)
            .field("created_at", .datetime, .required)
            .create()
    }

    public func revert(on database: Database) async throws {
        try await database.schema("notifications").delete()
    }
}
