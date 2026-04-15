import Fluent
import Vapor

public enum LockerDatabase {
    public static func addMigrations(to app: Application) {
        // Phase 1: Users & Auth
        app.migrations.add(CreateUsers())
        app.migrations.add(CreateSessions())
        app.migrations.add(CreateAccounts())
        app.migrations.add(CreateVerifications())

        // Phase 1: Workspaces
        app.migrations.add(CreateWorkspaces())
        app.migrations.add(CreateWorkspaceMembers())
        app.migrations.add(CreateWorkspaceInvites())

        // Phase 2: Files & Folders
        app.migrations.add(CreateFolders())
        app.migrations.add(CreateFiles())

        // Phase 4: Share Links & Upload Links
        app.migrations.add(CreateShareLinks())
        app.migrations.add(CreateUploadLinks())

        // Phase 6: Tags
        app.migrations.add(CreateTags())

        // Phase 7: BYOB Storage
        app.migrations.add(CreateWorkspaceStorageConfigs())

        // Phase 8: S3-Compatible API
        app.migrations.add(CreateS3ApiKeys())
        app.migrations.add(CreateS3Multipart())

        // Phase 9: Tracked Links
        app.migrations.add(CreateTrackedLinks())

        // Phase 10: Plugins & Transcriptions
        app.migrations.add(CreatePlugins())

        // Upgrade: Notifications
        app.migrations.add(CreateNotifications())

        // Upgrade: Knowledge Bases
        app.migrations.add(CreateKnowledgeBases())

        // Upgrade: File Blob Deduplication
        app.migrations.add(CreateFileBlobs())

        // Upgrade: Multi-Store Sync & Replication
        app.migrations.add(CreateStores())

        // Upgrade: Assistant Conversations
        app.migrations.add(CreateAssistantConversations())
    }
}
