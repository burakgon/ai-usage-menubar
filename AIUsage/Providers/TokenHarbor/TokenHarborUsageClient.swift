import Foundation

/// Token Harbor's documented allowance endpoint. The key is sent nowhere else.
struct TokenHarborUsageClient: Sendable {
    static let allowanceURL = URL(string: "https://tokenharbor.ai/api/cli/free-tier")!

    let http: HTTPClient

    init(http: HTTPClient = URLSessionHTTPClient()) {
        self.http = http
    }

    func fetchAllowance(_ credential: TokenHarborCredential) async throws -> HTTPResponse {
        try await http.send(HTTPRequest(
            method: .get,
            url: Self.allowanceURL,
            headers: [
                "Authorization": "Bearer \(credential.apiKey)",
                "Accept": "application/json",
                "User-Agent": "AIUsage"
            ]
        ))
    }
}
