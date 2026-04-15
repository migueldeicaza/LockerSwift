import Fluent
import Foundation

public final class WorkspaceMember: Model, @unchecked Sendable {
    public static let schema = "workspace_members"

    @ID(key: .id)
    public var id: UUID?

    @Parent(key: "workspace_id")
    public var workspace: Workspace

    @Field(key: "user_id")
    public var userId: String

    @Field(key: "role")
    public var role: String

    @Timestamp(key: "created_at", on: .create)
    public var createdAt: Date?

    public init() {}

    public init(
        id: UUID? = nil,
        workspaceID: UUID,
        userId: String,
        role: String = "member"
    ) {
        self.id = id
        self.$workspace.id = workspaceID
        self.userId = userId
        self.role = role
    }
}
