import Fluent
import Foundation

public final class KnowledgeBase: Model, @unchecked Sendable {
    public static let schema = "knowledge_bases"

    @ID(key: .id)
    public var id: UUID?

    @Field(key: "workspace_id")
    public var workspaceId: UUID

    @OptionalField(key: "created_by_id")
    public var createdById: String?

    @Field(key: "name")
    public var name: String

    @OptionalField(key: "description")
    public var description: String?

    @Field(key: "schema_prompt")
    public var schemaPrompt: String

    @OptionalField(key: "model")
    public var model: String?

    @Field(key: "status")
    public var status: String  // active, building, error

    @OptionalField(key: "last_ingested_at")
    public var lastIngestedAt: Date?

    @OptionalField(key: "last_linted_at")
    public var lastLintedAt: Date?

    @Field(key: "wiki_storage_path")
    public var wikiStoragePath: String

    @Timestamp(key: "created_at", on: .create)
    public var createdAt: Date?

    @Timestamp(key: "updated_at", on: .update)
    public var updatedAt: Date?

    public init() {}

    public init(
        id: UUID? = nil,
        workspaceId: UUID,
        createdById: String? = nil,
        name: String,
        description: String? = nil,
        schemaPrompt: String = "",
        model: String? = nil,
        wikiStoragePath: String
    ) {
        self.id = id
        self.workspaceId = workspaceId
        self.createdById = createdById
        self.name = name
        self.description = description
        self.schemaPrompt = schemaPrompt
        self.model = model
        self.status = "active"
        self.wikiStoragePath = wikiStoragePath
    }
}

public final class KBTag: Model, @unchecked Sendable {
    public static let schema = "kb_tags"

    @ID(key: .id)
    public var id: UUID?

    @Field(key: "knowledge_base_id")
    public var knowledgeBaseId: UUID

    @Field(key: "tag_id")
    public var tagId: UUID

    @Timestamp(key: "created_at", on: .create)
    public var createdAt: Date?

    public init() {}

    public init(id: UUID? = nil, knowledgeBaseId: UUID, tagId: UUID) {
        self.id = id
        self.knowledgeBaseId = knowledgeBaseId
        self.tagId = tagId
    }
}

public final class KBConversation: Model, @unchecked Sendable {
    public static let schema = "kb_conversations"

    @ID(key: .id)
    public var id: UUID?

    @Field(key: "knowledge_base_id")
    public var knowledgeBaseId: UUID

    @Field(key: "user_id")
    public var userId: String

    @OptionalField(key: "title")
    public var title: String?

    @Timestamp(key: "created_at", on: .create)
    public var createdAt: Date?

    @Timestamp(key: "updated_at", on: .update)
    public var updatedAt: Date?

    public init() {}
}

public final class KBMessage: Model, @unchecked Sendable {
    public static let schema = "kb_messages"

    @ID(custom: "id", generatedBy: .user)
    public var id: String?

    @Field(key: "conversation_id")
    public var conversationId: UUID

    @Field(key: "role")
    public var role: String  // user, assistant

    @Field(key: "parts")
    public var parts: String  // JSON

    @OptionalField(key: "metadata")
    public var metadata: String?  // JSON

    @Timestamp(key: "created_at", on: .create)
    public var createdAt: Date?

    public init() {}
}

public final class KBFileIngestion: Model, @unchecked Sendable {
    public static let schema = "kb_file_ingestions"

    @ID(key: .id)
    public var id: UUID?

    @Field(key: "knowledge_base_id")
    public var knowledgeBaseId: UUID

    @Field(key: "file_id")
    public var fileId: UUID

    @Field(key: "status")
    public var status: String  // pending, ingested

    @OptionalField(key: "ingested_at")
    public var ingestedAt: Date?

    @Timestamp(key: "created_at", on: .create)
    public var createdAt: Date?

    public init() {}
}
