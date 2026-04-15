import Foundation

public enum Constants {
    // ── File size limits ──────────────────────────────────────────────────
    public static let maxFileSize = 100 * 1024 * 1024           // 100MB
    public static let multipartThreshold = 10 * 1024 * 1024     // 10MB
    public static let multipartPartSize = 10 * 1024 * 1024      // 10MB per part
    public static let multipartMaxConcurrency = 4
    public static let maxStoragePerUser: Int64 = 5 * 1024 * 1024 * 1024     // 5GB
    public static let maxStoragePerWorkspace: Int64 = 5 * 1024 * 1024 * 1024 // 5GB

    // ── Pagination ────────────────────────────────────────────────────────
    public static let defaultPageSize = 50
    public static let maxPageSize = 200

    // ── Token lengths ─────────────────────────────────────────────────────
    public static let shareTokenLength = 32
    public static let uploadTokenLength = 32
    public static let inviteTokenLength = 32
    public static let trackedLinkTokenLength = 16
    public static let defaultShareExpiryDays = 7
    public static let inviteExpiryDays = 7

    // ── MIME types ────────────────────────────────────────────────────────
    public static let imageMimeTypes: Set<String> = [
        "image/jpeg", "image/png", "image/gif", "image/webp",
        "image/svg+xml", "image/bmp", "image/tiff",
    ]

    public static let documentMimeTypes: Set<String> = [
        "application/pdf",
        "application/msword",
        "application/vnd.openxmlformats-officedocument.wordprocessingml.document",
        "application/vnd.ms-excel",
        "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet",
        "application/vnd.ms-powerpoint",
        "application/vnd.openxmlformats-officedocument.presentationml.presentation",
        "text/plain", "text/csv", "text/markdown", "application/json",
    ]

    public static let videoMimeTypes: Set<String> = [
        "video/mp4", "video/webm", "video/quicktime", "video/x-msvideo",
    ]

    public static let audioMimeTypes: Set<String> = [
        "audio/mpeg", "audio/wav", "audio/ogg", "audio/webm", "audio/aac",
    ]

    public static let archiveMimeTypes: Set<String> = [
        "application/zip", "application/x-tar", "application/gzip",
        "application/x-7z-compressed", "application/x-rar-compressed",
    ]

    // ── Text-indexable types ──────────────────────────────────────────────
    public static let textIndexableTypes: Set<String> = [
        "application/json", "application/xml",
        "application/javascript", "application/typescript",
    ]
}
