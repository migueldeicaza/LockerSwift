import Vapor
import Fluent
import FluentPostgresDriver
import FluentSQLiteDriver
import Leaf
import LockerDatabase

func configure(_ app: Application) async throws {
    // ── Database ──────────────────────────────────────────────────────────
    let dbDriver = Environment.get("DB_DRIVER") ?? "postgres"

    switch dbDriver {
    case "sqlite":
        let sqlitePath = Environment.get("SQLITE_PATH") ?? "locker.sqlite"
        if sqlitePath == ":memory:" {
            app.databases.use(.sqlite(.memory), as: .sqlite)
        } else {
            app.databases.use(.sqlite(.file(sqlitePath)), as: .sqlite)
        }
        app.logger.info("Using SQLite database: \(sqlitePath)")

    default:
        let databaseURL = Environment.get("DATABASE_URL")
            ?? "postgresql://postgres:postgres@localhost:5432/locker"
        try app.databases.use(.postgres(url: databaseURL), as: .psql)
        app.logger.info("Using PostgreSQL database")
    }

    // ── Migrations ────────────────────────────────────────────────────────
    LockerDatabase.addMigrations(to: app)

    // ── Leaf Templates ────────────────────────────────────────────────────
    // Resolve views directory: check for source tree layout first (development),
    // then fall back to Vapor's default (working directory + Resources/Views).
    let sourceViewsPath = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()  // App/
        .appendingPathComponent("Resources/Views")
        .path

    if FileManager.default.fileExists(atPath: sourceViewsPath) {
        app.leaf.configuration.rootDirectory = sourceViewsPath
    }
    app.views.use(.leaf)

    // ── Static Files ──────────────────────────────────────────────────────
    // Same pattern: source tree for dev, working directory for production
    let sourcePublicPath = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .appendingPathComponent("Resources/Public")
        .path

    let publicDir = FileManager.default.fileExists(atPath: sourcePublicPath)
        ? sourcePublicPath
        : app.directory.publicDirectory
    app.middleware.use(FileMiddleware(publicDirectory: publicDir))

    // ── Sessions ──────────────────────────────────────────────────────────
    app.middleware.use(app.sessions.middleware)

    // ── Routes ────────────────────────────────────────────────────────────
    try routes(app)

    // ── Run Migrations ────────────────────────────────────────────────────
    if app.environment != .testing {
        try await app.autoMigrate()
    }
}
