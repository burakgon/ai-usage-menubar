import Foundation

/// The billing endpoints Vibe's own app server reads for the plan and the
/// monthly Vibe Code budget.
struct VibeUsageClient: Sendable {
    static let baseURL = URL(string: "https://api.mistral.ai/v1")!
    static let subscriptionPath = "billing/subscription"
    static let budgetPath = "billing/budget"

    let http: HTTPClient

    init(http: HTTPClient = URLSessionHTTPClient()) {
        self.http = http
    }

    /// The organization's plan and whether pay-as-you-go is on.
    func fetchSubscription(apiKey: String) async throws -> HTTPResponse {
        try await send(path: Self.subscriptionPath, apiKey: apiKey)
    }

    /// How much of the monthly Vibe Code allowance is used, and when it
    /// resets.
    func fetchBudget(apiKey: String) async throws -> HTTPResponse {
        try await send(path: Self.budgetPath, apiKey: apiKey)
    }

    private func send(path: String, apiKey: String) async throws -> HTTPResponse {
        let url = Self.baseURL.appendingPathComponent(path)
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
