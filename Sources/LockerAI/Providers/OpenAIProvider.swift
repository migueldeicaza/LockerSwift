import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// OpenAI-compatible provider (works with OpenAI, Grok/xAI, and other compatible APIs).
public struct OpenAICompatibleProvider: LLMProvider {
    public let name: String
    public let supportedModels: [String]

    private let apiKey: String
    private let baseURL: String

    public init(name: String, apiKey: String, baseURL: String, models: [String]) {
        self.name = name
        self.apiKey = apiKey
        self.baseURL = baseURL
        self.supportedModels = models
    }

    public func chat(
        messages: [ChatMessage],
        model: String,
        tools: [ToolDefinition],
        stream: Bool
    ) async throws -> AsyncStream<ChatChunk> {
        var apiMessages: [[String: Any]] = []
        for msg in messages {
            var m: [String: Any] = ["role": msg.role, "content": msg.content]
            if let tcId = msg.toolCallId {
                m["tool_call_id"] = tcId
            }
            if let tcs = msg.toolCalls {
                m["tool_calls"] = tcs.map { tc -> [String: Any] in
                    ["id": tc.id, "type": "function", "function": ["name": tc.name, "arguments": tc.arguments]]
                }
            }
            apiMessages.append(m)
        }

        var body: [String: Any] = [
            "model": model,
            "messages": apiMessages,
            "stream": stream,
        ]

        if !tools.isEmpty {
            body["tools"] = tools.map { tool -> [String: Any] in
                [
                    "type": "function",
                    "function": [
                        "name": tool.name,
                        "description": tool.description,
                        "parameters": tool.parameters,
                    ] as [String: Any],
                ]
            }
        }

        let jsonData = try JSONSerialization.data(withJSONObject: body)
        var request = URLRequest(url: URL(string: "\(baseURL)/chat/completions")!)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        request.httpBody = jsonData

        if stream {
            return streamSSE(request: request, parseAnthropicEvent: false)
        } else {
            return try await nonStreamingRequest(request: request)
        }
    }

    private func nonStreamingRequest(request: URLRequest) async throws -> AsyncStream<ChatChunk> {
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let httpResponse = response as? HTTPURLResponse else {
            throw LLMError.apiError(0, "Invalid response")
        }
        guard httpResponse.statusCode == 200 else {
            let body = String(data: data, encoding: .utf8) ?? "Unknown error"
            throw LLMError.apiError(httpResponse.statusCode, body)
        }

        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let choices = json["choices"] as? [[String: Any]],
              let choice = choices.first,
              let message = choice["message"] as? [String: Any]
        else {
            throw LLMError.apiError(0, "Invalid response format")
        }

        return AsyncStream { continuation in
            if let content = message["content"] as? String {
                continuation.yield(.text(content))
            }
            if let toolCalls = message["tool_calls"] as? [[String: Any]] {
                for tc in toolCalls {
                    if let function = tc["function"] as? [String: Any] {
                        let id = tc["id"] as? String ?? UUID().uuidString
                        let name = function["name"] as? String ?? ""
                        let args = function["arguments"] as? String ?? "{}"
                        continuation.yield(.toolCall(ToolCall(id: id, name: name, arguments: args)))
                    }
                }
            }
            let usage = (json["usage"] as? [String: Any]).map { u in
                TokenUsage(
                    inputTokens: u["prompt_tokens"] as? Int,
                    outputTokens: u["completion_tokens"] as? Int
                )
            }
            continuation.yield(.done(usage: usage))
            continuation.finish()
        }
    }
}

/// Convenience: Standard OpenAI provider
public struct OpenAIProvider {
    public static func create(apiKey: String) -> OpenAICompatibleProvider {
        OpenAICompatibleProvider(
            name: "openai",
            apiKey: apiKey,
            baseURL: "https://api.openai.com/v1",
            models: ["gpt-4o", "gpt-4o-mini", "gpt-4", "gpt-4-turbo"]
        )
    }
}

/// Convenience: Gemini via OpenAI-compatible endpoint
public struct GeminiProvider {
    public static func create(apiKey: String) -> OpenAICompatibleProvider {
        OpenAICompatibleProvider(
            name: "google",
            apiKey: apiKey,
            baseURL: "https://generativelanguage.googleapis.com/v1beta/openai",
            models: ["gemini-2.0-flash", "gemini-1.5-pro"]
        )
    }
}

/// Convenience: Grok via xAI's OpenAI-compatible endpoint
public struct GrokProvider {
    public static func create(apiKey: String) -> OpenAICompatibleProvider {
        OpenAICompatibleProvider(
            name: "xai",
            apiKey: apiKey,
            baseURL: "https://api.x.ai/v1",
            models: ["grok-2", "grok-2-mini"]
        )
    }
}
