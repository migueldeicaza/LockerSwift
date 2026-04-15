import Fluent

public struct CreateVerifications: AsyncMigration {
    public init() {}

    public func prepare(on database: Database) async throws {
        try await database.schema("verifications")
            .field("id", .string, .identifier(auto: false))
            .field("identifier", .string, .required)
            .field("value", .string, .required)
            .field("expires_at", .datetime, .required)
            .field("created_at", .datetime)
            .field("updated_at", .datetime)
            .create()
    }

    public func revert(on database: Database) async throws {
        try await database.schema("verifications").delete()
    }
}
