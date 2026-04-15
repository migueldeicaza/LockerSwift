import Vapor
import Fluent
import LockerDatabase
import LockerCore
import LockerStorage

struct UploadLinkController: RouteCollection {
    func boot(routes: RoutesBuilder) throws {
        // Workspace-scoped management (authenticated)
        let workspace = routes.grouped(":slug").grouped(WorkspaceMiddleware())
        workspace.get("upload-links", use: listUploadLinks)
        workspace.post("upload-links", use: createUploadLink)
        workspace.post("upload-links", ":linkId", "revoke", use: revokeUploadLink)
        workspace.post("upload-links", ":linkId", "delete", use: deleteUploadLink)

        // Public upload page (no auth)
        let publicRoutes = routes.grouped("")
        publicRoutes.get("upload", ":token", use: uploadPage)
        publicRoutes.post("upload", ":token", use: uploadPageWithPassword)
        publicRoutes.on(.POST, "upload", ":token", "submit", body: .collect(maxSize: "110mb"), use: handlePublicUpload)
    }

    // MARK: - List

    struct UploadLinkListContext: Encodable {
        let title: String
        let user: AuthenticatedUser
        let workspace: WorkspaceController.WorkspaceItem
        let links: [UploadLinkEntry]
    }

    struct UploadLinkEntry: Encodable {
        let id: String
        let token: String
        let name: String
        let folderName: String?
        let maxFiles: Int?
        let filesUploaded: Int
        let hasPassword: Bool
        let isActive: Bool
        let expiresAt: String?
        let createdAt: String
    }

    @Sendable
    func listUploadLinks(req: Request) async throws -> View {
        let ctx = try req.workspaceContext
        let user = try req.authenticatedUser

        let links = try await UploadLink.query(on: req.db)
            .filter(\.$workspaceId == ctx.workspace.id!)
            .sort(\.$createdAt, .descending)
            .all()

        var entries: [UploadLinkEntry] = []
        for link in links {
            var folderName: String? = nil
            if let folderId = link.folderId {
                folderName = try await Folder.query(on: req.db).filter(\.$id == folderId).first()?.name
            }
            entries.append(UploadLinkEntry(
                id: link.id!.uuidString, token: link.token, name: link.name,
                folderName: folderName, maxFiles: link.maxFiles,
                filesUploaded: link.filesUploaded, hasPassword: link.hasPassword,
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

        return try await req.view.render("pages/upload-links", UploadLinkListContext(
            title: "Upload Links", user: user, workspace: wsItem, links: entries
        ))
    }

    // MARK: - Create

    struct CreateUploadLinkRequest: Content {
        let name: String
        let folderId: UUID?
        let maxFiles: Int?
        let password: String?
        let expiresInDays: Int?
    }

    @Sendable
    func createUploadLink(req: Request) async throws -> Response {
        let ctx = try req.workspaceContext
        let user = try req.authenticatedUser
        let input = try req.content.decode(CreateUploadLinkRequest.self)

        if let folderId = input.folderId {
            guard try await Folder.query(on: req.db)
                .filter(\.$id == folderId)
                .filter(\.$workspaceId == ctx.workspace.id!)
                .first() != nil
            else { throw Abort(.notFound, reason: "Folder not found") }
        }

        let token = generateSecureToken(length: Constants.uploadTokenLength)
        var passwordHash: String? = nil
        if let pw = input.password, !pw.isEmpty {
            passwordHash = try Bcrypt.hash(pw)
        }

        let expiresAt: Date? = input.expiresInDays.map {
            Date().addingTimeInterval(Double($0) * 86400)
        }

        let link = UploadLink(
            workspaceId: ctx.workspace.id!,
            userId: user.id,
            folderId: input.folderId,
            token: token,
            name: input.name,
            maxFiles: input.maxFiles,
            hasPassword: passwordHash != nil,
            passwordHash: passwordHash,
            expiresAt: expiresAt
        )
        try await link.save(on: req.db)

        return req.redirect(to: "/\(ctx.workspace.slug)/upload-links")
    }

    // MARK: - Revoke / Delete

    @Sendable
    func revokeUploadLink(req: Request) async throws -> Response {
        let ctx = try req.workspaceContext
        guard let linkId = req.parameters.get("linkId", as: UUID.self) else { throw Abort(.badRequest) }

        guard let link = try await UploadLink.query(on: req.db)
            .filter(\.$id == linkId).filter(\.$workspaceId == ctx.workspace.id!).first()
        else { throw Abort(.notFound) }

        link.isActive = false
        try await link.save(on: req.db)
        return req.redirect(to: "/\(ctx.workspace.slug)/upload-links")
    }

    @Sendable
    func deleteUploadLink(req: Request) async throws -> Response {
        let ctx = try req.workspaceContext
        guard let linkId = req.parameters.get("linkId", as: UUID.self) else { throw Abort(.badRequest) }

        try await UploadLink.query(on: req.db)
            .filter(\.$id == linkId).filter(\.$workspaceId == ctx.workspace.id!).delete()
        return req.redirect(to: "/\(ctx.workspace.slug)/upload-links")
    }

    // MARK: - Public Upload Page

    struct PublicUploadContext: Encodable {
        let title: String
        let token: String
        let error: String?
        let success: String?
        let requiresPassword: Bool
        let linkName: String?
        let remainingUploads: Int?
        let maxFileSize: Int64?
    }

    @Sendable
    func uploadPage(req: Request) async throws -> View {
        guard let token = req.parameters.get("token") else { throw Abort(.badRequest) }
        let context = try await resolveUploadContext(token: token, password: nil, success: nil, on: req)
        return try await req.view.render("pages/public-upload", context)
    }

    @Sendable
    func uploadPageWithPassword(req: Request) async throws -> View {
        guard let token = req.parameters.get("token") else { throw Abort(.badRequest) }
        struct PasswordForm: Content { let password: String }
        let form = try req.content.decode(PasswordForm.self)
        let context = try await resolveUploadContext(token: token, password: form.password, success: nil, on: req)
        return try await req.view.render("pages/public-upload", context)
    }

    @Sendable
    func handlePublicUpload(req: Request) async throws -> View {
        guard let token = req.parameters.get("token") else { throw Abort(.badRequest) }

        guard let link = try await UploadLink.query(on: req.db)
            .filter(\.$token == token).filter(\.$isActive == true).first()
        else {
            return try await req.view.render("pages/public-upload",
                PublicUploadContext(title: "Not Found", token: token, error: "Upload link not found", success: nil, requiresPassword: false, linkName: nil, remainingUploads: nil, maxFileSize: nil))
        }

        // Validate link status
        if let expiresAt = link.expiresAt, expiresAt < Date() {
            return try await req.view.render("pages/public-upload",
                PublicUploadContext(title: "Expired", token: token, error: "This upload link has expired", success: nil, requiresPassword: false, linkName: link.name, remainingUploads: nil, maxFileSize: nil))
        }
        if let max = link.maxFiles, link.filesUploaded >= max {
            return try await req.view.render("pages/public-upload",
                PublicUploadContext(title: "Limit Reached", token: token, error: "Upload limit reached", success: nil, requiresPassword: false, linkName: link.name, remainingUploads: 0, maxFileSize: nil))
        }

        // Decode uploaded file
        struct UploadForm: Content { var file: Vapor.File? }
        let form = try req.content.decode(UploadForm.self)
        guard let uploadedFile = form.file else {
            let context = try await resolveUploadContext(token: token, password: nil, success: nil, on: req)
            return try await req.view.render("pages/public-upload", PublicUploadContext(
                title: context.title, token: token, error: "No file selected", success: nil,
                requiresPassword: false, linkName: context.linkName,
                remainingUploads: context.remainingUploads, maxFileSize: context.maxFileSize))
        }

        let fileSize = Int64(uploadedFile.data.readableBytes)
        if let maxSize = link.maxFileSize, fileSize > maxSize {
            let context = try await resolveUploadContext(token: token, password: nil, success: nil, on: req)
            return try await req.view.render("pages/public-upload", PublicUploadContext(
                title: context.title, token: token, error: "File too large", success: nil,
                requiresPassword: false, linkName: context.linkName,
                remainingUploads: context.remainingUploads, maxFileSize: context.maxFileSize))
        }

        // Upload to storage
        let fileId = UUID()
        let storagePath = "\(link.workspaceId)/\(fileId)/\(uploadedFile.filename)"
        let mimeType = uploadedFile.contentType?.serialize() ?? "application/octet-stream"
        let storage = StorageService.createDefault()
        let data = Data(buffer: uploadedFile.data)

        _ = try await storage.upload(path: storagePath, data: data, contentType: mimeType, metadata: nil)

        // Create file record
        let fileRecord = FileModel(
            id: fileId,
            workspaceId: link.workspaceId,
            userId: link.userId,
            folderId: link.folderId,
            name: uploadedFile.filename,
            mimeType: mimeType,
            size: fileSize,
            storagePath: storagePath,
            storageProvider: StorageService.defaultProviderName,
            status: "ready"
        )
        try await fileRecord.save(on: req.db)

        // Update link counter
        link.filesUploaded += 1
        try await link.save(on: req.db)

        // Update workspace storage
        if let workspace = try await Workspace.find(link.workspaceId, on: req.db) {
            workspace.storageUsed += fileSize
            try await workspace.save(on: req.db)
        }

        let context = try await resolveUploadContext(token: token, password: nil, success: "File uploaded successfully!", on: req)
        return try await req.view.render("pages/public-upload", context)
    }

    private func resolveUploadContext(token: String, password: String?, success: String?, on req: Request) async throws -> PublicUploadContext {
        guard let link = try await UploadLink.query(on: req.db)
            .filter(\.$token == token).first()
        else {
            return PublicUploadContext(title: "Not Found", token: token, error: "Upload link not found or has been revoked", success: nil, requiresPassword: false, linkName: nil, remainingUploads: nil, maxFileSize: nil)
        }

        if !link.isActive {
            return PublicUploadContext(title: "Revoked", token: token, error: "This link has been revoked", success: nil, requiresPassword: false, linkName: link.name, remainingUploads: nil, maxFileSize: nil)
        }
        if let expiresAt = link.expiresAt, expiresAt < Date() {
            return PublicUploadContext(title: "Expired", token: token, error: "This link has expired", success: nil, requiresPassword: false, linkName: link.name, remainingUploads: nil, maxFileSize: nil)
        }

        if link.hasPassword {
            guard let pw = password else {
                return PublicUploadContext(title: link.name, token: token, error: nil, success: nil, requiresPassword: true, linkName: link.name, remainingUploads: nil, maxFileSize: nil)
            }
            guard let hash = link.passwordHash, (try? Bcrypt.verify(pw, created: hash)) == true else {
                return PublicUploadContext(title: link.name, token: token, error: "Incorrect password", success: nil, requiresPassword: true, linkName: link.name, remainingUploads: nil, maxFileSize: nil)
            }
        }

        let remaining: Int? = link.maxFiles.map { $0 - link.filesUploaded }

        return PublicUploadContext(
            title: link.name, token: token, error: nil, success: success,
            requiresPassword: false, linkName: link.name,
            remainingUploads: remaining, maxFileSize: link.maxFileSize
        )
    }
}
