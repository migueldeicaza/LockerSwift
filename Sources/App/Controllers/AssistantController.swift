import Vapor
import Fluent
import LockerDatabase
import LockerCore
import LockerAI

struct AssistantController: RouteCollection {
    func boot(routes: RoutesBuilder) throws {
        let workspace = routes.grouped(":slug").grouped(WorkspaceMiddleware())

        workspace.get("chat", use: chatPage)
        workspace.post("chat", "new", use: createConversation)
        workspace.get("chat", ":convId", use: conversationPage)
        workspace.post("chat", ":convId", "send", use: sendMessage)
        workspace.post("chat", ":convId", "title", use: updateTitle)
        workspace.post("chat", ":convId", "delete", use: deleteConversation)
    }

    // MARK: - View Models

    struct ChatContext: Encodable {
        let title: String
        let user: AuthenticatedUser
        let workspace: WorkspaceController.WorkspaceItem
        let conversations: [ConversationEntry]
        let activeConversation: ConversationDetail?
        let availableModels: [String]
        let defaultModel: String
    }

    struct ConversationEntry: Encodable {
        let id: String
        let title: String
        let createdAt: String
    }

    struct ConversationDetail: Encodable {
        let id: String
        let title: String
        let messages: [MessageEntry]
    }

    struct MessageEntry: Encodable {
        let id: String
        let role: String
        let content: String
        let model: String?
        let createdAt: String
    }

    // MARK: - Chat Page

    @Sendable
    func chatPage(req: Request) async throws -> View {
        let ctx = try req.workspaceContext
        let user = try req.authenticatedUser

        let conversations = try await AssistantConversation.query(on: req.db)
            .filter(\.$workspaceId == ctx.workspace.id!)
            .filter(\.$userId == user.id)
            .sort(\.$updatedAt, .descending)
            .all()

        let gateway = LLMGateway.fromEnvironment()

        let wsItem = WorkspaceController.WorkspaceItem(
            id: ctx.workspace.id!.uuidString, name: ctx.workspace.name,
            slug: ctx.workspace.slug, role: ctx.membership.role,
            storageUsed: ctx.workspace.storageUsed, storageLimit: ctx.workspace.storageLimit
        )

        return try await req.view.render("pages/chat", ChatContext(
            title: "Chat - \(ctx.workspace.name)",
            user: user,
            workspace: wsItem,
            conversations: conversations.map { c in
                ConversationEntry(
                    id: c.id!.uuidString,
                    title: c.title,
                    createdAt: c.createdAt?.formatted(.iso8601) ?? ""
                )
            },
            activeConversation: nil,
            availableModels: gateway.availableModels,
            defaultModel: gateway.defaultModel ?? "claude-sonnet-4-20250514"
        ))
    }

    // MARK: - Conversation Page

    @Sendable
    func conversationPage(req: Request) async throws -> View {
        let ctx = try req.workspaceContext
        let user = try req.authenticatedUser
        guard let convId = req.parameters.get("convId", as: UUID.self) else {
            throw Abort(.badRequest)
        }

        let conversations = try await AssistantConversation.query(on: req.db)
            .filter(\.$workspaceId == ctx.workspace.id!)
            .filter(\.$userId == user.id)
            .sort(\.$updatedAt, .descending)
            .all()

        guard let conversation = conversations.first(where: { $0.id == convId }) else {
            throw Abort(.notFound)
        }

        let messages = try await AssistantMessage.query(on: req.db)
            .filter(\.$conversationId == convId)
            .sort(\.$createdAt)
            .all()

        let gateway = LLMGateway.fromEnvironment()

        let wsItem = WorkspaceController.WorkspaceItem(
            id: ctx.workspace.id!.uuidString, name: ctx.workspace.name,
            slug: ctx.workspace.slug, role: ctx.membership.role,
            storageUsed: ctx.workspace.storageUsed, storageLimit: ctx.workspace.storageLimit
        )

        return try await req.view.render("pages/chat", ChatContext(
            title: "Chat - \(conversation.title)",
            user: user,
            workspace: wsItem,
            conversations: conversations.map { c in
                ConversationEntry(
                    id: c.id!.uuidString,
                    title: c.title,
                    createdAt: c.createdAt?.formatted(.iso8601) ?? ""
                )
            },
            activeConversation: ConversationDetail(
                id: convId.uuidString,
                title: conversation.title,
                messages: messages.map { m in
                    MessageEntry(
                        id: m.id!.uuidString,
                        role: m.role,
                        content: m.content,
                        model: m.model,
                        createdAt: m.createdAt?.formatted(.iso8601) ?? ""
                    )
                }
            ),
            availableModels: gateway.availableModels,
            defaultModel: gateway.defaultModel ?? "claude-sonnet-4-20250514"
        ))
    }

    // MARK: - Create Conversation

    @Sendable
    func createConversation(req: Request) async throws -> Response {
        let ctx = try req.workspaceContext
        let user = try req.authenticatedUser

        let conv = AssistantConversation(
            workspaceId: ctx.workspace.id!,
            userId: user.id,
            title: "New Chat"
        )
        try await conv.save(on: req.db)

        return req.redirect(to: "/\(ctx.workspace.slug)/chat/\(conv.id!)")
    }

    // MARK: - Send Message (SSE Streaming)

    struct SendMessageRequest: Content {
        let message: String
        let model: String?
    }

    @Sendable
    func sendMessage(req: Request) async throws -> Response {
        let ctx = try req.workspaceContext
        let user = try req.authenticatedUser
        guard let convId = req.parameters.get("convId", as: UUID.self) else {
            throw Abort(.badRequest)
        }

        let input = try req.content.decode(SendMessageRequest.self)

        // Verify conversation belongs to this user/workspace
        guard let conversation = try await AssistantConversation.query(on: req.db)
            .filter(\.$id == convId)
            .filter(\.$workspaceId == ctx.workspace.id!)
            .filter(\.$userId == user.id)
            .first()
        else { throw Abort(.notFound) }

        // Save user message
        let userMsg = AssistantMessage(
            conversationId: convId,
            role: "user",
            content: input.message
        )
        try await userMsg.save(on: req.db)

        // Load conversation history
        let history = try await AssistantMessage.query(on: req.db)
            .filter(\.$conversationId == convId)
            .sort(\.$createdAt)
            .all()

        // Build LLM messages
        let fileCount = try await FileModel.query(on: req.db)
            .filter(\.$workspaceId == ctx.workspace.id!)
            .filter(\.$status == "ready")
            .count()
        let folderCount = try await Folder.query(on: req.db)
            .filter(\.$workspaceId == ctx.workspace.id!)
            .count()

        let systemPrompt = SystemPrompt.forWorkspace(
            name: ctx.workspace.name,
            slug: ctx.workspace.slug,
            fileCount: fileCount,
            folderCount: folderCount
        )

        var llmMessages: [ChatMessage] = [.system(systemPrompt)]
        for msg in history {
            llmMessages.append(ChatMessage(role: msg.role, content: msg.content))
        }

        let modelId = input.model ?? "claude-sonnet-4-20250514"
        let gateway = LLMGateway.fromEnvironment()
        let toolRegistry = createWorkspaceTools(db: req.db)
        let toolContext = ToolContext(
            workspaceId: ctx.workspace.id!,
            workspaceSlug: ctx.workspace.slug,
            userId: user.id
        )

        // Wrap mutable state for the closure
        final class StreamState: @unchecked Sendable {
            var messages: [ChatMessage]
            var fullResponse = ""
            init(messages: [ChatMessage]) { self.messages = messages }
        }
        let state = StreamState(messages: llmMessages)

        // Stream the response as SSE
        let headers = HTTPHeaders([
            ("Content-Type", "text/event-stream"),
            ("Cache-Control", "no-cache"),
            ("Connection", "keep-alive"),
        ])

        let response = Response(status: .ok, headers: headers)
        response.body = .init(asyncStream: { writer in
            do {
                let stream = try await gateway.chat(
                    messages: state.messages,
                    model: modelId,
                    tools: toolRegistry.definitions,
                    stream: true
                )

                for await chunk in stream {
                    switch chunk {
                    case .text(let text):
                        state.fullResponse += text
                        let escaped = text
                            .replacingOccurrences(of: "\\", with: "\\\\")
                            .replacingOccurrences(of: "\n", with: "\\n")
                            .replacingOccurrences(of: "\"", with: "\\\"")
                        let data = "data: {\"type\":\"text\",\"content\":\"\(escaped)\"}\n\n"
                        try await writer.write(.buffer(.init(string: data)))

                    case .toolCall(let tc):
                        let args = (try? JSONSerialization.jsonObject(
                            with: Data(tc.arguments.utf8))) as? [String: Any] ?? [:]
                        let result = try await toolRegistry.execute(
                            name: tc.name, arguments: args, context: toolContext
                        )
                        let toolData = "data: {\"type\":\"tool\",\"name\":\"\(tc.name)\",\"result\":\"...\"}\n\n"
                        try await writer.write(.buffer(.init(string: toolData)))

                        state.messages.append(.assistant(state.fullResponse))
                        state.messages.append(.tool(result, toolCallId: tc.id))
                        state.fullResponse = ""

                        let followUp = try await gateway.chat(
                            messages: state.messages, model: modelId, tools: [], stream: true
                        )
                        for await followChunk in followUp {
                            if case .text(let text) = followChunk {
                                state.fullResponse += text
                                let escaped = text
                                    .replacingOccurrences(of: "\\", with: "\\\\")
                                    .replacingOccurrences(of: "\n", with: "\\n")
                                    .replacingOccurrences(of: "\"", with: "\\\"")
                                let data = "data: {\"type\":\"text\",\"content\":\"\(escaped)\"}\n\n"
                                try await writer.write(.buffer(.init(string: data)))
                            }
                        }

                    case .done:
                        let data = "data: {\"type\":\"done\"}\n\n"
                        try await writer.write(.buffer(.init(string: data)))

                    case .error(let msg):
                        let data = "data: {\"type\":\"error\",\"message\":\"\(msg)\"}\n\n"
                        try await writer.write(.buffer(.init(string: data)))
                    }
                }

                // Save assistant response
                if !state.fullResponse.isEmpty {
                    let assistantMsg = AssistantMessage(
                        conversationId: convId,
                        role: "assistant",
                        content: state.fullResponse,
                        model: modelId
                    )
                    try? await assistantMsg.save(on: req.db)

                    // Auto-title on first message
                    if conversation.title == "New Chat" {
                        let preview = String(state.fullResponse.prefix(50))
                        conversation.title = preview.count < state.fullResponse.count ? "\(preview)..." : preview
                        try? await conversation.save(on: req.db)
                    }
                }
            } catch {
                let data = "data: {\"type\":\"error\",\"message\":\"Error: \(error.localizedDescription)\"}\n\n"
                try? await writer.write(.buffer(.init(string: data)))
            }

            try await writer.write(.end)
        })

        return response
    }

    // MARK: - Update Title

    struct UpdateTitleRequest: Content {
        let title: String
    }

    @Sendable
    func updateTitle(req: Request) async throws -> Response {
        let ctx = try req.workspaceContext
        let user = try req.authenticatedUser
        guard let convId = req.parameters.get("convId", as: UUID.self) else {
            throw Abort(.badRequest)
        }

        let input = try req.content.decode(UpdateTitleRequest.self)

        guard let conv = try await AssistantConversation.query(on: req.db)
            .filter(\.$id == convId)
            .filter(\.$workspaceId == ctx.workspace.id!)
            .filter(\.$userId == user.id)
            .first()
        else { throw Abort(.notFound) }

        conv.title = input.title
        try await conv.save(on: req.db)

        return req.redirect(to: "/\(ctx.workspace.slug)/chat/\(convId)")
    }

    // MARK: - Delete Conversation

    @Sendable
    func deleteConversation(req: Request) async throws -> Response {
        let ctx = try req.workspaceContext
        let user = try req.authenticatedUser
        guard let convId = req.parameters.get("convId", as: UUID.self) else {
            throw Abort(.badRequest)
        }

        guard let conv = try await AssistantConversation.query(on: req.db)
            .filter(\.$id == convId)
            .filter(\.$workspaceId == ctx.workspace.id!)
            .filter(\.$userId == user.id)
            .first()
        else { throw Abort(.notFound) }

        try await conv.delete(on: req.db)
        return req.redirect(to: "/\(ctx.workspace.slug)/chat")
    }
}
