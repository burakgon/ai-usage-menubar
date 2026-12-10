import Foundation

struct ClaudeUsageClient: Sendable {
    /// Anthropic shows reset grants only to a recent Claude Code
    /// (`ineligible_reason: cli_version` otherwise) on its CLI surface.
    static let claudeCodeVersion = "2.1.318"
    static let userAgent = "claude-cli/\(claudeCodeVersion) (external, cli)"

    let http: HTTPClient

    init(http: HTTPClient = URLSessionHTTPClient()) {
        self.http = http
    }

    func fetchUsage(
        accessToken: String,
        includingResetGrants: Bool = false
    ) async throws -> HTTPResponse {
        try await http.send(HTTPRequest(
            method: .get,
            url: includingResetGrants
                ? ClaudeAuthStore.usageWithResetGrantsURL
                : ClaudeAuthStore.usageURL,
            headers: [
                "Authorization": "Bearer \(accessToken.trimmingCharacters(in: .whitespacesAndNewlines))",
                "Accept": "application/json",
                "Content-Type": "application/json",
                "anthropic-beta": "oauth-2025-04-20",
                "User-Agent": Self.userAgent
            ]
        ))
    }
}
