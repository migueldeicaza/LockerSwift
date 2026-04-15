import Fluent

public struct CreateWorkspaceStorageConfigs: AsyncMigration {
    public init() {}

    public func prepare(on database: Database) async throws {
        try await database.schema("workspace_storage_configs")
            .id()
            .field("workspace_id", .uuid, .required, .references("workspaces", "id", onDelete: .cascade))
            .field("provider", .string, .required)
            .field("bucket", .string, .required)
            .field("region", .string)
            .field("endpoint", .string)
            .field("encrypted_credentials", .string, .required)
            .field("is_active", .bool, .required)
            .field("last_tested_at", .datetime)
            .field("created_at", .datetime, .required)
            .field("updated_at", .datetime, .required)
            .create()
    }

    public func revert(on database: Database) async throws {
        try await database.schema("workspace_storage_configs").delete()
    }
}
