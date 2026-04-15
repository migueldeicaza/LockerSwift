import Fluent
import Foundation

public final class Verification: Model, @unchecked Sendable {
    public static let schema = "verifications"

    @ID(custom: "id", generatedBy: .user)
    public var id: String?

    @Field(key: "identifier")
    public var identifier: String

    @Field(key: "value")
    public var value: String

    @Field(key: "expires_at")
    public var expiresAt: Date

    @Timestamp(key: "created_at", on: .create)
    public var createdAt: Date?

    @Timestamp(key: "updated_at", on: .update)
    public var updatedAt: Date?

    public init() {}
}
