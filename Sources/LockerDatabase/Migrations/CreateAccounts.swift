import Fluent

public struct CreateAccounts: AsyncMigration {
    public init() {}

    public func prepare(on database: Database) async throws {
        try await database.schema("accounts")
            .field("id", .string, .identifier(auto: false))
            .field("user_id", .string, .required, .references("users", "id", onDelete: .cascade))
            .field("account_id", .string, .required)
            .field("provider_id", .string, .required)
            .field("access_token", .string)
            .field("refresh_token", .string)
            .field("access_token_expires_at", .datetime)
            .field("refresh_token_expires_at", .datetime)
            .field("scope", .string)
            .field("id_token", .string)
            .field("password", .string)
            .field("created_at", .datetime)
            .field("updated_at", .datetime)
            .create()
    }

    public func revert(on database: Database) async throws {
        try await database.schema("accounts").delete()
    }
}
