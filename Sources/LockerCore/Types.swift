import Foundation

// MARK: - Storage

public enum StorageProviderType: String, Codable, Sendable {
    case local
    case s3
    case r2
}

// MARK: - Files

public enum FileStatus: String, Codable, Sendable {
    case uploading
    case ready
    case failed
}

public enum FileCategory: String, Codable, Sendable {
    case image
    case document
    case video
    case audio
    case archive
    case other
}

// MARK: - Sharing

public enum ShareLinkAccess: String, Codable, Sendable {
    case view
    case download
}

public enum UploadLinkStatus: String, Codable, Sendable {
    case active
    case expired
    case revoked
}

// MARK: - Sorting

public enum SortField: String, Codable, Sendable {
    case name
    case size
    case createdAt
    case updatedAt
}

public enum SortDirection: String, Codable, Sendable {
    case asc
    case desc
}

// MARK: - Workspaces

public enum WorkspaceRole: String, Codable, Sendable {
    case owner
    case admin
    case member
}

public enum InviteStatus: String, Codable, Sendable {
    case pending
    case accepted
    case expired
}

// MARK: - Plugins

public enum PluginSource: String, Codable, Sendable {
    case official
    case community
    case inhouse
}

public enum PluginStatus: String, Codable, Sendable {
    case active
    case disabled
}

public enum PluginPermission: String, Codable, Sendable {
    case filesRead = "files.read"
    case filesWrite = "files.write"
    case foldersRead = "folders.read"
    case foldersWrite = "folders.write"
    case searchRead = "search.read"
    case searchEnhance = "search.enhance"
    case linksRead = "links.read"
    case linksWrite = "links.write"
    case workspaceRead = "workspace.read"
    case workspaceMembersRead = "workspace.members.read"
    case externalNetwork = "external.network"
    case externalStorageService = "external.storage-service"
}

public enum PluginCapability: String, Codable, Sendable {
    case workspaceSearch = "workspace_search"
    case fileActions = "file_actions"
    case folderActions = "folder_actions"
    case importExport = "import_export"
    case documentTranscription = "document_transcription"
}

public enum PluginActionTarget: String, Codable, Sendable {
    case file
    case folder
    case workspace
}

public enum PluginConfigFieldType: String, Codable, Sendable {
    case text
    case url
    case number
    case boolean
    case secret
}

// MARK: - Pagination

public struct PaginationParams: Codable, Sendable {
    public let page: Int
    public let pageSize: Int

    public init(page: Int = 1, pageSize: Int = Constants.defaultPageSize) {
        self.page = max(1, page)
        self.pageSize = min(max(1, pageSize), Constants.maxPageSize)
    }
}

public struct PaginatedResult<T: Codable & Sendable>: Codable, Sendable {
    public let items: [T]
    public let total: Int
    public let page: Int
    public let pageSize: Int
    public let totalPages: Int

    public init(items: [T], total: Int, page: Int, pageSize: Int) {
        self.items = items
        self.total = total
        self.page = page
        self.pageSize = pageSize
        self.totalPages = pageSize > 0 ? Int((Double(total) / Double(pageSize)).rounded(.up)) : 0
    }
}

public struct BreadcrumbItem: Codable, Sendable {
    public let id: String
    public let name: String

    public init(id: String, name: String) {
        self.id = id
        self.name = name
    }
}
