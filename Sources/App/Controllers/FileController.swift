import Vapor
import Fluent
import LockerDatabase
import LockerCore
import LockerStorage

struct FileController: RouteCollection {
    func boot(routes: RoutesBuilder) throws {
        let workspace = routes.grouped(":slug").grouped(WorkspaceMiddleware())

        workspace.get("files", use: fileBrowser)
        workspace.get("files", "search", use: searchFilesJSON)
        workspace.get("files", ":fileId", "preview", use: previewFile)
        workspace.post("files", ":fileId", "rename", use: renameFile)
        workspace.post("files", ":fileId", "move", use: moveFile)
        workspace.post("files", ":fileId", "delete", use: deleteFile)
        workspace.get("files", ":fileId", "download", use: downloadFile)

        // File serve endpoint (public, uses signed URLs)
        routes.get("api", "files", "serve", "**", use: serveFile)
    }

    // MARK: - File Browser

    struct FileBrowserContext: Encodable {
        let title: String
        let user: AuthenticatedUser
        let workspace: WorkspaceController.WorkspaceItem
        let folderId: String?
        let breadcrumbs: [BreadcrumbEntry]
        let folders: [FolderEntry]
        let files: [FileEntry]
        let search: String?
        let filterTag: String?
        let allTags: [TagItem]
    }

    struct TagItem: Encodable {
        let id: String
        let name: String
        let slug: String
        let color: String?
    }

    struct BreadcrumbEntry: Encodable {
        let id: String
        let name: String
    }

    struct FolderEntry: Encodable {
        let id: String
        let name: String
        let color: String?
        let createdAt: String
    }

    struct FileEntry: Encodable {
        let id: String
        let name: String
        let mimeType: String
        let size: String
        let category: String
        let createdAt: String
        let tags: [TagItem]
    }

    @Sendable
    func fileBrowser(req: Request) async throws -> View {
        let ctx = try req.workspaceContext
        let user = try req.authenticatedUser

        let folderId = req.query[UUID.self, at: "folderId"]
        let search: String? = req.query[String.self, at: "search"]
        let filterTag: String? = req.query[String.self, at: "tag"]

        // Build breadcrumbs
        let breadcrumbData = try await buildBreadcrumbs(
            folderId: folderId,
            workspaceId: ctx.workspace.id!,
            on: req.db
        )
        let breadcrumbs = breadcrumbData.map { BreadcrumbEntry(id: $0.id, name: $0.name) }

        // Fetch folders in current directory
        let folderQuery = Folder.query(on: req.db)
            .filter(\.$workspaceId == ctx.workspace.id!)

        if let fid = folderId {
            folderQuery.filter(\.$parentId == fid)
        } else {
            folderQuery.filter(\.$parentId == .null)
        }

        let folderModels = try await folderQuery.sort(\.$name).all()

        let folderEntries = folderModels.map { f in
            FolderEntry(
                id: f.id!.uuidString,
                name: f.name,
                color: f.color,
                createdAt: f.createdAt?.formatted(.iso8601) ?? ""
            )
        }

        // Fetch files
        let fileQuery = FileModel.query(on: req.db)
            .filter(\.$workspaceId == ctx.workspace.id!)
            .filter(\.$status == "ready")

        if let searchTerm = search, !searchTerm.isEmpty {
            // LIKE is case-insensitive in SQLite for ASCII; ILIKE is Postgres-only.
            // Fluent's .contains is portable across both.
            fileQuery.filter(\.$name ~~ searchTerm)
        } else if let fid = folderId {
            fileQuery.filter(\.$folderId == fid)
        } else {
            fileQuery.filter(\.$folderId == .null)
        }

        var fileModels = try await fileQuery.sort(\.$name).all()

        // Tag filtering: if a tag slug is specified, filter files that have that tag
        if let tagSlug = filterTag, !tagSlug.isEmpty {
            let tag = try await Tag.query(on: req.db)
                .filter(\.$workspaceId == ctx.workspace.id!)
                .filter(\.$slug == tagSlug)
                .first()
            if let tag = tag {
                let taggedFileIds = try await FileTag.query(on: req.db)
                    .filter(\.$tagId == tag.id!)
                    .all()
                    .map(\.fileId)
                let taggedSet = Set(taggedFileIds)
                fileModels = fileModels.filter { taggedSet.contains($0.id!) }
            } else {
                fileModels = []
            }
        }

        // Fetch tags for displayed files
        let fileIds = fileModels.compactMap(\.id)
        let fileTagsMap = try await getFileTagsMap(fileIds: fileIds, workspaceId: ctx.workspace.id!, on: req.db)

        let fileEntries = fileModels.map { f in
            let fileTags = fileTagsMap[f.id!]?.map { t in
                TagItem(id: t.id, name: t.name, slug: "", color: t.color)
            } ?? []
            return FileEntry(
                id: f.id!.uuidString,
                name: f.name,
                mimeType: f.mimeType,
                size: formatFileSize(f.size),
                category: getFileCategory(f.mimeType).rawValue,
                createdAt: f.createdAt?.formatted(.iso8601) ?? "",
                tags: fileTags
            )
        }

        // Fetch all workspace tags for the filter dropdown
        let allTags = try await Tag.query(on: req.db)
            .filter(\.$workspaceId == ctx.workspace.id!)
            .sort(\.$name)
            .all()
            .map { t in TagItem(id: t.id!.uuidString, name: t.name, slug: t.slug, color: t.color) }

        let wsItem = WorkspaceController.WorkspaceItem(
            id: ctx.workspace.id!.uuidString,
            name: ctx.workspace.name,
            slug: ctx.workspace.slug,
            role: ctx.membership.role,
            storageUsed: ctx.workspace.storageUsed,
            storageLimit: ctx.workspace.storageLimit
        )

        return try await req.view.render("pages/files", FileBrowserContext(
            title: "Files - \(ctx.workspace.name)",
            user: user,
            workspace: wsItem,
            folderId: folderId?.uuidString,
            breadcrumbs: breadcrumbs,
            folders: folderEntries,
            files: fileEntries,
            search: search,
            filterTag: filterTag,
            allTags: allTags
        ))
    }

    // MARK: - Search (JSON for command palette)

    struct SearchResult: Content {
        let id: String
        let name: String
        let size: String
        let category: String
        let mimeType: String
    }

    @Sendable
    func searchFilesJSON(req: Request) async throws -> [SearchResult] {
        let ctx = try req.workspaceContext
        let q = req.query[String.self, at: "q"] ?? ""
        guard !q.isEmpty else { return [] }

        let files = try await FileModel.query(on: req.db)
            .filter(\.$workspaceId == ctx.workspace.id!)
            .filter(\.$status == "ready")
            .filter(\.$name ~~ q)
            .range(..<20)
            .all()

        return files.map { f in
            SearchResult(
                id: f.id!.uuidString,
                name: f.name,
                size: formatFileSize(f.size),
                category: getFileCategory(f.mimeType).rawValue,
                mimeType: f.mimeType
            )
        }
    }

    // MARK: - Preview (HTML partial for HTMX)

    @Sendable
    func previewFile(req: Request) async throws -> Response {
        let ctx = try req.workspaceContext
        guard let fileId = req.parameters.get("fileId", as: UUID.self) else {
            throw Abort(.badRequest)
        }

        guard let file = try await FileModel.query(on: req.db)
            .filter(\.$id == fileId)
            .filter(\.$workspaceId == ctx.workspace.id!)
            .first()
        else { throw Abort(.notFound) }

        let mime = file.mimeType.lowercased()
        let downloadURL = "/\(ctx.workspace.slug)/files/\(fileId)/download"
        var html = ""

        if mime.hasPrefix("image/") {
            html = """
            <div style="text-align: center;">
                <img src="\(downloadURL)" style="max-width: 100%; max-height: 70vh; border-radius: 8px;" alt="\(file.name)">
            </div>
            """
        } else if mime == "application/pdf" {
            html = """
            <locker-pdf-viewer src="\(downloadURL)" filename="\(file.name)"></locker-pdf-viewer>
            """
        } else if mime == "application/vnd.openxmlformats-officedocument.wordprocessingml.document" {
            html = """
            <locker-docx-viewer src="\(downloadURL)" filename="\(file.name)"></locker-docx-viewer>
            """
        } else if mime.hasPrefix("video/") {
            html = """
            <video controls style="width: 100%; max-height: 70vh; border-radius: 8px;">
                <source src="\(downloadURL)" type="\(file.mimeType)">
            </video>
            """
        } else if mime.hasPrefix("audio/") {
            html = """
            <div style="padding: 40px; text-align: center;">
                <div style="font-size: 48px; margin-bottom: 16px;">🎵</div>
                <audio controls style="width: 100%;">
                    <source src="\(downloadURL)" type="\(file.mimeType)">
                </audio>
            </div>
            """
        } else if mime == "text/plain" || mime == "text/markdown" || mime == "text/csv"
                    || mime == "application/json" || mime == "application/xml"
                    || mime == "text/html" || mime == "text/css"
                    || mime == "application/javascript" {
            // Text-based: download and display inline
            let storage = resolveStorage(for: req)
            let result = try await storage.download(path: file.storagePath)
            let text = String(data: result.data, encoding: .utf8) ?? "(binary content)"
            let escaped = text
                .replacingOccurrences(of: "&", with: "&amp;")
                .replacingOccurrences(of: "<", with: "&lt;")
                .replacingOccurrences(of: ">", with: "&gt;")

            if mime == "text/csv" {
                // Use the Lit CSV viewer component
                let csvEscaped = text
                    .replacingOccurrences(of: "&", with: "&amp;")
                    .replacingOccurrences(of: "<", with: "&lt;")
                    .replacingOccurrences(of: "\"", with: "&quot;")
                html = """
                <locker-csv-viewer src="\(downloadURL)"></locker-csv-viewer>
                """
            } else {
                html = """
                <pre style="background: var(--bg-tertiary); padding: 16px; border-radius: 8px; overflow-x: auto; font-size: 13px; line-height: 1.5; white-space: pre-wrap;"><code>\(escaped)</code></pre>
                """
            }
        } else {
            html = """
            <div style="text-align: center; padding: 60px; color: var(--text-muted);">
                <div style="font-size: 48px; margin-bottom: 16px;">📄</div>
                <p style="margin-bottom: 16px;">Preview not available for \(file.mimeType)</p>
                <a href="\(downloadURL)" class="btn btn-primary">Download File</a>
            </div>
            """
        }

        // Wrap with file info footer
        html += """
        <div style="margin-top: 16px; padding: 12px 16px; background: var(--bg-tertiary); border-radius: 8px; font-size: 13px; color: var(--text-muted);">
            <strong>\(file.name)</strong> &middot; \(formatFileSize(file.size)) &middot; \(file.mimeType)
            &middot; <a href="\(downloadURL)">Download</a>
        </div>
        """

        var headers = HTTPHeaders()
        headers.add(name: .contentType, value: "text/html; charset=utf-8")
        return Response(status: .ok, headers: headers, body: .init(string: html))
    }

    // MARK: - Rename

    struct RenameFileRequest: Content {
        let name: String
    }

    @Sendable
    func renameFile(req: Request) async throws -> Response {
        let ctx = try req.workspaceContext
        guard let fileId = req.parameters.get("fileId", as: UUID.self) else {
            throw Abort(.badRequest)
        }
        let input = try req.content.decode(RenameFileRequest.self)

        guard let file = try await FileModel.query(on: req.db)
            .filter(\.$id == fileId)
            .filter(\.$workspaceId == ctx.workspace.id!)
            .first()
        else {
            throw Abort(.notFound)
        }

        file.name = input.name
        try await file.save(on: req.db)

        let folderParam = file.folderId.map { "?folderId=\($0)" } ?? ""
        return req.redirect(to: "/\(ctx.workspace.slug)/files\(folderParam)")
    }

    // MARK: - Move

    struct MoveFileRequest: Content {
        let targetFolderId: UUID?
    }

    @Sendable
    func moveFile(req: Request) async throws -> Response {
        let ctx = try req.workspaceContext
        guard let fileId = req.parameters.get("fileId", as: UUID.self) else {
            throw Abort(.badRequest)
        }
        let input = try req.content.decode(MoveFileRequest.self)

        // Validate target folder
        if let targetId = input.targetFolderId {
            guard try await Folder.query(on: req.db)
                .filter(\.$id == targetId)
                .filter(\.$workspaceId == ctx.workspace.id!)
                .first() != nil
            else {
                throw Abort(.notFound, reason: "Target folder not found")
            }
        }

        guard let file = try await FileModel.query(on: req.db)
            .filter(\.$id == fileId)
            .filter(\.$workspaceId == ctx.workspace.id!)
            .first()
        else {
            throw Abort(.notFound)
        }

        file.folderId = input.targetFolderId
        try await file.save(on: req.db)

        return req.redirect(to: "/\(ctx.workspace.slug)/files")
    }

    // MARK: - Delete

    @Sendable
    func deleteFile(req: Request) async throws -> Response {
        let ctx = try req.workspaceContext
        guard let fileId = req.parameters.get("fileId", as: UUID.self) else {
            throw Abort(.badRequest)
        }

        guard let file = try await FileModel.query(on: req.db)
            .filter(\.$id == fileId)
            .filter(\.$workspaceId == ctx.workspace.id!)
            .first()
        else {
            throw Abort(.notFound)
        }

        let fileSize = file.size

        // Handle blob reference counting — only delete from storage when last reference
        if let blobId = file.blobId,
           let blob = try await FileBlob.query(on: req.db).filter(\.$id == blobId).first() {
            blob.referenceCount -= 1
            if blob.referenceCount <= 0 {
                let storage = resolveStorage(for: req)
                try await storage.delete(path: blob.storagePath)
                try await blob.delete(on: req.db)
            } else {
                try await blob.save(on: req.db)
            }
        } else {
            // Legacy file without blob — delete directly from storage
            let storage = resolveStorage(for: req)
            try await storage.delete(path: file.storagePath)
        }

        // Delete from database
        try await file.delete(on: req.db)

        // Update workspace storage usage
        ctx.workspace.storageUsed = max(0, ctx.workspace.storageUsed - fileSize)
        try await ctx.workspace.save(on: req.db)

        let folderParam = file.folderId.map { "?folderId=\($0)" } ?? ""
        return req.redirect(to: "/\(ctx.workspace.slug)/files\(folderParam)")
    }

    // MARK: - Download

    @Sendable
    func downloadFile(req: Request) async throws -> Response {
        let ctx = try req.workspaceContext
        guard let fileId = req.parameters.get("fileId", as: UUID.self) else {
            throw Abort(.badRequest)
        }

        guard let file = try await FileModel.query(on: req.db)
            .filter(\.$id == fileId)
            .filter(\.$workspaceId == ctx.workspace.id!)
            .first()
        else {
            throw Abort(.notFound)
        }

        let storage = resolveStorage(for: req)
        let result = try await storage.download(path: file.storagePath)

        var headers = HTTPHeaders()
        headers.add(name: .contentType, value: file.mimeType)
        headers.add(name: .contentDisposition, value: "attachment; filename=\"\(file.name)\"")
        headers.add(name: .contentLength, value: String(result.size))

        return Response(
            status: .ok,
            headers: headers,
            body: .init(data: result.data)
        )
    }

    // MARK: - Serve File (signed URL endpoint)

    @Sendable
    func serveFile(req: Request) async throws -> Response {
        // Extract path from catch-all
        let pathComponents = req.parameters.getCatchall()
        let filePath = pathComponents.joined(separator: "/")

        guard let expStr = req.query[String.self, at: "exp"],
              let exp = Int(expStr),
              let sig = req.query[String.self, at: "sig"]
        else {
            throw Abort(.badRequest, reason: "Missing signature parameters")
        }

        let storage = LocalStorageAdapter()
        guard storage.verifySignature(path: filePath, expiresAt: exp, signature: sig) else {
            throw Abort(.forbidden, reason: "Invalid or expired signature")
        }

        let result = try storage.readFile(at: filePath)

        // Guess content type from extension
        let contentType = mimeTypeForPath(filePath)

        var headers = HTTPHeaders()
        headers.add(name: .contentType, value: contentType)
        headers.add(name: .contentLength, value: String(result.size))
        headers.add(name: .cacheControl, value: "private, max-age=3600")

        return Response(
            status: .ok,
            headers: headers,
            body: .init(data: result.data)
        )
    }
}

// MARK: - Helpers

/// Resolve the storage adapter for a request. For new uploads, uses workspace BYOB
/// config if available. For existing file access, use `resolveStorageForFile` instead.
func resolveStorage(for req: Request) -> any StorageProvider {
    StorageService.createDefault()
}

/// Resolve storage for an existing file based on its storageConfigId.
/// Falls back to platform default if the config is missing.
func resolveStorageForFile(configId: UUID?, on db: Database) async throws -> any StorageProvider {
    guard let configId = configId else {
        return StorageService.createDefault()
    }

    guard let config = try await WorkspaceStorageConfig.query(on: db)
        .filter(\.$id == configId)
        .first()
    else {
        return StorageService.createDefault()
    }

    let encryptionSecret = Environment.get("S3_API_KEY_ENCRYPTION_SECRET")
        ?? Environment.get("PLUGIN_ENCRYPTION_SECRET")
        ?? "locker-dev-encryption-secret"

    let credentialsJSON = try EncryptionService.decrypt(config.encryptedCredentials, secret: encryptionSecret)
    guard let credentialsData = credentialsJSON.data(using: .utf8),
          let credentials = try JSONSerialization.jsonObject(with: credentialsData) as? [String: String]
    else {
        return StorageService.createDefault()
    }

    let s3Config = S3StorageConfig(
        accessKeyId: credentials["accessKeyId"] ?? "",
        secretAccessKey: credentials["secretAccessKey"] ?? "",
        region: config.region ?? "us-east-1",
        bucket: config.bucket,
        endpoint: config.endpoint
    )
    return S3StorageAdapter(config: s3Config)
}

/// Resolve storage for new uploads to a workspace, checking BYOB config first.
func resolveStorageForWorkspace(_ workspaceId: UUID, on db: Database) async throws -> (storage: any StorageProvider, configId: UUID?, providerName: String) {
    guard let config = try await WorkspaceStorageConfig.query(on: db)
        .filter(\.$workspaceId == workspaceId)
        .filter(\.$isActive == true)
        .first()
    else {
        return (StorageService.createDefault(), nil, StorageService.defaultProviderName)
    }

    let encryptionSecret = Environment.get("S3_API_KEY_ENCRYPTION_SECRET")
        ?? Environment.get("PLUGIN_ENCRYPTION_SECRET")
        ?? "locker-dev-encryption-secret"

    let credentialsJSON = try EncryptionService.decrypt(config.encryptedCredentials, secret: encryptionSecret)
    guard let credentialsData = credentialsJSON.data(using: .utf8),
          let credentials = try JSONSerialization.jsonObject(with: credentialsData) as? [String: String]
    else {
        return (StorageService.createDefault(), nil, StorageService.defaultProviderName)
    }

    let s3Config = S3StorageConfig(
        accessKeyId: credentials["accessKeyId"] ?? "",
        secretAccessKey: credentials["secretAccessKey"] ?? "",
        region: config.region ?? "us-east-1",
        bucket: config.bucket,
        endpoint: config.endpoint
    )
    return (S3StorageAdapter(config: s3Config), config.id, config.provider)
}

func formatFileSize(_ bytes: Int64) -> String {
    let units = ["B", "KB", "MB", "GB", "TB"]
    var size = Double(bytes)
    var unitIndex = 0
    while size >= 1024 && unitIndex < units.count - 1 {
        size /= 1024
        unitIndex += 1
    }
    if unitIndex == 0 {
        return "\(bytes) B"
    }
    return String(format: "%.1f %@", size, units[unitIndex])
}

func mimeTypeForPath(_ path: String) -> String {
    let ext = (path as NSString).pathExtension.lowercased()
    switch ext {
    case "jpg", "jpeg": return "image/jpeg"
    case "png": return "image/png"
    case "gif": return "image/gif"
    case "webp": return "image/webp"
    case "svg": return "image/svg+xml"
    case "pdf": return "application/pdf"
    case "mp4": return "video/mp4"
    case "webm": return "video/webm"
    case "mov": return "video/quicktime"
    case "mp3": return "audio/mpeg"
    case "wav": return "audio/wav"
    case "ogg": return "audio/ogg"
    case "zip": return "application/zip"
    case "json": return "application/json"
    case "txt": return "text/plain"
    case "html", "htm": return "text/html"
    case "css": return "text/css"
    case "js": return "application/javascript"
    case "md": return "text/markdown"
    case "csv": return "text/csv"
    case "xml": return "application/xml"
    default: return "application/octet-stream"
    }
}
