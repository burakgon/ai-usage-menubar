import Foundation

/// The endpoints the Command Code CLI's `/usage` reads.
struct CommandCodeUsageClient: Sendable {
    static let baseURL = URL(string: "https://api.commandcode.ai")!
    static let whoamiPath = "/alpha/whoami"
    static let creditsPath = "/alpha/billing/credits"

    let http: HTTPClient

    init(http: HTTPClient = URLSessionHTTPClient()) {
        self.http = http
    }

    /// The account and the organization the key belongs to.
    func fetchWhoami(apiKey: String) async throws -> HTTPResponse {
        try await send(
            path: Self.whoamiPath,
            query: [URLQueryItem(name: "limits", value: "1")],
            apiKey: apiKey
        )
    }

    /// The plan and the rolling five-hour and weekly limits.
    func fetchCredits(apiKey: String, organizationID: String?) async throws -> HTTPResponse {
        try await send(
            path: Self.creditsPath,
            query: organizationID.map { [URLQueryItem(name: "orgId", value: $0)] } ?? [],
            apiKey: apiKey
        )
    }

    private func send(
        path: String,
        query: [URLQueryItem],
        apiKey: String
    ) async throws -> HTTPResponse {
        guard var components = URLComponents(
            url: Self.baseURL.appendingPathComponent(String(path.dropFirst())),
            resolvingAgainstBaseURL: false
        ) else {
            throw ProviderFailure(.invalidResponse, "Invalid Command Code URL.")
        }
        components.queryItems = query.isEmpty ? nil : query
        guard let url = components.url else {
            throw ProviderFailure(.invalidResponse, "Invalid Command Code URL.")
        }
        return try await http.send(HTTPRequest(
            method: .get,
            url: url,
            headers: [
                "Authorization": "Bearer \(apiKey)",
                "Accept": "application/json",
                "User-Agent": "AIUsage"
            ]
        ))
    }
}
