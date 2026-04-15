import Fluent
import Foundation

public final class Account: Model, @unchecked Sendable {
    public static let schema = "accounts"

    @ID(custom: "id", generatedBy: .user)
    public var id: String?

    @Parent(key: "user_id")
    public var user: User

    @Field(key: "account_id")
    public var accountId: String

    @Field(key: "provider_id")
    public var providerId: String

    @OptionalField(key: "access_token")
    public var accessToken: String?

    @OptionalField(key: "refresh_token")
    public var refreshToken: String?

    @OptionalField(key: "access_token_expires_at")
    public var accessTokenExpiresAt: Date?

    @OptionalField(key: "refresh_token_expires_at")
    public var refreshTokenExpiresAt: Date?

    @OptionalField(key: "scope")
    public var scope: String?

    @OptionalField(key: "id_token")
    public var idToken: String?

    @OptionalField(key: "password")
    public var password: String?

    @Timestamp(key: "created_at", on: .create)
    public var createdAt: Date?

    @Timestamp(key: "updated_at", on: .update)
    public var updatedAt: Date?

    public init() {}
}
