import Vapor
import Fluent
import LockerDatabase
import LockerCore

struct TagController: RouteCollection {
    func boot(routes: RoutesBuilder) throws {
        let workspace = routes.grouped(":slug").grouped(WorkspaceMiddleware())
        workspace.get("tags", use: tagsPage)
        workspace.post("tags", use: createTag)
        workspace.post("tags", ":tagId", "update", use: updateTag)
        workspace.post("tags", ":tagId", "delete", use: deleteTag)
        workspace.post("files", ":fileId", "tags", use: setFileTags)
    }

    // MARK: - Tags Page

    struct TagsContext: Encodable {
        let title: String
        let user: AuthenticatedUser
        let workspace: WorkspaceController.WorkspaceItem
        let tags: [TagEntry]
    }

    struct TagEntry: Encodable {
        let id: String
        let name: String
        let slug: String
        let color: String?
        let fileCount: Int
    }

    @Sendable
    func tagsPage(req: Request) async throws -> View {
        let ctx = try req.workspaceContext
        let user = try req.authenticatedUser

        let allTags = try await Tag.query(on: req.db)
            .filter(\.$workspaceId == ctx.workspace.id!)
            .sort(\.$name)
            .all()

        var entries: [TagEntry] = []
        for tag in allTags {
            let count = try await FileTag.query(on: req.db)
                .filter(\.$tagId == tag.id!)
                .count()
            entries.append(TagEntry(
                id: tag.id!.uuidString,
                name: tag.name,
                slug: tag.slug,
                color: tag.color,
                fileCount: count
            ))
        }

        let wsItem = WorkspaceController.WorkspaceItem(
            id: ctx.workspace.id!.uuidString, name: ctx.workspace.name,
            slug: ctx.workspace.slug, role: ctx.membership.role,
            storageUsed: ctx.workspace.storageUsed, storageLimit: ctx.workspace.storageLimit
        )

        return try await req.view.render("pages/tags", TagsContext(
            title: "Tags", user: user, workspace: wsItem, tags: entries
        ))
    }

    // MARK: - Create Tag

    struct CreateTagRequest: Content {
        let name: String
        let color: String?
    }

    @Sendable
    func createTag(req: Request) async throws -> Response {
        let ctx = try req.workspaceContext
        let input = try req.content.decode(CreateTagRequest.self)

        let slug = generateTagSlug(from: input.name)

        // Check uniqueness
        let existing = try await Tag.query(on: req.db)
            .filter(\.$workspaceId == ctx.workspace.id!)
            .filter(\.$slug == slug)
            .first()

        if existing != nil {
            return req.redirect(to: "/\(ctx.workspace.slug)/tags?error=exists")
        }

        let tag = Tag(
            workspaceId: ctx.workspace.id!,
            name: input.name.trimmingCharacters(in: .whitespaces),
            slug: slug,
            color: input.color
        )
        try await tag.save(on: req.db)

        return req.redirect(to: "/\(ctx.workspace.slug)/tags")
    }

    // MARK: - Update Tag

    struct UpdateTagRequest: Content {
        let name: String?
        let color: String?
    }

    @Sendable
    func updateTag(req: Request) async throws -> Response {
        let ctx = try req.workspaceContext
        guard let tagId = req.parameters.get("tagId", as: UUID.self) else {
            throw Abort(.badRequest)
        }
        let input = try req.content.decode(UpdateTagRequest.self)

        guard let tag = try await Tag.query(on: req.db)
            .filter(\.$id == tagId)
            .filter(\.$workspaceId == ctx.workspace.id!)
            .first()
        else { throw Abort(.notFound) }

        if let name = input.name, !name.isEmpty {
            tag.name = name.trimmingCharacters(in: .whitespaces)
            tag.slug = generateTagSlug(from: name)
        }
        if let color = input.color {
            tag.color = color.isEmpty ? nil : color
        }

        try await tag.save(on: req.db)
        return req.redirect(to: "/\(ctx.workspace.slug)/tags")
    }

    // MARK: - Delete Tag

    @Sendable
    func deleteTag(req: Request) async throws -> Response {
        let ctx = try req.workspaceContext
        guard let tagId = req.parameters.get("tagId", as: UUID.self) else {
            throw Abort(.badRequest)
        }

        // Cascade: file_tags referencing this tag are auto-deleted by FK
        try await Tag.query(on: req.db)
            .filter(\.$id == tagId)
            .filter(\.$workspaceId == ctx.workspace.id!)
            .delete()

        return req.redirect(to: "/\(ctx.workspace.slug)/tags")
    }

    // MARK: - Set File Tags

    struct SetFileTagsRequest: Content {
        let tagIds: [UUID]
    }

    @Sendable
    func setFileTags(req: Request) async throws -> Response {
        let ctx = try req.workspaceContext
        guard let fileId = req.parameters.get("fileId", as: UUID.self) else {
            throw Abort(.badRequest)
        }
        let input = try req.content.decode(SetFileTagsRequest.self)

        // Verify file belongs to workspace
        guard try await FileModel.query(on: req.db)
            .filter(\.$id == fileId)
            .filter(\.$workspaceId == ctx.workspace.id!)
            .first() != nil
        else { throw Abort(.notFound, reason: "File not found") }

        // Verify all tags belong to workspace
        let uniqueTagIds = Array(Set(input.tagIds))
        if !uniqueTagIds.isEmpty {
            let validCount = try await Tag.query(on: req.db)
                .filter(\.$id ~~ uniqueTagIds)
                .filter(\.$workspaceId == ctx.workspace.id!)
                .count()
            guard validCount == uniqueTagIds.count else {
                throw Abort(.badRequest, reason: "One or more tags not found")
            }
        }

        // Delete existing file tags
        try await FileTag.query(on: req.db)
            .filter(\.$fileId == fileId)
            .delete()

        // Insert new ones
        for tagId in uniqueTagIds {
            let ft = FileTag(fileId: fileId, tagId: tagId)
            try await ft.save(on: req.db)
        }

        // Redirect back to the file browser
        let file = try await FileModel.find(fileId, on: req.db)
        let folderParam = file?.folderId.map { "?folderId=\($0)" } ?? ""
        return req.redirect(to: "/\(ctx.workspace.slug)/files\(folderParam)")
    }
}

// MARK: - Helper to get tags for files (used by FileController)

func getFileTagsMap(fileIds: [UUID], workspaceId: UUID, on db: Database) async throws -> [UUID: [(id: String, name: String, color: String?)]] {
    guard !fileIds.isEmpty else { return [:] }

    let fileTags = try await FileTag.query(on: db)
        .filter(\.$fileId ~~ fileIds)
        .all()

    let tagIds = Array(Set(fileTags.map(\.tagId)))
    guard !tagIds.isEmpty else { return [:] }

    let tags = try await Tag.query(on: db)
        .filter(\.$id ~~ tagIds)
        .filter(\.$workspaceId == workspaceId)
        .all()

    let tagMap = Dictionary(uniqueKeysWithValues: tags.compactMap { t in
        t.id.map { ($0, t) }
    })

    var result: [UUID: [(id: String, name: String, color: String?)]] = [:]
    for ft in fileTags {
        if let tag = tagMap[ft.tagId] {
            result[ft.fileId, default: []].append((
                id: tag.id!.uuidString,
                name: tag.name,
                color: tag.color
            ))
        }
    }
    return result
}
