import Foundation

/// Detects the runtime environment for deployment-specific behavior.
public enum RuntimeEnvironment: String, Sendable {
    case docker
    case fly
    case railway
    case render
    case development

    /// Local storage is only safe for persistent environments.
    public var supportsLocalStorage: Bool {
        switch self {
        case .docker, .development:
            return true
        case .fly, .railway, .render:
            return false
        }
    }

    /// Detect the current runtime from environment variables and filesystem markers.
    public static func detect() -> RuntimeEnvironment {
        // Fly.io
        if env("FLY_APP_NAME") != nil { return .fly }
        // Railway
        if env("RAILWAY_ENVIRONMENT") != nil || env("RAILWAY_PROJECT_ID") != nil { return .railway }
        // Render
        if env("RENDER") != nil || env("RENDER_SERVICE_ID") != nil { return .render }
        // Docker
        if FileManager.default.fileExists(atPath: "/.dockerenv") ||
           (try? String(contentsOfFile: "/proc/1/cgroup", encoding: .utf8))?.contains("docker") == true {
            return .docker
        }
        return .development
    }

    private static func env(_ key: String) -> String? {
        let val = ProcessInfo.processInfo.environment[key]
        return val?.isEmpty == true ? nil : val
    }
}
