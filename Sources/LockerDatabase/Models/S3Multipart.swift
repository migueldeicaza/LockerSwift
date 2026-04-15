import Fluent
import Foundation

public final class S3MultipartUpload: Model, @unchecked Sendable {
    public static let schema = "s3_multipart_uploads"

    @ID(key: .id)
    public var id: UUID?

    @Field(key: "workspace_id")
    public var workspaceId: UUID

    @Field(key: "upload_id")
    public var uploadId: String

    @Field(key: "s3_key")
    public var s3Key: String

    @Field(key: "storage_path")
    public var storagePath: String

    @Field(key: "content_type")
    public var contentType: String

    @Field(key: "user_id")
    public var userId: String

    @Field(key: "status")
    public var status: String

    @Timestamp(key: "created_at", on: .create)
    public var createdAt: Date?

    public init() {}
}

public final class S3MultipartPart: Model, @unchecked Sendable {
    public static let schema = "s3_multipart_parts"

    @ID(key: .id)
    public var id: UUID?

    @Field(key: "upload_id")
    public var uploadId: String

    @Field(key: "part_number")
    public var partNumber: Int

    @Field(key: "storage_path")
    public var storagePath: String

    @Field(key: "size")
    public var size: Int64

    @Field(key: "etag")
    public var etag: String

    @Timestamp(key: "created_at", on: .create)
    public var createdAt: Date?

    public init() {}
}
