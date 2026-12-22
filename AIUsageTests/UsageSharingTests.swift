import Foundation
import XCTest
@testable import AIUsage

final class UsageShareDocumentTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 1_800_000_000)

    func testMapsLimitsSpendAndResetsWithStableNames() throws {
        let now = t0.addingTimeInterval(3_600)
        let snapshot = ProviderSnapshot(
            provider: .claude,
            planName: "Ultra",
            windows: [
                QuotaWindow(
                    kind: .session,
                    usedPercent: 40,
                    resetsAt: t0.addingTimeInterval(5 * 3_600),
                    startsAt: t0
                ),
                QuotaWindow(
                    kind: .weekly,
                    usedPercent: 70,
                    resetsAt: t0.addingTimeInterval(3 * 86_400),
                    startsAt: t0.addingTimeInterval(-4 * 86_400)
                ),
                QuotaWindow(kind: .fable, usedPercent: 12.5, resetsAt: nil)
            ],
            billingUsage: .boundedSpend(usedAmount: 12.5, limitAmount: 100, currencyCode: "EUR"),
            resets: UsageResets(
                availableCount: 3,
                expirations: [t0.addingTimeInterval(-60), t0.addingTimeInterval(2 * 86_400)]
            ),
            fetchedAt: now
        )

        let content = makeContent(
            [ProviderState(provider: .claude, snapshot: snapshot)],
            menuBar: [.claude: [.weekly, .fable], .codex: [.session]],
            now: now
        )
        let provider = try XCTUnwrap(content.providers.first)

        XCTAssertEqual(provider.id, "claude")
        XCTAssertEqual(provider.name, "Claude Code")
        XCTAssertEqual(provider.plan, "Ultra")
        XCTAssertEqual(provider.status, "ok")
        XCTAssertEqual(provider.fetchedAt, now)
        XCTAssertNil(provider.error)
        XCTAssertEqual(provider.limits.map(\.id), ["session", "weekly", "fable"])
        XCTAssertEqual(provider.limits.map(\.title), ["Session", "Weekly", "Fable"])
        XCTAssertEqual(provider.limits.map(\.inMenuBar), [false, true, true])

        let session = provider.limits[0]
        XCTAssertEqual(session.usedPercent, 40)
        XCTAssertEqual(session.leftPercent, 60)
        XCTAssertEqual(session.startsAt, t0)
        XCTAssertEqual(session.resetsAt, t0.addingTimeInterval(5 * 3_600))
        // 40% in the first hour: the remaining 60% lasts another 1.5 hours.
        XCTAssertEqual(session.runsOutAt, now.addingTimeInterval(5_400))
        XCTAssertNil(provider.limits[1].runsOutAt, "a week has no forecast")
        XCTAssertNil(provider.limits[2].resetsAt)

        XCTAssertEqual(
            provider.extraUsage,
            UsageShareDocument.ExtraUsage(used: 12.5, limit: 100, currency: "EUR")
        )
        XCTAssertNil(provider.creditBalance)
        XCTAssertEqual(
            provider.resets,
            UsageShareDocument.Resets(
                available: 2,
                expiresAt: [t0.addingTimeInterval(2 * 86_400)]
            ),
            "a reset that expired since the reading isn't counted"
        )
    }

    func testStatusFollowsTheReadingAndTheLastFailure() {
        let snapshot = ProviderSnapshot(provider: .codex, planName: nil, windows: [], fetchedAt: t0)
        let failure = ProviderFailure(.rateLimited, "Slow down.", retryAt: t0.addingTimeInterval(600))
        let states = [
            ProviderState(provider: .codex, snapshot: snapshot),
            ProviderState(provider: .codex, snapshot: snapshot, failure: failure),
            ProviderState(provider: .codex, failure: ProviderFailure(.authentication, "Sign in.")),
            ProviderState(provider: .codex)
        ]

        let content = makeContent(states, now: t0)

        XCTAssertEqual(content.providers.map(\.status), ["ok", "stale", "error", "loading"])
        XCTAssertEqual(
            content.providers[1].error,
            UsageShareDocument.Failure(
                kind: "rateLimited",
                message: "Slow down.",
                retryAt: t0.addingTimeInterval(600)
            )
        )
        XCTAssertEqual(content.providers[2].error?.kind, "authentication")
        XCTAssertEqual(content.providers[3].limits, [])
    }

    func testFailureKindsHavePublicNames() {
        let kinds: [(ProviderFailureKind, String)] = [
            (.authentication, "authentication"),
            (.rateLimited, "rateLimited"),
            (.transient, "temporary"),
            (.invalidResponse, "unexpectedResponse"),
            (.storage, "storage")
        ]
        for (kind, name) in kinds {
            let state = ProviderState(provider: .claude, failure: ProviderFailure(kind, "x"))
            XCTAssertEqual(makeContent([state], now: t0).providers.first?.error?.kind, name)
        }
    }

    func testEveryProviderHasItsPublicID() {
        let states = ProviderID.allCases.map { ProviderState(provider: $0) }
        XCTAssertEqual(
            makeContent(states, now: t0).providers.map(\.id),
            [
                "claude", "codex", "cursor", "antigravity", "copilot", "devin", "grok", "kiro",
                "zai", "commandcode", "tokenharbor", "vibe"
            ]
        )
    }

    func testCreditsAndUncappedSpendAreSeparateFields() throws {
        let codex = ProviderSnapshot(
            provider: .codex,
            planName: "Pro 200",
            windows: [],
            billingUsage: .flexCreditBalance(remainingCredits: 120, usdValue: 4.8),
            fetchedAt: t0
        )
        let claude = ProviderSnapshot(
            provider: .claude,
            planName: nil,
            windows: [],
            billingUsage: .unboundedSpend(usedAmount: 3.2, currencyCode: "USD"),
            fetchedAt: t0
        )

        let content = makeContent(
            [ProviderState(provider: .codex, snapshot: codex), ProviderState(provider: .claude, snapshot: claude)],
            now: t0
        )

        XCTAssertEqual(
            content.providers[0].creditBalance,
            UsageShareDocument.CreditBalance(remaining: 120, usdValue: 4.8)
        )
        XCTAssertNil(content.providers[0].extraUsage)
        XCTAssertEqual(
            content.providers[1].extraUsage,
            UsageShareDocument.ExtraUsage(used: 3.2, limit: nil, currency: "USD")
        )
        XCTAssertNil(content.providers[1].creditBalance)
    }

    func testLeftPercentStaysWithinBoundsWhileUsedStaysAsReported() throws {
        let snapshot = ProviderSnapshot(
            provider: .cursor,
            planName: nil,
            windows: [
                QuotaWindow(kind: .totalUsage, usedPercent: 130, resetsAt: nil),
                QuotaWindow(kind: .apiUsage, usedPercent: -5, resetsAt: nil)
            ],
            fetchedAt: t0
        )

        let limits = try XCTUnwrap(makeContent([ProviderState(provider: .cursor, snapshot: snapshot)], now: t0)
            .providers.first?.limits)

        XCTAssertEqual(limits.map(\.usedPercent), [130, -5])
        XCTAssertEqual(limits.map(\.leftPercent), [0, 100])
    }

    func testForecastDisappearsOnceTheResetHasPassed() throws {
        let snapshot = ProviderSnapshot(
            provider: .claude,
            planName: nil,
            windows: [QuotaWindow(
                kind: .session,
                usedPercent: 40,
                resetsAt: t0.addingTimeInterval(5 * 3_600),
                startsAt: t0
            )],
            fetchedAt: t0.addingTimeInterval(3_600)
        )

        let later = makeContent(
            [ProviderState(provider: .claude, snapshot: snapshot)],
            now: t0.addingTimeInterval(6 * 3_600)
        )

        XCTAssertNil(later.providers.first?.limits.first?.runsOutAt)
    }

    func testFileUsesTheDocumentedKeysAndDates() throws {
        let now = t0.addingTimeInterval(3_600)
        let snapshot = ProviderSnapshot(
            provider: .claude,
            planName: "Max",
            windows: [QuotaWindow(
                kind: .session,
                usedPercent: 40,
                resetsAt: t0.addingTimeInterval(5 * 3_600),
                startsAt: t0
            )],
            billingUsage: .boundedSpend(usedAmount: 1, limitAmount: 10, currencyCode: "USD"),
            resets: UsageResets(availableCount: 1, expirations: [t0.addingTimeInterval(86_400)]),
            fetchedAt: now
        )
        let codex = ProviderSnapshot(
            provider: .codex,
            planName: nil,
            windows: [],
            billingUsage: .flexCreditBalance(remainingCredits: 5, usdValue: 0.2),
            fetchedAt: now
        )
        let document = UsageShareDocument(
            generatedAt: now,
            content: makeContent(
                [
                    ProviderState(
                        provider: .claude,
                        snapshot: snapshot,
                        failure: ProviderFailure(.transient, "Offline.")
                    ),
                    ProviderState(provider: .codex, snapshot: codex)
                ],
                now: now
            )
        )

        let text = try document.encodedText()
        let root = try XCTUnwrap(
            try JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any]
        )

        XCTAssertEqual(Set(root.keys), [
            "schema", "generatedAt", "app", "refreshIntervalSeconds",
            "lastRefreshAt", "displayMode", "providers"
        ])
        XCTAssertEqual(root["schema"] as? Int, 1)
        XCTAssertEqual(root["refreshIntervalSeconds"] as? Int, 300)
        XCTAssertEqual(root["displayMode"] as? String, "left")
        XCTAssertEqual(root["generatedAt"] as? String, "2027-01-15T09:00:00Z")
        let app = try XCTUnwrap(root["app"] as? [String: Any])
        XCTAssertEqual(Set(app.keys), ["name", "version"])
        XCTAssertEqual(app["name"] as? String, "AI Usage")

        let providers = try XCTUnwrap(root["providers"] as? [[String: Any]])
        let providerKeys: Set<String> = [
            "id", "name", "plan", "status", "fetchedAt", "error",
            "limits", "extraUsage", "creditBalance", "resets"
        ]
        XCTAssertEqual(providers.map { Set($0.keys) }, [providerKeys, providerKeys])
        XCTAssertTrue(providers[0]["creditBalance"] is NSNull, "absent values are null, not missing")
        XCTAssertTrue(providers[1]["error"] is NSNull)

        let error = try XCTUnwrap(providers[0]["error"] as? [String: Any])
        XCTAssertEqual(Set(error.keys), ["kind", "message", "retryAt"])
        XCTAssertTrue(error["retryAt"] is NSNull)

        let limit = try XCTUnwrap((providers[0]["limits"] as? [[String: Any]])?.first)
        XCTAssertEqual(Set(limit.keys), [
            "id", "title", "usedPercent", "leftPercent", "resetsAt", "startsAt", "runsOutAt", "inMenuBar"
        ])
        XCTAssertEqual(limit["resetsAt"] as? String, "2027-01-15T13:00:00Z")

        let extra = try XCTUnwrap(providers[0]["extraUsage"] as? [String: Any])
        XCTAssertEqual(Set(extra.keys), ["used", "limit", "currency"])
        let resets = try XCTUnwrap(providers[0]["resets"] as? [String: Any])
        XCTAssertEqual(Set(resets.keys), ["available", "expiresAt"])
        let credits = try XCTUnwrap(providers[1]["creditBalance"] as? [String: Any])
        XCTAssertEqual(Set(credits.keys), ["remaining", "usdValue"])

        XCTAssertFalse(text.localizedCaseInsensitiveContains("token"))
    }

    private func makeContent(
        _ states: [ProviderState],
        menuBar: [ProviderID: Set<QuotaKind>] = [:],
        now: Date
    ) -> UsageShareDocument.Content {
        UsageShareDocument.Content(
            providers: states,
            menuBar: menuBar,
            lastRefreshAt: now,
            refreshInterval: .fiveMinutes,
            displayMode: .remaining,
            appVersion: "9.9.9",
            now: now
        )
    }
}

final class UsageShareFileTests: XCTestCase {
    private var folder: URL!

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("UsageShareFileTests.\(UUID().uuidString)", isDirectory: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: folder)
    }

    func testDefaultLocationIsItsOwnFolderInApplicationSupport() {
        XCTAssertTrue(UsageShareFile.defaultURL.path.hasSuffix(
            "/Library/Application Support/AI Usage/Shared/usage.json"
        ))
    }

    func testWritesAPrivateFileAndRemovesIt() throws {
        let file = UsageShareFile(url: folder.appendingPathComponent("Shared/usage.json"))

        try file.write("{\"schema\":1}\n")

        XCTAssertEqual(try String(contentsOf: file.url, encoding: .utf8), "{\"schema\":1}\n")
        let attributes = try FileManager.default.attributesOfItem(atPath: file.url.path)
        XCTAssertEqual((attributes[.posixPermissions] as? NSNumber)?.intValue, 0o600)

        try file.remove()
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.url.path))
        XCTAssertNoThrow(try file.remove(), "removing a missing file is not an error")
    }
}

final class UsageSharingControllerTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 1_800_000_000)
    private var defaults: UserDefaults!
    private var suiteName: String!

    override func setUp() {
        super.setUp()
        suiteName = "UsageSharingControllerTests.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)
        defaults.removePersistentDomain(forName: suiteName)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suiteName)
        defaults = nil
        suiteName = nil
        super.tearDown()
    }

    @MainActor
    func testNothingIsWrittenWhileSharingIsOffAndALeftoverFileIsRemoved() async {
        let fixture = makeFixture()
        await fixture.store.refresh()

        fixture.controller.start()
        await settle()

        XCTAssertFalse(fixture.preferences.isUsageSharingEnabled)
        XCTAssertEqual(fixture.file.writes.count, 0)
        XCTAssertEqual(fixture.file.removals, 1)
    }

    @MainActor
    func testTurningSharingOnWritesTheLatestReadingOnce() async throws {
        let fixture = makeFixture()
        await fixture.store.refresh()
        fixture.controller.start()

        fixture.preferences.isUsageSharingEnabled = true
        await settle()
        // A change that ends where it started leaves the file alone.
        fixture.preferences.usageDisplayMode = .used
        fixture.preferences.usageDisplayMode = .remaining
        await settle()

        XCTAssertEqual(fixture.file.writes.count, 1)
        let root = try decode(fixture.file.writes[0])
        XCTAssertEqual(root["generatedAt"] as? String, "2027-01-15T08:00:00Z")
        let providers = try XCTUnwrap(root["providers"] as? [[String: Any]])
        XCTAssertEqual(providers.map { $0["id"] as? String }, ["claude"])
        XCTAssertEqual(providers.first?["status"] as? String, "ok")
    }

    @MainActor
    func testEveryRefreshRewritesTheFile() async throws {
        let fixture = makeFixture()
        fixture.preferences.isUsageSharingEnabled = true
        await fixture.store.refresh()
        fixture.controller.start()
        XCTAssertEqual(fixture.file.writes.count, 1)

        fixture.clock.date = t0.addingTimeInterval(300)
        await fixture.store.refresh()
        await settle()

        XCTAssertEqual(fixture.file.writes.count, 2)
        XCTAssertEqual(try decode(fixture.file.writes[1])["generatedAt"] as? String, "2027-01-15T08:05:00Z")
    }

    @MainActor
    func testWaitsForTheFirstRefreshBeforeWriting() async {
        let fixture = makeFixture()
        fixture.preferences.isUsageSharingEnabled = true

        fixture.controller.start()
        await settle()
        XCTAssertEqual(fixture.file.writes.count, 0)

        await fixture.store.refresh()
        await settle()
        XCTAssertEqual(fixture.file.writes.count, 1)
    }

    @MainActor
    func testTurningSharingOffRemovesTheFile() async {
        let fixture = makeFixture()
        fixture.preferences.isUsageSharingEnabled = true
        await fixture.store.refresh()
        fixture.controller.start()
        let removalsWhileOn = fixture.file.removals

        fixture.preferences.isUsageSharingEnabled = false
        await settle()

        XCTAssertEqual(fixture.file.writes.count, 1)
        XCTAssertEqual(fixture.file.removals, removalsWhileOn + 1)
    }

    @MainActor
    func testStopRemovesTheFileAndEndsWriting() async {
        let fixture = makeFixture()
        fixture.preferences.isUsageSharingEnabled = true
        await fixture.store.refresh()
        fixture.controller.start()

        fixture.controller.stop()
        await fixture.store.refresh()
        await settle()

        XCTAssertEqual(fixture.file.writes.count, 1)
        XCTAssertEqual(fixture.file.removals, 1)
    }

    @MainActor
    func testOnlyTrackedInstalledProvidersAreSharedInPanelOrder() async throws {
        let fixture = makeFixture(
            providers: [.claude, .codex, .cursor, .devin],
            installed: [.claude, .codex, .cursor],
            tracked: [.claude, .codex, .devin]
        )
        fixture.preferences.moveProvider(.codex, to: .claude)
        fixture.preferences.isUsageSharingEnabled = true
        await fixture.store.refresh()

        fixture.controller.start()

        let providers = try XCTUnwrap(try decode(fixture.file.writes.last ?? "{}")["providers"] as? [[String: Any]])
        XCTAssertEqual(providers.map { $0["id"] as? String }, ["codex", "claude"])
    }

    @MainActor
    func testMarksTheMenuBarLimitsAndRewritesWhenTheyChange() async throws {
        let fixture = makeFixture()
        fixture.preferences.isUsageSharingEnabled = true
        await fixture.store.refresh()
        fixture.controller.start()
        XCTAssertEqual(try weeklyInMenuBar(fixture.file.writes.last), false)

        let weekly = MenuBarItemID(provider: .claude, metric: .weekly)
        fixture.preferences.setMenuBarMetric(true, item: weekly, availableItems: [weekly])
        await settle()

        XCTAssertEqual(fixture.file.writes.count, 2)
        XCTAssertEqual(try weeklyInMenuBar(fixture.file.writes.last), true)
    }

    private func weeklyInMenuBar(_ text: String?) throws -> Bool? {
        let providers = try XCTUnwrap(try decode(XCTUnwrap(text))["providers"] as? [[String: Any]])
        let limits = try XCTUnwrap(providers.first?["limits"] as? [[String: Any]])
        return limits.first { $0["id"] as? String == "weekly" }?["inMenuBar"] as? Bool
    }

    @MainActor
    func testAFailedWriteIsReportedAndRetriedOnTheNextChange() async throws {
        let fixture = makeFixture()
        fixture.file.failsWrites = true
        fixture.preferences.isUsageSharingEnabled = true
        await fixture.store.refresh()
        fixture.controller.start()

        XCTAssertNotNil(fixture.controller.failure)
        XCTAssertEqual(fixture.file.writes.count, 0)

        fixture.file.failsWrites = false
        fixture.preferences.usageDisplayMode = .used
        await settle()

        XCTAssertNil(fixture.controller.failure)
        XCTAssertEqual(fixture.file.writes.count, 1)
        XCTAssertEqual(try decode(fixture.file.writes[0])["displayMode"] as? String, "used")
    }

    @MainActor
    func testSharingIsOffUntilTurnedOnAndRemembered() {
        let preferences = AppPreferences(defaults: defaults)
        XCTAssertFalse(preferences.isUsageSharingEnabled)

        preferences.isUsageSharingEnabled = true

        XCTAssertTrue(AppPreferences(defaults: defaults).isUsageSharingEnabled)
    }

    private struct Fixture {
        let store: UsageStore
        let preferences: AppPreferences
        let file: RecordingShareFile
        let clock: ShareTestClock
        let controller: UsageSharingController
    }

    @MainActor
    private func makeFixture(
        providers: [ProviderID] = [.claude],
        installed: Set<ProviderID> = [.claude],
        tracked: Set<ProviderID>? = nil
    ) -> Fixture {
        let clock = ShareTestClock(date: t0)
        let preferences = AppPreferences(defaults: defaults)
        let store = UsageStore(
            providers: providers.map { id in
                RepeatingSnapshotProvider(
                    id: id,
                    snapshot: ProviderSnapshot(
                        provider: id,
                        planName: "Plan",
                        windows: [QuotaWindow(kind: .weekly, usedPercent: 25, resetsAt: nil)],
                        fetchedAt: t0
                    )
                )
            },
            availabilityChecker: FixedProviderAvailabilityChecker(installed: installed),
            trackedProviderIDs: tracked ?? Set(providers)
        )
        let file = RecordingShareFile()
        let controller = UsageSharingController(
            store: store,
            preferences: preferences,
            file: file,
            appVersion: "9.9.9",
            dateProvider: clock
        )
        return Fixture(store: store, preferences: preferences, file: file, clock: clock, controller: controller)
    }

    /// Observation hands changes to the main actor in a new task.
    @MainActor
    private func settle() async {
        for _ in 0..<10 { await Task.yield() }
    }

    private func decode(_ text: String) throws -> [String: Any] {
        try XCTUnwrap(try JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any])
    }
}

private final class RecordingShareFile: UsageShareFileStoring, @unchecked Sendable {
    let url = URL(fileURLWithPath: "/nonexistent/AI Usage/Shared/usage.json")
    private let lock = NSLock()
    private var recordedWrites: [String] = []
    private var recordedRemovals = 0
    private var failing = false

    var writes: [String] { lock.withLock { recordedWrites } }
    var removals: Int { lock.withLock { recordedRemovals } }
    var failsWrites: Bool {
        get { lock.withLock { failing } }
        set { lock.withLock { failing = newValue } }
    }

    func write(_ text: String) throws {
        try lock.withLock {
            if failing { throw CocoaError(.fileWriteNoPermission) }
            recordedWrites.append(text)
        }
    }

    func remove() throws {
        lock.withLock { recordedRemovals += 1 }
    }
}

private final class ShareTestClock: DateProviding, @unchecked Sendable {
    private let lock = NSLock()
    private var current: Date

    init(date: Date) {
        current = date
    }

    var date: Date {
        get { lock.withLock { current } }
        set { lock.withLock { current = newValue } }
    }

    func now() -> Date { date }
}

private struct RepeatingSnapshotProvider: UsageProvider {
    let id: ProviderID
    let snapshot: ProviderSnapshot

    func fetch() async throws -> ProviderSnapshot { snapshot }
}
