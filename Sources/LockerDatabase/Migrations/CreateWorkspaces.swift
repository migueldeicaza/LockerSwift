import Fluent

public struct CreateWorkspaces: AsyncMigration {
    public init() {}

    public func prepare(on database: Database) async throws {
        try await database.schema("workspaces")
            .id()
            .field("name", .string, .required)
            .field("slug", .string, .required)
            .field("owner_id", .string, .required, .references("users", "id", onDelete: .cascade))
            .field("storage_used", .int64, .required)
            .field("storage_limit", .int64, .required)
            .field("created_at", .datetime, .required)
            .field("updated_at", .datetime, .required)
            .unique(on: "slug")
            .create()
    }

    public func revert(on database: Database) async throws {
        try await database.schema("workspaces").delete()
    }
}

public struct CreateWorkspaceMembers: AsyncMigration {
    public init() {}

    public func prepare(on database: Database) async throws {
        try await database.schema("workspace_members")
            .id()
            .field("workspace_id", .uuid, .required, .references("workspaces", "id", onDelete: .cascade))
            .field("user_id", .string, .required, .references("users", "id", onDelete: .cascade))
            .field("role", .string, .required)
            .field("created_at", .datetime, .required)
            .unique(on: "workspace_id", "user_id")
            .create()
    }

    public func revert(on database: Database) async throws {
        try await database.schema("workspace_members").delete()
    }
}

public struct CreateWorkspaceInvites: AsyncMigration {
    public init() {}

    public func prepare(on database: Database) async throws {
        try await database.schema("workspace_invites")
            .id()
            .field("workspace_id", .uuid, .required, .references("workspaces", "id", onDelete: .cascade))
            .field("email", .string, .required)
            .field("role", .string, .required)
            .field("token", .string, .required)
            .field("invited_by_id", .string, .required, .references("users", "id"))
            .field("status", .string, .required)
            .field("expires_at", .datetime, .required)
            .field("created_at", .datetime, .required)
            .unique(on: "token")
            .create()
    }

    public func revert(on database: Database) async throws {
        try await database.schema("workspace_invites").delete()
    }
}
