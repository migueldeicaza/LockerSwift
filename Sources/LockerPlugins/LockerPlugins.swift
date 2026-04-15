import Foundation
import Vapor
import Fluent
import LockerCore
import LockerDatabase

// MARK: - Plugin Handler Protocol

/// Protocol for built-in plugin handlers.
public protocol PluginHandler: Sendable {
    var slug: String { get }

    /// Execute a plugin action.
    func execute(
        action: String,
        targetType: String,
        targetId: UUID,
        workspaceId: UUID,
        userId: String,
        config: [String: String],
        on db: Database
    ) async throws -> PluginActionResult
}

public struct PluginActionResult: Content, Sendable {
    public let success: Bool
    public let message: String?
    public let data: [String: String]?

    public init(success: Bool, message: String? = nil, data: [String: String]? = nil) {
        self.success = success
        self.message = message
        self.data = data
    }
}

// MARK: - Plugin Registry

/// Central registry for built-in plugin handlers.
public final class PluginRegistry: Sendable {
    public static let shared = PluginRegistry()

    private let handlers: [String: any PluginHandler]

    private init() {
        let builtIn: [any PluginHandler] = [
            TranscriptionPluginHandler(),
            FTSPluginHandler(),
            GoogleDrivePluginHandler(),
        ]
        var map: [String: any PluginHandler] = [:]
        for h in builtIn { map[h.slug] = h }
        self.handlers = map
    }

    public func handler(for slug: String) -> (any PluginHandler)? {
        handlers[slug]
    }

    public var allSlugs: [String] {
        Array(handlers.keys)
    }
}

// MARK: - Built-in: Transcription Plugin

/// Transcription plugin — uses the LLM gateway to OCR images and PDFs.
struct TranscriptionPluginHandler: PluginHandler {
    let slug = "ai-transcription"

    func execute(
        action: String,
        targetType: String,
        targetId: UUID,
        workspaceId: UUID,
        userId: String,
        config: [String: String],
        on db: Database
    ) async throws -> PluginActionResult {
        guard action == "transcribe", targetType == "file" else {
            return PluginActionResult(success: false, message: "Unsupported action")
        }

        guard let file = try await FileModel.query(on: db)
            .filter(\.$id == targetId)
            .filter(\.$workspaceId == workspaceId)
            .first()
        else {
            return PluginActionResult(success: false, message: "File not found")
        }

        let mime = file.mimeType.lowercased()
        guard mime.hasPrefix("image/") || mime == "application/pdf" else {
            return PluginActionResult(success: false, message: "Only images and PDFs can be transcribed")
        }

        // Create or update transcription record
        let existing = try await FileTranscription.query(on: db)
            .filter(\.$fileId == targetId)
            .filter(\.$pluginSlug == slug)
            .first()

        if let existing = existing {
            existing.status = "processing"
            existing.errorMessage = nil
            try await existing.save(on: db)
        } else {
            let transcription = FileTranscription(
                fileId: targetId,
                workspaceId: workspaceId,
                pluginSlug: slug,
                status: "processing"
            )
            try await transcription.save(on: db)
        }

        // The actual LLM call is dispatched by the controller that has access
        // to the storage provider (to download the file) and the LLM gateway.
        // This handler just manages the transcription record lifecycle.

        return PluginActionResult(
            success: true,
            message: "Transcription queued for \(file.name)"
        )
    }
}

// MARK: - Built-in: Full-Text Search Plugin

/// FTS plugin — indexes text-based files using SQLite FTS5.
struct FTSPluginHandler: PluginHandler {
    let slug = "fts-search"

    /// Searchable MIME types for FTS indexing.
    static let indexableMIMETypes = Set([
        "text/plain", "text/markdown", "text/csv", "text/html", "text/css",
        "application/json", "application/xml", "application/javascript",
    ])

    func execute(
        action: String,
        targetType: String,
        targetId: UUID,
        workspaceId: UUID,
        userId: String,
        config: [String: String],
        on db: Database
    ) async throws -> PluginActionResult {
        switch action {
        case "index":
            return PluginActionResult(
                success: true,
                message: "File queued for FTS indexing"
            )

        case "search":
            guard let query = config["query"], !query.isEmpty else {
                return PluginActionResult(success: false, message: "No search query provided")
            }
            // FTS search is handled by the FTSService directly.
            // This handler just validates the action.
            return PluginActionResult(
                success: true,
                message: "Search dispatched",
                data: ["query": query]
            )

        case "reindex-all":
            return PluginActionResult(
                success: true,
                message: "Full reindex queued for workspace"
            )

        default:
            return PluginActionResult(success: false, message: "Unknown action: \(action)")
        }
    }
}

// MARK: - Built-in: Google Drive Sync Plugin

/// Google Drive sync plugin — imports files from Google Drive into the workspace.
struct GoogleDrivePluginHandler: PluginHandler {
    let slug = "google-drive"

    func execute(
        action: String,
        targetType: String,
        targetId: UUID,
        workspaceId: UUID,
        userId: String,
        config: [String: String],
        on db: Database
    ) async throws -> PluginActionResult {
        switch action {
        case "export-file":
            guard let googleFileId = config["googleFileId"] else {
                return PluginActionResult(success: false, message: "No Google file ID provided")
            }
            guard let accessToken = config["accessToken"], !accessToken.isEmpty else {
                return PluginActionResult(success: false, message: "No Google access token. Reconnect Google Drive.")
            }

            // Download from Google Drive API
            let url = URL(string: "https://www.googleapis.com/drive/v3/files/\(googleFileId)?alt=media")!
            var request = URLRequest(url: url)
            request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")

            let (data, response) = try await URLSession.shared.data(for: request)
            guard let httpResponse = response as? HTTPURLResponse,
                  httpResponse.statusCode == 200
            else {
                return PluginActionResult(success: false, message: "Failed to download from Google Drive")
            }

            let contentType = httpResponse.value(forHTTPHeaderField: "Content-Type") ?? "application/octet-stream"
            let fileName = config["fileName"] ?? "imported-file"

            return PluginActionResult(
                success: true,
                message: "Imported \(fileName) (\(data.count) bytes)",
                data: [
                    "fileName": fileName,
                    "contentType": contentType,
                    "size": String(data.count),
                ]
            )

        case "list-files":
            guard let accessToken = config["accessToken"], !accessToken.isEmpty else {
                return PluginActionResult(success: false, message: "No Google access token")
            }

            let url = URL(string: "https://www.googleapis.com/drive/v3/files?pageSize=50&fields=files(id,name,mimeType,size)")!
            var request = URLRequest(url: url)
            request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")

            let (data, _) = try await URLSession.shared.data(for: request)
            let json = String(data: data, encoding: .utf8) ?? "[]"

            return PluginActionResult(
                success: true,
                message: "Listed Google Drive files",
                data: ["files": json]
            )

        default:
            return PluginActionResult(success: false, message: "Unknown action: \(action)")
        }
    }
}
