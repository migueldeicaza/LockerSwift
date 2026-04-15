import Vapor
import Fluent
import LockerDatabase
import LockerCore
import LockerStorage

struct StoreController: RouteCollection {
    func boot(routes: RoutesBuilder) throws {
        let workspace = routes.grouped(":slug")
            .grouped(WorkspaceMiddleware())
            .grouped(WorkspaceAdminMiddleware())

        workspace.get("stores", use: listStores)
        workspace.post("stores", use: createStore)
        workspace.post("stores", ":storeId", "update", use: updateStore)
        workspace.post("stores", ":storeId", "delete", use: deleteStore)
        workspace.post("stores", ":storeId", "primary", use: setPrimary)
        workspace.post("stores", ":storeId", "syncable", use: toggleSyncable)
        workspace.post("stores", ":storeId", "test", use: testConnection)
        workspace.post("stores", "sync", use: triggerSync)
    }

    // MARK: - View Models

    struct StoresContext: Encodable {
        let title: String
        let user: AuthenticatedUser
        let workspace: WorkspaceController.WorkspaceItem
        let stores: [StoreEntry]
        let replicationRuns: [ReplicationEntry]
        let success: String?
        let error: String?
    }

    struct StoreEntry: Encodable {
        let id: String
        let name: String
        let provider: String
        let bucket: String
        let region: String?
        let endpoint: String?
        let isPrimary: Bool
        let isSyncable: Bool
        let status: String
        let createdAt: String
    }

    struct ReplicationEntry: Encodable {
        let id: String
        let sourceName: String
        let targetName: String
        let status: String
        let filesTotal: Int
        let filesSynced: Int
        let errors: Int
        let startedAt: String?
        let completedAt: String?
    }

    // MARK: - List

    @Sendable
    func listStores(req: Request) async throws -> View {
        let ctx = try req.workspaceContext
        let user = try req.authenticatedUser

        let stores = try await Store.query(on: req.db)
            .filter(\.$workspaceId == ctx.workspace.id!)
            .sort(\.$createdAt)
            .all()

        let storeMap = Dictionary(uniqueKeysWithValues: stores.compactMap { s in
            s.id.map { ($0, s.name) }
        })

        let runs = try await ReplicationRun.query(on: req.db)
            .filter(\.$workspaceId == ctx.workspace.id!)
            .sort(\.$createdAt, .descending)
            .range(..<10)
            .all()

        let storeEntries = stores.map { s in
            StoreEntry(
                id: s.id!.uuidString, name: s.name, provider: s.provider,
                bucket: s.bucket, region: s.region, endpoint: s.endpoint,
                isPrimary: s.isPrimary, isSyncable: s.isSyncable,
                status: s.status,
                createdAt: s.createdAt?.formatted(.iso8601) ?? ""
            )
        }

        let runEntries = runs.map { r in
            ReplicationEntry(
                id: r.id!.uuidString,
                sourceName: storeMap[r.sourceStoreId] ?? "Unknown",
                targetName: storeMap[r.targetStoreId] ?? "Unknown",
                status: r.status,
                filesTotal: r.filesTotal, filesSynced: r.filesSynced, errors: r.errors,
                startedAt: r.startedAt?.formatted(.iso8601),
                completedAt: r.completedAt?.formatted(.iso8601)
            )
        }

        let wsItem = WorkspaceController.WorkspaceItem(
            id: ctx.workspace.id!.uuidString, name: ctx.workspace.name,
            slug: ctx.workspace.slug, role: ctx.membership.role,
            storageUsed: ctx.workspace.storageUsed, storageLimit: ctx.workspace.storageLimit
        )

        return try await req.view.render("pages/stores", StoresContext(
            title: "Storage Stores", user: user, workspace: wsItem,
            stores: storeEntries, replicationRuns: runEntries,
            success: req.query[String.self, at: "success"],
            error: req.query[String.self, at: "error"]
        ))
    }

    // MARK: - Create

    struct CreateStoreRequest: Content {
        let name: String
        let provider: String
        let bucket: String
        let region: String?
        let endpoint: String?
        let basePath: String?
        let accessKeyId: String
        let secretAccessKey: String
        let isPrimary: Bool?
    }

    @Sendable
    func createStore(req: Request) async throws -> Response {
        let ctx = try req.workspaceContext
        let input = try req.content.decode(CreateStoreRequest.self)
        let makePrimary = input.isPrimary ?? false

        let encryptionSecret = Environment.get("S3_API_KEY_ENCRYPTION_SECRET")
            ?? Environment.get("PLUGIN_ENCRYPTION_SECRET")
            ?? "locker-dev-encryption-secret"

        // If this will be primary, unset the current primary
        if makePrimary {
            try await Store.query(on: req.db)
                .filter(\.$workspaceId == ctx.workspace.id!)
                .filter(\.$isPrimary == true)
                .set(\.$isPrimary, to: false)
                .update()
        }

        let store = Store(
            workspaceId: ctx.workspace.id!,
            name: input.name,
            provider: input.provider,
            bucket: input.bucket,
            region: input.region,
            endpoint: input.endpoint,
            basePath: input.basePath,
            isPrimary: makePrimary
        )
        try await store.save(on: req.db)

        // Encrypt and save credentials
        let encrypted = try EncryptionService.encrypt(input.secretAccessKey, secret: encryptionSecret)
        let secret = StoreSecret(
            storeId: store.id!,
            accessKeyId: input.accessKeyId,
            encryptedSecretKey: encrypted
        )
        try await secret.save(on: req.db)

        return req.redirect(to: "/\(ctx.workspace.slug)/stores?success=created")
    }

    // MARK: - Update

    @Sendable
    func updateStore(req: Request) async throws -> Response {
        let ctx = try req.workspaceContext
        guard let storeId = req.parameters.get("storeId", as: UUID.self) else {
            throw Abort(.badRequest)
        }
        let input = try req.content.decode(CreateStoreRequest.self)

        guard let store = try await Store.query(on: req.db)
            .filter(\.$id == storeId)
            .filter(\.$workspaceId == ctx.workspace.id!)
            .first()
        else { throw Abort(.notFound) }

        store.name = input.name
        store.bucket = input.bucket
        store.region = input.region
        store.endpoint = input.endpoint
        store.basePath = input.basePath
        try await store.save(on: req.db)

        return req.redirect(to: "/\(ctx.workspace.slug)/stores?success=updated")
    }

    // MARK: - Delete

    @Sendable
    func deleteStore(req: Request) async throws -> Response {
        let ctx = try req.workspaceContext
        guard let storeId = req.parameters.get("storeId", as: UUID.self) else {
            throw Abort(.badRequest)
        }

        guard let store = try await Store.query(on: req.db)
            .filter(\.$id == storeId)
            .filter(\.$workspaceId == ctx.workspace.id!)
            .first()
        else { throw Abort(.notFound) }

        guard !store.isPrimary else {
            return req.redirect(to: "/\(ctx.workspace.slug)/stores?error=Cannot+delete+primary+store")
        }

        try await store.delete(on: req.db)
        return req.redirect(to: "/\(ctx.workspace.slug)/stores?success=deleted")
    }

    // MARK: - Set Primary

    @Sendable
    func setPrimary(req: Request) async throws -> Response {
        let ctx = try req.workspaceContext
        guard let storeId = req.parameters.get("storeId", as: UUID.self) else {
            throw Abort(.badRequest)
        }

        // Unset all primaries for this workspace
        try await Store.query(on: req.db)
            .filter(\.$workspaceId == ctx.workspace.id!)
            .filter(\.$isPrimary == true)
            .set(\.$isPrimary, to: false)
            .update()

        // Set the new primary
        try await Store.query(on: req.db)
            .filter(\.$id == storeId)
            .filter(\.$workspaceId == ctx.workspace.id!)
            .set(\.$isPrimary, to: true)
            .update()

        return req.redirect(to: "/\(ctx.workspace.slug)/stores?success=primary_set")
    }

    // MARK: - Toggle Syncable

    @Sendable
    func toggleSyncable(req: Request) async throws -> Response {
        let ctx = try req.workspaceContext
        guard let storeId = req.parameters.get("storeId", as: UUID.self) else {
            throw Abort(.badRequest)
        }

        guard let store = try await Store.query(on: req.db)
            .filter(\.$id == storeId)
            .filter(\.$workspaceId == ctx.workspace.id!)
            .first()
        else { throw Abort(.notFound) }

        store.isSyncable = !store.isSyncable
        try await store.save(on: req.db)

        return req.redirect(to: "/\(ctx.workspace.slug)/stores?success=updated")
    }

    // MARK: - Test Connection

    @Sendable
    func testConnection(req: Request) async throws -> Response {
        let ctx = try req.workspaceContext
        guard let storeId = req.parameters.get("storeId", as: UUID.self) else {
            throw Abort(.badRequest)
        }

        guard let store = try await Store.query(on: req.db)
            .filter(\.$id == storeId)
            .filter(\.$workspaceId == ctx.workspace.id!)
            .first()
        else { throw Abort(.notFound) }

        let storage = try await resolveStorageForStore(store, on: req.db)
        let testPath = ".locker-store-test-\(Int(Date().timeIntervalSince1970))"

        do {
            _ = try await storage.upload(
                path: testPath,
                data: Data("connection-test".utf8),
                contentType: "text/plain",
                metadata: nil
            )
            try? await storage.delete(path: testPath)
            return req.redirect(to: "/\(ctx.workspace.slug)/stores?success=test_passed")
        } catch {
            let msg = error.localizedDescription
                .addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? "unknown"
            return req.redirect(to: "/\(ctx.workspace.slug)/stores?error=\(msg)")
        }
    }

    // MARK: - Trigger Sync

    struct SyncRequest: Content {
        let sourceStoreId: UUID
        let targetStoreId: UUID
    }

    @Sendable
    func triggerSync(req: Request) async throws -> Response {
        let ctx = try req.workspaceContext
        let input = try req.content.decode(SyncRequest.self)

        // Validate both stores belong to this workspace
        let source = try await Store.query(on: req.db)
            .filter(\.$id == input.sourceStoreId)
            .filter(\.$workspaceId == ctx.workspace.id!)
            .first()
        let target = try await Store.query(on: req.db)
            .filter(\.$id == input.targetStoreId)
            .filter(\.$workspaceId == ctx.workspace.id!)
            .first()

        guard let source = source, let target = target else {
            throw Abort(.notFound, reason: "Store not found")
        }

        // Find blobs in source that are not in target
        let sourceBlobIds = try await BlobLocation.query(on: req.db)
            .filter(\.$storeId == source.id!)
            .all()
            .map(\.blobId)

        let targetBlobIds = Set(try await BlobLocation.query(on: req.db)
            .filter(\.$storeId == target.id!)
            .all()
            .map(\.blobId))

        let missingBlobIds = sourceBlobIds.filter { !targetBlobIds.contains($0) }

        // Create replication run record
        let run = ReplicationRun(
            workspaceId: ctx.workspace.id!,
            sourceStoreId: source.id!,
            targetStoreId: target.id!,
            status: "running",
            filesTotal: missingBlobIds.count
        )
        run.startedAt = Date()
        try await run.save(on: req.db)

        // Perform sync (in the request for now; a production system would use a background job)
        let sourceStorage = try await resolveStorageForStore(source, on: req.db)
        let targetStorage = try await resolveStorageForStore(target, on: req.db)

        var synced = 0
        var errors = 0

        for blobId in missingBlobIds {
            guard let sourceLocation = try await BlobLocation.query(on: req.db)
                .filter(\.$blobId == blobId)
                .filter(\.$storeId == source.id!)
                .first()
            else { continue }

            do {
                let result = try await sourceStorage.download(path: sourceLocation.storagePath)
                let contentType = result.contentType
                _ = try await targetStorage.upload(
                    path: sourceLocation.storagePath,
                    data: result.data,
                    contentType: contentType,
                    metadata: nil
                )

                let location = BlobLocation(
                    blobId: blobId,
                    storeId: target.id!,
                    storagePath: sourceLocation.storagePath
                )
                location.verifiedAt = Date()
                try await location.save(on: req.db)
                synced += 1
            } catch {
                errors += 1
            }
        }

        run.filesSynced = synced
        run.errors = errors
        run.status = errors == 0 ? "completed" : "completed_with_errors"
        run.completedAt = Date()
        try await run.save(on: req.db)

        return req.redirect(to: "/\(ctx.workspace.slug)/stores?success=sync_complete")
    }
}

// MARK: - Helpers

/// Build a StorageProvider from a Store model by loading its secrets.
func resolveStorageForStore(_ store: Store, on db: Database) async throws -> any StorageProvider {
    guard store.provider != "local" else {
        return LocalStorageAdapter()
    }

    guard let secret = try await StoreSecret.query(on: db)
        .filter(\.$storeId == store.id!)
        .first()
    else {
        throw Abort(.internalServerError, reason: "Missing credentials for store \(store.name)")
    }

    let encryptionSecret = Environment.get("S3_API_KEY_ENCRYPTION_SECRET")
        ?? Environment.get("PLUGIN_ENCRYPTION_SECRET")
        ?? "locker-dev-encryption-secret"

    let decryptedSecret = try EncryptionService.decrypt(secret.encryptedSecretKey, secret: encryptionSecret)

    let s3Config = S3StorageConfig(
        accessKeyId: secret.accessKeyId,
        secretAccessKey: decryptedSecret,
        region: store.region ?? "us-east-1",
        bucket: store.bucket,
        endpoint: store.endpoint
    )
    return S3StorageAdapter(config: s3Config)
}
