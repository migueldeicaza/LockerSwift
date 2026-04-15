import Vapor
import Fluent
import LockerDatabase
import LockerCore
import LockerStorage
import Crypto

struct UploadController: RouteCollection {
    func boot(routes: RoutesBuilder) throws {
        let workspace = routes.grouped(":slug").grouped(WorkspaceMiddleware())
        workspace.on(.POST, "upload", body: .collect(maxSize: "110mb"), use: uploadFile)
    }

    @Sendable
    func uploadFile(req: Request) async throws -> Response {
        let ctx = try req.workspaceContext
        let user = try req.authenticatedUser

        // Decode multipart form
        let file = try req.content.decode(UploadRequest.self)

        guard let uploadedFile = file.file else {
            throw Abort(.badRequest, reason: "No file provided")
        }

        // Check file size
        let fileSize = Int64(uploadedFile.data.readableBytes)
        guard fileSize <= Constants.maxFileSize else {
            throw Abort(.payloadTooLarge, reason: "File too large (max 100MB)")
        }

        // Check storage quota (skip for local storage and BYOB)
        if StorageService.shouldEnforceQuota(isBYOB: false) {
            let newUsage = ctx.workspace.storageUsed + fileSize
            if newUsage > ctx.workspace.storageLimit {
                throw Abort(.insufficientStorage, reason: "Storage quota exceeded")
            }
        }

        // Validate folder if provided
        let folderId = file.folderId
        if let fid = folderId {
            guard try await Folder.query(on: req.db)
                .filter(\.$id == fid)
                .filter(\.$workspaceId == ctx.workspace.id!)
                .first() != nil
            else {
                throw Abort(.notFound, reason: "Folder not found")
            }
        }

        let fileId = UUID()
        let fileName = uploadedFile.filename
        let mimeType = uploadedFile.contentType?.serialize() ?? "application/octet-stream"
        let data = Data(buffer: uploadedFile.data)

        // Compute SHA-256 content hash for deduplication
        let contentHash = SHA256.hash(data: data).compactMap { String(format: "%02x", $0) }.joined()

        // Check for existing blob with the same hash
        let existingBlob = try await FileBlob.query(on: req.db)
            .filter(\.$contentHash == contentHash)
            .first()

        let blobId: UUID
        let storagePath: String
        let storageProvider: String

        if let blob = existingBlob {
            // Reuse existing blob — skip upload, increment reference count
            blobId = blob.id!
            storagePath = blob.storagePath
            storageProvider = blob.storageProvider
            blob.referenceCount += 1
            try await blob.save(on: req.db)
        } else {
            // New content — upload to storage and create blob record
            storagePath = "\(ctx.workspace.id!)/\(fileId)/\(fileName)"
            storageProvider = StorageService.defaultProviderName
            let storage = resolveStorage(for: req)

            _ = try await storage.upload(
                path: storagePath,
                data: data,
                contentType: mimeType,
                metadata: nil
            )

            let blob = FileBlob(
                contentHash: contentHash,
                size: fileSize,
                storagePath: storagePath,
                storageProvider: storageProvider
            )
            try await blob.save(on: req.db)
            blobId = blob.id!
        }

        // Create file record pointing to the blob
        let fileRecord = FileModel(
            id: fileId,
            workspaceId: ctx.workspace.id!,
            userId: user.id,
            folderId: folderId,
            name: fileName,
            mimeType: mimeType,
            size: fileSize,
            storagePath: storagePath,
            storageProvider: storageProvider,
            status: "ready"
        )
        fileRecord.blobId = blobId
        fileRecord.checksum = contentHash

        // Generate blur-up placeholder for images
        if mimeType.hasPrefix("image/") {
            fileRecord.thumbnailPath = generateBlurPlaceholder(from: data)
        }
        try await fileRecord.save(on: req.db)

        // Update workspace storage usage
        ctx.workspace.storageUsed += fileSize
        try await ctx.workspace.save(on: req.db)

        // Redirect back to file browser
        let folderParam = folderId.map { "?folderId=\($0)" } ?? ""
        return req.redirect(to: "/\(ctx.workspace.slug)/files\(folderParam)")
    }
}

struct UploadRequest: Content {
    var file: Vapor.File?
    var folderId: UUID?
}
