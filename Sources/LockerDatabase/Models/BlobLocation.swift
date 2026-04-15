import Fluent
import Foundation

/// Tracks which blobs are stored in which stores.
/// Enables multi-store replication and fallback downloads.
public final class BlobLocation: Model, @unchecked Sendable {
    public static let schema = "blob_locations"

    @ID(key: .id)
    public var id: UUID?

    @Field(key: "blob_id")
    public var blobId: UUID

    @Field(key: "store_id")
    public var storeId: UUID

    @Field(key: "storage_path")
    public var storagePath: String

    @OptionalField(key: "verified_at")
    public var verifiedAt: Date?

    @Timestamp(key: "created_at", on: .create)
    public var createdAt: Date?

    public init() {}

    public init(
        id: UUID? = nil,
        blobId: UUID,
        storeId: UUID,
        storagePath: String
    ) {
        self.id = id
        self.blobId = blobId
        self.storeId = storeId
        self.storagePath = storagePath
    }
}
