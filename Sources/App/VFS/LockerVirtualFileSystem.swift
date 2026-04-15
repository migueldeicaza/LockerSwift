import Foundation
import Fluent
import VirtualBash
import LockerDatabase
import LockerStorage

// MARK: - Snapshot Types

struct VirtualFileNode: Sendable {
    let fileId: UUID
    let path: String
    let name: String
    let mimeType: String
    let size: Int64
    let storagePath: String
    let storageConfigId: UUID?
    let mtime: Date
}

struct DirectoryNode: Sendable {
    let path: String
    let mtime: Date
    var children: [DirentEntry]
}

struct VfsSnapshot: Sendable {
    let directoriesByPath: [String: DirectoryNode]
    let filesByPath: [String: VirtualFileNode]
    let allPaths: [String]
}

// MARK: - Caches

private let FILE_MODE: Int = 0o444
private let DIRECTORY_MODE: Int = 0o555
private let TREE_CACHE_TTL: TimeInterval = 15
private let CONTENT_CACHE_TTL: TimeInterval = 120
private let MAX_CONTENT_CACHE_ENTRIES = 200
private let MAX_READ_BYTES = 10 * 1024 * 1024

actor SnapshotCache {
    private var cache: [UUID: (snapshot: VfsSnapshot, expiresAt: Date)] = [:]
    private var generations: [UUID: Int] = [:]

    func get(_ workspaceId: UUID) -> VfsSnapshot? {
        guard let entry = cache[workspaceId], entry.expiresAt > Date() else {
            cache.removeValue(forKey: workspaceId)
            return nil
        }
        return entry.snapshot
    }

    func set(_ workspaceId: UUID, snapshot: VfsSnapshot, generation: Int) {
        guard generations[workspaceId, default: 0] == generation else { return }
        cache[workspaceId] = (snapshot, Date().addingTimeInterval(TREE_CACHE_TTL))
    }

    func invalidate(_ workspaceId: UUID) {
        cache.removeValue(forKey: workspaceId)
        generations[workspaceId, default: 0] += 1
    }

    func currentGeneration(_ workspaceId: UUID) -> Int {
        generations[workspaceId, default: 0]
    }
}

actor ContentCache {
    private var cache: [String: (data: [UInt8], expiresAt: Date)] = [:]

    func get(_ key: String) -> [UInt8]? {
        guard let entry = cache[key], entry.expiresAt > Date() else {
            cache.removeValue(forKey: key)
            return nil
        }
        // LRU refresh
        cache.removeValue(forKey: key)
        cache[key] = entry
        return entry.data
    }

    func set(_ key: String, data: [UInt8]) {
        cache.removeValue(forKey: key)
        cache[key] = (data, Date().addingTimeInterval(CONTENT_CACHE_TTL))
        // Evict oldest if over limit
        while cache.count > MAX_CONTENT_CACHE_ENTRIES {
            if let oldest = cache.keys.first {
                cache.removeValue(forKey: oldest)
            }
        }
    }
}

// Global caches
let snapshotCache = SnapshotCache()
let contentCache = ContentCache()

/// Invalidate the VFS snapshot for a workspace (call after file/folder mutations).
func invalidateWorkspaceVfsSnapshot(_ workspaceId: UUID) {
    Task { await snapshotCache.invalidate(workspaceId) }
}

// MARK: - LockerVirtualFileSystem

/// Read-only virtual filesystem backed by Locker workspace data.
/// Conforms to VirtualBash's `FileSystem` protocol.
final class LockerVirtualFileSystem: FileSystem, @unchecked Sendable {
    private let workspaceId: UUID
    private let db: any Database
    private let storageResolver: (UUID?) async throws -> any StorageProvider
    private var snapshot: VfsSnapshot?

    init(
        workspaceId: UUID,
        db: any Database,
        storageResolver: @escaping (UUID?) async throws -> any StorageProvider
    ) {
        self.workspaceId = workspaceId
        self.db = db
        self.storageResolver = storageResolver
    }

    private func getSnapshot() async throws -> VfsSnapshot {
        if let cached = await snapshotCache.get(workspaceId) {
            return cached
        }
        let gen = await snapshotCache.currentGeneration(workspaceId)
        let snap = try await buildSnapshot()
        await snapshotCache.set(workspaceId, snapshot: snap, generation: gen)
        return snap
    }

    private func buildSnapshot() async throws -> VfsSnapshot {
        let folderRows = try await Folder.query(on: db)
            .filter(\.$workspaceId == workspaceId)
            .all()
        let fileRows = try await FileModel.query(on: db)
            .filter(\.$workspaceId == workspaceId)
            .filter(\.$status == "ready")
            .all()

        // Build folder path map
        var folderPaths: [UUID: String] = [:]
        var foldersByParent: [UUID?: [(id: UUID, name: String, updatedAt: Date)]] = [:]

        for f in folderRows {
            let parentKey = f.parentId
            foldersByParent[parentKey, default: []].append((id: f.id!, name: f.name, updatedAt: f.updatedAt ?? Date()))
        }

        // Resolve folder paths recursively
        func resolvePath(folderId: UUID, parentPath: String) {
            folderPaths[folderId] = parentPath
            let children = foldersByParent[folderId] ?? []
            let usedNames = Set<String>()
            for child in children.sorted(by: { $0.name < $1.name }) {
                var name = child.name
                if usedNames.contains(name) {
                    name = "\(name) (\(child.id.uuidString.prefix(8)))"
                }
                let childPath = parentPath == "/" ? "/\(name)" : "\(parentPath)/\(name)"
                resolvePath(folderId: child.id, parentPath: childPath)
            }
        }

        // Root-level folders
        let rootFolders = foldersByParent[nil] ?? []
        for folder in rootFolders.sorted(by: { $0.name < $1.name }) {
            let p = "/\(folder.name)"
            resolvePath(folderId: folder.id, parentPath: p)
        }

        // Build directory nodes
        var dirs: [String: DirectoryNode] = ["/": DirectoryNode(path: "/", mtime: Date(), children: [])]
        for f in folderRows {
            if let p = folderPaths[f.id!] {
                dirs[p] = DirectoryNode(path: p, mtime: f.updatedAt ?? Date(), children: [])
            }
        }

        // Build file nodes and populate directory children
        var files: [String: VirtualFileNode] = [:]
        for f in fileRows {
            let parentPath: String
            if let folderId = f.folderId, let fp = folderPaths[folderId] {
                parentPath = fp
            } else {
                parentPath = "/"
            }
            let filePath = parentPath == "/" ? "/\(f.name)" : "\(parentPath)/\(f.name)"

            files[filePath] = VirtualFileNode(
                fileId: f.id!, path: filePath, name: f.name,
                mimeType: f.mimeType, size: f.size,
                storagePath: f.storagePath, storageConfigId: f.storageConfigId,
                mtime: f.updatedAt ?? Date()
            )
            dirs[parentPath]?.children.append(
                DirentEntry(name: f.name, isFile: true, isDirectory: false, isSymbolicLink: false)
            )
        }

        // Add subdirectory entries to parent directories
        for f in folderRows {
            guard let p = folderPaths[f.id!] else { continue }
            let parentPath = p.contains("/") && p != "/"
                ? String(p[p.startIndex..<p.lastIndex(of: "/")!])
                : "/"
            let correctedParent = parentPath.isEmpty ? "/" : parentPath
            dirs[correctedParent]?.children.append(
                DirentEntry(name: f.name, isFile: false, isDirectory: true, isSymbolicLink: false)
            )
        }

        let allPaths = (Array(dirs.keys) + Array(files.keys)).sorted()
        return VfsSnapshot(directoriesByPath: dirs, filesByPath: files, allPaths: allPaths)
    }

    // MARK: - Content Loading

    private func loadFileBytes(_ node: VirtualFileNode) async throws -> [UInt8] {
        let cacheKey = "\(workspaceId):\(node.fileId):\(node.size)"
        if let cached = await contentCache.get(cacheKey) {
            return cached
        }

        guard node.size <= MAX_READ_BYTES else {
            throw FileSystemError.invalidOperation("File too large to read: \(node.size) bytes (max \(MAX_READ_BYTES))")
        }

        let storage = try await storageResolver(node.storageConfigId)
        let result = try await storage.download(path: node.storagePath)
        let bytes = [UInt8](result.data)
        await contentCache.set(cacheKey, data: bytes)
        return bytes
    }

    // MARK: - FileSystem Protocol

    func readFile(_ path: String) async throws -> String {
        let snap = try await getSnapshot()
        let normalized = normalizePath(path)
        guard let node = snap.filesByPath[normalized] else {
            throw FileSystemError.notFound(path)
        }
        let bytes = try await loadFileBytes(node)
        return String(bytes: bytes, encoding: .utf8) ?? String(decoding: bytes, as: UTF8.self)
    }

    func readFileBuffer(_ path: String) async throws -> [UInt8] {
        let snap = try await getSnapshot()
        let normalized = normalizePath(path)
        guard let node = snap.filesByPath[normalized] else {
            throw FileSystemError.notFound(path)
        }
        return try await loadFileBytes(node)
    }

    func fileExists(_ path: String) async -> Bool {
        guard let snap = try? await getSnapshot() else { return false }
        let normalized = normalizePath(path)
        return snap.filesByPath[normalized] != nil || snap.directoriesByPath[normalized] != nil
    }

    func stat(_ path: String) async throws -> FileStat {
        let snap = try await getSnapshot()
        let normalized = normalizePath(path)

        if let file = snap.filesByPath[normalized] {
            return FileStat(
                isFile: true,
                isDirectory: false,
                isSymbolicLink: false,
                size: Int(file.size),
                mode: FILE_MODE,
                mtime: Int(file.mtime.timeIntervalSince1970 * 1000)
            )
        }
        if let dir = snap.directoriesByPath[normalized] {
            return FileStat(
                isFile: false,
                isDirectory: true,
                isSymbolicLink: false,
                size: 4096,
                mode: DIRECTORY_MODE,
                mtime: Int(dir.mtime.timeIntervalSince1970 * 1000)
            )
        }
        throw FileSystemError.notFound(path)
    }

    func lstat(_ path: String) async throws -> FileStat {
        try await stat(path)
    }

    func readdir(_ path: String) async throws -> [String] {
        let snap = try await getSnapshot()
        let normalized = normalizePath(path)
        guard let dir = snap.directoriesByPath[normalized] else {
            throw FileSystemError.notDirectory(path)
        }
        return dir.children.map(\.name).sorted()
    }

    func readdirWithFileTypes(_ path: String) async throws -> [DirentEntry] {
        let snap = try await getSnapshot()
        let normalized = normalizePath(path)
        guard let dir = snap.directoriesByPath[normalized] else {
            throw FileSystemError.notDirectory(path)
        }
        return dir.children.sorted { $0.name < $1.name }
    }

    func realpath(_ path: String) async throws -> String {
        normalizePath(path)
    }

    func readLink(_ path: String) async throws -> String {
        throw FileSystemError.invalidOperation("not a symbolic link: \(path)")
    }

    func getAllPaths() async -> [String] {
        (try? await getSnapshot())?.allPaths ?? []
    }

    nonisolated func resolvePath(base: String, path: String) -> String {
        if path.hasPrefix("/") { return normalizePath(path) }
        let combined = base == "/" ? "/\(path)" : "\(base)/\(path)"
        return normalizePath(combined)
    }

    // Write operations — all throw read-only error
    func writeFile(_ path: String, _ content: String) async throws { throw readOnlyError(path) }
    func writeFileBuffer(_ path: String, _ content: [UInt8]) async throws { throw readOnlyError(path) }
    func appendFile(_ path: String, _ content: String) async throws { throw readOnlyError(path) }
    func appendFileBuffer(_ path: String, _ content: [UInt8]) async throws { throw readOnlyError(path) }
    func mkdir(_ path: String, recursive: Bool) async throws { throw readOnlyError(path) }
    func rm(_ path: String, recursive: Bool, force: Bool) async throws { throw readOnlyError(path) }
    func cp(_ src: String, _ dest: String, recursive: Bool) async throws { throw readOnlyError(src) }
    func mv(_ src: String, _ dest: String) async throws { throw readOnlyError(src) }
    func chmod(_ path: String, _ mode: Int) async throws { throw readOnlyError(path) }
    func symlink(_ target: String, _ linkPath: String) async throws { throw readOnlyError(linkPath) }
    func link(_ existing: String, _ new: String) async throws { throw readOnlyError(new) }
    func utimes(_ path: String, atime: Int, mtime: Int) async throws { throw readOnlyError(path) }

    private func readOnlyError(_ path: String) -> FileSystemError {
        .invalidOperation("read-only file system: \(path)")
    }
}

// MARK: - Path Helpers

private func normalizePath(_ path: String) -> String {
    var p = path.hasPrefix("/") ? path : "/\(path)"
    // Resolve . and ..
    var components: [String] = []
    for component in p.split(separator: "/") {
        switch component {
        case ".": continue
        case "..": if !components.isEmpty { components.removeLast() }
        default: components.append(String(component))
        }
    }
    let result = "/" + components.joined(separator: "/")
    return result
}
