import Fluent
import Foundation

/// Tracks replication runs between stores.
public final class ReplicationRun: Model, @unchecked Sendable {
    public static let schema = "replication_runs"

    @ID(key: .id)
    public var id: UUID?

    @Field(key: "workspace_id")
    public var workspaceId: UUID

    @Field(key: "source_store_id")
    public var sourceStoreId: UUID

    @Field(key: "target_store_id")
    public var targetStoreId: UUID

    @Field(key: "status")
    public var status: String

    @Field(key: "files_total")
    public var filesTotal: Int

    @Field(key: "files_synced")
    public var filesSynced: Int

    @Field(key: "errors")
    public var errors: Int

    @OptionalField(key: "started_at")
    public var startedAt: Date?

    @OptionalField(key: "completed_at")
    public var completedAt: Date?

    @Timestamp(key: "created_at", on: .create)
    public var createdAt: Date?

    public init() {}

    public init(
        id: UUID? = nil,
        workspaceId: UUID,
        sourceStoreId: UUID,
        targetStoreId: UUID,
        status: String = "pending",
        filesTotal: Int = 0,
        filesSynced: Int = 0,
        errors: Int = 0
    ) {
        self.id = id
        self.workspaceId = workspaceId
        self.sourceStoreId = sourceStoreId
        self.targetStoreId = targetStoreId
        self.status = status
        self.filesTotal = filesTotal
        self.filesSynced = filesSynced
        self.errors = errors
    }
}
