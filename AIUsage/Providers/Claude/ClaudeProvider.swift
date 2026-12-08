import CryptoKit
import Foundation

actor ClaudeProvider: UsageProvider {
    nonisolated let id = ProviderID.claude

    private let authStore: ClaudeAuthStore
    private let client: ClaudeUsageClient
    private let dateProvider: DateProviding
    private var activeCredentialFingerprint: Data?
    private var rateLimitedUntil: Date?
    private var rateLimitStrikes = 0
    private var resetGrants: ClaudeResetGrants?
    private var resetGrantsCheckedAt: Date?
    private var lastReading: (snapshot: ProviderSnapshot, readAt: Date)?

    /// Claude Code checks its reset grants only occasionally, and Anthropic
    /// answers a polled grants read with `429`.
    static let resetGrantsInterval: TimeInterval = 60 * 60

    /// Anthropic answers frequent usage reads with an hour of `429`s, so
    /// Claude is read at most this often. Refreshes in between, Refresh
    /// included, show the last reading; a new login is read at once.
    static let minimumReadInterval: TimeInterval = 15 * 60

    init(
        authStore: ClaudeAuthStore = ClaudeAuthStore(),
        client: ClaudeUsageClient = ClaudeUsageClient(),
        dateProvider: DateProviding = SystemDateProvider()
    ) {
        self.authStore = authStore
        self.client = client
        self.dateProvider = dateProvider
    }

    func fetch() async throws -> ProviderSnapshot {
        try await fetch(credentialReloadsRemaining: 1)
    }

    private func fetch(credentialReloadsRemaining: Int) async throws -> ProviderSnapshot {
        let candidates = authStore.loadCandidates().filter(\.hasUsableAccessToken)
        guard !candidates.isEmpty else {
            throw ProviderFailure(
                .authentication,
                "Not logged in. Run `claude` to authenticate."
            )
        }

        var generation = ClaudeCredentialGeneration(candidates)
        var lastAuthenticationFailure: ProviderFailure?

        for candidate in candidates {
            do {
                return try await probe(candidate, generation: &generation)
            } catch ClaudeProviderError.credentialsChanged where credentialReloadsRemaining > 0 {
                return try await fetch(credentialReloadsRemaining: credentialReloadsRemaining - 1)
            } catch ClaudeProviderError.credentialsChanged {
                // The stored login changed again after the reload. The other
                // candidates were loaded before that change, so probing them
                // could not publish a reading, and refreshing one would
                // rotate a token that could not be saved.
                throw ProviderFailure(
                    .transient,
                    "Claude's login changed while refreshing. Try again."
                )
            } catch let failure as ProviderFailure where failure.kind == .authentication {
                lastAuthenticationFailure = failure
                continue
            }
        }

        throw lastAuthenticationFailure ?? ProviderFailure(
            .authentication,
            "Not logged in. Run `claude` to authenticate."
        )
    }

    private func probe(
        _ initialState: ClaudeCredentialState,
        generation: inout ClaudeCredentialGeneration
    ) async throws -> ProviderSnapshot {
        guard authStore.hasUsageScope(initialState.oauth) else {
            throw ProviderFailure(
                .authentication,
                "Re-login for live usage. Run `claude` and sign in again."
            )
        }

        var state = initialState
        activateCooldown(for: state.oauth)
        let now = dateProvider.now()
        if let until = rateLimitedUntil, now < until {
            throw ProviderFailure(
                .rateLimited,
                "Claude is rate limited. Try again later.",
                retryAt: until
            )
        }
        if let lastReading, !Self.isDue(lastReadAt: lastReading.readAt, now: now) {
            return lastReading.snapshot
        }

        var expectedGeneration = generation
        if authStore.needsRefresh(state.oauth),
           let refreshToken = nonEmpty(state.oauth.refreshToken) {
            try await refreshAccessToken(
                state: &state,
                refreshToken: refreshToken,
                expectedGeneration: &expectedGeneration
            )
        }

        guard let accessToken = nonEmpty(state.oauth.accessToken) else {
            throw ProviderFailure(.authentication, "Claude token is missing. Run `claude` to log in.")
        }

        var readsResetGrants = resetGrantsCheckedAt.map {
            now.timeIntervalSince($0) >= Self.resetGrantsInterval
        } ?? true
        var response = try await readUsage(
            accessToken: accessToken,
            includingResetGrants: &readsResetGrants
        )
        if let blocked = Self.organizationBlockFailure(response) {
            throw blocked
        }
        if response.statusCode == 401 || response.statusCode == 403 {
            guard let refreshToken = nonEmpty(state.oauth.refreshToken) else {
                throw ProviderFailure(
                    .authentication,
                    "Token expired. Run `claude` to log in again."
                )
            }
            try await refreshAccessToken(
                state: &state,
                refreshToken: refreshToken,
                expectedGeneration: &expectedGeneration
            )
            guard let refreshedToken = nonEmpty(state.oauth.accessToken) else {
                throw ProviderFailure(.authentication, "Claude session expired.")
            }
            response = try await readUsage(
                accessToken: refreshedToken,
                includingResetGrants: &readsResetGrants
            )
            if let blocked = Self.organizationBlockFailure(response) {
                throw blocked
            }
            if response.statusCode == 401 || response.statusCode == 403 {
                throw ProviderFailure(
                    .authentication,
                    "Token expired. Run `claude` to log in again."
                )
            }
        }

        guard authStore.credentialGeneration() == expectedGeneration else {
            throw ClaudeProviderError.credentialsChanged
        }

        if response.statusCode == 429 {
            let failedAt = dateProvider.now()
            // Anthropic budgets this endpoint per account and keeps its own
            // penalty, so repeated limits wait progressively longer.
            rateLimitStrikes += 1
            let retryAt = max(
                ProviderParsing.retryDate(from: response, now: failedAt),
                failedAt.addingTimeInterval(Self.backoff(strikes: rateLimitStrikes))
            )
            rateLimitedUntil = retryAt
            throw ProviderFailure(
                .rateLimited,
                "Claude is rate limited. Try again later.",
                retryAt: retryAt
            )
        }

        let fetchedAt = dateProvider.now()
        if readsResetGrants, (200..<300).contains(response.statusCode) {
            resetGrants = ClaudeUsageMapper.resetGrants(from: response)
            resetGrantsCheckedAt = fetchedAt
        }
        let snapshot = try ClaudeUsageMapper.map(
            response: response,
            credentials: state.oauth,
            resets: resetGrants?.resets(at: fetchedAt),
            now: fetchedAt
        )
        rateLimitedUntil = nil
        rateLimitStrikes = 0
        lastReading = (snapshot, fetchedAt)
        generation = expectedGeneration
        return snapshot
    }

    /// Whether Claude can be read again. A clock set back reads again too,
    /// rather than waiting out the change.
    static func isDue(lastReadAt: Date, now: Date) -> Bool {
        let age = now.timeIntervalSince(lastReadAt)
        return age < 0 || age >= minimumReadInterval
    }

    /// A `403` that names the organization's own setting. Signing in again or
    /// renewing the token cannot change it, so it is reported as it is.
    static func organizationBlockFailure(_ response: HTTPResponse) -> ProviderFailure? {
        guard response.statusCode == 403,
              let body = try? ProviderParsing.object(from: response.body),
              let error = ProviderParsing.object(body["error"]),
              let details = ProviderParsing.object(error["details"]),
              ProviderParsing.string(details["error_code"]) == "oauth_not_allowed_for_organization"
        else {
            return nil
        }
        return ProviderFailure(
            .authentication,
            "This Claude organization doesn't allow OAuth sign-ins, " +
                "so its usage can't be read."
        )
    }

    /// Five minutes, doubling with each consecutive limit, up to an hour.
    static func backoff(strikes: Int) -> TimeInterval {
        let doublings = Double(min(max(strikes - 1, 0), 4))
        return min(300 * pow(2, doublings), 3_600)
    }

    private func refreshAccessToken(
        state: inout ClaudeCredentialState,
        refreshToken: String,
        expectedGeneration: inout ClaudeCredentialGeneration
    ) async throws {
        let response: HTTPResponse
        do {
            response = try await client.refreshToken(refreshToken)
        } catch {
            throw transportFailure(error)
        }

        if response.statusCode == 400 || response.statusCode == 401 {
            let body = try? ProviderParsing.object(from: response.body)
            let code = ProviderParsing.string(body?["error"])
                ?? ProviderParsing.string(body?["error_description"])
            if code == "invalid_grant" {
                throw ProviderFailure(
                    .authentication,
                    "Session expired. Run `claude` to log in again."
                )
            }
            throw ProviderFailure(
                .invalidResponse,
                "Claude token refresh failed (\(response.statusCode))."
            )
        }
        guard (200..<300).contains(response.statusCode) else {
            throw ProviderFailure(
                response.statusCode >= 500 ? .transient : .invalidResponse,
                "Claude token refresh failed (\(response.statusCode))."
            )
        }

        let decoded: ClaudeRefreshResponse
        do {
            decoded = try JSONDecoder().decode(ClaudeRefreshResponse.self, from: response.body)
        } catch {
            throw ProviderFailure(.invalidResponse, "Claude returned an invalid refreshed token.")
        }
        guard !decoded.accessToken.isEmpty else {
            throw ProviderFailure(.invalidResponse, "Claude returned an empty refreshed token.")
        }

        let previousFingerprint = Self.fingerprint(state.oauth)
        state.oauth.accessToken = decoded.accessToken
        if let refreshToken = nonEmpty(decoded.refreshToken) {
            state.oauth.refreshToken = refreshToken
        }
        if let expiresIn = decoded.expiresIn {
            state.oauth.expiresAt =
                dateProvider.now().timeIntervalSince1970 * 1_000 + expiresIn * 1_000
        }

        do {
            guard try authStore.save(state, ifUnchanged: expectedGeneration) else {
                throw ClaudeProviderError.credentialsChanged
            }
        } catch let error as ClaudeProviderError {
            throw error
        } catch {
            throw ProviderFailure(.storage, "Claude's refreshed login could not be saved.")
        }
        expectedGeneration = expectedGeneration.replacing(state)
        if activeCredentialFingerprint == previousFingerprint {
            activeCredentialFingerprint = Self.fingerprint(state.oauth)
        }
    }

    /// Reads usage, with the reset grants when they are due. Anthropic limits
    /// the grants read on its own, so a `429` there postpones only the grants
    /// for an hour and the usage is read again without them.
    private func readUsage(
        accessToken: String,
        includingResetGrants: inout Bool
    ) async throws -> HTTPResponse {
        let response = try await sendUsage(
            accessToken: accessToken,
            includingResetGrants: includingResetGrants
        )
        guard includingResetGrants, response.statusCode == 429 else {
            return response
        }
        resetGrantsCheckedAt = dateProvider.now()
        includingResetGrants = false
        return try await sendUsage(accessToken: accessToken, includingResetGrants: false)
    }

    private func sendUsage(
        accessToken: String,
        includingResetGrants: Bool
    ) async throws -> HTTPResponse {
        do {
            return try await client.fetchUsage(
                accessToken: accessToken,
                includingResetGrants: includingResetGrants
            )
        } catch {
            throw transportFailure(error)
        }
    }

    private func activateCooldown(for oauth: ClaudeOAuth) {
        let fingerprint = Self.fingerprint(oauth)
        guard fingerprint != activeCredentialFingerprint else { return }
        activeCredentialFingerprint = fingerprint
        rateLimitedUntil = nil
        rateLimitStrikes = 0
        lastReading = nil
    }

    private func transportFailure(_ error: Error) -> ProviderFailure {
        if let failure = error as? ProviderFailure {
            return failure
        }
        return ProviderFailure(.transient, "Claude could not be reached.")
    }

    private func nonEmpty(_ value: String?) -> String? {
        guard let value = value?.trimmingCharacters(in: .whitespacesAndNewlines),
              !value.isEmpty else {
            return nil
        }
        return value
    }

    private static func fingerprint(_ oauth: ClaudeOAuth) -> Data {
        var pair = Data(SHA256.hash(data: Data((oauth.accessToken ?? "").utf8)))
        pair.append(contentsOf: SHA256.hash(data: Data((oauth.refreshToken ?? "").utf8)))
        return Data(SHA256.hash(data: pair))
    }
}

private enum ClaudeProviderError: Error {
    case credentialsChanged
}
