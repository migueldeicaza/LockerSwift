import Foundation

/// A chunk of a streaming LLM response.
public enum ChatChunk: Sendable {
    /// A text token from the assistant's response
    case text(String)
    /// The model wants to call a tool
    case toolCall(ToolCall)
    /// The response is finished
    case done(usage: TokenUsage?)
    /// An error occurred during streaming
    case error(String)
}

/// A tool call request from the LLM.
public struct ToolCall: Sendable {
    public let id: String
    public let name: String
    public let arguments: String

    public init(id: String, name: String, arguments: String) {
        self.id = id
        self.name = name
        self.arguments = arguments
    }
}

/// Token usage statistics.
public struct TokenUsage: Sendable {
    public let inputTokens: Int?
    public let outputTokens: Int?

    public init(inputTokens: Int? = nil, outputTokens: Int? = nil) {
        self.inputTokens = inputTokens
        self.outputTokens = outputTokens
    }
}

/// A chat message for the LLM API.
public struct ChatMessage: Sendable, Codable {
    public let role: String
    public let content: String
    public let toolCallId: String?
    public let toolCalls: [ToolCallRecord]?

    public init(role: String, content: String, toolCallId: String? = nil, toolCalls: [ToolCallRecord]? = nil) {
        self.role = role
        self.content = content
        self.toolCallId = toolCallId
        self.toolCalls = toolCalls
    }

    public static func system(_ content: String) -> ChatMessage {
        ChatMessage(role: "system", content: content)
    }

    public static func user(_ content: String) -> ChatMessage {
        ChatMessage(role: "user", content: content)
    }

    public static func assistant(_ content: String) -> ChatMessage {
        ChatMessage(role: "assistant", content: content)
    }

    public static func tool(_ content: String, toolCallId: String) -> ChatMessage {
        ChatMessage(role: "tool", content: content, toolCallId: toolCallId)
    }
}

/// Serializable tool call for message history.
public struct ToolCallRecord: Sendable, Codable {
    public let id: String
    public let name: String
    public let arguments: String

    public init(id: String, name: String, arguments: String) {
        self.id = id
        self.name = name
        self.arguments = arguments
    }
}

/// A tool definition sent to the LLM.
public struct ToolDefinition: Sendable {
    public let name: String
    public let description: String
    /// JSON Schema for the parameters (serialized as JSON string)
    public let parametersJSON: String

    public init(name: String, description: String, parameters: [String: Any]) {
        self.name = name
        self.description = description
        self.parametersJSON = (try? String(
            data: JSONSerialization.data(withJSONObject: parameters),
            encoding: .utf8
        )) ?? "{}"
    }

    /// Deserialize parameters back to dictionary.
    public var parameters: [String: Any] {
        guard let data = parametersJSON.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else { return [:] }
        return obj
    }
}

/// Protocol for LLM provider implementations.
public protocol LLMProvider: Sendable {
    var name: String { get }
    var supportedModels: [String] { get }
    func chat(
        messages: [ChatMessage],
        model: String,
        tools: [ToolDefinition],
        stream: Bool
    ) async throws -> AsyncStream<ChatChunk>
}
