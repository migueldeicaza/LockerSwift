import Vapor
import Fluent
import LockerDatabase
import LockerStorage

struct VFSShellController: RouteCollection {
    func boot(routes: RoutesBuilder) throws {
        let workspace = routes.grouped(":slug").grouped(WorkspaceMiddleware())
        workspace.get("terminal", use: terminalPage)
        workspace.post("terminal", "create", use: createSession)
        workspace.post("terminal", "exec", use: execCommand)
        workspace.post("terminal", "close", use: closeSession)
    }

    // MARK: - Terminal Page

    struct TerminalContext: Encodable {
        let title: String
        let user: AuthenticatedUser
        let workspace: WorkspaceController.WorkspaceItem
    }

    @Sendable
    func terminalPage(req: Request) async throws -> View {
        let ctx = try req.workspaceContext
        let user = try req.authenticatedUser

        let wsItem = WorkspaceController.WorkspaceItem(
            id: ctx.workspace.id!.uuidString, name: ctx.workspace.name,
            slug: ctx.workspace.slug, role: ctx.membership.role,
            storageUsed: ctx.workspace.storageUsed, storageLimit: ctx.workspace.storageLimit
        )

        return try await req.view.render("pages/terminal", TerminalContext(
            title: "Terminal - \(ctx.workspace.name)",
            user: user,
            workspace: wsItem
        ))
    }

    // MARK: - Create Session

    struct CreateSessionResponse: Content {
        let sessionId: String
        let cwd: String
    }

    @Sendable
    func createSession(req: Request) async throws -> CreateSessionResponse {
        let ctx = try req.workspaceContext
        let user = try req.authenticatedUser

        let fs = LockerVirtualFileSystem(
            workspaceId: ctx.workspace.id!,
            db: req.db,
            storageResolver: { configId in
                try await resolveStorageForFile(configId: configId, on: req.db)
            }
        )

        let session = await VFSShellSessionManager.shared.createSession(
            workspaceId: ctx.workspace.id!,
            userId: user.id,
            fs: fs
        )

        return CreateSessionResponse(
            sessionId: session.id.uuidString,
            cwd: session.cwd
        )
    }

    // MARK: - Execute Command

    struct ExecRequest: Content {
        let sessionId: String
        let command: String
    }

    struct ExecResponse: Content {
        let stdout: String
        let stderr: String
        let exitCode: Int
        let cwd: String
    }

    @Sendable
    func execCommand(req: Request) async throws -> ExecResponse {
        let user = try req.authenticatedUser
        let input = try req.content.decode(ExecRequest.self)

        guard let sessionId = UUID(uuidString: input.sessionId) else {
            throw Abort(.badRequest, reason: "Invalid session ID")
        }

        do {
            let result = try await VFSShellSessionManager.shared.exec(
                sessionId: sessionId,
                userId: user.id,
                command: input.command
            )
            return ExecResponse(
                stdout: result.stdout,
                stderr: result.stderr,
                exitCode: result.exitCode,
                cwd: result.cwd
            )
        } catch VFSError.sessionNotFound {
            throw Abort(.notFound, reason: "Session not found or expired")
        } catch VFSError.accessDenied {
            throw Abort(.forbidden, reason: "Access denied")
        }
    }

    // MARK: - Close Session

    struct CloseRequest: Content {
        let sessionId: String
    }

    @Sendable
    func closeSession(req: Request) async throws -> HTTPStatus {
        let user = try req.authenticatedUser
        let input = try req.content.decode(CloseRequest.self)

        guard let sessionId = UUID(uuidString: input.sessionId) else {
            throw Abort(.badRequest)
        }

        _ = await VFSShellSessionManager.shared.closeSession(
            sessionId: sessionId,
            userId: user.id
        )
        return .ok
    }
}
