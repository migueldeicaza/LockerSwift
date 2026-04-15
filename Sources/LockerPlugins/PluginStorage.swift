import Foundation
import Fluent
import Vapor
import LockerDatabase
import LockerStorage

/// Provides file storage scoped to a plugin within a workspace.
/// Files are stored under a `.plugins/{slug}/` folder hierarchy.
public struct PluginStorage: Sendable {
    private let workspaceId: UUID
    private let userId: String
    private let pluginSlug: String
    private let db: any Database
    private let storage: any StorageProvider

    public init(
        workspaceId: UUID,
        userId: String,
        pluginSlug: String,
        db: any Database,
        storage: any StorageProvider
    ) {
        self.workspaceId = workspaceId
        self.userId = userId
        self.pluginSlug = pluginSlug
        self.db = db
        self.storage = storage
    }

    /// Ensure the `.plugins/{slug}/` folder exists, creating if needed.
    private func ensurePluginFolder() async throws -> UUID {
        // Find or create .plugins root
        let rootFolder: Folder
        if let existing = try await Folder.query(on: db)
            .filter(\.$workspaceId == workspaceId)
            .filter(\.$name == ".plugins")
            .filter(\.$parentId == .null)
            .first()
        {
            rootFolder = existing
        } else {
            rootFolder = Folder(
                workspaceId: workspaceId,
                userId: userId,
                parentId: nil,
                name: ".plugins"
            )
            try await rootFolder.save(on: db)
        }

        // Find or create plugin-specific subfolder
        if let existing = try await Folder.query(on: db)
            .filter(\.$workspaceId == workspaceId)
            .filter(\.$name == pluginSlug)
            .filter(\.$parentId == rootFolder.id!)
            .first()
        {
            return existing.id!
        }

        let pluginFolder = Folder(
            workspaceId: workspaceId,
            userId: userId,
            parentId: rootFolder.id,
            name: pluginSlug
        )
        try await pluginFolder.save(on: db)
        return pluginFolder.id!
    }

    /// Upload a file into this plugin's storage folder.
    public func upload(
        fileName: String,
        data: Data,
        contentType: String,
        subPath: String? = nil
    ) async throws -> (fileId: UUID, storagePath: String) {
        var parentFolderId = try await ensurePluginFolder()

        // Create subfolder if specified
        if let sub = subPath, !sub.isEmpty {
            if let existing = try await Folder.query(on: db)
                .filter(\.$workspaceId == workspaceId)
                .filter(\.$name == sub)
                .filter(\.$parentId == parentFolderId)
                .first()
            {
                parentFolderId = existing.id!
            } else {
                let subFolder = Folder(
                    workspaceId: workspaceId,
                    userId: userId,
                    parentId: parentFolderId,
                    name: sub
                )
                try await subFolder.save(on: db)
                parentFolderId = subFolder.id!
            }
        }

        let fileId = UUID()
        let storagePath = "\(workspaceId)/.plugins/\(pluginSlug)/\(fileId)/\(fileName)"

        _ = try await storage.upload(
            path: storagePath,
            data: data,
            contentType: contentType,
            metadata: nil
        )

        let fileRecord = FileModel(
            workspaceId: workspaceId,
            userId: userId,
            folderId: parentFolderId,
            name: fileName,
            mimeType: contentType,
            size: Int64(data.count),
            storagePath: storagePath,
            storageProvider: StorageService.defaultProviderName,
            status: "ready"
        )
        fileRecord.id = fileId
        try await fileRecord.save(on: db)

        // Update workspace storage usage
        if let workspace = try await Workspace.find(workspaceId, on: db) {
            workspace.storageUsed += Int64(data.count)
            try await workspace.save(on: db)
        }

        return (fileId: fileId, storagePath: storagePath)
    }

    /// Download a file previously stored by this plugin.
    public func download(fileId: UUID) async throws -> (data: Data, contentType: String, size: Int) {
        guard let file = try await FileModel.find(fileId, on: db),
              file.workspaceId == workspaceId
        else {
            throw Abort(.notFound, reason: "Plugin file not found")
        }
        return try await storage.download(path: file.storagePath)
    }

    /// Delete a plugin-stored file.
    public func delete(fileId: UUID) async throws {
        guard let file = try await FileModel.find(fileId, on: db),
              file.workspaceId == workspaceId
        else { return }

        try? await storage.delete(path: file.storagePath)
        let size = file.size
        try await file.delete(on: db)

        if let workspace = try await Workspace.find(workspaceId, on: db) {
            workspace.storageUsed = max(0, workspace.storageUsed - size)
            try await workspace.save(on: db)
        }
    }

    /// List files in this plugin's folder.
    public func listFiles(subPath: String? = nil) async throws -> [(id: UUID, name: String, size: Int64, mimeType: String)] {
        var parentFolderId = try await ensurePluginFolder()

        if let sub = subPath, !sub.isEmpty {
            guard let subFolder = try await Folder.query(on: db)
                .filter(\.$workspaceId == workspaceId)
                .filter(\.$name == sub)
                .filter(\.$parentId == parentFolderId)
                .first()
            else { return [] }
            parentFolderId = subFolder.id!
        }

        let files = try await FileModel.query(on: db)
            .filter(\.$workspaceId == workspaceId)
            .filter(\.$folderId == parentFolderId)
            .filter(\.$status == "ready")
            .sort(\.$name)
            .all()

        return files.map { f in
            (id: f.id!, name: f.name, size: f.size, mimeType: f.mimeType)
        }
    }
}
