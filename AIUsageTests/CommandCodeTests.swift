import XCTest
@testable import AIUsage

final class CommandCodeTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    func testKeyComesFromTheEnvironmentThenTheCLILogin() {
        let login = #"{"apiKey":"user_cli","userId":"u1","userName":"me","other":{}}"#
        let files = MemoryFiles([CommandCodeAuthStore.authPath: login])

        XCTAssertEqual(
            CommandCodeAuthStore(
                environment: MockEnvironment(values: ["COMMAND_CODE_API_KEY": "user_env"]),
                files: files
            ).loadAPIKey(),
            "user_env"
        )
        XCTAssertEqual(
            CommandCodeAuthStore(environment: MockEnvironment(), files: files).loadAPIKey(),
            "user_cli"
        )
        XCTAssertNil(
            CommandCodeAuthStore(environment: MockEnvironment(), files: MemoryFiles()).loadAPIKey()
        )
    }

    func testMapsTheFiveHourAndWeeklyLimits() throws {
        let snapshot = try CommandCodeUsageMapper.map(response: httpResponse(json: """
        {
          "credits": {"monthlyCredits": 9, "purchasedCredits": 0, "planId": "max"},
          "windowLimits": {
            "limited": true,
            "fiveHour": {"used": 3, "cap": 4, "resetAt": 1800007200000},
            "weekly": {"used": 10, "cap": 40, "resetAt": "2027-01-22T00:00:00Z"}
          }
        }
        """), now: now)

        XCTAssertEqual(snapshot.provider, .commandCode)
        XCTAssertEqual(snapshot.planName, "Max")
        XCTAssertEqual(snapshot.windows.map(\.kind), [.session, .weekly])
        XCTAssertEqual(snapshot.windows.map(\.usedPercent), [75, 25])
        XCTAssertEqual(
            snapshot.windows[0].resetsAt,
            Date(timeIntervalSince1970: 1_800_007_200)
        )
        XCTAssertEqual(
            snapshot.windows[0].startsAt,
            Date(timeIntervalSince1970: 1_800_007_200 - 5 * 3_600)
        )
    }

    func testPlansWithoutWindowLimitsHaveNoWindows() throws {
        let snapshot = try CommandCodeUsageMapper.map(
            response: httpResponse(json: #"{"credits":{"planId":"go"}}"#),
            now: now
        )
        XCTAssertEqual(snapshot.planName, "Go")
        XCTAssertTrue(snapshot.windows.isEmpty)
        XCTAssertThrowsError(try CommandCodeUsageMapper.map(
            response: httpResponse(json: #"{"windowLimits":"unexpected"}"#),
            now: now
        ))
    }

    func testProviderReadsTheOrganizationsLimits() async throws {
        let http = MockHTTPClient([
            httpResponse(json: #"{"user":{"id":"u1"},"org":{"id":"org 7"}}"#),
            httpResponse(json: #"{"windowLimits":{"weekly":{"used":1,"cap":4}}}"#),
            httpResponse(401)
        ])
        let provider = CommandCodeProvider(
            authStore: CommandCodeAuthStore(
                environment: MockEnvironment(values: ["COMMAND_CODE_API_KEY": "user_key"]),
                files: MemoryFiles()
            ),
            client: CommandCodeUsageClient(http: http),
            dateProvider: FixedDateProvider(value: now)
        )

        let snapshot = try await provider.fetch()
        XCTAssertEqual(snapshot.windows.map(\.usedPercent), [25])

        do {
            _ = try await provider.fetch()
            XCTFail("Expected a rejected login")
        } catch let failure as ProviderFailure {
            XCTAssertEqual(failure.kind, .authentication)
            XCTAssertTrue(failure.message.contains("cmd login"))
        }

        let requests = await http.capturedRequests()
        XCTAssertEqual(
            requests.map(\.url.absoluteString).prefix(2),
            [
                "https://api.commandcode.ai/alpha/whoami?limits=1",
                "https://api.commandcode.ai/alpha/billing/credits?orgId=org%207"
            ]
        )
        XCTAssertEqual(requests.first?.headers["Authorization"], "Bearer user_key")
    }
}
