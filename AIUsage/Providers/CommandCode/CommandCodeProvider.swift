import Foundation

actor CommandCodeProvider: UsageProvider {
    nonisolated let id = ProviderID.commandCode

    private let authStore: CommandCodeAuthStore
    private let client: CommandCodeUsageClient
    private let dateProvider: DateProviding

    init(
        authStore: CommandCodeAuthStore = CommandCodeAuthStore(),
        client: CommandCodeUsageClient = CommandCodeUsageClient(),
        dateProvider: DateProviding = SystemDateProvider()
    ) {
        self.authStore = authStore
        self.client = client
        self.dateProvider = dateProvider
    }

    func fetch() async throws -> ProviderSnapshot {
        guard let apiKey = authStore.loadAPIKey() else {
            throw ProviderFailure(.authentication, "Not logged in. Run `cmd login`.")
        }

        let whoami = try await send { try await client.fetchWhoami(apiKey: apiKey) }
        try check(whoami)
        let credits = try await send {
            try await client.fetchCredits(
                apiKey: apiKey,
                organizationID: CommandCodeUsageMapper.organizationID(whoami)
            )
        }
        try check(credits)
        return try CommandCodeUsageMapper.map(response: credits, now: dateProvider.now())
    }

    private func send(
        _ request: () async throws -> HTTPResponse
    ) async throws -> HTTPResponse {
        do {
            return try await request()
        } catch let failure as ProviderFailure {
            throw failure
        } catch {
            throw ProviderFailure(.transient, "Command Code could not be reached.")
        }
    }

    private func check(_ response: HTTPResponse) throws {
        switch response.statusCode {
        case 401, 403:
            throw ProviderFailure(
                .authentication,
                "Command Code rejected its login. Run `cmd login`."
            )
        case 429:
            throw ProviderFailure(
                .rateLimited,
                "Command Code is rate limited. Try again later.",
                retryAt: ProviderParsing.retryDate(
                    from: response,
                    now: dateProvider.now()
                )
            )
        case 500...:
            throw ProviderFailure(
                .transient,
                "Command Code usage request failed (\(response.statusCode))."
            )
        default:
            return
        }
    }
}
