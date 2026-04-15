import Fluent
import Foundation

public final class Notification: Model, @unchecked Sendable {
    public static let schema = "notifications"

    @ID(key: .id)
    public var id: UUID?

    @Field(key: "user_id")
    public var userId: String

    @Field(key: "type")
    public var type: String

    @Field(key: "title")
    public var title: String

    @OptionalField(key: "body")
    public var body: String?

    @OptionalField(key: "action_url")
    public var actionUrl: String?

    @OptionalField(key: "metadata")
    public var metadata: String?  // JSON string

    @Field(key: "read")
    public var read: Bool

    @Timestamp(key: "created_at", on: .create)
    public var createdAt: Date?

    public init() {}

    public init(
        id: UUID? = nil,
        userId: String,
        type: String,
        title: String,
        body: String? = nil,
        actionUrl: String? = nil
    ) {
        self.id = id
        self.userId = userId
        self.type = type
        self.title = title
        self.body = body
        self.actionUrl = actionUrl
        self.read = false
    }
}
