import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Anthropic Claude provider (Messages API).
public struct AnthropicProvider: LLMProvider {
    public let name = "anthropic"
    public let supportedModels = [
        "claude-sonnet-4-20250514",
        "claude-3-5-sonnet-20241022",
        "claude-3-haiku-20240307",
    ]

    private let apiKey: String
    private let baseURL: String

    public init(apiKey: String, baseURL: String = "https://api.anthropic.com") {
        self.apiKey = apiKey
        self.baseURL = baseURL
    }

    public func chat(
        messages: [ChatMessage],
        model: String,
        tools: [ToolDefinition],
        stream: Bool
    ) async throws -> AsyncStream<ChatChunk> {
        // Separate system message from conversation
        var systemPrompt: String?
        var conversationMessages: [[String: Any]] = []

        for msg in messages {
            if msg.role == "system" {
                systemPrompt = msg.content
            } else {
                var m: [String: Any] = ["role": msg.role, "content": msg.content]
                if let tcId = msg.toolCallId {
                    m["tool_use_id"] = tcId
                }
                conversationMessages.append(m)
            }
        }

        var body: [String: Any] = [
            "model": model,
            "max_tokens": 4096,
            "messages": conversationMessages,
            "stream": stream,
        ]
        if let sys = systemPrompt {
            body["system"] = sys
        }
        if !tools.isEmpty {
            body["tools"] = tools.map { tool -> [String: Any] in
                [
                    "name": tool.name,
                    "description": tool.description,
                    "input_schema": tool.parameters,
                ]
            }
        }

        let jsonData = try JSONSerialization.data(withJSONObject: body)
        var request = URLRequest(url: URL(string: "\(baseURL)/v1/messages")!)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(apiKey, forHTTPHeaderField: "x-api-key")
        request.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
        request.httpBody = jsonData

        if stream {
            return streamSSE(request: request, parseAnthropicEvent: true)
        } else {
            return try await nonStreamingRequest(request: request, parseAnthropicResponse: true)
        }
    }

    private func nonStreamingRequest(request: URLRequest, parseAnthropicResponse: Bool) async throws -> AsyncStream<ChatChunk> {
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let httpResponse = response as? HTTPURLResponse else {
            throw LLMError.apiError(0, "Invalid response")
        }
        guard httpResponse.statusCode == 200 else {
            let body = String(data: data, encoding: .utf8) ?? "Unknown error"
            throw LLMError.apiError(httpResponse.statusCode, body)
        }

        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let content = json["content"] as? [[String: Any]]
        else {
            throw LLMError.apiError(0, "Invalid response format")
        }

        return AsyncStream { continuation in
            for block in content {
                if let type = block["type"] as? String {
                    if type == "text", let text = block["text"] as? String {
                        continuation.yield(.text(text))
                    } else if type == "tool_use" {
                        let id = block["id"] as? String ?? UUID().uuidString
                        let name = block["name"] as? String ?? ""
                        let input = block["input"] as? [String: Any] ?? [:]
                        let argsData = (try? JSONSerialization.data(withJSONObject: input)) ?? Data()
                        let args = String(data: argsData, encoding: .utf8) ?? "{}"
                        continuation.yield(.toolCall(ToolCall(id: id, name: name, arguments: args)))
                    }
                }
            }
            let usage = (json["usage"] as? [String: Any]).map { u in
                TokenUsage(
                    inputTokens: u["input_tokens"] as? Int,
                    outputTokens: u["output_tokens"] as? Int
                )
            }
            continuation.yield(.done(usage: usage))
            continuation.finish()
        }
    }
}

/// Parse Server-Sent Events from a URLRequest into ChatChunks.
func streamSSE(request: URLRequest, parseAnthropicEvent: Bool) -> AsyncStream<ChatChunk> {
    AsyncStream { continuation in
        let task = Task {
            do {
                let (bytes, response) = try await URLSession.shared.bytes(for: request)
                guard let httpResponse = response as? HTTPURLResponse, httpResponse.statusCode == 200 else {
                    let code = (response as? HTTPURLResponse)?.statusCode ?? 0
                    continuation.yield(.error("HTTP \(code)"))
                    continuation.finish()
                    return
                }

                var buffer = ""
                for try await line in bytes.lines {
                    if line.hasPrefix("data: ") {
                        let data = String(line.dropFirst(6))
                        if data == "[DONE]" {
                            continuation.yield(.done(usage: nil))
                            continuation.finish()
                            return
                        }
                        guard let jsonData = data.data(using: .utf8),
                              let json = try? JSONSerialization.jsonObject(with: jsonData) as? [String: Any]
                        else { continue }

                        if parseAnthropicEvent {
                            parseAnthropicSSEEvent(json, continuation: continuation)
                        } else {
                            parseOpenAISSEEvent(json, continuation: continuation)
                        }
                    }
                }
                continuation.yield(.done(usage: nil))
                continuation.finish()
            } catch {
                continuation.yield(.error(error.localizedDescription))
                continuation.finish()
            }
        }
        continuation.onTermination = { _ in task.cancel() }
    }
}

private func parseAnthropicSSEEvent(_ json: [String: Any], continuation: AsyncStream<ChatChunk>.Continuation) {
    guard let type = json["type"] as? String else { return }
    switch type {
    case "content_block_delta":
        if let delta = json["delta"] as? [String: Any],
           let text = delta["text"] as? String {
            continuation.yield(.text(text))
        }
    case "content_block_start":
        if let block = json["content_block"] as? [String: Any],
           block["type"] as? String == "tool_use" {
            let id = block["id"] as? String ?? UUID().uuidString
            let name = block["name"] as? String ?? ""
            continuation.yield(.toolCall(ToolCall(id: id, name: name, arguments: "")))
        }
    case "message_stop":
        let usage = (json["usage"] as? [String: Any]).map { u in
            TokenUsage(inputTokens: u["input_tokens"] as? Int, outputTokens: u["output_tokens"] as? Int)
        }
        continuation.yield(.done(usage: usage))
    default:
        break
    }
}

private func parseOpenAISSEEvent(_ json: [String: Any], continuation: AsyncStream<ChatChunk>.Continuation) {
    guard let choices = json["choices"] as? [[String: Any]],
          let choice = choices.first,
          let delta = choice["delta"] as? [String: Any]
    else { return }

    if let content = delta["content"] as? String {
        continuation.yield(.text(content))
    }
    if let toolCalls = delta["tool_calls"] as? [[String: Any]] {
        for tc in toolCalls {
            if let function = tc["function"] as? [String: Any] {
                let id = tc["id"] as? String ?? UUID().uuidString
                let name = function["name"] as? String ?? ""
                let args = function["arguments"] as? String ?? ""
                continuation.yield(.toolCall(ToolCall(id: id, name: name, arguments: args)))
            }
        }
    }
}
