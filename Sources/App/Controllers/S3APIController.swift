import Vapor
import Fluent
import LockerDatabase
import LockerCore
import LockerStorage
import LockerS3API

struct S3APIController: RouteCollection {
    func boot(routes: RoutesBuilder) throws {
        // S3 API is mounted at /api/s3/:slug/**
        let s3 = routes.grouped("api", "s3", ":slug")
        s3.get("**", use: handleS3)
        s3.put("**", use: handleS3)
        s3.delete("**", use: handleS3)
        s3.on(.HEAD, "**", use: handleS3)
    }

    @Sendable
    func handleS3(req: Request) async throws -> Response {
        // Verify SigV4
        guard let auth = try await verifySignatureV4(req: req) else {
            return s3ErrorResponse(status: .forbidden, code: "AccessDenied", message: "Invalid signature or credentials")
        }

        let pathComponents = req.parameters.getCatchall()
        let s3Key = pathComponents.joined(separator: "/")

        switch req.method {
        case .GET:
            if s3Key.isEmpty || req.url.query?.contains("list-type=2") == true {
                return try await listObjects(req: req, auth: auth, prefix: s3Key)
            }
            return try await getObject(req: req, auth: auth, key: s3Key)

        case .PUT:
            guard auth.permissions == "readwrite" else {
                return s3ErrorResponse(status: .forbidden, code: "AccessDenied", message: "Read-only key")
            }
            return try await putObject(req: req, auth: auth, key: s3Key)

        case .DELETE:
            guard auth.permissions == "readwrite" else {
                return s3ErrorResponse(status: .forbidden, code: "AccessDenied", message: "Read-only key")
            }
            return try await deleteObject(req: req, auth: auth, key: s3Key)

        case .HEAD:
            return try await headObject(req: req, auth: auth, key: s3Key)

        default:
            return s3ErrorResponse(status: .methodNotAllowed, code: "MethodNotAllowed", message: "Method not allowed")
        }
    }

    // MARK: - ListObjectsV2

    private func listObjects(req: Request, auth: SigV4Result, prefix: String) async throws -> Response {
        let queryPrefix = req.query[String.self, at: "prefix"] ?? prefix
        let maxKeys = req.query[Int.self, at: "max-keys"] ?? 1000

        let fileQuery = FileModel.query(on: req.db)
            .filter(\.$workspaceId == auth.workspaceId)
            .filter(\.$status == "ready")

        if !queryPrefix.isEmpty {
            fileQuery.filter(\.$s3Key =~ queryPrefix)
        }

        let files = try await fileQuery
            .sort(\.$s3Key)
            .range(..<maxKeys)
            .all()

        let objects = files.map { f in
            S3Object(
                key: f.s3Key ?? f.storagePath,
                lastModified: f.createdAt ?? Date(),
                size: f.size,
                etag: f.checksum ?? f.id!.uuidString
            )
        }

        let xml = listObjectsV2XML(
            bucket: auth.workspaceSlug,
            prefix: queryPrefix,
            objects: objects,
            isTruncated: files.count >= maxKeys
        )

        var headers = HTTPHeaders()
        headers.add(name: .contentType, value: "application/xml")
        return Response(status: .ok, headers: headers, body: .init(string: xml))
    }

    // MARK: - GetObject

    private func getObject(req: Request, auth: SigV4Result, key: String) async throws -> Response {
        let fileQuery = FileModel.query(on: req.db)
            .filter(\.$workspaceId == auth.workspaceId)
            .filter(\.$status == "ready")
            .group(.or) { or in
                or.filter(\.$s3Key == key)
                or.filter(\.$storagePath == key)
            }
        guard let file = try await fileQuery.first() else {
            return s3ErrorResponse(status: .notFound, code: "NoSuchKey", message: "The specified key does not exist", resource: key)
        }

        let storage = try await resolveStorageForFile(configId: file.storageConfigId, on: req.db)
        let result = try await storage.download(path: file.storagePath)

        var headers = HTTPHeaders()
        headers.add(name: .contentType, value: file.mimeType)
        headers.add(name: .contentLength, value: String(result.size))
        headers.add(name: "ETag", value: "\"\(file.checksum ?? file.id!.uuidString)\"")
        headers.add(name: "Last-Modified", value: file.createdAt?.formatted(.iso8601) ?? "")

        return Response(status: .ok, headers: headers, body: .init(data: result.data))
    }

    // MARK: - PutObject

    private func putObject(req: Request, auth: SigV4Result, key: String) async throws -> Response {
        guard let body = req.body.data else {
            return s3ErrorResponse(status: .badRequest, code: "MissingContent", message: "Request body required")
        }

        let data = Data(buffer: body)
        let contentType = req.headers.first(name: .contentType) ?? "application/octet-stream"
        let fileSize = Int64(data.count)

        // Resolve storage
        let (storage, configId, providerName) = try await resolveStorageForWorkspace(auth.workspaceId, on: req.db)

        let storagePath = "\(auth.workspaceId)/\(UUID())/\(key.split(separator: "/").last ?? Substring(key))"

        _ = try await storage.upload(path: storagePath, data: data, contentType: contentType, metadata: nil)

        // Check if file with this s3Key already exists — update or create
        if let existing = try await FileModel.query(on: req.db)
            .filter(\.$workspaceId == auth.workspaceId)
            .filter(\.$s3Key == key)
            .first()
        {
            // Delete old storage
            let oldStorage = try await resolveStorageForFile(configId: existing.storageConfigId, on: req.db)
            try? await oldStorage.delete(path: existing.storagePath)

            let sizeDiff = fileSize - existing.size
            existing.storagePath = storagePath
            existing.storageProvider = providerName
            existing.storageConfigId = configId
            existing.size = fileSize
            existing.mimeType = contentType
            existing.name = String(key.split(separator: "/").last ?? Substring(key))
            try await existing.save(on: req.db)

            // Update workspace storage
            if let workspace = try await Workspace.find(auth.workspaceId, on: req.db) {
                workspace.storageUsed = max(0, workspace.storageUsed + sizeDiff)
                try await workspace.save(on: req.db)
            }
        } else {
            let fileRecord = FileModel(
                workspaceId: auth.workspaceId,
                userId: auth.userId,
                name: String(key.split(separator: "/").last ?? Substring(key)),
                mimeType: contentType,
                size: fileSize,
                storagePath: storagePath,
                storageProvider: providerName,
                status: "ready",
                storageConfigId: configId
            )
            fileRecord.s3Key = key
            try await fileRecord.save(on: req.db)

            if let workspace = try await Workspace.find(auth.workspaceId, on: req.db) {
                workspace.storageUsed += fileSize
                try await workspace.save(on: req.db)
            }
        }

        var headers = HTTPHeaders()
        headers.add(name: "ETag", value: "\"\(UUID().uuidString)\"")
        return Response(status: .ok, headers: headers)
    }

    // MARK: - DeleteObject

    private func deleteObject(req: Request, auth: SigV4Result, key: String) async throws -> Response {
        let deleteQuery = FileModel.query(on: req.db)
            .filter(\.$workspaceId == auth.workspaceId)
            .group(.or) { or in
                or.filter(\.$s3Key == key)
                or.filter(\.$storagePath == key)
            }
        guard let file = try await deleteQuery.first() else {
            // S3 DELETE is idempotent — return 204 even if not found
            return Response(status: .noContent)
        }

        let storage = try await resolveStorageForFile(configId: file.storageConfigId, on: req.db)
        try? await storage.delete(path: file.storagePath)

        let fileSize = file.size
        try await file.delete(on: req.db)

        if let workspace = try await Workspace.find(auth.workspaceId, on: req.db) {
            workspace.storageUsed = max(0, workspace.storageUsed - fileSize)
            try await workspace.save(on: req.db)
        }

        return Response(status: .noContent)
    }

    // MARK: - HeadObject

    private func headObject(req: Request, auth: SigV4Result, key: String) async throws -> Response {
        let fileQuery = FileModel.query(on: req.db)
            .filter(\.$workspaceId == auth.workspaceId)
            .filter(\.$status == "ready")
            .group(.or) { or in
                or.filter(\.$s3Key == key)
                or.filter(\.$storagePath == key)
            }
        guard let file = try await fileQuery.first() else {
            return Response(status: .notFound)
        }

        var headers = HTTPHeaders()
        headers.add(name: .contentType, value: file.mimeType)
        headers.add(name: .contentLength, value: String(file.size))
        headers.add(name: "ETag", value: "\"\(file.checksum ?? file.id!.uuidString)\"")
        headers.add(name: "Last-Modified", value: file.createdAt?.formatted(.iso8601) ?? "")

        return Response(status: .ok, headers: headers)
    }

    // MARK: - Error Helper

    private func s3ErrorResponse(status: HTTPResponseStatus, code: String, message: String, resource: String = "") -> Response {
        let xml = s3ErrorXML(code: code, message: message, resource: resource)
        var headers = HTTPHeaders()
        headers.add(name: .contentType, value: "application/xml")
        return Response(status: status, headers: headers, body: .init(string: xml))
    }
}
