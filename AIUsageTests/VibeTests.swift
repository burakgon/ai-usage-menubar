import XCTest
@testable import AIUsage

final class VibeTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    func testKeyComesFromTheEnvironmentThenTheEnvFileThenTheKeychain() {
        let envFile = "MISTRAL_API_KEY=file_key\nOTHER=value\n"
        let files = MemoryFiles(["~/.vibe/.env": envFile])
        let keychain = MemoryKeychain(generic: ["ai.mistral.vibe": "keychain_key"])

        XCTAssertEqual(
            VibeAuthStore(
                environment: MockEnvironment(values: ["MISTRAL_API_KEY": "env_key"]),
                files: files,
                keychain: keychain
            ).loadAPIKey(),
            "env_key"
        )
        XCTAssertEqual(
            VibeAuthStore(
                environment: MockEnvironment(),
                files: files,
                keychain: keychain
            ).loadAPIKey(),
            "file_key"
        )
        XCTAssertEqual(
            VibeAuthStore(
                environment: MockEnvironment(),
                files: MemoryFiles(),
                keychain: keychain
            ).loadAPIKey(),
            "keychain_key"
        )
        XCTAssertEqual(
            VibeAuthStore(
                environment: MockEnvironment(),
                files: MemoryFiles(),
                keychain: MemoryKeychain(generic: ["vibe": "legacy_key"])
            ).loadAPIKey(),
            "legacy_key"
        )
        XCTAssertNil(
            VibeAuthStore(
                environment: MockEnvironment(),
                files: MemoryFiles(),
                keychain: MemoryKeychain()
            ).loadAPIKey()
        )
    }

    func testTheEnvFileFollowsVibeHome() {
        let files = MemoryFiles(["/tmp/vibe-home/.env": "MISTRAL_API_KEY=home_key"])
        XCTAssertEqual(
            VibeAuthStore(
                environment: MockEnvironment(values: ["VIBE_HOME": "/tmp/vibe-home"]),
                files: files,
                keychain: MemoryKeychain()
            ).loadAPIKey(),
            "home_key"
        )
    }

    func testDotenvValueParsesExportQuotesAndComments() {
        let text = """
        # a comment
        OTHER=1
        export MISTRAL_API_KEY="quoted key"
        MISTRAL_API_KEY=ignored
        """
        XCTAssertEqual(
            VibeAuthStore.dotenvValue(named: "MISTRAL_API_KEY", in: text),
            "quoted key"
        )
        XCTAssertEqual(
            VibeAuthStore.dotenvValue(
                named: "MISTRAL_API_KEY",
                in: "MISTRAL_API_KEY='single'"
            ),
            "single"
        )
        XCTAssertEqual(
            VibeAuthStore.dotenvValue(
                named: "MISTRAL_API_KEY",
                in: "MISTRAL_API_KEY=sk-xxx # personal"
            ),
            "sk-xxx"
        )
        XCTAssertEqual(
            VibeAuthStore.dotenvValue(
                named: "MISTRAL_API_KEY",
                in: "MISTRAL_API_KEY=\"abc\" # note"
            ),
            "abc"
        )
        XCTAssertNil(VibeAuthStore.dotenvValue(named: "MISSING", in: text))
        XCTAssertNil(
            VibeAuthStore.dotenvValue(named: "MISTRAL_API_KEY", in: "MISTRAL_API_KEY=")
        )
        XCTAssertNil(
            VibeAuthStore.dotenvValue(
                named: "MISTRAL_API_KEY",
                in: "MISTRAL_API_KEY=\"unterminated"
            )
        )
    }

    func testMapsThePlanAndTheMonthlyBudget() throws {
        let snapshot = try VibeUsageMapper.map(
            subscription: httpResponse(json: #"{"plan_name":"pro","vibe_payg_enabled":false}"#),
            budget: httpResponse(json: """
            {"vibe_budget": {"usage_percentage": 37.5, "initial_budget": 100000,
                             "reset_at": "2027-02-15T00:00:00Z", "payg_enabled": false}}
            """),
            now: now
        )

        XCTAssertEqual(snapshot.provider, .vibe)
        XCTAssertEqual(snapshot.planName, "Pro")
        XCTAssertEqual(snapshot.windows.map(\.kind), [.monthly])
        XCTAssertEqual(snapshot.windows.map(\.usedPercent), [37.5])
        XCTAssertEqual(
            snapshot.windows[0].resetsAt,
            Date(timeIntervalSince1970: 1_802_649_600)
        )
        XCTAssertEqual(
            snapshot.windows[0].startsAt,
            Date(timeIntervalSince1970: 1_799_971_200)
        )
    }

    func testPlanNamesKeepTheirWrittenCase() {
        XCTAssertEqual(
            VibeUsageMapper.planName(httpResponse(json: #"{"plan_name":"PRO"}"#)),
            "Pro"
        )
        XCTAssertEqual(
            VibeUsageMapper.planName(httpResponse(json: #"{"plan_name":"Pro+"}"#)),
            "Pro+"
        )
        XCTAssertEqual(
            VibeUsageMapper.planName(httpResponse(json: #"{"plan_name":"le_chat_pro"}"#)),
            "Le Chat Pro"
        )
        XCTAssertNil(VibeUsageMapper.planName(httpResponse(json: #"{}"#)))
    }

    func testAPlanWithoutABudgetHasNoWindows() throws {
        let snapshot = try VibeUsageMapper.map(
            subscription: httpResponse(json: #"{"plan_name":"team"}"#),
            budget: httpResponse(json: #"{"vibe_budget":null}"#),
            now: now
        )
        XCTAssertEqual(snapshot.planName, "Team")
        XCTAssertTrue(snapshot.windows.isEmpty)
    }

    func testABudgetForbiddenByPermissionIsNotAFailure() throws {
        let snapshot = try VibeUsageMapper.map(
            subscription: httpResponse(json: #"{"plan_name":"team"}"#),
            budget: httpResponse(403),
            now: now
        )
        XCTAssertEqual(snapshot.planName, "Team")
        XCTAssertTrue(snapshot.windows.isEmpty)
    }

    func testAnUnexpectedBudgetShapeThrows() {
        XCTAssertThrowsError(try VibeUsageMapper.map(
            subscription: httpResponse(json: #"{"plan_name":"pro"}"#),
            budget: httpResponse(json: #"{"vibe_budget":"unexpected"}"#),
            now: now
        ))
    }

    func testProviderReadsThePlanAndTheBudget() async throws {
        let http = MockHTTPClient([
            httpResponse(json: #"{"plan_name":"pro"}"#),
            httpResponse(json: """
            {"vibe_budget": {"usage_percentage": 12, "initial_budget": 5000,
                             "reset_at": "2027-02-15T00:00:00Z"}}
            """),
            httpResponse(401),
            httpResponse(403)
        ])
        let provider = VibeProvider(
            authStore: VibeAuthStore(
                environment: MockEnvironment(values: ["MISTRAL_API_KEY": "user_key"]),
                files: MemoryFiles(),
                keychain: MemoryKeychain()
            ),
            client: VibeUsageClient(http: http),
            dateProvider: FixedDateProvider(value: now)
        )

        let snapshot = try await provider.fetch()
        XCTAssertEqual(snapshot.planName, "Pro")
        XCTAssertEqual(snapshot.windows.map(\.usedPercent), [12])

        // A 401 and a 403 on the subscription endpoint both mean the login
        // was rejected, like every other provider.
        for expected in [401, 403] {
            do {
                _ = try await provider.fetch()
                XCTFail("Expected a rejected login (\(expected))")
            } catch let failure as ProviderFailure {
                XCTAssertEqual(failure.kind, .authentication, "\(expected)")
                XCTAssertTrue(failure.message.contains("vibe --setup"), "\(expected)")
            }
        }

        let requests = await http.capturedRequests()
        XCTAssertEqual(
            requests.map(\.url.absoluteString).prefix(2),
            [
                "https://api.mistral.ai/v1/billing/subscription",
                "https://api.mistral.ai/v1/billing/budget"
            ]
        )
        XCTAssertEqual(requests.first?.headers["Authorization"], "Bearer user_key")
    }

    func testProviderWithoutAKeyAsksToSignIn() async {
        let provider = VibeProvider(
            authStore: VibeAuthStore(
                environment: MockEnvironment(),
                files: MemoryFiles(),
                keychain: MemoryKeychain()
            ),
            client: VibeUsageClient(http: MockHTTPClient([])),
            dateProvider: FixedDateProvider(value: now)
        )

        do {
            _ = try await provider.fetch()
            XCTFail("Expected a missing login")
        } catch let failure as ProviderFailure {
            XCTAssertEqual(failure.kind, .authentication)
            XCTAssertTrue(failure.message.contains("vibe --setup"))
        }
    }
}
