import Vapor

func routes(_ app: Application) throws {
    // Root redirect
    app.get { req -> Response in
        if req.cookies["locker_session"]?.string != nil {
            return req.redirect(to: "/workspaces")
        }
        return req.redirect(to: "/login")
    }

    // Health check
    app.get("health") { _ in
        ["status": "ok"]
    }

    // Auth routes (public)
    try app.register(collection: AuthController())

    // Protected routes requiring authentication
    let protected = app.grouped(SessionAuthMiddleware())

    // Workspace routes
    try protected.register(collection: WorkspaceController())

    // File & folder routes
    try protected.register(collection: FolderController())
    try protected.register(collection: FileController())
    try protected.register(collection: UploadController())

    // Share & upload link routes (controllers register both auth + public routes)
    try protected.register(collection: ShareController())
    try protected.register(collection: UploadLinkController())

    // Members & invites
    try protected.register(collection: MemberController())

    // Tags
    try protected.register(collection: TagController())

    // Storage config (BYOB)
    try protected.register(collection: StorageConfigController())

    // Tracked links
    try protected.register(collection: TrackedLinkController())

    // Plugins & transcriptions
    try protected.register(collection: PluginController())

    // Notifications
    try protected.register(collection: NotificationController())

    // Knowledge Bases
    try protected.register(collection: KnowledgeBaseController())

    // AI Assistant Chat
    try protected.register(collection: AssistantController())

    // Account settings, onboarding, notification prefs
    try app.register(collection: AccountController())

    // VFS Shell (terminal)
    try protected.register(collection: VFSShellController())

    // S3 API keys (authenticated management)
    try protected.register(collection: S3KeyController())

    // Storage Stores (multi-store sync)
    try protected.register(collection: StoreController())

    // S3 API gateway (uses SigV4 auth, no session needed)
    try app.register(collection: S3APIController())
}
