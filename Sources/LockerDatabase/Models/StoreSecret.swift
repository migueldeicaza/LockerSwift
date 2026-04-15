import Fluent
import Foundation

/// Encrypted credentials for a store (access key + secret).
public final class StoreSecret: Model, @unchecked Sendable {
    public static let schema = "store_secrets"

    @ID(key: .id)
    public var id: UUID?

    @Field(key: "store_id")
    public var storeId: UUID

    @Field(key: "access_key_id")
    public var accessKeyId: String

    /// AES-256-GCM encrypted secret access key
    @Field(key: "encrypted_secret_key")
    public var encryptedSecretKey: String

    @Timestamp(key: "created_at", on: .create)
    public var createdAt: Date?

    public init() {}

    public init(
        id: UUID? = nil,
        storeId: UUID,
        accessKeyId: String,
        encryptedSecretKey: String
    ) {
        self.id = id
        self.storeId = storeId
        self.accessKeyId = accessKeyId
        self.encryptedSecretKey = encryptedSecretKey
    }
}
