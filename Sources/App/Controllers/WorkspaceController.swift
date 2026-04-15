import Vapor
import Fluent
import LockerDatabase
import LockerCore

struct WorkspaceController: RouteCollection {
    func boot(routes: RoutesBuilder) throws {
        // Workspace list (authenticated, no workspace context needed)
        routes.get("workspaces", use: listWorkspaces)
        routes.post("workspaces", use: createWorkspace)

        // Workspace-scoped routes
        let workspace = routes.grouped(":slug")
            .grouped(WorkspaceMiddleware())

        workspace.get(use: workspaceDashboard)
        workspace.get("settings", use: workspaceSettings)
        workspace.post("settings", use: updateWorkspace)
    }

    // MARK: - Workspace List

    struct WorkspaceListContext: Encodable {
        let title: String
        let user: AuthenticatedUser
        let workspaces: [WorkspaceItem]
    }

    struct WorkspaceItem: Encodable {
        let id: String
        let name: String
        let slug: String
        let role: String
        let storageUsed: Int64
        let storageLimit: Int64
    }

    @Sendable
    func listWorkspaces(req: Request) async throws -> View {
        let user = try req.authenticatedUser

        // Get all workspaces the user is a member of
        let memberships = try await WorkspaceMember.query(on: req.db)
            .filter(\.$userId == user.id)
            .with(\.$workspace)
            .all()

        let workspaces = memberships.map { member in
            WorkspaceItem(
                id: member.workspace.id!.uuidString,
                name: member.workspace.name,
                slug: member.workspace.slug,
                role: member.role,
                storageUsed: member.workspace.storageUsed,
                storageLimit: member.workspace.storageLimit
            )
        }

        return try await req.view.render("pages/workspaces", WorkspaceListContext(
            title: "Workspaces",
            user: user,
            workspaces: workspaces
        ))
    }

    // MARK: - Create Workspace

    struct CreateWorkspaceRequest: Content {
        let name: String
    }

    @Sendable
    func createWorkspace(req: Request) async throws -> Response {
        let user = try req.authenticatedUser
        let input = try req.content.decode(CreateWorkspaceRequest.self)

        let slug = generateSlug(from: input.name)

        // Ensure slug uniqueness
        var finalSlug = slug
        var counter = 1
        while try await Workspace.query(on: req.db)
            .filter(\.$slug == finalSlug)
            .count() > 0
        {
            finalSlug = "\(slug)-\(counter)"
            counter += 1
        }

        // Create workspace
        let workspace = Workspace(
            name: input.name,
            slug: finalSlug,
            ownerId: user.id
        )
        try await workspace.save(on: req.db)

        // Add creator as owner member
        let member = WorkspaceMember(
            workspaceID: workspace.id!,
            userId: user.id,
            role: "owner"
        )
        try await member.save(on: req.db)

        return req.redirect(to: "/\(finalSlug)/files")
    }

    // MARK: - Workspace Dashboard

    struct DashboardContext: Encodable {
        let title: String
        let user: AuthenticatedUser
        let workspace: WorkspaceItem
    }

    @Sendable
    func workspaceDashboard(req: Request) async throws -> Response {
        let ctx = try req.workspaceContext
        return req.redirect(to: "/\(ctx.workspace.slug)/files")
    }

    @Sendable
    func workspaceDashboardLegacy(req: Request) async throws -> View {
        let user = try req.authenticatedUser
        let ctx = try req.workspaceContext

        let item = WorkspaceItem(
            id: ctx.workspace.id!.uuidString,
            name: ctx.workspace.name,
            slug: ctx.workspace.slug,
            role: ctx.membership.role,
            storageUsed: ctx.workspace.storageUsed,
            storageLimit: ctx.workspace.storageLimit
        )

        return try await req.view.render("pages/dashboard", DashboardContext(
            title: ctx.workspace.name,
            user: user,
            workspace: item
        ))
    }

    // MARK: - Workspace Settings

    @Sendable
    func workspaceSettings(req: Request) async throws -> View {
        let user = try req.authenticatedUser
        let ctx = try req.workspaceContext

        let item = WorkspaceItem(
            id: ctx.workspace.id!.uuidString,
            name: ctx.workspace.name,
            slug: ctx.workspace.slug,
            role: ctx.membership.role,
            storageUsed: ctx.workspace.storageUsed,
            storageLimit: ctx.workspace.storageLimit
        )

        return try await req.view.render("pages/workspace-settings", DashboardContext(
            title: "Settings - \(ctx.workspace.name)",
            user: user,
            workspace: item
        ))
    }

    struct UpdateWorkspaceRequest: Content {
        let name: String?
        let slug: String?
    }

    @Sendable
    func updateWorkspace(req: Request) async throws -> Response {
        let ctx = try req.workspaceContext
        let input = try req.content.decode(UpdateWorkspaceRequest.self)

        if let name = input.name {
            ctx.workspace.name = name
        }
        if let slug = input.slug {
            // Verify slug is unique
            let existing = try await Workspace.query(on: req.db)
                .filter(\.$slug == slug)
                .filter(\.$id != ctx.workspace.id!)
                .count()
            guard existing == 0 else {
                return req.redirect(to: "/\(ctx.workspace.slug)/settings?error=slug_taken")
            }
            ctx.workspace.slug = slug
        }

        try await ctx.workspace.save(on: req.db)
        return req.redirect(to: "/\(ctx.workspace.slug)/settings")
    }
}
