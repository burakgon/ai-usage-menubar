import XCTest
@testable import AIUsage

final class TokenHarborTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    func testKeyComesFromTheEnvironmentTheCLIThenClaudeCode() {
        let claudeSettings = """
        {"env":{"ANTHROPIC_BASE_URL":"https://tokenharbor.ai",
                "ANTHROPIC_AUTH_TOKEN":"thk_live_claude"}}
        """
        let config = #"{"key":"thk_live_cli","connected":{}}"#

        XCTAssertEqual(
            TokenHarborAuthStore(
                environment: MockEnvironment(values: ["TOKENHARBOR_API_KEY": "thk_env"]),
                files: MemoryFiles([TokenHarborAuthStore.configPath: config])
            ).loadCredential()?.source,
            .environment
        )
        XCTAssertEqual(
            TokenHarborAuthStore(
                environment: MockEnvironment(),
                files: MemoryFiles([
                    TokenHarborAuthStore.configPath: config,
                    "~/.claude/settings.json": claudeSettings
                ])
            ).loadCredential()?.apiKey,
            "thk_live_cli"
        )
        XCTAssertEqual(
            TokenHarborAuthStore(
                environment: MockEnvironment(),
                files: MemoryFiles(["~/.claude/settings.json": claudeSettings])
            ).loadCredential()?.source,
            .claudeCodeSettings
        )
    }

    func testOnlyATokenHarborBaseURLMakesClaudeCodeSettingsAKey() {
        XCTAssertTrue(TokenHarborAuthStore.isTokenHarborURL("https://tokenharbor.ai"))
        XCTAssertTrue(TokenHarborAuthStore.isTokenHarborURL("https://api.tokenharbor.ai/v1"))
        XCTAssertFalse(TokenHarborAuthStore.isTokenHarborURL("https://tokenharbor.ai.example.com"))
        XCTAssertFalse(TokenHarborAuthStore.isTokenHarborURL("https://api.anthropic.com"))
        XCTAssertNil(TokenHarborAuthStore(
            environment: MockEnvironment(),
            files: MemoryFiles(["~/.claude/settings.json": """
            {"env":{"ANTHROPIC_BASE_URL":"https://api.z.ai/api/anthropic",
                    "ANTHROPIC_AUTH_TOKEN":"zai-key"}}
            """])
        ).loadCredential())
    }

    func testMapsThePassOrTheFreeModelsAllowance() throws {
        let pass = try TokenHarborUsageMapper.map(response: httpResponse(json: """
        {"plan_name": "Agent Pass", "on_plan": true, "plan_used_pct": 64,
         "used_pct": 3, "period_started_at": "2027-01-12T00:00:00Z",
         "reset_at": "2027-01-19T00:00:00Z"}
        """), now: now)
        XCTAssertEqual(pass.provider, .tokenHarbor)
        XCTAssertEqual(pass.planName, "Agent Pass")
        XCTAssertEqual(pass.windows.map(\.kind), [.weekly])
        XCTAssertEqual(pass.windows.map(\.usedPercent), [64])
        XCTAssertEqual(pass.windows[0].startsAt, ProviderParsing.date("2027-01-12T00:00:00Z"))

        let free = try TokenHarborUsageMapper.map(response: httpResponse(json: """
        {"on_plan": false, "used_pct": 3, "reset_at": "2027-01-19T00:00:00Z"}
        """), now: now)
        XCTAssertEqual(free.planName, "Pay as you go")
        XCTAssertEqual(free.windows.map(\.usedPercent), [3])

        let exhausted = try TokenHarborUsageMapper.map(
            response: httpResponse(json: #"{"on_plan": false, "exhausted": true}"#),
            now: now
        )
        XCTAssertEqual(exhausted.windows.map(\.usedPercent), [100])
    }

    func testProviderSendsTheKeyOnlyToTokenHarbor() async throws {
        let http = MockHTTPClient([
            httpResponse(json: #"{"on_plan": false, "used_pct": 10}"#),
            httpResponse(403, json: #"{"error":"email_verification_required"}"#)
        ])
        let provider = TokenHarborProvider(
            authStore: TokenHarborAuthStore(
                environment: MockEnvironment(values: ["TOKENHARBOR_API_KEY": "thk_key"]),
                files: MemoryFiles()
            ),
            client: TokenHarborUsageClient(http: http),
            dateProvider: FixedDateProvider(value: now)
        )

        let snapshot = try await provider.fetch()
        XCTAssertEqual(snapshot.windows.map(\.usedPercent), [10])

        do {
            _ = try await provider.fetch()
            XCTFail("Expected an unverified account")
        } catch let failure as ProviderFailure {
            XCTAssertEqual(failure.kind, .authentication)
            XCTAssertTrue(failure.message.contains("Verify"))
        }

        let requests = await http.capturedRequests()
        let request = try XCTUnwrap(requests.first)
        XCTAssertEqual(request.url.absoluteString, "https://tokenharbor.ai/api/cli/free-tier")
        XCTAssertEqual(request.headers["Authorization"], "Bearer thk_key")
    }
}
