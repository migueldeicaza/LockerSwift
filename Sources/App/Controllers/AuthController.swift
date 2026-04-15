import Vapor
import Fluent
import LockerDatabase

struct AuthController: RouteCollection {
    func boot(routes: RoutesBuilder) throws {
        routes.get("login", use: loginPage)
        routes.post("login", use: loginAction)
        routes.get("register", use: registerPage)
        routes.post("register", use: registerAction)
        routes.post("logout", use: logoutAction)

        // Google OAuth
        routes.get("auth", "google", use: googleRedirect)
        routes.get("auth", "google", "callback", use: googleCallback)
    }

    // MARK: - Pages

    @Sendable
    func loginPage(req: Request) async throws -> Response {
        if req.cookies["locker_session"]?.string != nil {
            return req.redirect(to: "/workspaces")
        }
        let view = try await req.view.render("pages/login", ["title": "Login"])
        return try view.encodeResponse(for: req).wait()
    }

    @Sendable
    func registerPage(req: Request) async throws -> Response {
        if req.cookies["locker_session"]?.string != nil {
            return req.redirect(to: "/workspaces")
        }
        let view = try await req.view.render("pages/register", ["title": "Register"])
        return try view.encodeResponse(for: req).wait()
    }

    // MARK: - Actions

    struct LoginRequest: Content {
        let email: String
        let password: String
    }

    @Sendable
    func loginAction(req: Request) async throws -> Response {
        let login = try req.content.decode(LoginRequest.self)

        // Find account with credential provider
        guard let account = try await Account.query(on: req.db)
            .filter(\.$providerId == "credential")
            .join(User.self, on: \Account.$user.$id == \User.$id)
            .filter(User.self, \.$email == login.email)
            .with(\.$user)
            .first(),
            let passwordHash = account.password
        else {
            return req.redirect(to: "/login?error=invalid")
        }

        // Verify password
        guard try Bcrypt.verify(login.password, created: passwordHash) else {
            return req.redirect(to: "/login?error=invalid")
        }

        // Create session
        let response = try await createSession(for: account.user, on: req)
        return response
    }

    struct RegisterRequest: Content {
        let email: String
        let name: String
        let password: String
    }

    @Sendable
    func registerAction(req: Request) async throws -> Response {
        let registration = try req.content.decode(RegisterRequest.self)

        // Check for existing user
        let existingUser = try await User.query(on: req.db)
            .filter(\.$email == registration.email)
            .first()

        if existingUser != nil {
            return req.redirect(to: "/register?error=exists")
        }

        // Create user
        let userId = UUID().uuidString
        let user = User(
            id: userId,
            email: registration.email,
            name: registration.name
        )
        try await user.save(on: req.db)

        // Create credential account with hashed password
        let account = Account()
        account.id = UUID().uuidString
        account.$user.id = userId
        account.accountId = userId
        account.providerId = "credential"
        account.password = try Bcrypt.hash(registration.password)
        try await account.save(on: req.db)

        // Create session and redirect
        return try await createSession(for: user, on: req)
    }

    @Sendable
    func logoutAction(req: Request) async throws -> Response {
        if let token = req.cookies["locker_session"]?.string {
            // Delete session from database
            try await Session.query(on: req.db)
                .filter(\.$token == token)
                .delete()
        }

        let response = req.redirect(to: "/login")
        response.cookies["locker_session"] = .expired
        return response
    }

    // MARK: - Google OAuth

    @Sendable
    func googleRedirect(req: Request) async throws -> Response {
        guard let clientId = Environment.get("GOOGLE_CLIENT_ID") else {
            throw Abort(.notImplemented, reason: "Google OAuth not configured")
        }
        let baseURL = Environment.get("APP_URL") ?? "http://localhost:8080"
        let redirectURI = "\(baseURL)/auth/google/callback"
        let state = [UInt8].random(count: 16).map { String(format: "%02x", $0) }.joined()

        // Store state in a short-lived cookie for CSRF protection
        let response = req.redirect(to:
            "https://accounts.google.com/o/oauth2/v2/auth" +
            "?client_id=\(clientId)" +
            "&redirect_uri=\(redirectURI.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? redirectURI)" +
            "&response_type=code" +
            "&scope=openid%20email%20profile" +
            "&state=\(state)"
        )
        response.cookies["oauth_state"] = HTTPCookies.Value(
            string: state, maxAge: 600, isHTTPOnly: true, sameSite: .lax
        )
        return response
    }

    struct GoogleTokenResponse: Content {
        let access_token: String
        let id_token: String?
        let token_type: String?
        let expires_in: Int?
    }

    struct GoogleUserInfo: Content {
        let id: String
        let email: String
        let name: String?
        let picture: String?
    }

    @Sendable
    func googleCallback(req: Request) async throws -> Response {
        guard let code = req.query[String.self, at: "code"],
              let state = req.query[String.self, at: "state"],
              let savedState = req.cookies["oauth_state"]?.string,
              state == savedState
        else {
            return req.redirect(to: "/login?error=oauth_failed")
        }

        guard let clientId = Environment.get("GOOGLE_CLIENT_ID"),
              let clientSecret = Environment.get("GOOGLE_CLIENT_SECRET")
        else {
            return req.redirect(to: "/login?error=oauth_not_configured")
        }

        let baseURL = Environment.get("APP_URL") ?? "http://localhost:8080"
        let redirectURI = "\(baseURL)/auth/google/callback"

        // Exchange code for tokens
        let tokenResponse = try await req.client.post(URI(string: "https://oauth2.googleapis.com/token")) { tokenReq in
            try tokenReq.content.encode([
                "code": code,
                "client_id": clientId,
                "client_secret": clientSecret,
                "redirect_uri": redirectURI,
                "grant_type": "authorization_code",
            ], as: .urlEncodedForm)
        }

        guard let tokens = try? tokenResponse.content.decode(GoogleTokenResponse.self) else {
            return req.redirect(to: "/login?error=oauth_token_failed")
        }

        // Fetch user info
        let userInfoResponse = try await req.client.get(URI(string: "https://www.googleapis.com/oauth2/v2/userinfo")) { uiReq in
            uiReq.headers.bearerAuthorization = BearerAuthorization(token: tokens.access_token)
        }

        guard let googleUser = try? userInfoResponse.content.decode(GoogleUserInfo.self) else {
            return req.redirect(to: "/login?error=oauth_userinfo_failed")
        }

        // Find or create user
        let existingAccount = try await Account.query(on: req.db)
            .filter(\.$providerId == "google")
            .filter(\.$accountId == googleUser.id)
            .with(\.$user)
            .first()

        let user: User
        if let existingAccount = existingAccount {
            // Existing Google account — update tokens
            existingAccount.accessToken = tokens.access_token
            try await existingAccount.save(on: req.db)
            user = existingAccount.user
        } else {
            // Check if user exists with this email
            if let existingUser = try await User.query(on: req.db)
                .filter(\.$email == googleUser.email)
                .first()
            {
                // Link Google account to existing user
                let account = Account()
                account.id = UUID().uuidString
                account.$user.id = existingUser.id!
                account.accountId = googleUser.id
                account.providerId = "google"
                account.accessToken = tokens.access_token
                try await account.save(on: req.db)
                user = existingUser
            } else {
                // Create new user + account
                let newUser = User(
                    id: UUID().uuidString,
                    email: googleUser.email,
                    name: googleUser.name,
                    emailVerified: true,
                    image: googleUser.picture
                )
                try await newUser.save(on: req.db)

                let account = Account()
                account.id = UUID().uuidString
                account.$user.id = newUser.id!
                account.accountId = googleUser.id
                account.providerId = "google"
                account.accessToken = tokens.access_token
                try await account.save(on: req.db)
                user = newUser
            }
        }

        // Clear state cookie and create session
        let response = try await createSession(for: user, on: req)
        response.cookies["oauth_state"] = .expired
        return response
    }

    // MARK: - Helpers

    private func createSession(for user: User, on req: Request) async throws -> Response {
        let token = generateSessionToken()
        let expiresAt = Date().addingTimeInterval(60 * 60 * 24 * 30) // 30 days

        let session = Session(
            id: UUID().uuidString,
            userID: user.id!,
            token: token,
            expiresAt: expiresAt,
            ipAddress: req.peerAddress?.description,
            userAgent: req.headers.first(name: .userAgent)
        )
        try await session.save(on: req.db)

        // Check if user has any workspaces — if not, redirect to onboarding
        let membershipCount = try await WorkspaceMember.query(on: req.db)
            .filter(\.$userId == user.id!)
            .count()

        let redirectTo = membershipCount > 0 ? "/workspaces" : "/onboarding"

        let response = req.redirect(to: redirectTo)
        response.cookies["locker_session"] = HTTPCookies.Value(
            string: token,
            expires: expiresAt,
            maxAge: 60 * 60 * 24 * 30,
            isHTTPOnly: true,
            sameSite: .lax
        )
        return response
    }

    private func generateSessionToken() -> String {
        let bytes = [UInt8].random(count: 32)
        return bytes.map { String(format: "%02x", $0) }.joined()
    }
}
