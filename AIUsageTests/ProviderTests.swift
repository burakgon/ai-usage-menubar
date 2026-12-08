import XCTest
@testable import AIUsage

final class ProviderTests: XCTestCase {
    func testClaudeRetriesOnceAfter401AndPersistsRotation() async throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let oauth = ClaudeOAuth(
            accessToken: "old-access",
            refreshToken: "old-refresh",
            expiresAt: (now.timeIntervalSince1970 + 3_600) * 1_000,
            subscriptionType: "pro",
            rateLimitTier: "max_20x",
            scopes: ["user:profile"]
        )
        let keychain = MemoryKeychain(currentUser: [
            "Claude Code-credentials":
                encodedJSON(ClaudeCredentialsDocument(claudeAiOauth: oauth))
        ])
        let http = MockHTTPClient([
            httpResponse(401),
            httpResponse(json: """
            {
              "access_token": "new-access",
              "refresh_token": "new-refresh",
              "expires_in": 3600
            }
            """),
            httpResponse(json: """
            {"five_hour": {"utilization": 31, "resets_at": 1800003600}}
            """)
        ])
        let date = FixedDateProvider(value: now)
        let store = ClaudeAuthStore(
            environment: MockEnvironment(),
            files: MemoryFiles(),
            keychain: keychain,
            dateProvider: date
        )
        let provider = ClaudeProvider(
            authStore: store,
            client: ClaudeUsageClient(http: http),
            dateProvider: date
        )

        let snapshot = try await provider.fetch()

        XCTAssertEqual(snapshot.sessionWindow?.usedPercent, 31)
        let requests = await http.capturedRequests()
        // The first read of a session also takes the hourly reset grants.
        XCTAssertEqual(requests.map(\.url), [
            ClaudeAuthStore.usageWithResetGrantsURL,
            ClaudeAuthStore.refreshURL,
            ClaudeAuthStore.usageWithResetGrantsURL
        ])
        XCTAssertEqual(
            requests[0].headers["User-Agent"],
            ClaudeUsageClient.userAgent
        )
        let saved = try XCTUnwrap(keychain.currentValue(service: "Claude Code-credentials"))
        let savedDocument = try XCTUnwrap(
            ProviderParsing.decodeWithHexFallback(saved, as: ClaudeCredentialsDocument.self)
        )
        XCTAssertEqual(savedDocument.claudeAiOauth?.accessToken, "new-access")
        XCTAssertEqual(savedDocument.claudeAiOauth?.refreshToken, "new-refresh")
    }

    func testClaudeOrganizationBlockDoesNotRefreshAndReportsReason() async {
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
        XCTAssertFalse(requests.contains { $0.url == ClaudeAuthStore.refreshURL })
    }

    func testClaudeOrdinary403StillRenewsOnceBeforeAnOrganizationBlockIsReported() async {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let http = MockHTTPClient([
            httpResponse(403, json: """
            {"type":"error","error":{"type":"permission_error","message":"Forbidden"}}
            """),
            httpResponse(json: """
            {"access_token": "new-access", "refresh_token": "new-refresh", "expires_in": 3600}
            """),
            httpResponse(403, json: """
            {"type":"error","error":{"type":"permission_error","details":{"error_code":"oauth_not_allowed_for_organization"}}}
            """)
        ])
        let date = FixedDateProvider(value: now)
        let provider = ClaudeProvider(
            authStore: ClaudeAuthStore(
                environment: MockEnvironment(),
                files: MemoryFiles(),
                keychain: claudeKeychain(expiresAt: now.addingTimeInterval(3_600)),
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
            XCTAssertEqual(
                failure.message,
                "This Claude organization doesn't allow OAuth sign-ins, " +
                    "so its usage can't be read."
            )
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
        // A 403 without the organization's error code is still treated as an
        // expired token: one renewal, one retry.
        let requests = await http.capturedRequests()
        XCTAssertEqual(requests.map(\.url), [
            ClaudeAuthStore.usageWithResetGrantsURL,
            ClaudeAuthStore.refreshURL,
            ClaudeAuthStore.usageWithResetGrantsURL
        ])
    }

    func testClaudeStopsWhenTheLoginKeepsChanging() async {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        @Sendable func document(accessToken: String, expiresIn: TimeInterval) -> String {
            encodedJSON(ClaudeCredentialsDocument(claudeAiOauth: ClaudeOAuth(
                accessToken: accessToken,
                refreshToken: "refresh",
                expiresAt: (now.timeIntervalSince1970 + expiresIn) * 1_000,
                subscriptionType: nil,
                rateLimitTier: nil,
                scopes: ["user:profile"]
            )))
        }
        // Claude Code rotates its Keychain login during every read.
        let keychain = RotatingKeychain { read in
            document(accessToken: "access-\(read)", expiresIn: 3_600)
        }
        // A second login that is due for a token refresh.
        let files = MemoryFiles([
            "~/.claude/.credentials.json":
                document(accessToken: "file-access", expiresIn: -60)
        ])
        let usage = httpResponse(json: """
        {"five_hour": {"utilization": 31, "resets_at": 1800003600}}
        """)
        let http = MockHTTPClient([usage, usage])
        let date = FixedDateProvider(value: now)
        let provider = ClaudeProvider(
            authStore: ClaudeAuthStore(
                environment: MockEnvironment(),
                files: files,
                keychain: keychain,
                dateProvider: date
            ),
            client: ClaudeUsageClient(http: http),
            dateProvider: date
        )

        do {
            _ = try await provider.fetch()
            XCTFail("Expected a retryable failure")
        } catch let failure as ProviderFailure {
            XCTAssertEqual(failure.kind, .transient)
            XCTAssertEqual(
                failure.message,
                "Claude's login changed while refreshing. Try again."
            )
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
        // One usage read before the change and one after reloading. The
        // file login was loaded before the second change, so it is neither
        // probed nor refreshed against a login that no longer matches.
        let requests = await http.capturedRequests()
        XCTAssertEqual(requests.map(\.url), [
            ClaudeAuthStore.usageWithResetGrantsURL,
            ClaudeAuthStore.usageWithResetGrantsURL
        ])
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
