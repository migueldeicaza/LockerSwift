import Foundation

/// Protocol for workspace-scoped AI tools the assistant can invoke.
public protocol AssistantTool: Sendable {
    var name: String { get }
    var description: String { get }
    /// JSON Schema for the parameters object
    var parameters: [String: Any] { get }
    /// Execute the tool and return a string result.
    func execute(arguments: [String: Any], context: ToolContext) async throws -> String
}

/// Context passed to tools during execution.
public struct ToolContext: @unchecked Sendable {
    public let workspaceId: UUID
    public let workspaceSlug: String
    public let userId: String

    public init(workspaceId: UUID, workspaceSlug: String, userId: String) {
        self.workspaceId = workspaceId
        self.workspaceSlug = workspaceSlug
        self.userId = userId
    }
}

/// Registry of available tools; dispatches tool calls.
public final class ToolRegistry: Sendable {
    private let tools: [String: any AssistantTool]

    public init(tools: [any AssistantTool]) {
        var map: [String: any AssistantTool] = [:]
        for tool in tools {
            map[tool.name] = tool
        }
        self.tools = map
    }

    /// Get ToolDefinitions for the LLM API.
    public var definitions: [ToolDefinition] {
        tools.values.map { tool in
            ToolDefinition(name: tool.name, description: tool.description, parameters: tool.parameters)
        }
    }

    /// Execute a tool call and return the result string.
    public func execute(name: String, arguments: [String: Any], context: ToolContext) async throws -> String {
        guard let tool = tools[name] else {
            return "Error: Unknown tool '\(name)'"
        }
        return try await tool.execute(arguments: arguments, context: context)
    }
}
