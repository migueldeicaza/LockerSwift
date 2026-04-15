import Fluent
import Foundation

public final class WorkspaceInvite: Model, @unchecked Sendable {
    public static let schema = "workspace_invites"

    @ID(key: .id)
    public var id: UUID?

    @Parent(key: "workspace_id")
    public var workspace: Workspace

    @Field(key: "email")
    public var email: String

    @Field(key: "role")
    public var role: String

    @Field(key: "token")
    public var token: String

    @Field(key: "invited_by_id")
    public var invitedById: String

    @Field(key: "status")
    public var status: String

    @Field(key: "expires_at")
    public var expiresAt: Date

    @Timestamp(key: "created_at", on: .create)
    public var createdAt: Date?

    public init() {}

    public init(
        id: UUID? = nil,
        workspaceID: UUID,
        email: String,
        role: String = "member",
        token: String,
        invitedById: String,
        status: String = "pending",
        expiresAt: Date
    ) {
        self.id = id
        self.$workspace.id = workspaceID
        self.email = email
        self.role = role
        self.token = token
        self.invitedById = invitedById
        self.status = status
        self.expiresAt = expiresAt
    }
}
