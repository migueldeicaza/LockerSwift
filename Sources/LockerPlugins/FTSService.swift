import Foundation
import LockerCore
#if canImport(SQLite3)
import SQLite3
#endif

/// Lightweight full-text search service using a standalone SQLite FTS5 database.
/// Runs in-process alongside the main application — no external service needed.
public final class FTSService: @unchecked Sendable {
    private let dbPath: String
    private let queue = DispatchQueue(label: "com.locker.fts", qos: .utility)
    private var db: OpaquePointer?

    public init(dbPath: String? = nil) {
        self.dbPath = dbPath ?? {
            ProcessInfo.processInfo.environment["FTS_DB_PATH"] ?? "locker-fts.sqlite"
        }()
    }

    deinit {
        if let db = db { sqlite3_close(db) }
    }

    /// Open the database and create FTS5 tables if needed.
    public func initialize() throws {
        var dbPtr: OpaquePointer?
        let rc = sqlite3_open(dbPath, &dbPtr)
        guard rc == SQLITE_OK, let dbPtr else {
            throw FTSError.openFailed(dbPath)
        }
        self.db = dbPtr

        try execute("""
            CREATE VIRTUAL TABLE IF NOT EXISTS fts_files USING fts5(
                file_id,
                workspace_id UNINDEXED,
                name,
                content,
                tokenize='porter unicode61'
            );
        """)
    }

    /// Index a file's text content.
    public func indexFile(fileId: String, workspaceId: String, name: String, content: String) throws {
        try queue.sync {
            try execute("DELETE FROM fts_files WHERE file_id = ?", params: [fileId])
            try execute(
                "INSERT INTO fts_files (file_id, workspace_id, name, content) VALUES (?, ?, ?, ?)",
                params: [fileId, workspaceId, name, content]
            )
        }
    }

    /// Remove a file from the index.
    public func removeFile(fileId: String) throws {
        try queue.sync {
            try execute("DELETE FROM fts_files WHERE file_id = ?", params: [fileId])
        }
    }

    /// Search for files matching a query within a workspace.
    public func search(query: String, workspaceId: String, limit: Int = 20) throws -> [FTSResult] {
        guard let db = db else { return [] }

        let safeQuery = query
            .replacingOccurrences(of: "\"", with: "\"\"")
            .trimmingCharacters(in: .whitespaces)
        guard !safeQuery.isEmpty else { return [] }

        let sql = """
            SELECT file_id, name, snippet(fts_files, 3, '<mark>', '</mark>', '...', 32) as snippet,
                   rank
            FROM fts_files
            WHERE fts_files MATCH ? AND workspace_id = ?
            ORDER BY rank
            LIMIT ?
        """

        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else {
            return []
        }
        defer { sqlite3_finalize(stmt) }

        // Wrap query terms in quotes for phrase matching
        let matchQuery = "\"\(safeQuery)\""
        sqlite3_bind_text(stmt, 1, matchQuery, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self))
        sqlite3_bind_text(stmt, 2, workspaceId, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self))
        sqlite3_bind_int(stmt, 3, Int32(limit))

        var results: [FTSResult] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            let fileId = String(cString: sqlite3_column_text(stmt, 0))
            let name = String(cString: sqlite3_column_text(stmt, 1))
            let snippet = String(cString: sqlite3_column_text(stmt, 2))
            let rank = sqlite3_column_double(stmt, 3)
            results.append(FTSResult(fileId: fileId, name: name, snippet: snippet, rank: rank))
        }

        return results
    }

    private func execute(_ sql: String, params: [String] = []) throws {
        guard let db = db else { throw FTSError.notInitialized }

        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else {
            let msg = String(cString: sqlite3_errmsg(db))
            throw FTSError.prepareFailed(msg)
        }
        defer { sqlite3_finalize(stmt) }

        for (i, param) in params.enumerated() {
            sqlite3_bind_text(stmt, Int32(i + 1), param, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self))
        }

        let rc = sqlite3_step(stmt)
        guard rc == SQLITE_DONE || rc == SQLITE_ROW else {
            let msg = String(cString: sqlite3_errmsg(db))
            throw FTSError.executeFailed(msg)
        }
    }
}

public enum FTSError: Error, CustomStringConvertible {
    case openFailed(String)
    case notInitialized
    case prepareFailed(String)
    case executeFailed(String)

    public var description: String {
        switch self {
        case .openFailed(let path): return "Failed to open FTS database at \(path)"
        case .notInitialized: return "FTS service not initialized"
        case .prepareFailed(let msg): return "SQL prepare failed: \(msg)"
        case .executeFailed(let msg): return "SQL execute failed: \(msg)"
        }
    }
}

/// A full-text search result.
public struct FTSResult: Sendable {
    public let fileId: String
    public let name: String
    public let snippet: String
    public let rank: Double
}
