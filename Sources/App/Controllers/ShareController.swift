import Vapor
import Fluent
import LockerDatabase
import LockerCore
import LockerStorage

struct ShareController: RouteCollection {
    func boot(routes: RoutesBuilder) throws {
        // Workspace-scoped management routes (authenticated)
        let workspace = routes.grouped(":slug").grouped(WorkspaceMiddleware())
        workspace.get("shares", use: listShares)
        workspace.post("shares", use: createShare)
        workspace.post("shares", ":shareId", "revoke", use: revokeShare)
        workspace.post("shares", ":shareId", "delete", use: deleteShare)

        // Public share access (no auth required)
        let publicRoutes = routes.grouped("")
        publicRoutes.get("shared", ":token", use: accessShare)
        publicRoutes.post("shared", ":token", use: accessShareWithPassword)
        publicRoutes.get("shared", ":token", "download", use: downloadSharedFile)
        publicRoutes.get("shared", ":token", "download", ":fileId", use: downloadSharedFile)
        publicRoutes.get("shared", ":token", "folder", ":folderId", use: browseSharedFolder)
    }

    // MARK: - List Shares

    struct ShareListContext: Encodable {
        let title: String
        let user: AuthenticatedUser
        let workspace: WorkspaceController.WorkspaceItem
        let shares: [ShareEntry]
    }

    struct ShareEntry: Encodable {
        let id: String
        let token: String
        let access: String
        let itemName: String
        let itemType: String
        let hasPassword: Bool
        let downloadCount: Int
        let maxDownloads: Int?
        let isActive: Bool
        let expiresAt: String?
        let createdAt: String
    }

    @Sendable
    func listShares(req: Request) async throws -> View {
        let ctx = try req.workspaceContext
        let user = try req.authenticatedUser

        let links = try await ShareLink.query(on: req.db)
            .filter(\.$workspaceId == ctx.workspace.id!)
            .sort(\.$createdAt, .descending)
            .all()

        var entries: [ShareEntry] = []
        for link in links {
            var itemName = "Unknown"
            var itemType = "file"

            if let fileId = link.fileId {
                if let file = try await FileModel.query(on: req.db).filter(\.$id == fileId).first() {
                    itemName = file.name
                } else { itemName = "Deleted file" }
            } else if let folderId = link.folderId {
                if let folder = try await Folder.query(on: req.db).filter(\.$id == folderId).first() {
                    itemName = folder.name
                    itemType = "folder"
                } else { itemName = "Deleted folder"; itemType = "folder" }
            }

            entries.append(ShareEntry(
                id: link.id!.uuidString,
                token: link.token,
                access: link.access,
                itemName: itemName,
                itemType: itemType,
                hasPassword: link.hasPassword,
                downloadCount: link.downloadCount,
                maxDownloads: link.maxDownloads,
                isActive: link.isActive,
                expiresAt: link.expiresAt?.formatted(.iso8601),
                createdAt: link.createdAt?.formatted(.iso8601) ?? ""
            ))
        }

        let wsItem = WorkspaceController.WorkspaceItem(
            id: ctx.workspace.id!.uuidString, name: ctx.workspace.name,
            slug: ctx.workspace.slug, role: ctx.membership.role,
            storageUsed: ctx.workspace.storageUsed, storageLimit: ctx.workspace.storageLimit
        )

        return try await req.view.render("pages/shares", ShareListContext(
            title: "Share Links", user: user, workspace: wsItem, shares: entries
        ))
    }

    // MARK: - Create Share

    struct CreateShareRequest: Content {
        let fileId: UUID?
        let folderId: UUID?
        let access: String?
        let password: String?
        let expiresInDays: Int?
        let maxDownloads: Int?
    }

    @Sendable
    func createShare(req: Request) async throws -> Response {
        let ctx = try req.workspaceContext
        let user = try req.authenticatedUser
        let input = try req.content.decode(CreateShareRequest.self)

        guard input.fileId != nil || input.folderId != nil else {
            throw Abort(.badRequest, reason: "Must specify fileId or folderId")
        }

        // Validate ownership
        if let fileId = input.fileId {
            guard try await FileModel.query(on: req.db)
                .filter(\.$id == fileId)
                .filter(\.$workspaceId == ctx.workspace.id!)
                .first() != nil
            else { throw Abort(.notFound, reason: "File not found") }
        }
        if let folderId = input.folderId {
            guard try await Folder.query(on: req.db)
                .filter(\.$id == folderId)
                .filter(\.$workspaceId == ctx.workspace.id!)
                .first() != nil
            else { throw Abort(.notFound, reason: "Folder not found") }
        }

        let token = generateSecureToken(length: Constants.shareTokenLength)
        var passwordHash: String? = nil
        if let pw = input.password, !pw.isEmpty {
            passwordHash = try Bcrypt.hash(pw)
        }

        let expiresAt: Date? = input.expiresInDays.map {
            Date().addingTimeInterval(Double($0) * 86400)
        }

        let link = ShareLink(
            workspaceId: ctx.workspace.id!,
            userId: user.id,
            fileId: input.fileId,
            folderId: input.folderId,
            token: token,
            access: input.access ?? "view",
            hasPassword: passwordHash != nil,
            passwordHash: passwordHash,
            expiresAt: expiresAt,
            maxDownloads: input.maxDownloads
        )
        try await link.save(on: req.db)

        return req.redirect(to: "/\(ctx.workspace.slug)/shares")
    }

    // MARK: - Revoke / Delete

    @Sendable
    func revokeShare(req: Request) async throws -> Response {
        let ctx = try req.workspaceContext
        guard let shareId = req.parameters.get("shareId", as: UUID.self) else { throw Abort(.badRequest) }

        guard let link = try await ShareLink.query(on: req.db)
            .filter(\.$id == shareId)
            .filter(\.$workspaceId == ctx.workspace.id!)
            .first()
        else { throw Abort(.notFound) }

        link.isActive = false
        try await link.save(on: req.db)

        return req.redirect(to: "/\(ctx.workspace.slug)/shares")
    }

    @Sendable
    func deleteShare(req: Request) async throws -> Response {
        let ctx = try req.workspaceContext
        guard let shareId = req.parameters.get("shareId", as: UUID.self) else { throw Abort(.badRequest) }

        try await ShareLink.query(on: req.db)
            .filter(\.$id == shareId)
            .filter(\.$workspaceId == ctx.workspace.id!)
            .delete()

        return req.redirect(to: "/\(ctx.workspace.slug)/shares")
    }

    // MARK: - Public Access

    struct PublicShareContext: Encodable {
        let title: String
        let token: String
        let error: String?
        let requiresPassword: Bool
        let item: SharedItem?
        let access: String?
    }

    struct SharedItem: Encodable {
        let type: String
        let name: String
        let size: String?
        let mimeType: String?
        let files: [SharedFileEntry]?
    }

    struct SharedFileEntry: Encodable {
        let id: String
        let name: String
        let size: String
        let mimeType: String
    }

    @Sendable
    func accessShare(req: Request) async throws -> View {
        guard let token = req.parameters.get("token") else { throw Abort(.badRequest) }
        let context = try await resolveShareContext(token: token, password: nil, on: req)
        return try await req.view.render("pages/shared", context)
    }

    @Sendable
    func accessShareWithPassword(req: Request) async throws -> View {
        guard let token = req.parameters.get("token") else { throw Abort(.badRequest) }

        struct PasswordForm: Content { let password: String }
        let form = try req.content.decode(PasswordForm.self)

        let context = try await resolveShareContext(token: token, password: form.password, on: req)
        return try await req.view.render("pages/shared", context)
    }

    private func resolveShareContext(token: String, password: String?, on req: Request) async throws -> PublicShareContext {
        guard let link = try await ShareLink.query(on: req.db)
            .filter(\.$token == token)
            .first()
        else {
            return PublicShareContext(title: "Not Found", token: token, error: "Link not found or has been revoked", requiresPassword: false, item: nil, access: nil)
        }

        if !link.isActive {
            return PublicShareContext(title: "Revoked", token: token, error: "This link has been revoked", requiresPassword: false, item: nil, access: nil)
        }

        if let expiresAt = link.expiresAt, expiresAt < Date() {
            return PublicShareContext(title: "Expired", token: token, error: "This link has expired", requiresPassword: false, item: nil, access: nil)
        }

        if link.hasPassword {
            guard let pw = password else {
                return PublicShareContext(title: "Password Required", token: token, error: nil, requiresPassword: true, item: nil, access: nil)
            }
            guard let hash = link.passwordHash, (try? Bcrypt.verify(pw, created: hash)) == true else {
                return PublicShareContext(title: "Password Required", token: token, error: "Incorrect password", requiresPassword: true, item: nil, access: nil)
            }
        }

        // Resolve shared item
        var sharedItem: SharedItem? = nil

        if let fileId = link.fileId {
            if let file = try await FileModel.query(on: req.db).filter(\.$id == fileId).first() {
                sharedItem = SharedItem(type: "file", name: file.name, size: formatFileSize(file.size), mimeType: file.mimeType, files: nil)
            }
        } else if let folderId = link.folderId {
            if let folder = try await Folder.query(on: req.db).filter(\.$id == folderId).first() {
                let folderFiles = try await FileModel.query(on: req.db)
                    .filter(\.$folderId == folderId)
                    .filter(\.$status == "ready")
                    .sort(\.$name)
                    .all()
                let entries = folderFiles.map { f in
                    SharedFileEntry(id: f.id!.uuidString, name: f.name, size: formatFileSize(f.size), mimeType: f.mimeType)
                }
                sharedItem = SharedItem(type: "folder", name: folder.name, size: nil, mimeType: nil, files: entries)
            }
        }

        // Update last accessed
        link.lastAccessedAt = Date()
        try? await link.save(on: req.db)

        return PublicShareContext(title: sharedItem?.name ?? "Shared", token: token, error: nil, requiresPassword: false, item: sharedItem, access: link.access)
    }

    // MARK: - Browse Shared Folder

    struct BrowseFolderContext: Encodable {
        let title: String
        let token: String
        let folderName: String
        let access: String
        let breadcrumbs: [BreadcrumbInfo]
        let subfolders: [SubfolderInfo]
        let files: [SharedFileEntry]
    }

    struct BreadcrumbInfo: Encodable {
        let id: String
        let name: String
    }

    struct SubfolderInfo: Encodable {
        let id: String
        let name: String
    }

    @Sendable
    func browseSharedFolder(req: Request) async throws -> View {
        guard let token = req.parameters.get("token"),
              let folderId = req.parameters.get("folderId", as: UUID.self)
        else { throw Abort(.badRequest) }

        guard let link = try await ShareLink.query(on: req.db)
            .filter(\.$token == token)
            .filter(\.$isActive == true)
            .first(),
              let sharedFolderId = link.folderId
        else { throw Abort(.notFound) }

        // Verify the requested folder is a descendant of the shared folder
        guard try await isDescendantFolder(folderId, of: sharedFolderId, on: req.db) else {
            throw Abort(.forbidden, reason: "Folder not accessible via this share link")
        }

        guard let folder = try await Folder.find(folderId, on: req.db) else {
            throw Abort(.notFound)
        }

        // Get subfolders
        let subfolders = try await Folder.query(on: req.db)
            .filter(\.$parentId == folderId)
            .filter(\.$workspaceId == link.workspaceId)
            .sort(\.$name)
            .all()
            .map { SubfolderInfo(id: $0.id!.uuidString, name: $0.name) }

        // Get files
        let files = try await FileModel.query(on: req.db)
            .filter(\.$folderId == folderId)
            .filter(\.$status == "ready")
            .sort(\.$name)
            .all()
            .map { SharedFileEntry(id: $0.id!.uuidString, name: $0.name, size: formatFileSize($0.size), mimeType: $0.mimeType) }

        // Build breadcrumbs from shared root to current folder
        let breadcrumbs = try await buildSharedBreadcrumbs(from: sharedFolderId, to: folderId, on: req.db)

        return try await req.view.render("pages/shared-folder", BrowseFolderContext(
            title: folder.name, token: token, folderName: folder.name,
            access: link.access, breadcrumbs: breadcrumbs,
            subfolders: subfolders, files: files
        ))
    }

    /// Check if `childId` is a descendant of `parentId` by walking up the tree.
    private func isDescendantFolder(_ childId: UUID, of parentId: UUID, on db: Database) async throws -> Bool {
        if childId == parentId { return true }
        var currentId: UUID? = childId
        while let cid = currentId {
            guard let folder = try await Folder.find(cid, on: db) else { return false }
            if folder.parentId == parentId { return true }
            currentId = folder.parentId
        }
        return false
    }

    private func buildSharedBreadcrumbs(from rootId: UUID, to targetId: UUID, on db: Database) async throws -> [BreadcrumbInfo] {
        var crumbs: [BreadcrumbInfo] = []
        var currentId: UUID? = targetId
        while let cid = currentId, cid != rootId {
            guard let folder = try await Folder.find(cid, on: db) else { break }
            crumbs.insert(BreadcrumbInfo(id: folder.id!.uuidString, name: folder.name), at: 0)
            currentId = folder.parentId
        }
        return crumbs
    }

    // MARK: - Download

    @Sendable
    func downloadSharedFile(req: Request) async throws -> Response {
        guard let token = req.parameters.get("token") else { throw Abort(.badRequest) }
        let specificFileId = req.parameters.get("fileId", as: UUID.self)

        guard let link = try await ShareLink.query(on: req.db)
            .filter(\.$token == token)
            .filter(\.$isActive == true)
            .first()
        else { throw Abort(.notFound) }

        guard link.access == "download" else { throw Abort(.forbidden, reason: "Download not allowed") }

        if let expiresAt = link.expiresAt, expiresAt < Date() {
            throw Abort(.gone, reason: "Link expired")
        }
        if let max = link.maxDownloads, link.downloadCount >= max {
            throw Abort(.gone, reason: "Download limit reached")
        }

        // Determine which file to download
        let file: FileModel
        if let fileId = link.fileId {
            guard let f = try await FileModel.query(on: req.db).filter(\.$id == fileId).filter(\.$status == "ready").first() else {
                throw Abort(.notFound)
            }
            file = f
        } else if let folderId = link.folderId {
            guard let fid = specificFileId else { throw Abort(.badRequest, reason: "Specify a file to download") }
            guard let f = try await FileModel.query(on: req.db)
                .filter(\.$id == fid)
                .filter(\.$folderId == folderId)
                .filter(\.$status == "ready")
                .first()
            else { throw Abort(.notFound) }
            file = f
        } else {
            throw Abort(.notFound)
        }

        // Download from storage
        let storage = resolveStorage(for: req)
        let result = try await storage.download(path: file.storagePath)

        // Increment download count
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
