import Fluent
import Foundation

public final class Workspace: Model, @unchecked Sendable {
    public static let schema = "workspaces"

    @ID(key: .id)
    public var id: UUID?

    @Field(key: "name")
    public var name: String

    @Field(key: "slug")
    public var slug: String

    @Field(key: "owner_id")
    public var ownerId: String

    @Field(key: "storage_used")
    public var storageUsed: Int64

    @Field(key: "storage_limit")
    public var storageLimit: Int64

    @Timestamp(key: "created_at", on: .create)
    public var createdAt: Date?

    @Timestamp(key: "updated_at", on: .update)
    public var updatedAt: Date?

    // Relations
    @Children(for: \.$workspace)
    public var members: [WorkspaceMember]

    @Children(for: \.$workspace)
    public var invites: [WorkspaceInvite]

    public init() {}

    public init(
        id: UUID? = nil,
        name: String,
        slug: String,
        ownerId: String,
        storageUsed: Int64 = 0,
        storageLimit: Int64 = 5_368_709_120
    ) {
        self.id = id
        self.name = name
        self.slug = slug
        self.ownerId = ownerId
        self.storageUsed = storageUsed
        self.storageLimit = storageLimit
    }
}
