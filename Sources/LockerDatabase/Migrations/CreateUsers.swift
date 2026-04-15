import Fluent

public struct CreateUsers: AsyncMigration {
    public init() {}

    public func prepare(on database: Database) async throws {
        try await database.schema("users")
            .field("id", .string, .identifier(auto: false))
            .field("email", .string, .required)
            .field("name", .string)
            .field("email_verified", .bool, .required)
            .field("image", .string)
            .field("storage_used", .int64, .required)
            .field("storage_limit", .int64, .required)
            .field("created_at", .datetime)
            .field("updated_at", .datetime)
            .unique(on: "email")
            .create()
    }

    public func revert(on database: Database) async throws {
        try await database.schema("users").delete()
    }
}
