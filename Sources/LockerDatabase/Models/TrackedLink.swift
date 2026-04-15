import Fluent
import Foundation

public final class TrackedLink: Model, @unchecked Sendable {
    public static let schema = "tracked_links"

    @ID(key: .id)
    public var id: UUID?

    @Field(key: "workspace_id")
    public var workspaceId: UUID

    @Field(key: "user_id")
    public var userId: String

    @OptionalField(key: "file_id")
    public var fileId: UUID?

    @OptionalField(key: "folder_id")
    public var folderId: UUID?

    @Field(key: "token")
    public var token: String

    @Field(key: "name")
    public var name: String

    @OptionalField(key: "description")
    public var description: String?

    @Field(key: "access")
    public var access: String

    @Field(key: "has_password")
    public var hasPassword: Bool

    @OptionalField(key: "password_hash")
    public var passwordHash: String?

    @Field(key: "require_email")
    public var requireEmail: Bool

    @OptionalField(key: "expires_at")
    public var expiresAt: Date?

    @OptionalField(key: "valid_from")
    public var validFrom: Date?

    @OptionalField(key: "valid_until")
    public var validUntil: Date?

    @OptionalField(key: "max_views")
    public var maxViews: Int?

    @Field(key: "view_count")
    public var viewCount: Int

    @Field(key: "download_count")
    public var downloadCount: Int

    @Field(key: "is_active")
    public var isActive: Bool

    @OptionalField(key: "last_accessed_at")
    public var lastAccessedAt: Date?

    @Timestamp(key: "created_at", on: .create)
    public var createdAt: Date?

    @Timestamp(key: "updated_at", on: .update)
    public var updatedAt: Date?

    public init() {}

    public init(
        id: UUID? = nil,
        workspaceId: UUID,
        userId: String,
        fileId: UUID? = nil,
        folderId: UUID? = nil,
        token: String,
        name: String,
        description: String? = nil,
        access: String = "view",
        hasPassword: Bool = false,
        passwordHash: String? = nil,
        requireEmail: Bool = false,
        expiresAt: Date? = nil,
        maxViews: Int? = nil
    ) {
        self.id = id
        self.workspaceId = workspaceId
        self.userId = userId
        self.fileId = fileId
        self.folderId = folderId
        self.token = token
        self.name = name
        self.description = description
        self.access = access
        self.hasPassword = hasPassword
        self.passwordHash = passwordHash
        self.requireEmail = requireEmail
        self.expiresAt = expiresAt
        self.maxViews = maxViews
        self.viewCount = 0
        self.downloadCount = 0
        self.isActive = true
    }
}

public final class TrackedLinkEvent: Model, @unchecked Sendable {
    public static let schema = "tracked_link_events"

    @ID(key: .id)
    public var id: UUID?

    @Field(key: "tracked_link_id")
    public var trackedLinkId: UUID

    @Field(key: "event_type")
    public var eventType: String

    @Field(key: "timestamp")
    public var timestamp: Date

    @OptionalField(key: "visitor_id")
    public var visitorId: String?

    @OptionalField(key: "email")
    public var email: String?

    @OptionalField(key: "ip_address")
    public var ipAddress: String?

    @OptionalField(key: "country")
    public var country: String?

    @OptionalField(key: "country_code")
    public var countryCode: String?

    @OptionalField(key: "region")
    public var region: String?

    @OptionalField(key: "city")
    public var city: String?

    @OptionalField(key: "user_agent")
    public var userAgent: String?

    @OptionalField(key: "browser")
    public var browser: String?

    @OptionalField(key: "browser_version")
    public var browserVersion: String?

    @OptionalField(key: "os")
    public var os: String?

    @OptionalField(key: "os_version")
    public var osVersion: String?

    @OptionalField(key: "device_type")
    public var deviceType: String?

    @OptionalField(key: "referrer")
    public var referrer: String?

    @OptionalField(key: "utm_source")
    public var utmSource: String?

    @OptionalField(key: "utm_medium")
    public var utmMedium: String?

    @OptionalField(key: "utm_campaign")
    public var utmCampaign: String?

    @OptionalField(key: "language")
    public var language: String?

    @OptionalField(key: "duration_seconds")
    public var durationSeconds: Int?

    public init() {}
}
