import Fluent

public struct CreateSessions: AsyncMigration {
    public init() {}

    public func prepare(on database: Database) async throws {
        try await database.schema("sessions")
            .field("id", .string, .identifier(auto: false))
            .field("user_id", .string, .required, .references("users", "id", onDelete: .cascade))
            .field("token", .string, .required)
            .field("expires_at", .datetime, .required)
            .field("ip_address", .string)
            .field("user_agent", .string)
            .field("created_at", .datetime)
            .field("updated_at", .datetime)
            .unique(on: "token")
            .create()
    }

    public func revert(on database: Database) async throws {
        try await database.schema("sessions").delete()
    }
}
