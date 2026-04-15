import Fluent
import Foundation

public final class PluginRegistryEntry: Model, @unchecked Sendable {
    public static let schema = "plugin_registry_entries"

    @ID(key: .id)
    public var id: UUID?

    @Field(key: "workspace_id")
    public var workspaceId: UUID

    @OptionalField(key: "created_by_id")
    public var createdById: String?

    @Field(key: "slug")
    public var slug: String

    @Field(key: "manifest")
    public var manifest: String  // JSON string

    @Field(key: "source")
    public var source: String

    @Field(key: "is_active")
    public var isActive: Bool

    @Timestamp(key: "created_at", on: .create)
    public var createdAt: Date?

    @Timestamp(key: "updated_at", on: .update)
    public var updatedAt: Date?

    public init() {}
}

public final class WorkspacePlugin: Model, @unchecked Sendable {
    public static let schema = "workspace_plugins"

    @ID(key: .id)
    public var id: UUID?

    @Field(key: "workspace_id")
    public var workspaceId: UUID

    @OptionalField(key: "installed_by_id")
    public var installedById: String?

    @Field(key: "plugin_slug")
    public var pluginSlug: String

    @Field(key: "source")
    public var source: String

    @Field(key: "manifest")
    public var manifest: String  // JSON string

    @Field(key: "granted_permissions")
    public var grantedPermissions: String  // JSON array string

    @Field(key: "config")
    public var config: String  // JSON object string

    @Field(key: "status")
    public var status: String

    @Timestamp(key: "created_at", on: .create)
    public var createdAt: Date?

    @Timestamp(key: "updated_at", on: .update)
    public var updatedAt: Date?

    public init() {}
}

public final class WorkspacePluginSecret: Model, @unchecked Sendable {
    public static let schema = "workspace_plugin_secrets"

    @ID(key: .id)
    public var id: UUID?

    @Field(key: "workspace_plugin_id")
    public var workspacePluginId: UUID

    @Field(key: "key")
    public var key: String

    @Field(key: "encrypted_value")
    public var encryptedValue: String

    @Timestamp(key: "created_at", on: .create)
    public var createdAt: Date?

    @Timestamp(key: "updated_at", on: .update)
    public var updatedAt: Date?

    public init() {}
}

public final class PluginInvocationLog: Model, @unchecked Sendable {
    public static let schema = "plugin_invocation_logs"

    @ID(key: .id)
    public var id: UUID?

    @Field(key: "workspace_plugin_id")
    public var workspacePluginId: UUID

    @OptionalField(key: "actor_user_id")
    public var actorUserId: String?

    @Field(key: "action_id")
    public var actionId: String

    @OptionalField(key: "target_type")
    public var targetType: String?

    @OptionalField(key: "target_id")
    public var targetId: UUID?

    @Field(key: "status")
    public var status: String

    @OptionalField(key: "details")
    public var details: String?  // JSON string

    @Timestamp(key: "created_at", on: .create)
    public var createdAt: Date?

    public init() {}
}

public final class FileTranscription: Model, @unchecked Sendable {
    public static let schema = "file_transcriptions"

    @ID(key: .id)
    public var id: UUID?

    @Field(key: "file_id")
    public var fileId: UUID

    @Field(key: "workspace_id")
    public var workspaceId: UUID

    @Field(key: "plugin_slug")
    public var pluginSlug: String

    @Field(key: "content")
    public var content: String

    @Field(key: "status")
    public var status: String

    @OptionalField(key: "error_message")
    public var errorMessage: String?

    @Timestamp(key: "created_at", on: .create)
    public var createdAt: Date?

    @Timestamp(key: "updated_at", on: .update)
    public var updatedAt: Date?

    public init() {}

    public init(
        id: UUID? = nil,
        fileId: UUID,
        workspaceId: UUID,
        pluginSlug: String,
        content: String = "",
        status: String = "pending"
    ) {
        self.id = id
        self.fileId = fileId
        self.workspaceId = workspaceId
        self.pluginSlug = pluginSlug
        self.content = content
        self.status = status
    }
}
