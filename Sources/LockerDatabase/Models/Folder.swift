import Fluent
import Foundation

public final class Folder: Model, @unchecked Sendable {
    public static let schema = "folders"

    @ID(key: .id)
    public var id: UUID?

    @Field(key: "workspace_id")
    public var workspaceId: UUID

    @Field(key: "user_id")
    public var userId: String

    @OptionalField(key: "parent_id")
    public var parentId: UUID?

    @Field(key: "name")
    public var name: String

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
        userId: String,
        parentId: UUID? = nil,
        name: String,
        color: String? = nil
    ) {
        self.id = id
        self.workspaceId = workspaceId
        self.userId = userId
        self.parentId = parentId
        self.name = name
        self.color = color
    }
}
