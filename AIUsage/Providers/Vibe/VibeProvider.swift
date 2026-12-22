import Foundation

actor VibeProvider: UsageProvider {
    nonisolated let id = ProviderID.vibe

    private let authStore: VibeAuthStore
    private let client: VibeUsageClient
    private let dateProvider: DateProviding

    init(
        authStore: VibeAuthStore = VibeAuthStore(),
        client: VibeUsageClient = VibeUsageClient(),
        dateProvider: DateProviding = SystemDateProvider()
    ) {
        self.authStore = authStore
        self.client = client
        self.dateProvider = dateProvider
    }

    func fetch() async throws -> ProviderSnapshot {
        guard let apiKey = authStore.loadAPIKey() else {
            throw ProviderFailure(.authentication, "Not logged in. Run `vibe --setup`.")
        }

        let subscription = try await send {
            try await client.fetchSubscription(apiKey: apiKey)
        }
        try check(subscription)
        let budget = try await send {
            try await client.fetchBudget(apiKey: apiKey)
        }
        // A 403 here is a member without the usage permission, which the
        // mapper reads as no budget window rather than a failure.
        if budget.statusCode != 403 {
            try check(budget)
        }
        return try VibeUsageMapper.map(
            subscription: subscription,
            budget: budget,
            now: dateProvider.now()
        )
    }

    private func send(
        _ request: () async throws -> HTTPResponse
    ) async throws -> HTTPResponse {
        do {
            return try await request()
        } catch let failure as ProviderFailure {
            throw failure
        } catch {
            throw ProviderFailure(.transient, "Mistral could not be reached.")
        }
    }

    private func check(_ response: HTTPResponse) throws {
        switch response.statusCode {
        case 401, 403:
            throw ProviderFailure(
                .authentication,
                "Mistral rejected its login. Run `vibe --setup`."
            )
        case 429:
            throw ProviderFailure(
                .rateLimited,
                "Mistral is rate limited. Try again later.",
                retryAt: ProviderParsing.retryDate(
                    from: response,
                    now: dateProvider.now()
                )
            )
        case 500...:
            throw ProviderFailure(
                .transient,
                "Mistral usage request failed (\(response.statusCode))."
            )
        case 200..<300:
            return
        default:
            throw ProviderFailure(
                .invalidResponse,
                "Mistral usage request failed (\(response.statusCode))."
            )
        }
    }
}
