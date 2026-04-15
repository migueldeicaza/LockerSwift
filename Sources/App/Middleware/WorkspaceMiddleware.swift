import Vapor
import Fluent
import LockerDatabase

struct WorkspaceContext: Sendable {
    let workspace: Workspace
    let membership: WorkspaceMember
}

struct WorkspaceContextKey: StorageKey {
    typealias Value = WorkspaceContext
}

extension Request {
    var workspaceContext: WorkspaceContext {
        get throws {
            guard let ctx = storage[WorkspaceContextKey.self] else {
                throw Abort(.notFound, reason: "Workspace not found")
            }
            return ctx
        }
    }
}

struct WorkspaceMiddleware: AsyncMiddleware {
    func respond(to request: Request, chainingTo next: AsyncResponder) async throws -> Response {
        // Get the slug from the route parameter
        guard let slug = request.parameters.get("slug") else {
            throw Abort(.notFound, reason: "Workspace slug required")
        }

        // Get the authenticated user
        let user = try request.authenticatedUser

        // Look up workspace by slug
        guard let workspace = try await Workspace.query(on: request.db)
            .filter(\.$slug == slug)
            .first()
        else {
            throw Abort(.notFound, reason: "Workspace not found")
        }

        // Check membership
        guard let membership = try await WorkspaceMember.query(on: request.db)
            .filter(\.$workspace.$id == workspace.id!)
            .filter(\.$userId == user.id)
            .first()
        else {
            throw Abort(.forbidden, reason: "Not a member of this workspace")
        }

        // Store workspace context
        request.storage[WorkspaceContextKey.self] = WorkspaceContext(
            workspace: workspace,
            membership: membership
        )

        return try await next.respond(to: request)
    }
}

struct WorkspaceAdminMiddleware: AsyncMiddleware {
    func respond(to request: Request, chainingTo next: AsyncResponder) async throws -> Response {
        let ctx = try request.workspaceContext

        guard ctx.membership.role == "owner" || ctx.membership.role == "admin" else {
            throw Abort(.forbidden, reason: "Admin access required")
        }

        return try await next.respond(to: request)
    }
}
