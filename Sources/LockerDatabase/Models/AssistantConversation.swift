import Fluent
import Foundation

/// A workspace-scoped AI assistant conversation.
public final class AssistantConversation: Model, @unchecked Sendable {
    public static let schema = "assistant_conversations"

    @ID(key: .id)
    public var id: UUID?

    @Field(key: "workspace_id")
    public var workspaceId: UUID

    @Field(key: "user_id")
    public var userId: String

    @Field(key: "title")
    public var title: String

    @Timestamp(key: "created_at", on: .create)
    public var createdAt: Date?

    @Timestamp(key: "updated_at", on: .update)
    public var updatedAt: Date?

    public init() {}

    public init(
        id: UUID? = nil,
        workspaceId: UUID,
        userId: String,
        title: String = "New Chat"
    ) {
        self.id = id
        self.workspaceId = workspaceId
        self.userId = userId
        self.title = title
    }
}
