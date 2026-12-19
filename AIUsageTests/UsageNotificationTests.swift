import XCTest
@testable import AIUsage

@MainActor
final class UsageNotificationTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    func testNotificationPreferencesUseExpectedDefaultsAndPersist() {
        let suiteName = "UsageNotificationTests.defaults.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defaults.removePersistentDomain(forName: suiteName)
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let initial = AppPreferences(defaults: defaults)
        XCTAssertTrue(initial.isExpiringResetNotificationEnabled)
        XCTAssertEqual(initial.resetWarningLeadTime, .oneDay)
        XCTAssertTrue(initial.isWeeklyQuotaRenewalNotificationEnabled)
        XCTAssertFalse(initial.isSessionQuotaRenewalNotificationEnabled)

        initial.isExpiringResetNotificationEnabled = false
        initial.resetWarningLeadTime = .threeDays
        initial.isWeeklyQuotaRenewalNotificationEnabled = false
        initial.isSessionQuotaRenewalNotificationEnabled = true

        let reloaded = AppPreferences(defaults: defaults)
        XCTAssertFalse(reloaded.isExpiringResetNotificationEnabled)
        XCTAssertEqual(reloaded.resetWarningLeadTime, .threeDays)
        XCTAssertFalse(reloaded.isWeeklyQuotaRenewalNotificationEnabled)
        XCTAssertTrue(reloaded.isSessionQuotaRenewalNotificationEnabled)
    }

    func testResetsPresentationFollowsConfiguredWarningLeadTime() {
        let resets = UsageResets(
            availableCount: 2,
            expirations: [
                now.addingTimeInterval(2 * 86_400 + 3_600),
                now.addingTimeInterval(10 * 86_400)
            ]
        )

        let oneDay = ResetsPresentation(
            resets: resets,
            now: now,
            warningInterval: ResetWarningLeadTime.oneDay.interval
        )
        XCTAssertFalse(oneDay.isExpiringSoon)
        XCTAssertFalse(oneDay.accessibilityValue.contains("Expiring soon"))

        let threeDays = ResetsPresentation(
            resets: resets,
            now: now,
            warningInterval: ResetWarningLeadTime.threeDays.interval
        )
        XCTAssertTrue(threeDays.isExpiringSoon)
        XCTAssertTrue(threeDays.accessibilityValue.contains("Expiring soon"))
    }

    func testExpiringResetNotifiesOnceWithinLeadTimeAndSurvivesRelaunch() {
        let suiteName = "UsageNotificationTests.dedupe.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defaults.removePersistentDomain(forName: suiteName)
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let expiringAt = now.addingTimeInterval(18 * 3_600 + 59 * 60)
        let laterAt = now.addingTimeInterval(10 * 86_400)
        let state = ProviderState(
            provider: .claude,
            snapshot: ProviderSnapshot(
                provider: .claude,
                planName: "Max",
                windows: [],
                resets: UsageResets(availableCount: 2, expirations: [expiringAt, laterAt]),
                fetchedAt: now
            )
        )
        let config = UsageNotificationEvaluator.Configuration(
            isExpiringResetEnabled: true,
            resetWarningLeadTime: .oneDay,
            isWeeklyRenewalEnabled: false,
            isSessionRenewalEnabled: false,
            displayMode: .remaining
        )

        var evaluator = UsageNotificationEvaluator(defaults: defaults)
        let first = evaluator.evaluate(providers: [state], configuration: config, now: now)
        XCTAssertEqual(first.count, 1)
        XCTAssertEqual(first[0].title, "Claude Code reset expires soon")
        XCTAssertTrue(first[0].body.contains("2 resets available"))
        XCTAssertTrue(first[0].body.contains("18h 59m"))

        // Subsequent refreshes don't repeat the same warning.
        let repeatSameRun = evaluator.evaluate(
            providers: [state],
            configuration: config,
            now: now.addingTimeInterval(300)
        )
        XCTAssertTrue(repeatSameRun.isEmpty)

        // Relaunching with the same UserDefaults still suppresses duplicates.
        var relaunched = UsageNotificationEvaluator(defaults: defaults)
        let repeatAfterRelaunch = relaunched.evaluate(
            providers: [state],
            configuration: config,
            now: now.addingTimeInterval(600)
        )
        XCTAssertTrue(repeatAfterRelaunch.isEmpty)
    }

    func testExpiringResetRespectsToggleAndCustomLeadTime() {
        let expiringAt = now.addingTimeInterval(2 * 86_400 + 12 * 3_600)
        let state = ProviderState(
            provider: .codex,
            snapshot: ProviderSnapshot(
                provider: .codex,
                planName: "Pro",
                windows: [],
                resets: UsageResets(availableCount: 1, expirations: [expiringAt]),
                fetchedAt: now
            )
        )

        var evaluator = UsageNotificationEvaluator()
        // Outside 1-day window: no alert.
        let oneDay = evaluator.evaluate(
            providers: [state],
            configuration: .init(
                isExpiringResetEnabled: true,
                resetWarningLeadTime: .oneDay,
                isWeeklyRenewalEnabled: false,
                isSessionRenewalEnabled: false,
                displayMode: .remaining
            ),
            now: now
        )
        XCTAssertTrue(oneDay.isEmpty)

        // Within 3-day window, but disabled: no alert.
        let disabled = evaluator.evaluate(
            providers: [state],
            configuration: .init(
                isExpiringResetEnabled: false,
                resetWarningLeadTime: .threeDays,
                isWeeklyRenewalEnabled: false,
                isSessionRenewalEnabled: false,
                displayMode: .remaining
            ),
            now: now
        )
        XCTAssertTrue(disabled.isEmpty)

        // Enabled with 3-day lead time: fires once.
        let threeDays = evaluator.evaluate(
            providers: [state],
            configuration: .init(
                isExpiringResetEnabled: true,
                resetWarningLeadTime: .threeDays,
                isWeeklyRenewalEnabled: false,
                isSessionRenewalEnabled: false,
                displayMode: .remaining
            ),
            now: now
        )
        XCTAssertEqual(threeDays.count, 1)
        XCTAssertEqual(threeDays[0].title, "Codex reset expires soon")
        XCTAssertEqual(threeDays[0].body, "1 reset available — expires in 2d 12h.")
    }

    func testWeeklyAndSessionQuotaRenewalsAreControlledSeparately() {
        var evaluator = UsageNotificationEvaluator()
        let resetAt = now.addingTimeInterval(3_600)
        let initial = ProviderState(
            provider: .claude,
            snapshot: ProviderSnapshot(
                provider: .claude,
                planName: "Max",
                windows: [
                    QuotaWindow(kind: .session, usedPercent: 72, resetsAt: resetAt),
                    QuotaWindow(kind: .weekly, usedPercent: 64, resetsAt: resetAt)
                ],
                fetchedAt: now
            )
        )
        let weeklyOnly = UsageNotificationEvaluator.Configuration(
            isExpiringResetEnabled: false,
            resetWarningLeadTime: .oneDay,
            isWeeklyRenewalEnabled: true,
            isSessionRenewalEnabled: false,
            displayMode: .remaining
        )

        // First reading establishes the baseline without notifying.
        XCTAssertTrue(
            evaluator.evaluate(providers: [initial], configuration: weeklyOnly, now: now).isEmpty
        )

        // Both windows renew after `resetAt`, but only weekly is enabled.
        let afterReset = resetAt.addingTimeInterval(120)
        let renewed = ProviderState(
            provider: .claude,
            snapshot: ProviderSnapshot(
                provider: .claude,
                planName: "Max",
                windows: [
                    QuotaWindow(
                        kind: .session,
                        usedPercent: 0,
                        resetsAt: afterReset.addingTimeInterval(5 * 3_600)
                    ),
                    QuotaWindow(
                        kind: .weekly,
                        usedPercent: 0,
                        resetsAt: afterReset.addingTimeInterval(7 * 86_400)
                    )
                ],
                fetchedAt: afterReset
            )
        )
        let alerts = evaluator.evaluate(
            providers: [renewed],
            configuration: weeklyOnly,
            now: afterReset
        )
        XCTAssertEqual(alerts.count, 1)
        XCTAssertEqual(alerts[0].title, "Claude Code Weekly quota renewed")
        XCTAssertEqual(alerts[0].body, "Weekly limit reset and is back to 100% left.")

        // Now turn Session notifications ON and verify a session renewal notifies.
        let sessionReset = afterReset.addingTimeInterval(5 * 3_600)
        let sessionUsed = ProviderState(
            provider: .claude,
            snapshot: ProviderSnapshot(
                provider: .claude,
                planName: "Max",
                windows: [
                    QuotaWindow(kind: .session, usedPercent: 85, resetsAt: sessionReset)
                ],
                fetchedAt: afterReset.addingTimeInterval(3_600)
            )
        )
        let sessionEnabled = UsageNotificationEvaluator.Configuration(
            isExpiringResetEnabled: false,
            resetWarningLeadTime: .oneDay,
            isWeeklyRenewalEnabled: false,
            isSessionRenewalEnabled: true,
            displayMode: .used
        )
        XCTAssertTrue(
            evaluator.evaluate(
                providers: [sessionUsed],
                configuration: sessionEnabled,
                now: afterReset.addingTimeInterval(3_600)
            ).isEmpty
        )

        let afterSessionReset = sessionReset.addingTimeInterval(60)
        let sessionRenewed = ProviderState(
            provider: .claude,
            snapshot: ProviderSnapshot(
                provider: .claude,
                planName: "Max",
                windows: [
                    QuotaWindow(kind: .session, usedPercent: 0, resetsAt: nil)
                ],
                fetchedAt: afterSessionReset
            )
        )
        let sessionAlerts = evaluator.evaluate(
            providers: [sessionRenewed],
            configuration: sessionEnabled,
            now: afterSessionReset
        )
        XCTAssertEqual(sessionAlerts.count, 1)
        XCTAssertEqual(sessionAlerts[0].title, "Claude Code Session quota renewed")
        XCTAssertEqual(sessionAlerts[0].body, "Session limit reset and is back to 0% used.")
    }

    func testUnusedOrJitteredOrMidWindowDropsDoNotFireFalseRenewals() {
        var evaluator = UsageNotificationEvaluator()
        let resetAt = now.addingTimeInterval(3_600)
        let config = UsageNotificationEvaluator.Configuration(
            isExpiringResetEnabled: false,
            resetWarningLeadTime: .oneDay,
            isWeeklyRenewalEnabled: true,
            isSessionRenewalEnabled: true,
            displayMode: .remaining
        )

        // 1. Unused window rolling over does not notify.
        let unused = ProviderState(
            provider: .codex,
            snapshot: ProviderSnapshot(
                provider: .codex,
                planName: nil,
                windows: [QuotaWindow(kind: .weekly, usedPercent: 0, resetsAt: resetAt)],
                fetchedAt: now
            )
        )
        _ = evaluator.evaluate(providers: [unused], configuration: config, now: now)
        let unusedRolled = ProviderState(
            provider: .codex,
            snapshot: ProviderSnapshot(
                provider: .codex,
                planName: nil,
                windows: [QuotaWindow(
                    kind: .weekly,
                    usedPercent: 0,
                    resetsAt: resetAt.addingTimeInterval(7 * 86_400)
                )],
                fetchedAt: resetAt.addingTimeInterval(60)
            )
        )
        XCTAssertTrue(
            evaluator.evaluate(
                providers: [unusedRolled],
                configuration: config,
                now: resetAt.addingTimeInterval(60)
            ).isEmpty
        )

        // 2. Small `resetsAt` jitter or mid-window drop before `resetAt` does not notify.
        let activeReset = now.addingTimeInterval(4 * 86_400)
        let busy = ProviderState(
            provider: .antigravity,
            snapshot: ProviderSnapshot(
                provider: .antigravity,
                planName: nil,
                windows: [QuotaWindow(kind: .weekly, usedPercent: 50, resetsAt: activeReset)],
                fetchedAt: now
            )
        )
        _ = evaluator.evaluate(providers: [busy], configuration: config, now: now)
        let midWindowDrop = ProviderState(
            provider: .antigravity,
            snapshot: ProviderSnapshot(
                provider: .antigravity,
                planName: nil,
                windows: [QuotaWindow(
                    kind: .weekly,
                    usedPercent: 10,
                    resetsAt: activeReset.addingTimeInterval(60)
                )],
                fetchedAt: now.addingTimeInterval(300)
            )
        )
        XCTAssertTrue(
            evaluator.evaluate(
                providers: [midWindowDrop],
                configuration: config,
                now: now.addingTimeInterval(300)
            ).isEmpty
        )
    }

    func testControllerDeliversNotificationsOnStoreRefreshAndTracksAuthorization() async {
        let suiteName = "UsageNotificationTests.controller.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defaults.removePersistentDomain(forName: suiteName)
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let date = MutableDateProvider(now)
        let resetAt = now.addingTimeInterval(3_600)
        let expiringAt = now.addingTimeInterval(12 * 3_600)
        let provider = SequenceProvider(id: .claude, results: [
            .success(ProviderSnapshot(
                provider: .claude,
                planName: "Max",
                windows: [QuotaWindow(kind: .weekly, usedPercent: 80, resetsAt: resetAt)],
                resets: UsageResets(availableCount: 1, expirations: [expiringAt]),
                fetchedAt: now
            )),
            .success(ProviderSnapshot(
                provider: .claude,
                planName: "Max",
                windows: [QuotaWindow(
                    kind: .weekly,
                    usedPercent: 0,
                    resetsAt: resetAt.addingTimeInterval(7 * 86_400)
                )],
                resets: UsageResets(availableCount: 1, expirations: [expiringAt]),
                fetchedAt: resetAt.addingTimeInterval(120)
            ))
        ])

        let preferences = AppPreferences(defaults: defaults)
        let store = UsageStore(
            providers: [provider],
            availabilityChecker: FixedAvailabilityChecker([.claude]),
            trackedProviderIDs: [.claude]
        )
        let deliverer = RecordingNotificationDeliverer(status: .authorized)
        let controller = UsageNotificationController(
            store: store,
            preferences: preferences,
            deliverer: deliverer,
            defaults: defaults,
            dateProvider: date
        )
        controller.start()

        await store.refresh()
        await Task.yield()
        try? await Task.sleep(for: .milliseconds(50))

        XCTAssertEqual(deliverer.requestCount, 1)
        XCTAssertEqual(controller.authorizationState, .authorized)
        XCTAssertEqual(deliverer.delivered.map(\.title), ["Claude Code reset expires soon"])

        date.advance(by: 3_720)
        await store.refresh()
        await Task.yield()
        try? await Task.sleep(for: .milliseconds(50))

        XCTAssertEqual(
            deliverer.delivered.map(\.title),
            [
                "Claude Code reset expires soon",
                "Claude Code Weekly quota renewed"
            ]
        )
        controller.stop()
    }
}

@MainActor
private final class RecordingNotificationDeliverer: UsageNotificationDelivering {
    var status: NotificationAuthorizationState
    private(set) var requestCount = 0
    private(set) var delivered: [UsageNotification] = []

    init(status: NotificationAuthorizationState) {
        self.status = status
    }

    func authorizationStatus() async -> NotificationAuthorizationState {
        status
    }

    func requestAuthorization() async -> NotificationAuthorizationState {
        requestCount += 1
        return status
    }

    func deliver(_ notification: UsageNotification) async {
        delivered.append(notification)
    }
}

private actor SequenceProvider: UsageProvider {
    nonisolated let id: ProviderID
    private var results: [Result<ProviderSnapshot, Error>]

    init(id: ProviderID, results: [Result<ProviderSnapshot, Error>]) {
        self.id = id
        self.results = results
    }

    func fetch() async throws -> ProviderSnapshot {
        guard !results.isEmpty else {
            throw ProviderFailure(.transient, "No scripted snapshot left.")
        }
        return try results.removeFirst().get()
    }
}

private struct FixedAvailabilityChecker: ProviderAvailabilityChecking {
    let installed: Set<ProviderID>

    init(_ installed: Set<ProviderID>) {
        self.installed = installed
    }

    func installedProviders() async -> Set<ProviderID>? {
        installed
    }
}
