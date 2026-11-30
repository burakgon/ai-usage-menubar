import Foundation

actor TokenHarborProvider: UsageProvider {
    nonisolated let id = ProviderID.tokenHarbor

    private let authStore: TokenHarborAuthStore
    private let client: TokenHarborUsageClient
    private let dateProvider: DateProviding

    init(
        authStore: TokenHarborAuthStore = TokenHarborAuthStore(),
        client: TokenHarborUsageClient = TokenHarborUsageClient(),
        dateProvider: DateProviding = SystemDateProvider()
    ) {
        self.authStore = authStore
        self.client = client
        self.dateProvider = dateProvider
    }

    func fetch() async throws -> ProviderSnapshot {
        guard let credential = authStore.loadCredential() else {
            throw ProviderFailure(
                .authentication,
                "No Token Harbor key found. Run `tokenharbor connect`."
            )
        }

        let response: HTTPResponse
        do {
            response = try await client.fetchAllowance(credential)
        } catch {
            throw ProviderFailure(.transient, "Token Harbor could not be reached.")
        }

        switch response.statusCode {
        case 403 where Self.errorCode(response) == "email_verification_required":
            throw ProviderFailure(
                .authentication,
                "Verify your Token Harbor email to read its usage."
            )
        case 401, 403:
            throw ProviderFailure(.authentication, "Token Harbor rejected the API key.")
        case 429:
            throw ProviderFailure(
                .rateLimited,
                "Token Harbor is rate limited. Try again later.",
                retryAt: ProviderParsing.retryDate(
                    from: response,
                    now: dateProvider.now()
                )
            )
        default:
            return try TokenHarborUsageMapper.map(
                response: response,
                now: dateProvider.now()
            )
        }
    }

    private static func errorCode(_ response: HTTPResponse) -> String? {
        guard let body = try? ProviderParsing.object(from: response.body) else {
            return nil
        }
        return ProviderParsing.string(body["error"])
    }
}
