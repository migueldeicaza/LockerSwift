import Vapor

/// Lightweight HTTP client for the Resend email API.
public struct ResendClient: Sendable {
    private let apiKey: String
    private let fromAddress: String

    public init(
        apiKey: String? = nil,
        fromAddress: String? = nil
    ) {
        self.apiKey = apiKey
            ?? ProcessInfo.processInfo.environment["RESEND_API_KEY"]
            ?? ""
        self.fromAddress = fromAddress
            ?? ProcessInfo.processInfo.environment["EMAIL_FROM"]
            ?? "Locker <noreply@locker.app>"
    }

    public var isConfigured: Bool {
        !apiKey.isEmpty
    }

    /// Send an email via Resend API.
    public func send(
        to: String,
        subject: String,
        html: String,
        on client: Vapor.Client
    ) async throws {
        guard isConfigured else { return }

        struct ResendPayload: Content {
            let from: String
            let to: [String]
            let subject: String
            let html: String
        }

        let payload = ResendPayload(
            from: fromAddress,
            to: [to],
            subject: subject,
            html: html
        )

        var headers = HTTPHeaders()
        headers.add(name: .authorization, value: "Bearer \(apiKey)")
        headers.add(name: .contentType, value: "application/json")

        let response = try await client.post(
            URI(string: "https://api.resend.com/emails"),
            headers: headers,
            content: payload
        )

        if response.status.code >= 400 {
            print("[ResendClient] Email send failed: \(response.status)")
        }
    }
}

// MARK: - Email Templates

/// Shared email wrapper with Locker branding.
private func emailWrapper(title: String, body: String) -> String {
    """
    <!DOCTYPE html>
    <html>
    <head><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1.0"></head>
    <body style="font-family: -apple-system, BlinkMacSystemFont, 'Segoe UI', system-ui, sans-serif; background: #0a0a0a; color: #e5e5e5; padding: 40px 16px; margin: 0;">
        <div style="max-width: 520px; margin: 0 auto;">
            <div style="text-align: center; margin-bottom: 24px;">
                <span style="font-size: 24px; font-weight: 700; color: #3b82f6;">🔒 Locker</span>
            </div>
            <div style="background: #141414; border: 1px solid #2a2a2a; border-radius: 12px; padding: 32px;">
                <h2 style="margin: 0 0 16px; font-size: 20px;">\(title)</h2>
                \(body)
            </div>
            <div style="text-align: center; margin-top: 24px; font-size: 12px; color: #525252;">
                Sent by Locker &middot; Secure file storage
            </div>
        </div>
    </body>
    </html>
    """
}

private func primaryButton(text: String, url: String) -> String {
    """
    <a href="\(url)" style="display: inline-block; margin-top: 16px; padding: 12px 28px; background: #3b82f6; color: white; text-decoration: none; border-radius: 8px; font-weight: 600; font-size: 15px;">\(text)</a>
    """
}

/// Workspace invitation email.
public func workspaceInviteEmailHTML(
    workspaceName: String,
    inviterName: String?,
    inviterEmail: String?,
    inviteURL: String
) -> String {
    let inviterLine: String
    if let name = inviterName {
        inviterLine = "<strong>\(name)</strong> has invited you"
    } else if let email = inviterEmail {
        inviterLine = "<strong>\(email)</strong> has invited you"
    } else {
        inviterLine = "You have been invited"
    }

    return emailWrapper(
        title: "Join \(workspaceName)",
        body: """
        <p style="color: #a3a3a3; line-height: 1.6; margin: 0 0 8px;">\(inviterLine) to collaborate on <strong>\(workspaceName)</strong>.</p>
        <p style="color: #a3a3a3; line-height: 1.6; margin: 0;">You'll be able to upload, organize, and share files with the team.</p>
        \(primaryButton(text: "Accept Invitation", url: inviteURL))
        <p style="margin-top: 20px; font-size: 13px; color: #525252;">If you didn't expect this invitation, you can safely ignore this email.</p>
        """
    )
}

/// Share link notification email.
public func shareLinkNotificationEmailHTML(
    fileName: String,
    senderName: String?,
    shareURL: String,
    message: String? = nil
) -> String {
    let fromLine = senderName.map { "<strong>\($0)</strong> shared a file with you" }
        ?? "Someone shared a file with you"
    let messageBlock = message.map { """
        <div style="background: #1e1e1e; border-left: 3px solid #3b82f6; padding: 12px 16px; margin: 12px 0; border-radius: 0 6px 6px 0;">
            <p style="color: #d4d4d4; margin: 0; font-style: italic;">\($0)</p>
        </div>
        """ } ?? ""

    return emailWrapper(
        title: fileName,
        body: """
        <p style="color: #a3a3a3; line-height: 1.6; margin: 0;">\(fromLine):</p>
        <div style="margin: 16px 0; padding: 16px; background: #1e1e1e; border-radius: 8px;">
            <span style="font-size: 24px;">📄</span>
            <span style="font-size: 16px; font-weight: 500; margin-left: 8px;">\(fileName)</span>
        </div>
        \(messageBlock)
        \(primaryButton(text: "View File", url: shareURL))
        """
    )
}

/// Upload link notification email.
public func uploadLinkNotificationEmailHTML(
    workspaceName: String,
    uploaderInfo: String?,
    fileCount: Int,
    uploadLinkName: String
) -> String {
    let whoLine = uploaderInfo ?? "Someone"
    return emailWrapper(
        title: "New Upload Received",
        body: """
        <p style="color: #a3a3a3; line-height: 1.6; margin: 0;">
            \(whoLine) uploaded <strong>\(fileCount) file(s)</strong> via your upload link "<strong>\(uploadLinkName)</strong>" in <strong>\(workspaceName)</strong>.
        </p>
        <p style="color: #a3a3a3; line-height: 1.6; margin: 8px 0 0;">Check your workspace to review the uploaded files.</p>
        """
    )
}
