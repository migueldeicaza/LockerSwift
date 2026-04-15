import Foundation

/// Unified gateway for multiple LLM providers.
/// Routes requests to the appropriate provider based on model name.
public final class LLMGateway: Sendable {
    private let providers: [String: any LLMProvider]
    private let modelToProvider: [String: String]

    public init(providers: [any LLMProvider]) {
        var providerMap: [String: any LLMProvider] = [:]
        var modelMap: [String: String] = [:]
        for provider in providers {
            providerMap[provider.name] = provider
            for model in provider.supportedModels {
                modelMap[model] = provider.name
            }
        }
        self.providers = providerMap
        self.modelToProvider = modelMap
    }

    /// Create a gateway from environment variables (only registers providers with configured API keys).
    public static func fromEnvironment() -> LLMGateway {
        var providers: [any LLMProvider] = []

        if let key = env("ANTHROPIC_API_KEY"), !key.isEmpty {
            providers.append(AnthropicProvider(apiKey: key))
        }
        if let key = env("OPENAI_API_KEY"), !key.isEmpty {
            providers.append(OpenAIProvider.create(apiKey: key))
        }
        if let key = env("GOOGLE_AI_KEY"), !key.isEmpty {
            providers.append(GeminiProvider.create(apiKey: key))
        }
        if let key = env("XAI_API_KEY"), !key.isEmpty {
            providers.append(GrokProvider.create(apiKey: key))
        }

        return LLMGateway(providers: providers)
    }

    /// All available model IDs across registered providers.
    public var availableModels: [String] {
        Array(modelToProvider.keys).sorted()
    }

    /// Chat with the appropriate provider for the given model.
    public func chat(
        messages: [ChatMessage],
        model: String,
        tools: [ToolDefinition] = [],
        stream: Bool = true
    ) async throws -> AsyncStream<ChatChunk> {
        guard let providerName = modelToProvider[model],
              let provider = providers[providerName]
        else {
            throw LLMError.unknownModel(model)
        }
        return try await provider.chat(messages: messages, model: model, tools: tools, stream: stream)
    }

    /// Returns the default model (prefers Claude, then GPT, then anything available).
    public var defaultModel: String? {
        let preferred = ["claude-sonnet-4-20250514", "claude-3-5-sonnet-20241022", "gpt-4o", "gpt-4"]
        for model in preferred {
            if modelToProvider[model] != nil { return model }
        }
        return modelToProvider.keys.first
    }
}

public enum LLMError: Error, CustomStringConvertible {
    case unknownModel(String)
    case apiError(Int, String)
    case noProviderConfigured

    public var description: String {
        switch self {
        case .unknownModel(let m): return "Unknown model: \(m)"
        case .apiError(let code, let msg): return "API error \(code): \(msg)"
        case .noProviderConfigured: return "No LLM provider configured"
        }
    }
}

private func env(_ key: String) -> String? {
    ProcessInfo.processInfo.environment[key]
}
