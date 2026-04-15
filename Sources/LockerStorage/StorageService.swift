import Foundation
import LockerCore

/// Factory that creates the appropriate storage adapter based on configuration.
public enum StorageService {

    /// Create a storage adapter from the platform environment configuration.
    /// Reads STORAGE_PROVIDER (or BLOB_STORAGE_PROVIDER) env var.
    public static func createDefault() -> any StorageProvider {
        let provider = env("STORAGE_PROVIDER") ?? env("BLOB_STORAGE_PROVIDER") ?? "local"

        switch provider {
        case "s3":
            guard let config = S3StorageConfig.fromS3Environment() else {
                fatalError("S3 storage configured but AWS_ACCESS_KEY_ID / AWS_SECRET_ACCESS_KEY not set")
            }
            return S3StorageAdapter(config: config)

        case "r2":
            guard let config = S3StorageConfig.fromR2Environment() else {
                fatalError("R2 storage configured but R2_ACCOUNT_ID / R2_ACCESS_KEY_ID / R2_SECRET_ACCESS_KEY not set")
            }
            return S3StorageAdapter(config: config)

        default:
            let runtime = RuntimeEnvironment.detect()
            if !runtime.supportsLocalStorage {
                print("⚠️  WARNING: Local storage on \(runtime.rawValue) — files may not persist across deploys. Configure S3 or R2.")
            }
            return LocalStorageAdapter()
        }
    }

    /// Create a storage adapter from an explicit S3-compatible config.
    /// Used for BYOB (Bring Your Own Bucket) workspace storage.
    public static func createFromConfig(
        provider: String,
        bucket: String,
        region: String?,
        endpoint: String?,
        accessKeyId: String,
        secretAccessKey: String
    ) -> any StorageProvider {
        let config = S3StorageConfig(
            accessKeyId: accessKeyId,
            secretAccessKey: secretAccessKey,
            region: region ?? "us-east-1",
            bucket: bucket,
            endpoint: endpoint
        )
        return S3StorageAdapter(config: config)
    }

    /// The name of the current platform storage provider.
    public static var defaultProviderName: String {
        env("STORAGE_PROVIDER") ?? env("BLOB_STORAGE_PROVIDER") ?? "local"
    }

    /// Whether storage quota should be enforced.
    /// Quotas are skipped for local storage and BYOB configs.
    public static func shouldEnforceQuota(isBYOB: Bool) -> Bool {
        if isBYOB { return false }
        return defaultProviderName != "local"
    }
}

private func env(_ key: String) -> String? {
    ProcessInfo.processInfo.environment[key]
}
