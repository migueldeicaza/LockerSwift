import Vapor
import Fluent
import LockerDatabase
import LockerCore
import LockerS3API

struct S3KeyController: RouteCollection {
    func boot(routes: RoutesBuilder) throws {
        let workspace = routes.grouped(":slug")
            .grouped(WorkspaceMiddleware())
            .grouped(WorkspaceAdminMiddleware())

        workspace.get("s3-keys", use: listKeys)
        workspace.post("s3-keys", use: createKey)
        workspace.post("s3-keys", ":keyId", "revoke", use: revokeKey)
        workspace.post("s3-keys", ":keyId", "delete", use: deleteKey)
    }

    // MARK: - List

    struct S3KeysContext: Encodable {
        let title: String
        let user: AuthenticatedUser
        let workspace: WorkspaceController.WorkspaceItem
        let keys: [S3KeyEntry]
        let newKey: NewKeyInfo?
    }

    struct S3KeyEntry: Encodable {
        let id: String
        let accessKeyId: String
        let name: String
        let permissions: String
        let isActive: Bool
        let lastUsedAt: String?
        let createdAt: String
    }

    struct NewKeyInfo: Encodable {
        let accessKeyId: String
        let secretKey: String
    }

    @Sendable
    func listKeys(req: Request) async throws -> View {
        let ctx = try req.workspaceContext
        let user = try req.authenticatedUser

        let keys = try await S3ApiKey.query(on: req.db)
            .filter(\.$workspaceId == ctx.workspace.id!)
            .sort(\.$createdAt, .descending)
            .all()

        let entries = keys.map { k in
            S3KeyEntry(
                id: k.id!.uuidString,
                accessKeyId: k.accessKeyId,
                name: k.name,
                permissions: k.permissions,
                isActive: k.isActive,
                lastUsedAt: k.lastUsedAt?.formatted(.iso8601),
                createdAt: k.createdAt?.formatted(.iso8601) ?? ""
            )
        }

        // Check for freshly created key in session
        let newKey: NewKeyInfo? = req.query[String.self, at: "newAccessKey"].flatMap { ak in
            req.query[String.self, at: "newSecret"].map { sk in
                NewKeyInfo(accessKeyId: ak, secretKey: sk)
            }
        }

        let wsItem = WorkspaceController.WorkspaceItem(
            id: ctx.workspace.id!.uuidString, name: ctx.workspace.name,
            slug: ctx.workspace.slug, role: ctx.membership.role,
            storageUsed: ctx.workspace.storageUsed, storageLimit: ctx.workspace.storageLimit
        )

        return try await req.view.render("pages/s3-keys", S3KeysContext(
            title: "S3 API Keys", user: user, workspace: wsItem,
            keys: entries, newKey: newKey
        ))
    }

    // MARK: - Create

    struct CreateKeyRequest: Content {
        let name: String
        let permissions: String?
    }

    @Sendable
    func createKey(req: Request) async throws -> Response {
        let ctx = try req.workspaceContext
        let user = try req.authenticatedUser
        let input = try req.content.decode(CreateKeyRequest.self)

        let accessKeyId = generateS3AccessKeyId()
        let secretKey = generateS3SecretKey()

        let encryptionSecret = Environment.get("S3_API_KEY_ENCRYPTION_SECRET") ?? "locker-dev-encryption-secret"
        let encryptedSecret = try EncryptionService.encrypt(secretKey, secret: encryptionSecret)

        let key = S3ApiKey(
            workspaceId: ctx.workspace.id!,
            userId: user.id,
            accessKeyId: accessKeyId,
            encryptedSecret: encryptedSecret,
            name: input.name,
            permissions: input.permissions ?? "readwrite"
        )
        try await key.save(on: req.db)

        // Pass the secret in the redirect so it can be shown once
        let encodedSecret = secretKey.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? secretKey
        return req.redirect(to: "/\(ctx.workspace.slug)/s3-keys?newAccessKey=\(accessKeyId)&newSecret=\(encodedSecret)")
    }

    // MARK: - Revoke / Delete

    @Sendable
    func revokeKey(req: Request) async throws -> Response {
        let ctx = try req.workspaceContext
        guard let keyId = req.parameters.get("keyId", as: UUID.self) else { throw Abort(.badRequest) }

        guard let key = try await S3ApiKey.query(on: req.db)
            .filter(\.$id == keyId).filter(\.$workspaceId == ctx.workspace.id!).first()
        else { throw Abort(.notFound) }

        key.isActive = false
        try await key.save(on: req.db)
        return req.redirect(to: "/\(ctx.workspace.slug)/s3-keys")
    }

    @Sendable
    func deleteKey(req: Request) async throws -> Response {
        let ctx = try req.workspaceContext
        guard let keyId = req.parameters.get("keyId", as: UUID.self) else { throw Abort(.badRequest) }

        try await S3ApiKey.query(on: req.db)
            .filter(\.$id == keyId).filter(\.$workspaceId == ctx.workspace.id!).delete()
        return req.redirect(to: "/\(ctx.workspace.slug)/s3-keys")
    }
}
