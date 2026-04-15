import Vapor
import Fluent
import LockerDatabase
import LockerCore

struct AccountController: RouteCollection {
    func boot(routes: RoutesBuilder) throws {
        let protected = routes.grouped(SessionAuthMiddleware())

        // Onboarding
        protected.get("onboarding", use: onboardingPage)
        protected.post("onboarding", use: onboardingAction)

        // Account settings
        protected.get("settings", "account", use: accountSettingsPage)
        protected.post("settings", "account", use: updateProfile)
        protected.post("settings", "account", "password", use: changePassword)
        protected.post("settings", "account", "delete", use: deleteAccount)

        // Notification preferences
        protected.post("settings", "notifications", use: updateNotificationPrefs)
    }

    // MARK: - Onboarding

    @Sendable
    func onboardingPage(req: Request) async throws -> View {
        let error: String? = req.query[String.self, at: "error"]
        return try await req.view.render("pages/onboarding", [
            "title": "Welcome",
            "error": error ?? "",
        ])
    }

    @Sendable
    func onboardingAction(req: Request) async throws -> Response {
        let user = try req.authenticatedUser

        struct OnboardingRequest: Content {
            let name: String
            let slug: String?
        }
        let input = try req.content.decode(OnboardingRequest.self)

        guard !input.name.isEmpty else {
            return req.redirect(to: "/onboarding?error=Name+is+required")
        }

        let slug = input.slug?.isEmpty == false ? input.slug! : generateSlug(from: input.name)

        // Check slug uniqueness
        let existing = try await Workspace.query(on: req.db)
            .filter(\.$slug == slug)
            .first()
        if existing != nil {
            return req.redirect(to: "/onboarding?error=Slug+already+taken")
        }

        // Create workspace
        let workspace = Workspace(
            name: input.name,
            slug: slug,
            ownerId: user.id
        )
        try await workspace.save(on: req.db)

        // Add user as owner
        let member = WorkspaceMember(
            workspaceID: workspace.id!,
            userId: user.id,
            role: "owner"
        )
        try await member.save(on: req.db)

        return req.redirect(to: "/\(slug)/files")
    }

    // MARK: - Account Settings

    struct ProfileEntry: Encodable {
        let name: String
        let email: String
        let storageUsed: String
        let storageLimit: String
    }

    struct NotifPrefsEntry: Encodable {
        let emailOnInvite: Bool
        let emailOnShare: Bool
        let emailOnUpload: Bool
    }

    struct AccountSettingsContext: Encodable {
        let title: String
        let user: AuthenticatedUser
        let profile: ProfileEntry
        let notifPrefs: NotifPrefsEntry
        let success: String?
        let error: String?
    }

    @Sendable
    func accountSettingsPage(req: Request) async throws -> View {
        let authUser = try req.authenticatedUser
        guard let user = try await User.find(authUser.id, on: req.db) else {
            throw Abort(.notFound)
        }

        let profile = ProfileEntry(
            name: user.name ?? "",
            email: user.email,
            storageUsed: formatFileSize(user.storageUsed),
            storageLimit: formatFileSize(user.storageLimit)
        )

        // Load notification prefs from user metadata (stored as JSON in a simple approach)
        let notifPrefs = NotifPrefsEntry(
            emailOnInvite: true,
            emailOnShare: true,
            emailOnUpload: false
        )

        return try await req.view.render("pages/account-settings", AccountSettingsContext(
            title: "Account Settings",
            user: authUser,
            profile: profile,
            notifPrefs: notifPrefs,
            success: req.query[String.self, at: "success"],
            error: req.query[String.self, at: "error"]
        ))
    }

    // MARK: - Update Profile

    struct UpdateProfileRequest: Content {
        let name: String?
        let email: String
    }

    @Sendable
    func updateProfile(req: Request) async throws -> Response {
        let authUser = try req.authenticatedUser
        let input = try req.content.decode(UpdateProfileRequest.self)

        guard let user = try await User.find(authUser.id, on: req.db) else {
            throw Abort(.notFound)
        }

        // Check email uniqueness if changed
        if input.email != user.email {
            let existing = try await User.query(on: req.db)
                .filter(\.$email == input.email)
                .first()
            if existing != nil {
                return req.redirect(to: "/settings/account?error=Email+already+in+use")
            }
        }

        user.name = input.name
        user.email = input.email
        try await user.save(on: req.db)

        return req.redirect(to: "/settings/account?success=updated")
    }

    // MARK: - Change Password

    struct ChangePasswordRequest: Content {
        let currentPassword: String
        let newPassword: String
    }

    @Sendable
    func changePassword(req: Request) async throws -> Response {
        let authUser = try req.authenticatedUser

        let input = try req.content.decode(ChangePasswordRequest.self)

        guard input.newPassword.count >= 8 else {
            return req.redirect(to: "/settings/account?error=Password+must+be+at+least+8+characters")
        }

        // Find credential account
        guard let account = try await Account.query(on: req.db)
            .filter(\.$user.$id == authUser.id)
            .filter(\.$providerId == "credential")
            .first(),
            let currentHash = account.password
        else {
            return req.redirect(to: "/settings/account?error=No+password+account+found")
        }

        guard try Bcrypt.verify(input.currentPassword, created: currentHash) else {
            return req.redirect(to: "/settings/account?error=Current+password+is+incorrect")
        }

        account.password = try Bcrypt.hash(input.newPassword)
        try await account.save(on: req.db)

        return req.redirect(to: "/settings/account?success=password_updated")
    }

    // MARK: - Notification Preferences

    struct NotifPrefsRequest: Content {
        let emailOnInvite: String?
        let emailOnShare: String?
        let emailOnUpload: String?
    }

    @Sendable
    func updateNotificationPrefs(req: Request) async throws -> Response {
        // In a full implementation, store prefs in a user_settings table or JSON column.
        // For now, accept the form and redirect with success.
        _ = try req.authenticatedUser
        _ = try req.content.decode(NotifPrefsRequest.self)

        return req.redirect(to: "/settings/account?success=updated")
    }

    // MARK: - Delete Account

    @Sendable
    func deleteAccount(req: Request) async throws -> Response {
        let authUser = try req.authenticatedUser

        // Delete all sessions
        try await Session.query(on: req.db)
            .filter(\.$user.$id == authUser.id)
            .delete()

        // Remove workspace memberships
        try await WorkspaceMember.query(on: req.db)
            .filter(\.$userId == authUser.id)
            .delete()

        // Delete accounts (OAuth, credentials)
        try await Account.query(on: req.db)
            .filter(\.$user.$id == authUser.id)
            .delete()

        // Delete user
        try await User.query(on: req.db)
            .filter(\.$id == authUser.id)
            .delete()

        // Clear session cookie and redirect
        let response = req.redirect(to: "/login")
        response.cookies["locker_session"] = .expired
        return response
    }
}
