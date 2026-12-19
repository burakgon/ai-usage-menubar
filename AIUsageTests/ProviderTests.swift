import XCTest
@testable import AIUsage

final class ProviderTests: XCTestCase {
    func testClaudeWaitsForClaudeCodeAfter401Or403WithoutRenewing() async throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        for status in [401, 403] {
            let keychain = claudeKeychain(expiresAt: now.addingTimeInterval(3_600))
            let stored = keychain.currentValue(service: "Claude Code-credentials")
            let http = MockHTTPClient([
                httpResponse(status, json: """
                {"type":"error","error":{"type":"authentication_error","message":"Expired"}}
                """)
            ])
            let date = FixedDateProvider(value: now)
            let provider = ClaudeProvider(
                authStore: ClaudeAuthStore(
                    environment: MockEnvironment(),
                    files: MemoryFiles(),
                    keychain: keychain,
                    dateProvider: date
                ),
                client: ClaudeUsageClient(http: http),
                dateProvider: date
            )

            let result = await failure(of: provider)

            // Renewing would retire the refresh token Claude Code holds, so the
            // login is left to Claude Code and the card keeps its last reading.
            XCTAssertEqual(result, ClaudeProvider.waitingForRenewal, "\(status)")
            XCTAssertTrue(result?.preservesLastGood == true)
            let requests = await http.capturedRequests()
            XCTAssertEqual(requests.map(\.url), [ClaudeAuthStore.usageWithResetGrantsURL])
            XCTAssertEqual(requests[0].headers["User-Agent"], ClaudeUsageClient.userAgent)
            XCTAssertEqual(keychain.currentValue(service: "Claude Code-credentials"), stored)
        }
    }

    func testClaudeExpiredLoginWaitsAndIsReadOnceClaudeCodeRenewsIt() async throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let keychain = claudeKeychain(expiresAt: now.addingTimeInterval(-60))
        let http = MockHTTPClient([
            httpResponse(json: """
            {"five_hour": {"utilization": 31, "resets_at": 1800003600}}
            """)
        ])
        let date = FixedDateProvider(value: now)
        let provider = ClaudeProvider(
            authStore: ClaudeAuthStore(
                environment: MockEnvironment(),
                files: MemoryFiles(),
                keychain: keychain,
                dateProvider: date
            ),
            client: ClaudeUsageClient(http: http),
            dateProvider: date
        )

        let waiting = await failure(of: provider)
        XCTAssertEqual(waiting, ClaudeProvider.waitingForRenewal)
        XCTAssertTrue(waiting?.preservesLastGood == true)
        XCTAssertTrue(waiting?.message.contains("desktop app") == true)
        XCTAssertTrue(waiting?.message.contains("Terminal") == true)
        let requestsWhileWaiting = await http.capturedRequests()
        XCTAssertTrue(requestsWhileWaiting.isEmpty)

        // Claude Code renews its login and writes the new one.
        try keychain.writeGenericPasswordForCurrentUser(
            service: "Claude Code-credentials",
            value: encodedJSON(ClaudeCredentialsDocument(claudeAiOauth: ClaudeOAuth(
                accessToken: "renewed-access",
                refreshToken: "renewed-refresh",
                expiresAt: (now.timeIntervalSince1970 + 28_800) * 1_000,
                subscriptionType: "max",
                rateLimitTier: "default_claude_max_20x",
                scopes: ["user:profile"]
            )))
        )

        let snapshot = try await provider.fetch()

        XCTAssertEqual(snapshot.sessionWindow?.usedPercent, 31)
        let requests = await http.capturedRequests()
        XCTAssertEqual(requests.map(\.url), [ClaudeAuthStore.usageWithResetGrantsURL])
        XCTAssertEqual(requests[0].headers["Authorization"], "Bearer renewed-access")
    }

    func testClaudeExpiredLoginDoesNotTakeTurnsWithACurrentOne() async throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        // The Keychain login has expired; the credentials file holds one that
        // is still current.
        let current = ClaudeOAuth(
            accessToken: "file-access",
            refreshToken: "file-refresh",
            expiresAt: (now.timeIntervalSince1970 + 3_600) * 1_000,
            subscriptionType: "pro",
            rateLimitTier: nil,
            scopes: ["user:profile"]
        )
        let usage = httpResponse(json: """
        {"five_hour": {"utilization": 31, "resets_at": 1800003600}}
        """)
        let http = MockHTTPClient([usage, usage])
        let date = FixedDateProvider(value: now)
        let provider = ClaudeProvider(
            authStore: ClaudeAuthStore(
                environment: MockEnvironment(),
                files: MemoryFiles([
                    "~/.claude/.credentials.json":
                        encodedJSON(ClaudeCredentialsDocument(claudeAiOauth: current))
                ]),
                keychain: claudeKeychain(expiresAt: now.addingTimeInterval(-60)),
                dateProvider: date
            ),
            client: ClaudeUsageClient(http: http),
            dateProvider: date
        )

        let first = try await provider.fetch()
        let second = try await provider.fetch()

        // The second refresh shows the first reading instead of reading again.
        XCTAssertEqual(first.sessionWindow?.usedPercent, 31)
        XCTAssertEqual(second.fetchedAt, first.fetchedAt)
        let requests = await http.capturedRequests()
        XCTAssertEqual(requests.map(\.url), [ClaudeAuthStore.usageWithResetGrantsURL])
        XCTAssertEqual(requests[0].headers["Authorization"], "Bearer file-access")
    }

    func testClaudeSendsATurnedDownLoginAgainOnlyAfterTheReadInterval() async throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let keychain = claudeKeychain(expiresAt: now.addingTimeInterval(28_800))
        let http = MockHTTPClient([
            httpResponse(401),
            httpResponse(401),
            httpResponse(json: #"{"five_hour": {"utilization": 31, "resets_at": 1800003600}}"#)
        ])
        let date = MutableDateProvider(now)
        let provider = ClaudeProvider(
            authStore: ClaudeAuthStore(
                environment: MockEnvironment(),
                files: MemoryFiles(),
                keychain: keychain,
                dateProvider: date
            ),
            client: ClaudeUsageClient(http: http),
            dateProvider: date
        )

        let first = await failure(of: provider)
        let between = await failure(of: provider)
        let afterBetween = await http.capturedRequests().count
        date.advance(by: ClaudeProvider.minimumReadInterval)
        let again = await failure(of: provider)
        // Claude Code replaces the login: it is read at once.
        try keychain.writeGenericPasswordForCurrentUser(
            service: "Claude Code-credentials",
            value: encodedJSON(ClaudeCredentialsDocument(claudeAiOauth: ClaudeOAuth(
                accessToken: "renewed-access",
                refreshToken: "renewed-refresh",
                expiresAt: (now.timeIntervalSince1970 + 28_800) * 1_000,
                subscriptionType: "max",
                rateLimitTier: nil,
                scopes: ["user:profile"]
            )))
        )
        let snapshot = try await provider.fetch()

        XCTAssertEqual(first, ClaudeProvider.waitingForRenewal)
        XCTAssertEqual(between, ClaudeProvider.waitingForRenewal)
        XCTAssertEqual(afterBetween, 1)
        XCTAssertEqual(again, ClaudeProvider.waitingForRenewal)
        XCTAssertEqual(snapshot.sessionWindow?.usedPercent, 31)
        let tokens = await http.capturedRequests().map { $0.headers["Authorization"] }
        XCTAssertEqual(tokens, ["Bearer access", "Bearer access", "Bearer renewed-access"])
    }

    func testClaudeTurnedDownLoginLeavesTheBackoffOfTheLoginInUse() async throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        // The Keychain login was revoked before its expiry; the credentials
        // file holds a login that works but is rate limited for an hour.
        let fileLogin = ClaudeOAuth(
            accessToken: "file-access",
            refreshToken: "file-refresh",
            expiresAt: (now.timeIntervalSince1970 + 28_800) * 1_000,
            subscriptionType: "pro",
            rateLimitTier: nil,
            scopes: ["user:profile"]
        )
        let limited = httpResponse(429, headers: ["Retry-After": "3600"])
        let http = MockHTTPClient([
            httpResponse(401),
            limited,
            limited,
            httpResponse(401),
            httpResponse(json: #"{"five_hour": {"utilization": 31}}"#)
        ])
        let date = MutableDateProvider(now)
        let provider = ClaudeProvider(
            authStore: ClaudeAuthStore(
                environment: MockEnvironment(),
                files: MemoryFiles([
                    "~/.claude/.credentials.json":
                        encodedJSON(ClaudeCredentialsDocument(claudeAiOauth: fileLogin))
                ]),
                keychain: claudeKeychain(expiresAt: now.addingTimeInterval(28_800)),
                dateProvider: date
            ),
            client: ClaudeUsageClient(http: http),
            dateProvider: date
        )

        let first = await failure(of: provider)
        date.advance(by: ClaudeProvider.minimumReadInterval + 60)
        let second = await failure(of: provider)

        XCTAssertEqual(first?.kind, .rateLimited)
        XCTAssertEqual(second?.kind, .rateLimited)
        // After the read interval the revoked login is tried once more, but
        // the file login waits out its hour.
        let tokens = await http.capturedRequests().map { $0.headers["Authorization"] }
        XCTAssertEqual(tokens, [
            "Bearer access",
            "Bearer file-access",
            "Bearer file-access",
            "Bearer access"
        ])
    }

    func testClaudeReportsTheFailureOfTheFirstSource() async {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        // An old copy in the credentials file has expired.
        let stale = ClaudeOAuth(
            accessToken: "file-access",
            refreshToken: "file-refresh",
            expiresAt: (now.timeIntervalSince1970 - 86_400) * 1_000,
            subscriptionType: nil,
            rateLimitTier: nil,
            scopes: ["user:profile"]
        )
        let http = MockHTTPClient([
            httpResponse(403, json: """
            {"type":"error","error":{"type":"permission_error","details":{"error_code":"oauth_not_allowed_for_organization"}}}
            """)
        ])
        let date = FixedDateProvider(value: now)
        let provider = ClaudeProvider(
            authStore: ClaudeAuthStore(
                environment: MockEnvironment(),
                files: MemoryFiles([
                    "~/.claude/.credentials.json":
                        encodedJSON(ClaudeCredentialsDocument(claudeAiOauth: stale))
                ]),
                keychain: claudeKeychain(expiresAt: now.addingTimeInterval(3_600)),
                dateProvider: date
            ),
            client: ClaudeUsageClient(http: http),
            dateProvider: date
        )

        let result = await failure(of: provider)

        // The Keychain login's organization block, not the stale file's expiry.
        XCTAssertEqual(result?.kind, .authentication)
        XCTAssertEqual(
            result?.message,
            "This Claude organization doesn't allow OAuth sign-ins, so its usage can't be read."
        )
    }

    func testClaudeExpiredLoginWithoutARefreshTokenAsksToLogInAgain() async {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let oauth = ClaudeOAuth(
            accessToken: "access",
            refreshToken: nil,
            expiresAt: (now.timeIntervalSince1970 - 60) * 1_000,
            subscriptionType: "max",
            rateLimitTier: nil,
            scopes: ["user:profile"]
        )
        let http = MockHTTPClient([])
        let date = FixedDateProvider(value: now)
        let provider = ClaudeProvider(
            authStore: ClaudeAuthStore(
                environment: MockEnvironment(),
                files: MemoryFiles(),
                keychain: MemoryKeychain(currentUser: [
                    "Claude Code-credentials":
                        encodedJSON(ClaudeCredentialsDocument(claudeAiOauth: oauth))
                ]),
                dateProvider: date
            ),
            client: ClaudeUsageClient(http: http),
            dateProvider: date
        )

        let result = await failure(of: provider)

        // Claude Code can't renew a login without its refresh token.
        XCTAssertEqual(result?.kind, .authentication)
        XCTAssertEqual(result?.message, "Token expired. Run `claude` to log in again.")
        let requests = await http.capturedRequests()
        XCTAssertTrue(requests.isEmpty)
    }

    func testClaudeOrganizationBlockReportsReason() async {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let oauth = ClaudeOAuth(
            accessToken: "access",
            refreshToken: "refresh",
            expiresAt: (now.timeIntervalSince1970 + 3_600) * 1_000,
            subscriptionType: nil,
            rateLimitTier: nil,
            scopes: ["user:profile"]
        )
        let keychain = MemoryKeychain(currentUser: [
            "Claude Code-credentials":
                encodedJSON(ClaudeCredentialsDocument(claudeAiOauth: oauth))
        ])
        let http = MockHTTPClient([
            httpResponse(403, json: """
            {"type":"error","error":{"type":"permission_error","details":{"error_code":"oauth_not_allowed_for_organization"}}}
            """)
        ])
        let date = FixedDateProvider(value: now)
        let provider = ClaudeProvider(
            authStore: ClaudeAuthStore(
                environment: MockEnvironment(),
                files: MemoryFiles(),
                keychain: keychain,
                dateProvider: date
            ),
            client: ClaudeUsageClient(http: http),
            dateProvider: date
        )

        do {
            _ = try await provider.fetch()
            XCTFail("Expected authentication failure")
        } catch let failure as ProviderFailure {
            XCTAssertEqual(failure.kind, .authentication)
            XCTAssertTrue(failure.message.contains("organization"))
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
        let requests = await http.capturedRequests()
        XCTAssertEqual(requests.map(\.url), [ClaudeAuthStore.usageWithResetGrantsURL])
    }

    func testClaudeCooldownSkipsSecondRequestAfter429() async {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let oauth = ClaudeOAuth(
            accessToken: "access",
            refreshToken: "refresh",
            expiresAt: (now.timeIntervalSince1970 + 3_600) * 1_000,
            subscriptionType: nil,
            rateLimitTier: nil,
            scopes: ["user:profile"]
        )
        let keychain = MemoryKeychain(currentUser: [
            "Claude Code-credentials":
                encodedJSON(ClaudeCredentialsDocument(claudeAiOauth: oauth))
        ])
        // The first fetch reads the reset grants; their limit only falls back
        // to the plain read, whose limit starts the cooldown.
        let http = MockHTTPClient([
            httpResponse(429, headers: ["Retry-After": "120"]),
            httpResponse(429, headers: ["Retry-After": "120"])
        ])
        let date = FixedDateProvider(value: now)
        let provider = ClaudeProvider(
            authStore: ClaudeAuthStore(
                environment: MockEnvironment(),
                files: MemoryFiles(),
                keychain: keychain,
                dateProvider: date
            ),
            client: ClaudeUsageClient(http: http),
            dateProvider: date
        )

        for _ in 0..<2 {
            do {
                _ = try await provider.fetch()
                XCTFail("Expected rate limit")
            } catch let failure as ProviderFailure {
                XCTAssertEqual(failure.kind, .rateLimited)
                // A short Retry-After still waits the five-minute minimum,
                // because Anthropic keeps its own penalty for longer.
                XCTAssertEqual(
                    failure.retryAt,
                    now.addingTimeInterval(300)
                )
            } catch {
                XCTFail("Unexpected error: \(error)")
            }
        }

        let urls = await http.capturedRequests().map(\.url)
        XCTAssertEqual(urls, [
            ClaudeAuthStore.usageWithResetGrantsURL,
            ClaudeAuthStore.usageURL
        ])
    }

    func testCodexProactiveRefreshUsesExactSourceAndFormEncoding() async throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let auth = CodexAuth(
            tokens: CodexTokens(
                accessToken: jwt(expiration: now.timeIntervalSince1970 + 60),
                refreshToken: "refresh +&",
                idToken: "old-id",
                accountID: "account-1"
            ),
            lastRefresh: nil,
            apiKey: nil
        )
        let files = MemoryFiles([
            "~/.config/codex/auth.json": encodedJSON(auth)
        ])
        let http = MockHTTPClient([
            httpResponse(json: """
            {
              "access_token": "new-access",
              "refresh_token": "new-refresh",
              "id_token": "new-id"
            }
            """),
            httpResponse(json: """
            {
              "plan_type": "pro",
              "rate_limit": {
                "primary_window": {
                  "used_percent": 9,
                  "limit_window_seconds": 18000
                }
              }
            }
            """)
        ])
        let date = FixedDateProvider(value: now)
        let provider = CodexProvider(
            authStore: CodexAuthStore(
                environment: MockEnvironment(),
                files: files,
                keychain: MemoryKeychain(),
                dateProvider: date
            ),
            client: CodexUsageClient(http: http),
            dateProvider: date
        )

        let snapshot = try await provider.fetch()

        XCTAssertEqual(snapshot.planName, "Pro 200")
        XCTAssertEqual(snapshot.sessionWindow?.usedPercent, 9)
        let requests = await http.capturedRequests()
        XCTAssertEqual(requests.map(\.url), [
            CodexUsageClient.refreshURL,
            CodexUsageClient.usageURL
        ])
        let form = String(data: requests[0].body ?? Data(), encoding: .utf8)
        XCTAssertTrue(form?.contains("refresh_token=refresh%20%2B%26") == true)
        XCTAssertEqual(requests[1].headers["ChatGPT-Account-Id"], "account-1")

        let saved = try XCTUnwrap(files.value(at: "~/.config/codex/auth.json"))
        let savedAuth = try XCTUnwrap(CodexAuthStore.parseAuth(saved))
        XCTAssertEqual(savedAuth.tokens?.accessToken, "new-access")
        XCTAssertEqual(savedAuth.tokens?.refreshToken, "new-refresh")
    }
}
