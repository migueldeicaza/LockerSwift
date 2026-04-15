import Vapor
import Fluent
import LockerDatabase
import LockerCore
import LockerStorage

struct StorageConfigController: RouteCollection {
    func boot(routes: RoutesBuilder) throws {
        let workspace = routes.grouped(":slug")
            .grouped(WorkspaceMiddleware())
            .grouped(WorkspaceAdminMiddleware())

        workspace.get("storage", use: storageConfigPage)
        workspace.post("storage", use: saveConfig)
        workspace.post("storage", "test", use: testConfig)
        workspace.post("storage", "remove", use: removeConfig)
    }

    // MARK: - Page

    struct StorageConfigContext: Encodable {
        let title: String
        let user: AuthenticatedUser
        let workspace: WorkspaceController.WorkspaceItem
        let config: ConfigEntry?
        let success: String?
        let error: String?
    }

    struct ConfigEntry: Encodable {
        let id: String
        let provider: String
        let bucket: String
        let region: String?
        let endpoint: String?
        let isActive: Bool
        let lastTestedAt: String?
        let createdAt: String
    }

    @Sendable
    func storageConfigPage(req: Request) async throws -> View {
        let ctx = try req.workspaceContext
        let user = try req.authenticatedUser

        let config = try await WorkspaceStorageConfig.query(on: req.db)
            .filter(\.$workspaceId == ctx.workspace.id!)
            .filter(\.$isActive == true)
            .first()

        let entry = config.map { c in
            ConfigEntry(
                id: c.id!.uuidString,
                provider: c.provider,
                bucket: c.bucket,
                region: c.region,
                endpoint: c.endpoint,
                isActive: c.isActive,
                lastTestedAt: c.lastTestedAt?.formatted(.iso8601),
                createdAt: c.createdAt?.formatted(.iso8601) ?? ""
            )
        }

        let wsItem = WorkspaceController.WorkspaceItem(
            id: ctx.workspace.id!.uuidString, name: ctx.workspace.name,
            slug: ctx.workspace.slug, role: ctx.membership.role,
            storageUsed: ctx.workspace.storageUsed, storageLimit: ctx.workspace.storageLimit
        )

        let success: String? = req.query[String.self, at: "success"]
        let error: String? = req.query[String.self, at: "error"]

        return try await req.view.render("pages/storage-config", StorageConfigContext(
            title: "Storage Config", user: user, workspace: wsItem,
            config: entry, success: success, error: error
        ))
    }

    // MARK: - Save Config

    struct SaveConfigRequest: Content {
        let provider: String
        let bucket: String
        let region: String?
        let endpoint: String?
        let accessKeyId: String
        let secretAccessKey: String
        let accountId: String?  // R2 only
    }

    @Sendable
    func saveConfig(req: Request) async throws -> Response {
        let ctx = try req.workspaceContext
        let input = try req.content.decode(SaveConfigRequest.self)

        let encryptionSecret = Environment.get("S3_API_KEY_ENCRYPTION_SECRET")
            ?? Environment.get("PLUGIN_ENCRYPTION_SECRET")
            ?? "locker-dev-encryption-secret"

        // Build credentials JSON
        var credentials: [String: String] = [
            "provider": input.provider,
            "accessKeyId": input.accessKeyId,
            "secretAccessKey": input.secretAccessKey,
        ]
        if let accountId = input.accountId, !accountId.isEmpty {
            credentials["accountId"] = accountId
        }

        let credentialsJSON = try JSONSerialization.data(
            withJSONObject: credentials,
            options: [.sortedKeys]
        )
        let credentialsString = String(data: credentialsJSON, encoding: .utf8)!

        let encrypted = try EncryptionService.encrypt(credentialsString, secret: encryptionSecret)

        // Determine endpoint for R2
        var endpoint = input.endpoint
        if input.provider == "r2", let accountId = input.accountId, !accountId.isEmpty {
            endpoint = "https://\(accountId).r2.cloudflarestorage.com"
        }

        // Deactivate existing config
        try await WorkspaceStorageConfig.query(on: req.db)
            .filter(\.$workspaceId == ctx.workspace.id!)
            .filter(\.$isActive == true)
            .set(\.$isActive, to: false)
            .update()

        // Create new config
        let config = WorkspaceStorageConfig(
            workspaceId: ctx.workspace.id!,
            provider: input.provider,
            bucket: input.bucket,
            region: input.region,
            endpoint: endpoint,
            encryptedCredentials: encrypted
        )
        try await config.save(on: req.db)

        return req.redirect(to: "/\(ctx.workspace.slug)/storage?success=saved")
    }

    // MARK: - Test Config

    @Sendable
    func testConfig(req: Request) async throws -> Response {
        let ctx = try req.workspaceContext
        let input = try req.content.decode(SaveConfigRequest.self)

        var endpoint = input.endpoint
        if input.provider == "r2", let accountId = input.accountId, !accountId.isEmpty {
            endpoint = "https://\(accountId).r2.cloudflarestorage.com"
        }

        let s3Config = S3StorageConfig(
            accessKeyId: input.accessKeyId,
            secretAccessKey: input.secretAccessKey,
            region: input.region ?? "us-east-1",
            bucket: input.bucket,
            endpoint: endpoint
        )

        let storage = S3StorageAdapter(config: s3Config)
        let testPath = ".locker-connection-test-\(Int(Date().timeIntervalSince1970))"

        do {
            _ = try await storage.upload(
                path: testPath,
                data: Data("connection-test".utf8),
                contentType: "text/plain",
                metadata: nil
            )
            try? await storage.delete(path: testPath)

            // Update last tested timestamp on active config
            try await WorkspaceStorageConfig.query(on: req.db)
                .filter(\.$workspaceId == ctx.workspace.id!)
                .filter(\.$isActive == true)
                .set(\.$lastTestedAt, to: Date())
                .update()

            return req.redirect(to: "/\(ctx.workspace.slug)/storage?success=test_passed")
        } catch {
            let msg = error.localizedDescription.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? "unknown"
            return req.redirect(to: "/\(ctx.workspace.slug)/storage?error=\(msg)")
        }
    }

    // MARK: - Remove Config

    @Sendable
    func removeConfig(req: Request) async throws -> Response {
        let ctx = try req.workspaceContext

        // Deactivate rather than delete — existing files reference this config
        try await WorkspaceStorageConfig.query(on: req.db)
            .filter(\.$workspaceId == ctx.workspace.id!)
            .filter(\.$isActive == true)
            .set(\.$isActive, to: false)
            .update()

        return req.redirect(to: "/\(ctx.workspace.slug)/storage?success=removed")
    }
}
