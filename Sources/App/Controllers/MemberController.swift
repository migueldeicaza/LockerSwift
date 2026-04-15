import Vapor
import Fluent
import LockerDatabase
import LockerCore
import LockerEmail

struct MemberController: RouteCollection {
    func boot(routes: RoutesBuilder) throws {
        // Workspace-scoped (authenticated + workspace middleware)
        let workspace = routes.grouped(":slug").grouped(WorkspaceMiddleware())
        workspace.get("members", use: membersPage)
        workspace.post("members", "invite", use: inviteMember)
        workspace.post("members", ":memberId", "role", use: updateRole)
        workspace.post("members", ":memberId", "remove", use: removeMember)
        workspace.post("members", "invites", ":inviteId", "revoke", use: revokeInvite)
        workspace.post("members", "leave", use: leaveWorkspace)

        // Invite accept flow (authenticated but no workspace context)
        routes.get("invite", ":token", use: inviteInfoPage)
        routes.post("invite", ":token", "accept", use: acceptInvite)
    }

    // MARK: - Members Page

    struct MembersContext: Encodable {
        let title: String
        let user: AuthenticatedUser
        let workspace: WorkspaceController.WorkspaceItem
        let members: [MemberEntry]
        let invites: [InviteEntry]
        let isAdmin: Bool
    }

    struct MemberEntry: Encodable {
        let id: String
        let userId: String
        let name: String?
        let email: String
        let role: String
        let createdAt: String
    }

    struct InviteEntry: Encodable {
        let id: String
        let email: String
        let role: String
        let status: String
        let expiresAt: String
        let createdAt: String
    }

    @Sendable
    func membersPage(req: Request) async throws -> View {
        let ctx = try req.workspaceContext
        let user = try req.authenticatedUser
        let isAdmin = ctx.membership.role == "owner" || ctx.membership.role == "admin"

        // Fetch members with user info
        let memberships = try await WorkspaceMember.query(on: req.db)
            .filter(\.$workspace.$id == ctx.workspace.id!)
            .all()

        var memberEntries: [MemberEntry] = []
        for m in memberships {
            let u = try await User.find(m.userId, on: req.db)
            memberEntries.append(MemberEntry(
                id: m.id!.uuidString,
                userId: m.userId,
                name: u?.name,
                email: u?.email ?? "unknown",
                role: m.role,
                createdAt: m.createdAt?.formatted(.iso8601) ?? ""
            ))
        }

        // Fetch pending invites
        let pendingInvites = try await WorkspaceInvite.query(on: req.db)
            .filter(\.$workspace.$id == ctx.workspace.id!)
            .filter(\.$status == "pending")
            .all()

        let inviteEntries = pendingInvites.map { inv in
            InviteEntry(
                id: inv.id!.uuidString,
                email: inv.email,
                role: inv.role,
                status: inv.status,
                expiresAt: inv.expiresAt.formatted(.iso8601),
                createdAt: inv.createdAt?.formatted(.iso8601) ?? ""
            )
        }

        let wsItem = WorkspaceController.WorkspaceItem(
            id: ctx.workspace.id!.uuidString, name: ctx.workspace.name,
            slug: ctx.workspace.slug, role: ctx.membership.role,
            storageUsed: ctx.workspace.storageUsed, storageLimit: ctx.workspace.storageLimit
        )

        return try await req.view.render("pages/members", MembersContext(
            title: "Members", user: user, workspace: wsItem,
            members: memberEntries, invites: inviteEntries, isAdmin: isAdmin
        ))
    }

    // MARK: - Invite

    struct InviteRequest: Content {
        let email: String
        let role: String?
    }

    @Sendable
    func inviteMember(req: Request) async throws -> Response {
        let ctx = try req.workspaceContext
        let user = try req.authenticatedUser

        guard ctx.membership.role == "owner" || ctx.membership.role == "admin" else {
            throw Abort(.forbidden, reason: "Admin access required")
        }

        let input = try req.content.decode(InviteRequest.self)
        let role = input.role ?? "member"

        // Check if already a member
        let existingUsers = try await User.query(on: req.db)
            .filter(\.$email == input.email)
            .all()

        for existingUser in existingUsers {
            let membership = try await WorkspaceMember.query(on: req.db)
                .filter(\.$workspace.$id == ctx.workspace.id!)
                .filter(\.$userId == existingUser.id!)
                .first()
            if membership != nil {
                return req.redirect(to: "/\(ctx.workspace.slug)/members?error=already_member")
            }
        }

        // Check for existing pending invite
        let existingInvite = try await WorkspaceInvite.query(on: req.db)
            .filter(\.$workspace.$id == ctx.workspace.id!)
            .filter(\.$email == input.email)
            .filter(\.$status == "pending")
            .first()

        if existingInvite != nil {
            return req.redirect(to: "/\(ctx.workspace.slug)/members?error=already_invited")
        }

        // Create invite
        let token = generateSecureToken(length: Constants.inviteTokenLength)
        let expiresAt = Date().addingTimeInterval(Double(Constants.inviteExpiryDays) * 86400)

        let invite = WorkspaceInvite(
            workspaceID: ctx.workspace.id!,
            email: input.email,
            role: role,
            token: token,
            invitedById: user.id,
            expiresAt: expiresAt
        )
        try await invite.save(on: req.db)

        // Send email (fire-and-forget)
        let resend = ResendClient()
        if resend.isConfigured {
            let inviterUser = try await User.find(user.id, on: req.db)
            let baseURL = Environment.get("APP_URL") ?? "http://localhost:8080"
            let inviteURL = "\(baseURL)/invite/\(token)"

            let html = workspaceInviteEmailHTML(
                workspaceName: ctx.workspace.name,
                inviterName: inviterUser?.name,
                inviterEmail: inviterUser?.email,
                inviteURL: inviteURL
            )

            try? await resend.send(
                to: input.email,
                subject: "Join \(ctx.workspace.name) on Locker",
                html: html,
                on: req.client
            )
        }

        return req.redirect(to: "/\(ctx.workspace.slug)/members")
    }

    // MARK: - Update Role

    struct UpdateRoleRequest: Content {
        let role: String
    }

    @Sendable
    func updateRole(req: Request) async throws -> Response {
        let ctx = try req.workspaceContext
        let user = try req.authenticatedUser

        guard ctx.membership.role == "owner" || ctx.membership.role == "admin" else {
            throw Abort(.forbidden)
        }
        guard let memberId = req.parameters.get("memberId", as: UUID.self) else {
            throw Abort(.badRequest)
        }

        let input = try req.content.decode(UpdateRoleRequest.self)

        guard let member = try await WorkspaceMember.query(on: req.db)
            .filter(\.$id == memberId)
            .filter(\.$workspace.$id == ctx.workspace.id!)
            .first()
        else { throw Abort(.notFound) }

        guard member.role != "owner" else {
            throw Abort(.forbidden, reason: "Cannot change owner's role")
        }
        guard member.userId != user.id else {
            throw Abort(.forbidden, reason: "Cannot change your own role")
        }

        member.role = input.role
        try await member.save(on: req.db)

        return req.redirect(to: "/\(ctx.workspace.slug)/members")
    }

    // MARK: - Remove Member

    @Sendable
    func removeMember(req: Request) async throws -> Response {
        let ctx = try req.workspaceContext
        guard ctx.membership.role == "owner" || ctx.membership.role == "admin" else {
            throw Abort(.forbidden)
        }
        guard let memberId = req.parameters.get("memberId", as: UUID.self) else {
            throw Abort(.badRequest)
        }

        guard let member = try await WorkspaceMember.query(on: req.db)
            .filter(\.$id == memberId)
            .filter(\.$workspace.$id == ctx.workspace.id!)
            .first()
        else { throw Abort(.notFound) }

        guard member.role != "owner" else {
            throw Abort(.forbidden, reason: "Cannot remove workspace owner")
        }

        try await member.delete(on: req.db)
        return req.redirect(to: "/\(ctx.workspace.slug)/members")
    }

    // MARK: - Revoke Invite

    @Sendable
    func revokeInvite(req: Request) async throws -> Response {
        let ctx = try req.workspaceContext
        guard ctx.membership.role == "owner" || ctx.membership.role == "admin" else {
            throw Abort(.forbidden)
        }
        guard let inviteId = req.parameters.get("inviteId", as: UUID.self) else {
            throw Abort(.badRequest)
        }

        guard let invite = try await WorkspaceInvite.query(on: req.db)
            .filter(\.$id == inviteId)
            .filter(\.$workspace.$id == ctx.workspace.id!)
            .first()
        else { throw Abort(.notFound) }

        invite.status = "expired"
        try await invite.save(on: req.db)

        return req.redirect(to: "/\(ctx.workspace.slug)/members")
    }

    // MARK: - Leave Workspace

    @Sendable
    func leaveWorkspace(req: Request) async throws -> Response {
        let ctx = try req.workspaceContext
        let user = try req.authenticatedUser

        guard ctx.membership.role != "owner" else {
            throw Abort(.forbidden, reason: "Owner cannot leave. Transfer ownership first.")
        }

        try await WorkspaceMember.query(on: req.db)
            .filter(\.$workspace.$id == ctx.workspace.id!)
            .filter(\.$userId == user.id)
            .delete()

        return req.redirect(to: "/workspaces")
    }

    // MARK: - Invite Accept Flow

    struct InviteInfoContext: Encodable {
        let title: String
        let user: AuthenticatedUser
        let token: String
        let workspaceName: String?
        let inviterName: String?
        let role: String?
        let error: String?
        let expired: Bool
    }

    @Sendable
    func inviteInfoPage(req: Request) async throws -> View {
        let user = try req.authenticatedUser
        guard let token = req.parameters.get("token") else { throw Abort(.badRequest) }

        guard let invite = try await WorkspaceInvite.query(on: req.db)
            .filter(\.$token == token)
            .with(\.$workspace)
            .first()
        else {
            return try await req.view.render("pages/invite", InviteInfoContext(
                title: "Invite", user: user, token: token,
                workspaceName: nil, inviterName: nil, role: nil,
                error: "Invitation not found or already used", expired: false
            ))
        }

        if invite.status != "pending" {
            return try await req.view.render("pages/invite", InviteInfoContext(
                title: "Invite", user: user, token: token,
                workspaceName: invite.workspace.name, inviterName: nil, role: invite.role,
                error: "This invitation has already been used", expired: false
            ))
        }

        let isExpired = invite.expiresAt < Date()
        let inviter = try await User.find(invite.invitedById, on: req.db)

        return try await req.view.render("pages/invite", InviteInfoContext(
            title: "Join \(invite.workspace.name)",
            user: user, token: token,
            workspaceName: invite.workspace.name,
            inviterName: inviter?.name ?? inviter?.email,
            role: invite.role,
            error: isExpired ? "This invitation has expired" : nil,
            expired: isExpired
        ))
    }

    @Sendable
    func acceptInvite(req: Request) async throws -> Response {
        let user = try req.authenticatedUser
        guard let token = req.parameters.get("token") else { throw Abort(.badRequest) }

        guard let invite = try await WorkspaceInvite.query(on: req.db)
            .filter(\.$token == token)
            .filter(\.$status == "pending")
            .with(\.$workspace)
            .first()
        else {
            throw Abort(.notFound, reason: "Invitation not found or already used")
        }

        guard invite.expiresAt > Date() else {
            invite.status = "expired"
            try await invite.save(on: req.db)
            throw Abort(.gone, reason: "Invitation has expired")
        }

        // Verify email matches
        let dbUser = try await User.find(user.id, on: req.db)
        guard dbUser?.email == invite.email else {
            throw Abort(.forbidden, reason: "This invitation was sent to a different email address")
        }

        // Check if already a member
        let existing = try await WorkspaceMember.query(on: req.db)
            .filter(\.$workspace.$id == invite.workspace.id!)
            .filter(\.$userId == user.id)
            .first()

        if existing == nil {
            let member = WorkspaceMember(
                workspaceID: invite.workspace.id!,
                userId: user.id,
                role: invite.role
            )
            try await member.save(on: req.db)
        }

        invite.status = "accepted"
        try await invite.save(on: req.db)

        return req.redirect(to: "/\(invite.workspace.slug)/files")
    }
}
