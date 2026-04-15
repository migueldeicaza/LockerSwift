import Foundation
import VirtualBash
import LockerDatabase

// MARK: - Session

struct VFSShellSessionInfo: Sendable {
    let id: UUID
    let workspaceId: UUID
    let userId: String
    let cwd: String
    let expiresAt: Date
}

// MARK: - Session Manager

actor VFSShellSessionManager {
    static let shared = VFSShellSessionManager()

    private let sessionTTL: TimeInterval = 20 * 60  // 20 minutes
    private let maxSessionsPerWorkspace = 20

    private struct Session {
        let id: UUID
        let workspaceId: UUID
        let userId: String
        let bash: Bash
        var lastUsedAt: Date
        var expiresAt: Date
    }

    private var sessions: [UUID: Session] = [:]

    func createSession(
        workspaceId: UUID,
        userId: String,
        fs: FileSystem,
        cwd: String = "/"
    ) async -> VFSShellSessionInfo {
        // Prune expired sessions
        pruneExpired()

        // Enforce per-workspace cap
        let workspaceSessions = sessions.values.filter { $0.workspaceId == workspaceId }
        if workspaceSessions.count >= maxSessionsPerWorkspace {
            // Remove oldest
            if let oldest = workspaceSessions.min(by: { $0.lastUsedAt < $1.lastUsedAt }) {
                sessions.removeValue(forKey: oldest.id)
            }
        }

        let sessionId = UUID()
        let expiresAt = Date().addingTimeInterval(sessionTTL)

        let bash = Bash(options: BashOptions(
            cwd: cwd,
            fs: fs,
            executionLimits: ExecutionLimits(
                maxCommandCount: 10_000,
                maxLoopIterations: 10_000
            )
        ))

        sessions[sessionId] = Session(
            id: sessionId,
            workspaceId: workspaceId,
            userId: userId,
            bash: bash,
            lastUsedAt: Date(),
            expiresAt: expiresAt
        )

        return VFSShellSessionInfo(
            id: sessionId,
            workspaceId: workspaceId,
            userId: userId,
            cwd: cwd,
            expiresAt: expiresAt
        )
    }

    func exec(sessionId: UUID, userId: String, command: String) async throws -> (stdout: String, stderr: String, exitCode: Int, cwd: String) {
        guard var session = sessions[sessionId] else {
            throw VFSError.sessionNotFound
        }
        guard session.userId == userId else {
            throw VFSError.accessDenied
        }

        let result = try await session.bash.exec(command)

        // Update session state
        session.lastUsedAt = Date()
        session.expiresAt = Date().addingTimeInterval(sessionTTL)
        sessions[sessionId] = session

        // Get current cwd from env
        let cwd = result.env["PWD"] ?? "/"

        return (stdout: result.stdout, stderr: result.stderr, exitCode: result.exitCode, cwd: cwd)
    }

    func getSession(sessionId: UUID, userId: String) -> VFSShellSessionInfo? {
        guard let session = sessions[sessionId], session.userId == userId else {
            return nil
        }
        return VFSShellSessionInfo(
            id: session.id,
            workspaceId: session.workspaceId,
            userId: session.userId,
            cwd: "/",
            expiresAt: session.expiresAt
        )
    }

    func closeSession(sessionId: UUID, userId: String) -> Bool {
        guard let session = sessions[sessionId], session.userId == userId else {
            return false
        }
        sessions.removeValue(forKey: sessionId)
        return true
    }

    private func pruneExpired() {
        let now = Date()
        sessions = sessions.filter { $0.value.expiresAt > now }
    }
}

enum VFSError: Error {
    case sessionNotFound
    case accessDenied
}
