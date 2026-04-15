import Vapor
import Fluent
import LockerDatabase

struct NotificationController: RouteCollection {
    func boot(routes: RoutesBuilder) throws {
        routes.get("notifications", use: listNotifications)
        routes.post("notifications", ":notifId", "read", use: markRead)
        routes.post("notifications", "read-all", use: markAllRead)
    }

    // MARK: - List

    struct NotificationsContext: Encodable {
        let title: String
        let user: AuthenticatedUser
        let notifications: [NotificationEntry]
    }

    struct NotificationEntry: Encodable {
        let id: String
        let type: String
        let title: String
        let body: String?
        let actionUrl: String?
        let read: Bool
        let createdAt: String
    }

    @Sendable
    func listNotifications(req: Request) async throws -> View {
        let user = try req.authenticatedUser

        let notifs = try await Notification.query(on: req.db)
            .filter(\.$userId == user.id)
            .sort(\.$createdAt, .descending)
            .range(..<50)
            .all()

        let entries = notifs.map { n in
            NotificationEntry(
                id: n.id!.uuidString,
                type: n.type,
                title: n.title,
                body: n.body,
                actionUrl: n.actionUrl,
                read: n.read,
                createdAt: n.createdAt?.formatted(.iso8601) ?? ""
            )
        }

        return try await req.view.render("pages/notifications", NotificationsContext(
            title: "Notifications",
            user: user,
            notifications: entries
        ))
    }

    // MARK: - Mark Read

    @Sendable
    func markRead(req: Request) async throws -> Response {
        let user = try req.authenticatedUser
        guard let notifId = req.parameters.get("notifId", as: UUID.self) else {
            throw Abort(.badRequest)
        }

        guard let notif = try await Notification.query(on: req.db)
            .filter(\.$id == notifId)
            .filter(\.$userId == user.id)
            .first()
        else { throw Abort(.notFound) }

        notif.read = true
        try await notif.save(on: req.db)

        return req.redirect(to: "/notifications")
    }

    // MARK: - Mark All Read

    @Sendable
    func markAllRead(req: Request) async throws -> Response {
        let user = try req.authenticatedUser

        let unread = try await Notification.query(on: req.db)
            .filter(\.$userId == user.id)
            .filter(\.$read == false)
            .all()

        for n in unread {
            n.read = true
            try await n.save(on: req.db)
        }

        return req.redirect(to: "/notifications")
    }
}
