import Foundation

// MARK: - File Category Detection

public func getFileCategory(_ mimeType: String) -> FileCategory {
    if Constants.imageMimeTypes.contains(mimeType) { return .image }
    if Constants.documentMimeTypes.contains(mimeType) { return .document }
    if Constants.videoMimeTypes.contains(mimeType) { return .video }
    if Constants.audioMimeTypes.contains(mimeType) { return .audio }
    if Constants.archiveMimeTypes.contains(mimeType) { return .archive }
    return .other
}

// MARK: - Text Indexability

public func isTextIndexable(_ mimeType: String) -> Bool {
    if mimeType.hasPrefix("text/") { return true }
    return Constants.textIndexableTypes.contains(mimeType)
}

// MARK: - Slug Generation

public func generateSlug(from name: String) -> String {
    let slug = name
        .lowercased()
        .trimmingCharacters(in: .whitespaces)
        .replacing(/[^a-z0-9\s-]/, with: "")
        .replacing(/\s+/, with: "-")
        .replacing(/-+/, with: "-")
        .replacing(/^-+|-+$/, with: "")
        .prefix(48)

    let result = String(slug).replacing(/^-+|-+$/, with: "")
    return result.isEmpty ? "workspace" : result
}

public func generateTagSlug(from name: String) -> String {
    let slug = name
        .lowercased()
        .trimmingCharacters(in: .whitespaces)
        .replacing(/[^a-z0-9\s-]/, with: "")
        .replacing(/\s+/, with: "-")
        .replacing(/-+/, with: "-")
        .replacing(/^-+|-+$/, with: "")
        .prefix(100)

    let result = String(slug).replacing(/^-+|-+$/, with: "")
    return result.isEmpty ? "tag" : result
}

// MARK: - Secure Token Generation

public func generateSecureToken(length: Int = 32) -> String {
    let bytes = (0..<length).map { _ in UInt8.random(in: 0...255) }
    return bytes.map { String(format: "%02x", $0) }.joined().prefix(length).description
}
