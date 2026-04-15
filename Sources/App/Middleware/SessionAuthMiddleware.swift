import Vapor
import Fluent
import LockerDatabase

struct AuthenticatedUser: Content, Sendable {
    let id: String
    let email: String
    let name: String?
    let image: String?
}

struct SessionAuthMiddleware: AsyncMiddleware {
    func respond(to request: Request, chainingTo next: AsyncResponder) async throws -> Response {
        // Check for session token in cookie
        guard let token = request.cookies["locker_session"]?.string else {
            return request.redirect(to: "/login")
        }

        // Look up session in database
        guard let session = try await Session.query(on: request.db)
            .filter(\.$token == token)
            .filter(\.$expiresAt > Date())
            .with(\.$user)
            .first()
        else {
            // Invalid or expired session — clear cookie and redirect
            let response = request.redirect(to: "/login")
            response.cookies["locker_session"] = .expired
            return response
        }

        // Store authenticated user in request storage
        let authedUser = AuthenticatedUser(
            id: session.user.id!,
            email: session.user.email,
            name: session.user.name,
            image: session.user.image
        )
        request.storage[AuthenticatedUserKey.self] = authedUser

        return try await next.respond(to: request)
    }
}

// MARK: - Request Storage Key

struct AuthenticatedUserKey: StorageKey {
    typealias Value = AuthenticatedUser
}

extension Request {
    var authenticatedUser: AuthenticatedUser {
        get throws {
            guard let user = storage[AuthenticatedUserKey.self] else {
                throw Abort(.unauthorized, reason: "Not authenticated")
            }
            return user
        }
    }
}
