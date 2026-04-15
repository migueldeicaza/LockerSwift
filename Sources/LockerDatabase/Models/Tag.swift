import Fluent
import Foundation

public final class Tag: Model, @unchecked Sendable {
    public static let schema = "tags"

    @ID(key: .id)
    public var id: UUID?

    @Field(key: "workspace_id")
    public var workspaceId: UUID

    @Field(key: "name")
    public var name: String

    @Field(key: "slug")
    public var slug: String

    @OptionalField(key: "color")
    public var color: String?

    @Timestamp(key: "created_at", on: .create)
    public var createdAt: Date?

    @Timestamp(key: "updated_at", on: .update)
    public var updatedAt: Date?

    public init() {}

    public init(
        id: UUID? = nil,
        workspaceId: UUID,
        name: String,
        slug: String,
        color: String? = nil
    ) {
        self.id = id
        self.workspaceId = workspaceId
        self.name = name
        self.slug = slug
        self.color = color
    }
}

public final class FileTag: Model, @unchecked Sendable {
    public static let schema = "file_tags"

    @ID(key: .id)
    public var id: UUID?

    @Field(key: "file_id")
    public var fileId: UUID

    @Field(key: "tag_id")
    public var tagId: UUID

    @Timestamp(key: "created_at", on: .create)
    public var createdAt: Date?

    public init() {}

    public init(id: UUID? = nil, fileId: UUID, tagId: UUID) {
        self.id = id
        self.fileId = fileId
        self.tagId = tagId
    }
}
