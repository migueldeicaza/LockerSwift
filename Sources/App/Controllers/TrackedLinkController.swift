import Vapor
import Fluent
import LockerDatabase
import LockerCore
import LockerStorage

struct TrackedLinkController: RouteCollection {
    func boot(routes: RoutesBuilder) throws {
        let workspace = routes.grouped(":slug").grouped(WorkspaceMiddleware())
        workspace.get("tracked-links", use: listTrackedLinks)
        workspace.post("tracked-links", use: createTrackedLink)
        workspace.get("tracked-links", ":linkId", "analytics", use: analyticsPage)
        workspace.post("tracked-links", ":linkId", "revoke", use: revokeTrackedLink)
        workspace.post("tracked-links", ":linkId", "delete", use: deleteTrackedLink)

        // Public tracked link access
        let pub = routes.grouped("")
        pub.get("t", ":token", use: accessTrackedLink)
        pub.post("t", ":token", use: accessTrackedLinkWithPassword)
        pub.get("t", ":token", "download", use: downloadTrackedFile)
        pub.get("t", ":token", "download", ":fileId", use: downloadTrackedFile)
    }

    // MARK: - List

    struct TrackedLinksContext: Encodable {
        let title: String
        let user: AuthenticatedUser
        let workspace: WorkspaceController.WorkspaceItem
        let links: [TrackedLinkEntry]
    }

    struct TrackedLinkEntry: Encodable {
        let id: String
        let token: String
        let name: String
        let itemName: String
        let access: String
        let viewCount: Int
        let downloadCount: Int
        let maxViews: Int?
        let isActive: Bool
        let createdAt: String
    }

    @Sendable
    func listTrackedLinks(req: Request) async throws -> View {
        let ctx = try req.workspaceContext
        let user = try req.authenticatedUser

        let links = try await TrackedLink.query(on: req.db)
            .filter(\.$workspaceId == ctx.workspace.id!)
            .sort(\.$createdAt, .descending)
            .all()

        var entries: [TrackedLinkEntry] = []
        for link in links {
            var itemName = "Unknown"
            if let fileId = link.fileId {
                itemName = try await FileModel.find(fileId, on: req.db)?.name ?? "Deleted file"
            } else if let folderId = link.folderId {
                itemName = try await Folder.find(folderId, on: req.db)?.name ?? "Deleted folder"
            }
            entries.append(TrackedLinkEntry(
                id: link.id!.uuidString, token: link.token, name: link.name,
                itemName: itemName, access: link.access,
                viewCount: link.viewCount, downloadCount: link.downloadCount,
                maxViews: link.maxViews, isActive: link.isActive,
                createdAt: link.createdAt?.formatted(.iso8601) ?? ""
            ))
        }

        let wsItem = WorkspaceController.WorkspaceItem(
            id: ctx.workspace.id!.uuidString, name: ctx.workspace.name,
            slug: ctx.workspace.slug, role: ctx.membership.role,
            storageUsed: ctx.workspace.storageUsed, storageLimit: ctx.workspace.storageLimit
        )

        return try await req.view.render("pages/tracked-links", TrackedLinksContext(
            title: "Tracked Links", user: user, workspace: wsItem, links: entries
        ))
    }

    // MARK: - Create

    struct CreateTrackedLinkRequest: Content {
        let fileId: UUID?
        let folderId: UUID?
        let name: String
        let access: String?
        let password: String?
        let requireEmail: Bool?
        let maxViews: Int?
        let expiresInDays: Int?
    }

    @Sendable
    func createTrackedLink(req: Request) async throws -> Response {
        let ctx = try req.workspaceContext
        let user = try req.authenticatedUser
        let input = try req.content.decode(CreateTrackedLinkRequest.self)

        guard input.fileId != nil || input.folderId != nil else {
            throw Abort(.badRequest, reason: "Must specify fileId or folderId")
        }

        let token = generateSecureToken(length: Constants.trackedLinkTokenLength)
        var passwordHash: String? = nil
        if let pw = input.password, !pw.isEmpty {
            passwordHash = try Bcrypt.hash(pw)
        }

        let link = TrackedLink(
            workspaceId: ctx.workspace.id!,
            userId: user.id,
            fileId: input.fileId,
            folderId: input.folderId,
            token: token,
            name: input.name,
            access: input.access ?? "view",
            hasPassword: passwordHash != nil,
            passwordHash: passwordHash,
            requireEmail: input.requireEmail ?? false,
            expiresAt: input.expiresInDays.map { Date().addingTimeInterval(Double($0) * 86400) },
            maxViews: input.maxViews
        )
        try await link.save(on: req.db)

        return req.redirect(to: "/\(ctx.workspace.slug)/tracked-links")
    }

    // MARK: - Analytics

    struct AnalyticsContext: Encodable {
        let title: String
        let user: AuthenticatedUser
        let workspace: WorkspaceController.WorkspaceItem
        let link: TrackedLinkEntry
        let events: [EventEntry]
        let totalViews: Int
        let totalDownloads: Int
        let uniqueVisitors: Int
        let topCountries: [CountryStat]
        let topBrowsers: [BrowserStat]
    }

    struct EventEntry: Encodable {
        let eventType: String
        let timestamp: String
        let ipAddress: String?
        let country: String?
        let city: String?
        let browser: String?
        let os: String?
        let deviceType: String?
        let referrer: String?
    }

    struct CountryStat: Encodable {
        let country: String
        let count: Int
    }

    struct BrowserStat: Encodable {
        let browser: String
        let count: Int
    }

    @Sendable
    func analyticsPage(req: Request) async throws -> View {
        let ctx = try req.workspaceContext
        let user = try req.authenticatedUser
        guard let linkId = req.parameters.get("linkId", as: UUID.self) else { throw Abort(.badRequest) }

        guard let link = try await TrackedLink.query(on: req.db)
            .filter(\.$id == linkId)
            .filter(\.$workspaceId == ctx.workspace.id!)
            .first()
        else { throw Abort(.notFound) }

        let events = try await TrackedLinkEvent.query(on: req.db)
            .filter(\.$trackedLinkId == linkId)
            .sort(\.$timestamp, .descending)
            .range(..<100)
            .all()

        let eventEntries = events.map { e in
            EventEntry(
                eventType: e.eventType,
                timestamp: e.timestamp.formatted(.iso8601),
                ipAddress: e.ipAddress, country: e.country, city: e.city,
                browser: e.browser, os: e.os, deviceType: e.deviceType,
                referrer: e.referrer
            )
        }

        // Compute stats
        let allEvents = try await TrackedLinkEvent.query(on: req.db)
            .filter(\.$trackedLinkId == linkId)
            .all()

        let totalViews = allEvents.filter { $0.eventType == "view" }.count
        let totalDownloads = allEvents.filter { $0.eventType == "download" }.count
        let uniqueVisitors = Set(allEvents.compactMap(\.visitorId)).count

        // Top countries
        var countryCounts: [String: Int] = [:]
        for e in allEvents {
            if let c = e.country { countryCounts[c, default: 0] += 1 }
        }
        let topCountries = countryCounts.sorted { $0.value > $1.value }.prefix(10)
            .map { CountryStat(country: $0.key, count: $0.value) }

        // Top browsers
        var browserCounts: [String: Int] = [:]
        for e in allEvents {
            if let b = e.browser { browserCounts[b, default: 0] += 1 }
        }
        let topBrowsers = browserCounts.sorted { $0.value > $1.value }.prefix(10)
            .map { BrowserStat(browser: $0.key, count: $0.value) }

        var itemName = "Unknown"
        if let fid = link.fileId { itemName = try await FileModel.find(fid, on: req.db)?.name ?? "Deleted" }
        else if let fid = link.folderId { itemName = try await Folder.find(fid, on: req.db)?.name ?? "Deleted" }

        let linkEntry = TrackedLinkEntry(
            id: link.id!.uuidString, token: link.token, name: link.name,
            itemName: itemName, access: link.access,
            viewCount: link.viewCount, downloadCount: link.downloadCount,
            maxViews: link.maxViews, isActive: link.isActive,
            createdAt: link.createdAt?.formatted(.iso8601) ?? ""
        )

        let wsItem = WorkspaceController.WorkspaceItem(
            id: ctx.workspace.id!.uuidString, name: ctx.workspace.name,
            slug: ctx.workspace.slug, role: ctx.membership.role,
            storageUsed: ctx.workspace.storageUsed, storageLimit: ctx.workspace.storageLimit
        )

        return try await req.view.render("pages/tracked-link-analytics", AnalyticsContext(
            title: "Analytics - \(link.name)", user: user, workspace: wsItem,
            link: linkEntry, events: eventEntries,
            totalViews: totalViews, totalDownloads: totalDownloads,
            uniqueVisitors: uniqueVisitors,
            topCountries: topCountries, topBrowsers: topBrowsers
        ))
    }

    // MARK: - Revoke / Delete

    @Sendable
    func revokeTrackedLink(req: Request) async throws -> Response {
        let ctx = try req.workspaceContext
        guard let linkId = req.parameters.get("linkId", as: UUID.self) else { throw Abort(.badRequest) }
        guard let link = try await TrackedLink.query(on: req.db)
            .filter(\.$id == linkId).filter(\.$workspaceId == ctx.workspace.id!).first()
        else { throw Abort(.notFound) }
        link.isActive = false
        try await link.save(on: req.db)
        return req.redirect(to: "/\(ctx.workspace.slug)/tracked-links")
    }

    @Sendable
    func deleteTrackedLink(req: Request) async throws -> Response {
        let ctx = try req.workspaceContext
        guard let linkId = req.parameters.get("linkId", as: UUID.self) else { throw Abort(.badRequest) }
        try await TrackedLink.query(on: req.db)
            .filter(\.$id == linkId).filter(\.$workspaceId == ctx.workspace.id!).delete()
        return req.redirect(to: "/\(ctx.workspace.slug)/tracked-links")
    }

    // MARK: - Public Access

    @Sendable
    func accessTrackedLink(req: Request) async throws -> View {
        guard let token = req.parameters.get("token") else { throw Abort(.badRequest) }
        return try await renderTrackedPage(token: token, password: nil, req: req)
    }

    @Sendable
    func accessTrackedLinkWithPassword(req: Request) async throws -> View {
        guard let token = req.parameters.get("token") else { throw Abort(.badRequest) }
        struct PwForm: Content { let password: String }
        let form = try req.content.decode(PwForm.self)
        return try await renderTrackedPage(token: token, password: form.password, req: req)
    }

    private func renderTrackedPage(token: String, password: String?, req: Request) async throws -> View {
        guard let link = try await TrackedLink.query(on: req.db)
            .filter(\.$token == token).first()
        else {
            return try await req.view.render("pages/shared", ShareController.PublicShareContext(
                title: "Not Found", token: token, error: "Link not found", requiresPassword: false, item: nil, access: nil
            ))
        }

        if !link.isActive {
            return try await req.view.render("pages/shared", ShareController.PublicShareContext(
                title: "Revoked", token: token, error: "This link has been revoked", requiresPassword: false, item: nil, access: nil
            ))
        }

        if let exp = link.expiresAt, exp < Date() {
            return try await req.view.render("pages/shared", ShareController.PublicShareContext(
                title: "Expired", token: token, error: "This link has expired", requiresPassword: false, item: nil, access: nil
            ))
        }

        if let max = link.maxViews, link.viewCount >= max {
            return try await req.view.render("pages/shared", ShareController.PublicShareContext(
                title: "Limit", token: token, error: "View limit reached", requiresPassword: false, item: nil, access: nil
            ))
        }

        if link.hasPassword {
            guard let pw = password else {
                return try await req.view.render("pages/shared", ShareController.PublicShareContext(
                    title: "Password Required", token: token, error: nil, requiresPassword: true, item: nil, access: nil
                ))
            }
            guard let hash = link.passwordHash, (try? Bcrypt.verify(pw, created: hash)) == true else {
                return try await req.view.render("pages/shared", ShareController.PublicShareContext(
                    title: "Password Required", token: token, error: "Incorrect password", requiresPassword: true, item: nil, access: nil
                ))
            }
        }

        // Record view event
        let event = TrackedLinkEvent()
        event.id = UUID()
        event.trackedLinkId = link.id!
        event.eventType = "view"
        event.timestamp = Date()
        event.ipAddress = req.peerAddress?.description
        event.userAgent = req.headers.first(name: .userAgent)
        event.referrer = req.headers.first(name: .referer)
        event.visitorId = req.peerAddress?.description // simplified visitor ID
        // Parse UTM from query
        event.utmSource = req.query[String.self, at: "utm_source"]
        event.utmMedium = req.query[String.self, at: "utm_medium"]
        event.utmCampaign = req.query[String.self, at: "utm_campaign"]
        try? await event.save(on: req.db)

        // Update counters
        link.viewCount += 1
        link.lastAccessedAt = Date()
        try? await link.save(on: req.db)

        // Resolve item (reuse shared template)
        var sharedItem: ShareController.SharedItem? = nil
        if let fileId = link.fileId {
            if let file = try await FileModel.find(fileId, on: req.db) {
                sharedItem = ShareController.SharedItem(type: "file", name: file.name, size: formatFileSize(file.size), mimeType: file.mimeType, files: nil)
            }
        } else if let folderId = link.folderId {
            if let folder = try await Folder.find(folderId, on: req.db) {
                let files = try await FileModel.query(on: req.db)
                    .filter(\.$folderId == folderId).filter(\.$status == "ready").sort(\.$name).all()
                let entries = files.map { f in
                    ShareController.SharedFileEntry(id: f.id!.uuidString, name: f.name, size: formatFileSize(f.size), mimeType: f.mimeType)
                }
                sharedItem = ShareController.SharedItem(type: "folder", name: folder.name, size: nil, mimeType: nil, files: entries)
            }
        }

        // Reuse the shared template — tracked links look the same to visitors
        return try await req.view.render("pages/shared", ShareController.PublicShareContext(
            title: sharedItem?.name ?? "Shared", token: token, error: nil,
            requiresPassword: false, item: sharedItem, access: link.access
        ))
    }

    // MARK: - Download

    @Sendable
    func downloadTrackedFile(req: Request) async throws -> Response {
        guard let token = req.parameters.get("token") else { throw Abort(.badRequest) }
        let specificFileId = req.parameters.get("fileId", as: UUID.self)

        guard let link = try await TrackedLink.query(on: req.db)
            .filter(\.$token == token).filter(\.$isActive == true).first()
        else { throw Abort(.notFound) }

        guard link.access == "download" else { throw Abort(.forbidden) }

        let file: FileModel
        if let fileId = link.fileId {
            guard let f = try await FileModel.find(fileId, on: req.db), f.status == "ready" else { throw Abort(.notFound) }
            file = f
        } else if let folderId = link.folderId {
            guard let fid = specificFileId else { throw Abort(.badRequest) }
            guard let f = try await FileModel.query(on: req.db)
                .filter(\.$id == fid).filter(\.$folderId == folderId).filter(\.$status == "ready").first()
            else { throw Abort(.notFound) }
            file = f
        } else { throw Abort(.notFound) }

        let storage = try await resolveStorageForFile(configId: file.storageConfigId, on: req.db)
        let result = try await storage.download(path: file.storagePath)

        // Record download event
        let event = TrackedLinkEvent()
        event.id = UUID()
        event.trackedLinkId = link.id!
        event.eventType = "download"
        event.timestamp = Date()
        event.ipAddress = req.peerAddress?.description
        event.userAgent = req.headers.first(name: .userAgent)
        event.visitorId = req.peerAddress?.description
        try? await event.save(on: req.db)

        link.downloadCount += 1
        link.lastAccessedAt = Date()
        try? await link.save(on: req.db)

        var headers = HTTPHeaders()
        headers.add(name: .contentType, value: file.mimeType)
        headers.add(name: .contentDisposition, value: "attachment; filename=\"\(file.name)\"")
        headers.add(name: .contentLength, value: String(result.size))
        return Response(status: .ok, headers: headers, body: .init(data: result.data))
    }
}
