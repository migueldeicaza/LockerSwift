import Vapor
import Fluent
import LockerDatabase
import LockerCore
import LockerStorage

struct KnowledgeBaseController: RouteCollection {
    func boot(routes: RoutesBuilder) throws {
        let workspace = routes.grouped(":slug").grouped(WorkspaceMiddleware())
        workspace.get("knowledge-bases", use: listKBs)
        workspace.post("knowledge-bases", use: createKB)
        workspace.get("knowledge-bases", ":kbId", use: kbDetail)
        workspace.post("knowledge-bases", ":kbId", "update", use: updateKB)
        workspace.post("knowledge-bases", ":kbId", "delete", use: deleteKB)
        workspace.post("knowledge-bases", ":kbId", "ingest-all", use: ingestAll)

        // Wiki pages
        workspace.get("knowledge-bases", ":kbId", "wiki", "**", use: viewWikiPage)
        workspace.post("knowledge-bases", ":kbId", "wiki", "**", use: saveWikiPage)

        // Chat
        workspace.get("knowledge-bases", ":kbId", "chat", use: chatPage)
        workspace.post("knowledge-bases", ":kbId", "chat", "new", use: createConversation)
        workspace.get("knowledge-bases", ":kbId", "chat", ":convId", use: conversationPage)
        workspace.post("knowledge-bases", ":kbId", "chat", ":convId", "send", use: sendMessage)
    }

    // MARK: - List

    struct KBListContext: Encodable {
        let title: String
        let user: AuthenticatedUser
        let workspace: WorkspaceController.WorkspaceItem
        let knowledgeBases: [KBEntry]
        let allTags: [TagItem]
    }

    struct KBEntry: Encodable {
        let id: String
        let name: String
        let description: String?
        let status: String
        let tagNames: String
        let createdAt: String
    }

    struct TagItem: Encodable {
        let id: String
        let name: String
    }

    @Sendable
    func listKBs(req: Request) async throws -> View {
        let ctx = try req.workspaceContext
        let user = try req.authenticatedUser

        let kbs = try await KnowledgeBase.query(on: req.db)
            .filter(\.$workspaceId == ctx.workspace.id!)
            .sort(\.$createdAt, .descending)
            .all()

        var entries: [KBEntry] = []
        for kb in kbs {
            let kbTags = try await KBTag.query(on: req.db)
                .filter(\.$knowledgeBaseId == kb.id!)
                .all()
            let tagIds = kbTags.map(\.tagId)
            var tagNames = ""
            if !tagIds.isEmpty {
                let tags = try await Tag.query(on: req.db).filter(\.$id ~~ tagIds).all()
                tagNames = tags.map(\.name).joined(separator: ", ")
            }
            entries.append(KBEntry(
                id: kb.id!.uuidString, name: kb.name, description: kb.description,
                status: kb.status, tagNames: tagNames,
                createdAt: kb.createdAt?.formatted(.iso8601) ?? ""
            ))
        }

        let allTags = try await Tag.query(on: req.db)
            .filter(\.$workspaceId == ctx.workspace.id!)
            .sort(\.$name).all()
            .map { TagItem(id: $0.id!.uuidString, name: $0.name) }

        let wsItem = WorkspaceController.WorkspaceItem(
            id: ctx.workspace.id!.uuidString, name: ctx.workspace.name,
            slug: ctx.workspace.slug, role: ctx.membership.role,
            storageUsed: ctx.workspace.storageUsed, storageLimit: ctx.workspace.storageLimit
        )

        return try await req.view.render("pages/knowledge-bases", KBListContext(
            title: "Knowledge Bases", user: user, workspace: wsItem,
            knowledgeBases: entries, allTags: allTags
        ))
    }

    // MARK: - Create

    struct CreateKBRequest: Content {
        let name: String
        let description: String?
        let tagIds: [UUID]?
    }

    @Sendable
    func createKB(req: Request) async throws -> Response {
        let ctx = try req.workspaceContext
        let user = try req.authenticatedUser
        let input = try req.content.decode(CreateKBRequest.self)

        let kbId = UUID()
        let wikiPath = "\(ctx.workspace.id!)/.kb/\(kbId)/wiki/"

        let kb = KnowledgeBase(
            id: kbId,
            workspaceId: ctx.workspace.id!,
            createdById: user.id,
            name: input.name,
            description: input.description,
            wikiStoragePath: wikiPath
        )
        try await kb.save(on: req.db)

        // Link tags
        if let tagIds = input.tagIds {
            for tagId in tagIds {
                let kbTag = KBTag(knowledgeBaseId: kbId, tagId: tagId)
                try await kbTag.save(on: req.db)
            }
        }

        return req.redirect(to: "/\(ctx.workspace.slug)/knowledge-bases")
    }

    // MARK: - Detail

    struct KBDetailContext: Encodable {
        let title: String
        let user: AuthenticatedUser
        let workspace: WorkspaceController.WorkspaceItem
        let kb: KBEntry
        let kbId: String
        let wikiPages: [String]
        let wikiGraph: String?
        let conversations: [ConversationEntry]
    }

    struct ConversationEntry: Encodable {
        let id: String
        let title: String?
        let createdAt: String
    }

    @Sendable
    func kbDetail(req: Request) async throws -> View {
        let ctx = try req.workspaceContext
        let user = try req.authenticatedUser
        guard let kbId = req.parameters.get("kbId", as: UUID.self) else { throw Abort(.badRequest) }

        guard let kb = try await KnowledgeBase.query(on: req.db)
            .filter(\.$id == kbId).filter(\.$workspaceId == ctx.workspace.id!).first()
        else { throw Abort(.notFound) }

        // Get linked tag names
        let kbTags = try await KBTag.query(on: req.db).filter(\.$knowledgeBaseId == kbId).all()
        let tagIds = kbTags.map(\.tagId)
        var tagNames = ""
        if !tagIds.isEmpty {
            let tags = try await Tag.query(on: req.db).filter(\.$id ~~ tagIds).all()
            tagNames = tags.map(\.name).joined(separator: ", ")
        }

        // List wiki pages from storage (try to read index.md)
        var wikiPages: [String] = []
        let storage = StorageService.createDefault()
        if let indexData = try? await storage.download(path: "\(kb.wikiStoragePath)index.md") {
            let indexContent = String(data: indexData.data, encoding: .utf8) ?? ""
            // Extract [[links]] from index
            let linkPattern = /\[\[([^\]]+)\]\]/
            for match in indexContent.matches(of: linkPattern) {
                wikiPages.append(String(match.1))
            }
        }

        // Build wiki graph data — nodes are pages, edges are [[links]] between them
        var wikiGraphJSON: String? = nil
        if !wikiPages.isEmpty {
            struct GraphNode: Encodable { let id: String; let label: String }
            struct GraphLink: Encodable { let source: String; let target: String }
            struct GraphData: Encodable { let nodes: [GraphNode]; let links: [GraphLink] }

            let pageSet = Set(wikiPages)
            var nodes = wikiPages.map { GraphNode(id: $0, label: $0.replacingOccurrences(of: ".md", with: "")) }
            var links: [GraphLink] = []

            // Scan each page for [[links]] to other pages
            for page in wikiPages {
                if let pageData = try? await storage.download(path: "\(kb.wikiStoragePath)\(page)") {
                    let pageContent = String(data: pageData.data, encoding: .utf8) ?? ""
                    let linkPattern = /\[\[([^\]]+)\]\]/
                    for match in pageContent.matches(of: linkPattern) {
                        let target = String(match.1)
                        if pageSet.contains(target) && target != page {
                            links.append(GraphLink(source: page, target: target))
                        }
                    }
                }
            }

            if !links.isEmpty {
                let graphData = GraphData(nodes: nodes, links: links)
                if let jsonData = try? JSONEncoder().encode(graphData) {
                    wikiGraphJSON = String(data: jsonData, encoding: .utf8)
                }
            }
        }

        // Get conversations
        let conversations = try await KBConversation.query(on: req.db)
            .filter(\.$knowledgeBaseId == kbId)
            .filter(\.$userId == user.id)
            .sort(\.$createdAt, .descending)
            .range(..<20)
            .all()
            .map { ConversationEntry(id: $0.id!.uuidString, title: $0.title, createdAt: $0.createdAt?.formatted(.iso8601) ?? "") }

        let entry = KBEntry(id: kbId.uuidString, name: kb.name, description: kb.description,
                           status: kb.status, tagNames: tagNames, createdAt: kb.createdAt?.formatted(.iso8601) ?? "")

        let wsItem = WorkspaceController.WorkspaceItem(
            id: ctx.workspace.id!.uuidString, name: ctx.workspace.name,
            slug: ctx.workspace.slug, role: ctx.membership.role,
            storageUsed: ctx.workspace.storageUsed, storageLimit: ctx.workspace.storageLimit
        )

        return try await req.view.render("pages/knowledge-base-detail", KBDetailContext(
            title: kb.name, user: user, workspace: wsItem,
            kb: entry, kbId: kbId.uuidString, wikiPages: wikiPages,
            wikiGraph: wikiGraphJSON,
            conversations: conversations
        ))
    }

    // MARK: - Update / Delete

    struct UpdateKBRequest: Content {
        let name: String?
        let description: String?
        let schemaPrompt: String?
    }

    @Sendable
    func updateKB(req: Request) async throws -> Response {
        let ctx = try req.workspaceContext
        guard let kbId = req.parameters.get("kbId", as: UUID.self) else { throw Abort(.badRequest) }
        let input = try req.content.decode(UpdateKBRequest.self)

        guard let kb = try await KnowledgeBase.query(on: req.db)
            .filter(\.$id == kbId).filter(\.$workspaceId == ctx.workspace.id!).first()
        else { throw Abort(.notFound) }

        if let name = input.name { kb.name = name }
        if let desc = input.description { kb.description = desc }
        if let prompt = input.schemaPrompt { kb.schemaPrompt = prompt }
        try await kb.save(on: req.db)

        return req.redirect(to: "/\(ctx.workspace.slug)/knowledge-bases/\(kbId)")
    }

    @Sendable
    func deleteKB(req: Request) async throws -> Response {
        let ctx = try req.workspaceContext
        guard let kbId = req.parameters.get("kbId", as: UUID.self) else { throw Abort(.badRequest) }

        try await KnowledgeBase.query(on: req.db)
            .filter(\.$id == kbId).filter(\.$workspaceId == ctx.workspace.id!).delete()

        return req.redirect(to: "/\(ctx.workspace.slug)/knowledge-bases")
    }

    // MARK: - Ingest All

    @Sendable
    func ingestAll(req: Request) async throws -> Response {
        let ctx = try req.workspaceContext
        guard let kbId = req.parameters.get("kbId", as: UUID.self) else { throw Abort(.badRequest) }

        guard let kb = try await KnowledgeBase.query(on: req.db)
            .filter(\.$id == kbId).filter(\.$workspaceId == ctx.workspace.id!).first()
        else { throw Abort(.notFound) }

        // Get files matching KB's tags
        let kbTags = try await KBTag.query(on: req.db).filter(\.$knowledgeBaseId == kbId).all()
        let tagIds = kbTags.map(\.tagId)

        if !tagIds.isEmpty {
            let fileTags = try await FileTag.query(on: req.db).filter(\.$tagId ~~ tagIds).all()
            let fileIds = Array(Set(fileTags.map(\.fileId)))

            for fileId in fileIds {
                // Create or update ingestion record
                let existing = try await KBFileIngestion.query(on: req.db)
                    .filter(\.$knowledgeBaseId == kbId)
                    .filter(\.$fileId == fileId)
                    .first()

                if existing == nil {
                    let ingestion = KBFileIngestion()
                    ingestion.id = UUID()
                    ingestion.knowledgeBaseId = kbId
                    ingestion.fileId = fileId
                    ingestion.status = "pending"
                    try await ingestion.save(on: req.db)
                }
            }

            kb.status = "building"
            kb.lastIngestedAt = Date()
            try await kb.save(on: req.db)
        }

        return req.redirect(to: "/\(ctx.workspace.slug)/knowledge-bases/\(kbId)")
    }

    // MARK: - Wiki Pages

    @Sendable
    func viewWikiPage(req: Request) async throws -> View {
        let ctx = try req.workspaceContext
        let user = try req.authenticatedUser
        guard let kbId = req.parameters.get("kbId", as: UUID.self) else { throw Abort(.badRequest) }

        guard let kb = try await KnowledgeBase.query(on: req.db)
            .filter(\.$id == kbId).filter(\.$workspaceId == ctx.workspace.id!).first()
        else { throw Abort(.notFound) }

        let pagePath = req.parameters.getCatchall().joined(separator: "/")
        let fullPath = "\(kb.wikiStoragePath)\(pagePath)"

        var content = ""
        let storage = StorageService.createDefault()
        if let data = try? await storage.download(path: fullPath) {
            content = String(data: data.data, encoding: .utf8) ?? ""
        }

        struct WikiPageContext: Encodable {
            let title: String
            let user: AuthenticatedUser
            let workspace: WorkspaceController.WorkspaceItem
            let kbId: String
            let kbName: String
            let pagePath: String
            let content: String
        }

        let wsItem = WorkspaceController.WorkspaceItem(
            id: ctx.workspace.id!.uuidString, name: ctx.workspace.name,
            slug: ctx.workspace.slug, role: ctx.membership.role,
            storageUsed: ctx.workspace.storageUsed, storageLimit: ctx.workspace.storageLimit
        )

        return try await req.view.render("pages/wiki-page", WikiPageContext(
            title: pagePath.isEmpty ? "Wiki" : pagePath, user: user, workspace: wsItem,
            kbId: kbId.uuidString, kbName: kb.name, pagePath: pagePath, content: content
        ))
    }

    struct SaveWikiRequest: Content {
        let content: String
    }

    @Sendable
    func saveWikiPage(req: Request) async throws -> Response {
        let ctx = try req.workspaceContext
        guard let kbId = req.parameters.get("kbId", as: UUID.self) else { throw Abort(.badRequest) }

        guard let kb = try await KnowledgeBase.query(on: req.db)
            .filter(\.$id == kbId).filter(\.$workspaceId == ctx.workspace.id!).first()
        else { throw Abort(.notFound) }

        let input = try req.content.decode(SaveWikiRequest.self)
        let pagePath = req.parameters.getCatchall().joined(separator: "/")
        let fullPath = "\(kb.wikiStoragePath)\(pagePath)"

        let storage = StorageService.createDefault()
        _ = try await storage.upload(
            path: fullPath,
            data: Data(input.content.utf8),
            contentType: "text/markdown",
            metadata: nil
        )

        return req.redirect(to: "/\(ctx.workspace.slug)/knowledge-bases/\(kbId)/wiki/\(pagePath)")
    }

    // MARK: - Chat

    struct ChatContext: Encodable {
        let title: String
        let user: AuthenticatedUser
        let workspace: WorkspaceController.WorkspaceItem
        let kbId: String
        let kbName: String
        let conversations: [ConversationEntry]
    }

    @Sendable
    func chatPage(req: Request) async throws -> View {
        let ctx = try req.workspaceContext
        let user = try req.authenticatedUser
        guard let kbId = req.parameters.get("kbId", as: UUID.self) else { throw Abort(.badRequest) }

        guard let kb = try await KnowledgeBase.query(on: req.db)
            .filter(\.$id == kbId).filter(\.$workspaceId == ctx.workspace.id!).first()
        else { throw Abort(.notFound) }

        let conversations = try await KBConversation.query(on: req.db)
            .filter(\.$knowledgeBaseId == kbId).filter(\.$userId == user.id)
            .sort(\.$createdAt, .descending).range(..<20).all()
            .map { ConversationEntry(id: $0.id!.uuidString, title: $0.title, createdAt: $0.createdAt?.formatted(.iso8601) ?? "") }

        let wsItem = WorkspaceController.WorkspaceItem(
            id: ctx.workspace.id!.uuidString, name: ctx.workspace.name,
            slug: ctx.workspace.slug, role: ctx.membership.role,
            storageUsed: ctx.workspace.storageUsed, storageLimit: ctx.workspace.storageLimit
        )

        return try await req.view.render("pages/kb-chat", ChatContext(
            title: "Chat - \(kb.name)", user: user, workspace: wsItem,
            kbId: kbId.uuidString, kbName: kb.name, conversations: conversations
        ))
    }

    @Sendable
    func createConversation(req: Request) async throws -> Response {
        let ctx = try req.workspaceContext
        let user = try req.authenticatedUser
        guard let kbId = req.parameters.get("kbId", as: UUID.self) else { throw Abort(.badRequest) }

        let conv = KBConversation()
        conv.id = UUID()
        conv.knowledgeBaseId = kbId
        conv.userId = user.id
        conv.title = "New conversation"
        try await conv.save(on: req.db)

        return req.redirect(to: "/\(ctx.workspace.slug)/knowledge-bases/\(kbId)/chat/\(conv.id!)")
    }

    struct ConvPageContext: Encodable {
        let title: String
        let user: AuthenticatedUser
        let workspace: WorkspaceController.WorkspaceItem
        let kbId: String
        let kbName: String
        let convId: String
        let messages: [MessageEntry]
    }

    struct MessageEntry: Encodable {
        let role: String
        let content: String
        let createdAt: String
    }

    @Sendable
    func conversationPage(req: Request) async throws -> View {
        let ctx = try req.workspaceContext
        let user = try req.authenticatedUser
        guard let kbId = req.parameters.get("kbId", as: UUID.self),
              let convId = req.parameters.get("convId", as: UUID.self)
        else { throw Abort(.badRequest) }

        guard let kb = try await KnowledgeBase.query(on: req.db)
            .filter(\.$id == kbId).filter(\.$workspaceId == ctx.workspace.id!).first()
        else { throw Abort(.notFound) }

        let messages = try await KBMessage.query(on: req.db)
            .filter(\.$conversationId == convId)
            .sort(\.$createdAt)
            .all()
            .map { m in
                // Extract text from parts JSON
                let text = (try? JSONSerialization.jsonObject(with: Data(m.parts.utf8)) as? [[String: Any]])
                    .flatMap { $0.first?["text"] as? String } ?? m.parts
                return MessageEntry(role: m.role, content: text, createdAt: m.createdAt?.formatted(.iso8601) ?? "")
            }

        let wsItem = WorkspaceController.WorkspaceItem(
            id: ctx.workspace.id!.uuidString, name: ctx.workspace.name,
            slug: ctx.workspace.slug, role: ctx.membership.role,
            storageUsed: ctx.workspace.storageUsed, storageLimit: ctx.workspace.storageLimit
        )

        return try await req.view.render("pages/kb-conversation", ConvPageContext(
            title: "Chat", user: user, workspace: wsItem,
            kbId: kbId.uuidString, kbName: kb.name, convId: convId.uuidString,
            messages: messages
        ))
    }

    struct SendMessageRequest: Content {
        let message: String
    }

    @Sendable
    func sendMessage(req: Request) async throws -> Response {
        let ctx = try req.workspaceContext
        let user = try req.authenticatedUser
        guard let kbId = req.parameters.get("kbId", as: UUID.self),
              let convId = req.parameters.get("convId", as: UUID.self)
        else { throw Abort(.badRequest) }

        let input = try req.content.decode(SendMessageRequest.self)

        // Save user message
        let userMsg = KBMessage()
        userMsg.id = generateNanoId()
        userMsg.conversationId = convId
        userMsg.role = "user"
        userMsg.parts = "[{\"type\":\"text\",\"text\":\(jsonEscape(input.message))}]"
        try await userMsg.save(on: req.db)

        // Call AI gateway if configured
        let gatewayURL = Environment.get("AI_GATEWAY_URL")
        if let url = gatewayURL, !url.isEmpty {
            let aiResponse = try await callAIGateway(
                url: url,
                message: input.message,
                client: req.client
            )

            let assistantMsg = KBMessage()
            assistantMsg.id = generateNanoId()
            assistantMsg.conversationId = convId
            assistantMsg.role = "assistant"
            assistantMsg.parts = "[{\"type\":\"text\",\"text\":\(jsonEscape(aiResponse))}]"
            try await assistantMsg.save(on: req.db)
        } else {
            // No AI gateway — save a placeholder response
            let assistantMsg = KBMessage()
            assistantMsg.id = generateNanoId()
            assistantMsg.conversationId = convId
            assistantMsg.role = "assistant"
            assistantMsg.parts = "[{\"type\":\"text\",\"text\":\"AI gateway not configured. Set AI_GATEWAY_URL to enable chat.\"}]"
            try await assistantMsg.save(on: req.db)
        }

        return req.redirect(to: "/\(ctx.workspace.slug)/knowledge-bases/\(kbId)/chat/\(convId)")
    }

    // MARK: - Helpers

    private func generateNanoId() -> String {
        let bytes = (0..<12).map { _ in UInt8.random(in: 0...255) }
        return Data(bytes).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
            .prefix(16)
            .description
    }

    private func jsonEscape(_ string: String) -> String {
        let data = try! JSONSerialization.data(withJSONObject: string)
        return String(data: data, encoding: .utf8)!
    }

    private func callAIGateway(url: String, message: String, client: Vapor.Client) async throws -> String {
        struct AIRequest: Content {
            let messages: [[String: String]]
        }
        struct AIResponse: Content {
            let choices: [Choice]?
            let content: String?
            struct Choice: Content {
                let message: MessageContent?
                struct MessageContent: Content {
                    let content: String?
                }
            }
        }

        let apiKey = Environment.get("AI_GATEWAY_API_KEY") ?? ""
        var headers = HTTPHeaders()
        if !apiKey.isEmpty { headers.add(name: .authorization, value: "Bearer \(apiKey)") }
        headers.add(name: .contentType, value: "application/json")

        let response = try await client.post(URI(string: url), headers: headers) { req in
            try req.content.encode(AIRequest(messages: [["role": "user", "content": message]]))
        }

        if let aiResponse = try? response.content.decode(AIResponse.self) {
            return aiResponse.choices?.first?.message?.content ?? aiResponse.content ?? "No response from AI"
        }
        return "Failed to get AI response"
    }
}
