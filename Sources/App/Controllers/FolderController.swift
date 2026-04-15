import Vapor
import Fluent
import LockerDatabase

struct FolderController: RouteCollection {
    func boot(routes: RoutesBuilder) throws {
        let workspace = routes.grouped(":slug").grouped(WorkspaceMiddleware())

        workspace.post("folders", use: createFolder)
        workspace.post("folders", ":folderId", "rename", use: renameFolder)
        workspace.post("folders", ":folderId", "move", use: moveFolder)
        workspace.post("folders", ":folderId", "delete", use: deleteFolder)
    }

    // MARK: - Create

    struct CreateFolderRequest: Content {
        let name: String
        let parentId: UUID?
    }

    @Sendable
    func createFolder(req: Request) async throws -> Response {
        let ctx = try req.workspaceContext
        let user = try req.authenticatedUser
        let input = try req.content.decode(CreateFolderRequest.self)

        // Validate parent folder
        if let parentId = input.parentId {
            let parent = try await Folder.query(on: req.db)
                .filter(\.$workspaceId == ctx.workspace.id!)
                .filter(\.$id == parentId)
                .first()
            guard parent != nil else {
                throw Abort(.notFound, reason: "Parent folder not found")
            }
        }

        // Prevent duplicate folder names in the same parent
        let duplicateQuery = Folder.query(on: req.db)
            .filter(\.$workspaceId == ctx.workspace.id!)
            .filter(\.$name == input.name)
        if let parentId = input.parentId {
            duplicateQuery.filter(\.$parentId == parentId)
        } else {
            duplicateQuery.filter(\.$parentId == .null)
        }
        if try await duplicateQuery.count() > 0 {
            let parentParam = input.parentId.map { "?folderId=\($0)" } ?? ""
            return req.redirect(to: "/\(ctx.workspace.slug)/files\(parentParam)")
        }

        let folder = Folder(
            workspaceId: ctx.workspace.id!,
            userId: user.id,
            parentId: input.parentId,
            name: input.name
        )
        try await folder.save(on: req.db)

        // Redirect back to the current folder view
        let parentParam = input.parentId.map { "?folderId=\($0)" } ?? ""
        return req.redirect(to: "/\(ctx.workspace.slug)/files\(parentParam)")
    }

    // MARK: - Rename

    struct RenameFolderRequest: Content {
        let name: String
    }

    @Sendable
    func renameFolder(req: Request) async throws -> Response {
        let ctx = try req.workspaceContext
        guard let folderId = req.parameters.get("folderId", as: UUID.self) else {
            throw Abort(.badRequest)
        }
        let input = try req.content.decode(RenameFolderRequest.self)

        guard let folder = try await Folder.query(on: req.db)
            .filter(\.$id == folderId)
            .filter(\.$workspaceId == ctx.workspace.id!)
            .first()
        else {
            throw Abort(.notFound)
        }

        folder.name = input.name
        try await folder.save(on: req.db)

        let parentParam = folder.parentId.map { "?folderId=\($0)" } ?? ""
        return req.redirect(to: "/\(ctx.workspace.slug)/files\(parentParam)")
    }

    // MARK: - Move

    struct MoveFolderRequest: Content {
        let targetFolderId: UUID?
    }

    @Sendable
    func moveFolder(req: Request) async throws -> Response {
        let ctx = try req.workspaceContext
        guard let folderId = req.parameters.get("folderId", as: UUID.self) else {
            throw Abort(.badRequest)
        }
        let input = try req.content.decode(MoveFolderRequest.self)

        // Prevent moving folder into itself or descendants
        if let targetId = input.targetFolderId {
            var currentId: UUID? = targetId
            while let cid = currentId {
                if cid == folderId {
                    throw Abort(.badRequest, reason: "Cannot move folder into itself or its subfolder")
                }
                let parent = try await Folder.query(on: req.db)
                    .filter(\.$id == cid)
                    .filter(\.$workspaceId == ctx.workspace.id!)
                    .first()
                currentId = parent?.parentId
            }
        }

        guard let folder = try await Folder.query(on: req.db)
            .filter(\.$id == folderId)
            .filter(\.$workspaceId == ctx.workspace.id!)
            .first()
        else {
            throw Abort(.notFound)
        }

        folder.parentId = input.targetFolderId
        try await folder.save(on: req.db)

        return req.redirect(to: "/\(ctx.workspace.slug)/files")
    }

    // MARK: - Delete

    @Sendable
    func deleteFolder(req: Request) async throws -> Response {
        let ctx = try req.workspaceContext
        guard let folderId = req.parameters.get("folderId", as: UUID.self) else {
            throw Abort(.badRequest)
        }

        try await deleteFolderRecursive(on: req.db, workspaceId: ctx.workspace.id!, folderId: folderId)

        return req.redirect(to: "/\(ctx.workspace.slug)/files")
    }

    // Recursively delete a folder and its children, moving files to root
    private func deleteFolderRecursive(on db: Database, workspaceId: UUID, folderId: UUID) async throws {
        // Get all subfolders
        let subfolders = try await Folder.query(on: db)
            .filter(\.$parentId == folderId)
            .filter(\.$workspaceId == workspaceId)
            .all()

        for subfolder in subfolders {
            try await deleteFolderRecursive(on: db, workspaceId: workspaceId, folderId: subfolder.id!)
        }

        // Move files in this folder to root
        let filesInFolder = try await FileModel.query(on: db)
            .filter(\.$folderId == folderId)
            .filter(\.$workspaceId == workspaceId)
            .all()

        for file in filesInFolder {
            file.folderId = nil
            try await file.save(on: db)
        }

        // Delete the folder
        try await Folder.query(on: db)
            .filter(\.$id == folderId)
            .filter(\.$workspaceId == workspaceId)
            .delete()
    }
}

// MARK: - Breadcrumb Helper

func buildBreadcrumbs(folderId: UUID?, workspaceId: UUID, on db: Database) async throws -> [(id: String, name: String)] {
    guard let startId = folderId else { return [] }

    var breadcrumbs: [(id: String, name: String)] = []
    var currentId: UUID? = startId

    while let cid = currentId {
        guard let folder = try await Folder.query(on: db)
            .filter(\.$id == cid)
            .filter(\.$workspaceId == workspaceId)
            .first()
        else { break }

        breadcrumbs.insert((id: folder.id!.uuidString, name: folder.name), at: 0)
        currentId = folder.parentId
    }

    return breadcrumbs
}
