import Fluent
import Foundation

/// A message in an assistant conversation.
public final class AssistantMessage: Model, @unchecked Sendable {
    public static let schema = "assistant_messages"

    @ID(key: .id)
    public var id: UUID?

    @Field(key: "conversation_id")
    public var conversationId: UUID

    /// Role: user, assistant, system, tool
    @Field(key: "role")
    public var role: String

    @Field(key: "content")
    public var content: String

    /// JSON-encoded tool calls (for assistant messages that invoke tools)
    @OptionalField(key: "tool_calls")
    public var toolCalls: String?

    /// JSON-encoded tool results (for tool messages)
    @OptionalField(key: "tool_results")
    public var toolResults: String?

    /// Which model generated this message
    @OptionalField(key: "model")
    public var model: String?

    @Timestamp(key: "created_at", on: .create)
    public var createdAt: Date?

    public init() {}

    public init(
        id: UUID? = nil,
        conversationId: UUID,
        role: String,
        content: String,
        toolCalls: String? = nil,
        toolResults: String? = nil,
        model: String? = nil
    ) {
        self.id = id
        self.conversationId = conversationId
        self.role = role
        self.content = content
        self.toolCalls = toolCalls
        self.toolResults = toolResults
        self.model = model
    }
}
