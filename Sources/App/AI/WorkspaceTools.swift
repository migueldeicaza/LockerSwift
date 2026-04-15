import Foundation
import Fluent
import LockerDatabase
import LockerAI

/// Tool for searching and reading files in the workspace.
struct FileSearchTool: @unchecked Sendable, AssistantTool {
    let name = "search_files"
    let description = "Search for files in the workspace by name or content. Returns matching file names, sizes, and IDs."
    nonisolated(unsafe) let parameters: [String: Any] = [
        "type": "object",
        "properties": [
            "query": ["type": "string", "description": "Search term to match against file names"],
            "mime_type": ["type": "string", "description": "Optional MIME type filter (e.g. 'image/png')"],
            "limit": ["type": "integer", "description": "Max results (default 20)"],
        ],
        "required": ["query"],
    ]

    let db: any Database

    func execute(arguments: [String: Any], context: ToolContext) async throws -> String {
        let queryStr = arguments["query"] as? String ?? ""
        let mimeFilter = arguments["mime_type"] as? String
        let limit = arguments["limit"] as? Int ?? 20

        let fileQuery = FileModel.query(on: db)
            .filter(\.$workspaceId == context.workspaceId)
            .filter(\.$status == "ready")
            .filter(\.$name ~~ queryStr)

        if let mime = mimeFilter {
            fileQuery.filter(\.$mimeType == mime)
        }

        let files = try await fileQuery.range(..<limit).all()

        if files.isEmpty {
            return "No files found matching '\(queryStr)'"
        }

        let results = files.map { f in
            "- \(f.name) (\(f.mimeType), \(formatSize(f.size))) [id: \(f.id!)]"
        }
        return "Found \(files.count) file(s):\n" + results.joined(separator: "\n")
    }

    private func formatSize(_ bytes: Int64) -> String {
        if bytes < 1024 { return "\(bytes) B" }
        let kb = Double(bytes) / 1024
        if kb < 1024 { return String(format: "%.1f KB", kb) }
        return String(format: "%.1f MB", kb / 1024)
    }
}

/// Tool for listing and navigating folders.
struct FolderListTool: @unchecked Sendable, AssistantTool {
    let name = "list_folders"
    let description = "List folders in the workspace, optionally under a parent folder."
    nonisolated(unsafe) let parameters: [String: Any] = [
        "type": "object",
        "properties": [
            "parent_id": ["type": "string", "description": "Parent folder UUID. Omit for root folders."],
        ],
    ]

    let db: any Database

    func execute(arguments: [String: Any], context: ToolContext) async throws -> String {
        let parentId = (arguments["parent_id"] as? String).flatMap(UUID.init(uuidString:))

        let folderQuery = Folder.query(on: db)
            .filter(\.$workspaceId == context.workspaceId)

        if let pid = parentId {
            folderQuery.filter(\.$parentId == pid)
        } else {
            folderQuery.filter(\.$parentId == .null)
        }

        let folders = try await folderQuery.sort(\.$name).all()

        if folders.isEmpty {
            return parentId == nil ? "No folders in workspace root." : "No subfolders."
        }

        let results = folders.map { f in "- 📁 \(f.name) [id: \(f.id!)]" }
        return "Folders:\n" + results.joined(separator: "\n")
    }
}

/// Tool for getting workspace info.
struct WorkspaceInfoTool: @unchecked Sendable, AssistantTool {
    let name = "workspace_info"
    let description = "Get information about the current workspace including storage usage and member count."
    nonisolated(unsafe) let parameters: [String: Any] = [
        "type": "object",
        "properties": [:] as [String: Any],
    ]

    let db: any Database

    func execute(arguments: [String: Any], context: ToolContext) async throws -> String {
        guard let workspace = try await Workspace.find(context.workspaceId, on: db)
        else { return "Workspace not found." }

        let memberCount = try await WorkspaceMember.query(on: db)
            .filter(\.$workspace.$id == context.workspaceId)
            .count()

        let fileCount = try await FileModel.query(on: db)
            .filter(\.$workspaceId == context.workspaceId)
            .filter(\.$status == "ready")
            .count()

        let usedMB = Double(workspace.storageUsed) / (1024 * 1024)
        let limitMB = Double(workspace.storageLimit) / (1024 * 1024)

        return """
        Workspace: \(workspace.name)
        Slug: \(workspace.slug)
        Members: \(memberCount)
        Files: \(fileCount)
        Storage: \(String(format: "%.1f", usedMB)) MB / \(String(format: "%.0f", limitMB)) MB
        """
    }
}

/// Create the default tool registry for a workspace.
func createWorkspaceTools(db: any Database) -> ToolRegistry {
    ToolRegistry(tools: [
        FileSearchTool(db: db),
        FolderListTool(db: db),
        WorkspaceInfoTool(db: db),
    ])
}
