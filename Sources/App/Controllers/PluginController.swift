import Vapor
import Fluent
import LockerDatabase
import LockerCore
import LockerPlugins

struct PluginController: RouteCollection {
    func boot(routes: RoutesBuilder) throws {
        let workspace = routes.grouped(":slug").grouped(WorkspaceMiddleware())
        workspace.get("plugins", use: pluginsPage)
        workspace.post("plugins", "install", use: installPlugin)
        workspace.post("plugins", ":pluginId", "status", use: updatePluginStatus)
        workspace.post("plugins", ":pluginId", "uninstall", use: uninstallPlugin)

        // Transcriptions
        workspace.get("transcriptions", use: transcriptionsPage)
        workspace.post("transcriptions", "trigger", use: triggerTranscription)
    }

    // MARK: - Plugins Page

    struct PluginsContext: Encodable {
        let title: String
        let user: AuthenticatedUser
        let workspace: WorkspaceController.WorkspaceItem
        let plugins: [PluginEntry]
        let availablePlugins: [String]
    }

    struct PluginEntry: Encodable {
        let id: String
        let slug: String
        let source: String
        let status: String
        let createdAt: String
    }

    @Sendable
    func pluginsPage(req: Request) async throws -> View {
        let ctx = try req.workspaceContext
        let user = try req.authenticatedUser

        let plugins = try await WorkspacePlugin.query(on: req.db)
            .filter(\.$workspaceId == ctx.workspace.id!)
            .sort(\.$createdAt, .descending)
            .all()

        let entries = plugins.map { p in
            PluginEntry(
                id: p.id!.uuidString, slug: p.pluginSlug, source: p.source,
                status: p.status, createdAt: p.createdAt?.formatted(.iso8601) ?? ""
            )
        }

        let installedSlugs = Set(plugins.map(\.pluginSlug))
        let available = PluginRegistry.shared.allSlugs.filter { !installedSlugs.contains($0) }

        let wsItem = WorkspaceController.WorkspaceItem(
            id: ctx.workspace.id!.uuidString, name: ctx.workspace.name,
            slug: ctx.workspace.slug, role: ctx.membership.role,
            storageUsed: ctx.workspace.storageUsed, storageLimit: ctx.workspace.storageLimit
        )

        return try await req.view.render("pages/plugins", PluginsContext(
            title: "Plugins", user: user, workspace: wsItem,
            plugins: entries, availablePlugins: available
        ))
    }

    // MARK: - Install

    struct InstallPluginRequest: Content {
        let slug: String
    }

    @Sendable
    func installPlugin(req: Request) async throws -> Response {
        let ctx = try req.workspaceContext
        let user = try req.authenticatedUser
        let input = try req.content.decode(InstallPluginRequest.self)

        // Check not already installed
        let existing = try await WorkspacePlugin.query(on: req.db)
            .filter(\.$workspaceId == ctx.workspace.id!)
            .filter(\.$pluginSlug == input.slug)
            .first()

        if existing != nil {
            return req.redirect(to: "/\(ctx.workspace.slug)/plugins?error=already_installed")
        }

        let plugin = WorkspacePlugin()
        plugin.id = UUID()
        plugin.workspaceId = ctx.workspace.id!
        plugin.installedById = user.id
        plugin.pluginSlug = input.slug
        plugin.source = "inhouse"
        plugin.manifest = "{}"
        plugin.grantedPermissions = "[]"
        plugin.config = "{}"
        plugin.status = "active"
        try await plugin.save(on: req.db)

        return req.redirect(to: "/\(ctx.workspace.slug)/plugins")
    }

    // MARK: - Status / Uninstall

    struct StatusRequest: Content {
        let status: String
    }

    @Sendable
    func updatePluginStatus(req: Request) async throws -> Response {
        let ctx = try req.workspaceContext
        guard let pluginId = req.parameters.get("pluginId", as: UUID.self) else { throw Abort(.badRequest) }
        let input = try req.content.decode(StatusRequest.self)

        guard let plugin = try await WorkspacePlugin.query(on: req.db)
            .filter(\.$id == pluginId).filter(\.$workspaceId == ctx.workspace.id!).first()
        else { throw Abort(.notFound) }

        plugin.status = input.status
        try await plugin.save(on: req.db)

        return req.redirect(to: "/\(ctx.workspace.slug)/plugins")
    }

    @Sendable
    func uninstallPlugin(req: Request) async throws -> Response {
        let ctx = try req.workspaceContext
        guard let pluginId = req.parameters.get("pluginId", as: UUID.self) else { throw Abort(.badRequest) }

        try await WorkspacePlugin.query(on: req.db)
            .filter(\.$id == pluginId).filter(\.$workspaceId == ctx.workspace.id!).delete()

        return req.redirect(to: "/\(ctx.workspace.slug)/plugins")
    }

    // MARK: - Transcriptions Page

    struct TranscriptionsContext: Encodable {
        let title: String
        let user: AuthenticatedUser
        let workspace: WorkspaceController.WorkspaceItem
        let transcriptions: [TranscriptionEntry]
    }

    struct TranscriptionEntry: Encodable {
        let id: String
        let fileName: String
        let pluginSlug: String
        let status: String
        let contentPreview: String
        let errorMessage: String?
        let createdAt: String
    }

    @Sendable
    func transcriptionsPage(req: Request) async throws -> View {
        let ctx = try req.workspaceContext
        let user = try req.authenticatedUser

        let transcriptions = try await FileTranscription.query(on: req.db)
            .filter(\.$workspaceId == ctx.workspace.id!)
            .sort(\.$createdAt, .descending)
            .range(..<50)
            .all()

        var entries: [TranscriptionEntry] = []
        for t in transcriptions {
            let fileName = try await FileModel.find(t.fileId, on: req.db)?.name ?? "Deleted file"
            let preview = t.content.isEmpty ? "" : String(t.content.prefix(200))
            entries.append(TranscriptionEntry(
                id: t.id!.uuidString, fileName: fileName,
                pluginSlug: t.pluginSlug, status: t.status,
                contentPreview: preview, errorMessage: t.errorMessage,
                createdAt: t.createdAt?.formatted(.iso8601) ?? ""
            ))
        }

        let wsItem = WorkspaceController.WorkspaceItem(
            id: ctx.workspace.id!.uuidString, name: ctx.workspace.name,
            slug: ctx.workspace.slug, role: ctx.membership.role,
            storageUsed: ctx.workspace.storageUsed, storageLimit: ctx.workspace.storageLimit
        )

        return try await req.view.render("pages/transcriptions", TranscriptionsContext(
            title: "Transcriptions", user: user, workspace: wsItem,
            transcriptions: entries
        ))
    }

    // MARK: - Trigger Transcription

    struct TriggerRequest: Content {
        let fileId: UUID
    }

    @Sendable
    func triggerTranscription(req: Request) async throws -> Response {
        let ctx = try req.workspaceContext
        let user = try req.authenticatedUser
        let input = try req.content.decode(TriggerRequest.self)

        guard let handler = PluginRegistry.shared.handler(for: "ai-transcription") else {
            throw Abort(.notFound, reason: "Transcription plugin not available")
        }

        _ = try await handler.execute(
            action: "transcribe",
            targetType: "file",
            targetId: input.fileId,
            workspaceId: ctx.workspace.id!,
            userId: user.id,
            config: [:],
            on: req.db
        )

        return req.redirect(to: "/\(ctx.workspace.slug)/transcriptions")
    }
}
