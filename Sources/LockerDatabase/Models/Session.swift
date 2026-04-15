import Fluent
import Foundation

public final class Session: Model, @unchecked Sendable {
    public static let schema = "sessions"

    @ID(custom: "id", generatedBy: .user)
    public var id: String?

    @Parent(key: "user_id")
    public var user: User

    @Field(key: "token")
    public var token: String

    @Field(key: "expires_at")
    public var expiresAt: Date

    @OptionalField(key: "ip_address")
    public var ipAddress: String?

    @OptionalField(key: "user_agent")
    public var userAgent: String?

    @Timestamp(key: "created_at", on: .create)
    public var createdAt: Date?

    @Timestamp(key: "updated_at", on: .update)
    public var updatedAt: Date?

    public init() {}

    public init(
        id: String,
        userID: String,
        token: String,
        expiresAt: Date,
        ipAddress: String? = nil,
        userAgent: String? = nil
    ) {
        self.id = id
        self.$user.id = userID
        self.token = token
        self.expiresAt = expiresAt
        self.ipAddress = ipAddress
        self.userAgent = userAgent
    }
}
