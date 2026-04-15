import Fluent
import Foundation

public final class User: Model, @unchecked Sendable {
    public static let schema = "users"

    @ID(custom: "id", generatedBy: .user)
    public var id: String?

    @Field(key: "email")
    public var email: String

    @OptionalField(key: "name")
    public var name: String?

    @Field(key: "email_verified")
    public var emailVerified: Bool

    @OptionalField(key: "image")
    public var image: String?

    @Field(key: "storage_used")
    public var storageUsed: Int64

    @Field(key: "storage_limit")
    public var storageLimit: Int64

    @Timestamp(key: "created_at", on: .create)
    public var createdAt: Date?

    @Timestamp(key: "updated_at", on: .update)
    public var updatedAt: Date?

    // Relations
    @Children(for: \.$user)
    public var sessions: [Session]

    @Children(for: \.$user)
    public var accounts: [Account]

    public init() {}

    public init(
        id: String,
        email: String,
        name: String? = nil,
        emailVerified: Bool = false,
        image: String? = nil,
        storageUsed: Int64 = 0,
        storageLimit: Int64 = 5_368_709_120
    ) {
        self.id = id
        self.email = email
        self.name = name
        self.emailVerified = emailVerified
        self.image = image
        self.storageUsed = storageUsed
        self.storageLimit = storageLimit
    }
}
