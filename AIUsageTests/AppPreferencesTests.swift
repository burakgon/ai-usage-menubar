import Foundation
import XCTest
@testable import AIUsage

final class AppPreferencesTests: XCTestCase {
    private var defaults: UserDefaults!
    private var suiteName: String!

    override func setUp() {
        super.setUp()
        suiteName = "AppPreferencesTests.\(UUID().uuidString)"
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
    func testFreshInstallDefaultsMatchProductChoices() {
        let preferences = AppPreferences(defaults: defaults)

        XCTAssertEqual(
            preferences.trackedProviderIDs,
            Set(ProviderID.allCases)
        )
        XCTAssertEqual(preferences.visibleMenuBarProviderIDs, [])
        XCTAssertEqual(preferences.menuBarMetricSelections, [:])
        XCTAssertFalse(preferences.hasConfiguredMenuBar)
        XCTAssertFalse(preferences.hasCompletedInitialSetup)
        XCTAssertEqual(preferences.usageDisplayMode, .remaining)
        XCTAssertEqual(preferences.refreshInterval, .fiveMinutes)
    }

    @MainActor
    func testFreshConfigurationPrefersWeeklyPerProvider() {
        let preferences = AppPreferences(defaults: defaults)

        preferences.configureDefaultMenuBarProviders(
            availableItemsByProvider: availableItemsByProvider
        )

        XCTAssertEqual(
            preferences.visibleMenuBarProviderIDs,
            [.claude, .codex]
        )
        XCTAssertEqual(
            preferences.selectedMenuBarMetrics(for: .claude),
            [.weekly]
        )
        XCTAssertEqual(
            preferences.selectedMenuBarMetrics(for: .codex),
            [.weekly]
        )
        XCTAssertTrue(preferences.hasConfiguredMenuBar)
    }

    @MainActor
    func testFreshConfigurationKeepsWeeklyWhenLiveDataOmitsIt() {
        let preferences = AppPreferences(defaults: defaults)
        let claudeItems = [
            MenuBarItemID(provider: .claude, metric: .session),
            MenuBarItemID(provider: .claude, metric: .fable)
        ]

        preferences.configureDefaultMenuBarProviders(
            availableItemsByProvider: [.claude: claudeItems]
        )

        XCTAssertEqual(
            preferences.visibleMenuBarProviderIDs,
            [.claude, .codex]
        )
        XCTAssertEqual(
            preferences.selectedMenuBarMetrics(for: .claude),
            [.weekly]
        )
        XCTAssertEqual(
            preferences.selectedMenuBarMetrics(for: .codex),
            [.weekly]
        )
    }

    @MainActor
    func testFreshConfigurationKeepsWeeklyReadyWithNoToolsInstalled() {
        let preferences = AppPreferences(defaults: defaults)

        preferences.configureDefaultMenuBarProviders(
            availableItemsByProvider: [:]
        )

        XCTAssertEqual(
            preferences.visibleMenuBarProviderIDs,
            [.claude, .codex]
        )
        XCTAssertEqual(
            preferences.selectedMenuBarMetrics(for: .claude),
            [.weekly]
        )
        XCTAssertEqual(
            preferences.selectedMenuBarMetrics(for: .codex),
            [.weekly]
        )
    }

    @MainActor
    func testProviderAndMetricSelectionsPersist() {
        let preferences = AppPreferences(defaults: defaults)
        let claudeItems = availableItemsByProvider[.claude]!

        preferences.setMenuBarMetric(
            true,
            item: claudeItems[1],
            availableItems: claudeItems
        )
        preferences.setMenuBarVisibility(
            true,
            for: .claude,
            availableItems: claudeItems
        )
        preferences.usageDisplayMode = .used
        preferences.refreshInterval = .thirtyMinutes
        preferences.markInitialSetupCompleted()

        let restored = AppPreferences(defaults: defaults)

        XCTAssertEqual(restored.visibleMenuBarProviderIDs, [.claude])
        XCTAssertEqual(
            restored.selectedMenuBarMetrics(for: .claude),
            [.weekly]
        )
        XCTAssertEqual(restored.usageDisplayMode, .used)
        XCTAssertEqual(restored.refreshInterval, .thirtyMinutes)
        XCTAssertTrue(restored.hasCompletedInitialSetup)
    }

    @MainActor
    func testEnablingProviderWithNoSelectionChoosesFirstLiveMetric() {
        let preferences = AppPreferences(defaults: defaults)
        let codexItems = availableItemsByProvider[.codex]!

        preferences.setMenuBarVisibility(
            true,
            for: .codex,
            availableItems: codexItems
        )

        XCTAssertTrue(preferences.isProviderShownInMenuBar(.codex))
        XCTAssertEqual(
            preferences.selectedMenuBarMetrics(for: .codex),
            [.weekly]
        )
    }

    @MainActor
    func testTurningOffProviderPreservesMetricSelections() {
        let preferences = AppPreferences(defaults: defaults)
        let claudeItems = availableItemsByProvider[.claude]!

        preferences.setMenuBarVisibility(
            true,
            for: .claude,
            availableItems: claudeItems
        )
        preferences.setMenuBarMetric(
            true,
            item: claudeItems[0],
            availableItems: claudeItems
        )
        preferences.setMenuBarVisibility(
            false,
            for: .claude,
            availableItems: claudeItems
        )

        XCTAssertFalse(preferences.isProviderShownInMenuBar(.claude))
        XCTAssertEqual(
            preferences.selectedMenuBarMetrics(for: .claude),
            [.session, .weekly]
        )
    }

    @MainActor
    func testTurningOffLastMetricHidesProviderButKeepsTracking() {
        let preferences = AppPreferences(defaults: defaults)
        let claudeItems = availableItemsByProvider[.claude]!
        let weekly = claudeItems[1]

        preferences.setMenuBarVisibility(
            true,
            for: .claude,
            availableItems: claudeItems
        )
        preferences.setMenuBarMetric(
            false,
            item: weekly,
            availableItems: claudeItems
        )

        XCTAssertFalse(preferences.isProviderShownInMenuBar(.claude))
        XCTAssertEqual(
            preferences.selectedMenuBarMetrics(for: .claude),
            []
        )
        XCTAssertTrue(preferences.isTracking(.claude))

        preferences.setMenuBarMetric(
            true,
            item: weekly,
            availableItems: claudeItems
        )

        XCTAssertTrue(preferences.isProviderShownInMenuBar(.claude))
        XCTAssertEqual(
            preferences.selectedMenuBarMetrics(for: .claude),
            [.weekly]
        )
    }

    @MainActor
    func testSelectingMetricShowsHiddenProviderAgain() {
        let preferences = AppPreferences(defaults: defaults)
        let codexItems = availableItemsByProvider[.codex]!

        preferences.setMenuBarMetric(
            true,
            item: codexItems[1],
            availableItems: codexItems
        )

        XCTAssertTrue(preferences.isProviderShownInMenuBar(.codex))
        XCTAssertEqual(
            preferences.selectedMenuBarMetrics(for: .codex),
            [.spark]
        )
    }

    @MainActor
    func testMetricSelectionsUseProviderLiveOrder() {
        let preferences = AppPreferences(defaults: defaults)
        let codexItems = availableItemsByProvider[.codex]!

        preferences.setMenuBarMetric(
            true,
            item: codexItems[2],
            availableItems: codexItems
        )
        preferences.setMenuBarMetric(
            true,
            item: codexItems[0],
            availableItems: codexItems
        )
        preferences.setMenuBarMetric(
            true,
            item: codexItems[1],
            availableItems: codexItems
        )

        XCTAssertEqual(
            preferences.selectedMenuBarMetrics(for: .codex),
            [.weekly, .spark, .credits]
        )
    }

    @MainActor
    func testTurningOffTrackingHidesProviderButPreservesMetrics() {
        let preferences = AppPreferences(defaults: defaults)
        let claudeItems = availableItemsByProvider[.claude]!

        preferences.setMenuBarVisibility(
            true,
            for: .claude,
            availableItems: claudeItems
        )
        preferences.setTracking(false, for: .claude)

        XCTAssertFalse(preferences.isProviderShownInMenuBar(.claude))
        XCTAssertEqual(
            preferences.selectedMenuBarMetrics(for: .claude),
            [.weekly]
        )
        XCTAssertFalse(preferences.isTracking(.claude))
    }

    @MainActor
    func testV2ItemsMigrateIntoProviderGroupsUsingLiveOrder() throws {
        let oldItems = [
            MenuBarItemID(provider: .codex, metric: .spark),
            MenuBarItemID(provider: .claude, metric: .weekly),
            MenuBarItemID(provider: .claude, metric: .session)
        ]
        defaults.set(
            try JSONEncoder().encode(oldItems),
            forKey: "menuBarItems.v2"
        )
        defaults.set(true, forKey: "menuBarItemsConfigured.v2")

        let preferences = AppPreferences(defaults: defaults)
        XCTAssertFalse(preferences.hasConfiguredMenuBar)

        preferences.configureDefaultMenuBarProviders(
            availableItemsByProvider: availableItemsByProvider
        )

        XCTAssertEqual(
            preferences.visibleMenuBarProviderIDs,
            [.claude, .codex]
        )
        XCTAssertEqual(
            preferences.selectedMenuBarMetrics(for: .claude),
            [.session, .weekly]
        )
        XCTAssertEqual(
            preferences.selectedMenuBarMetrics(for: .codex),
            [.spark]
        )
        XCTAssertEqual(
            preferences.menuBarProviderConfigurations.map(\.provider),
            [.claude, .codex]
        )
    }

    @MainActor
    func testUnavailableV2MetricFallsBackToFirstLiveMetric() throws {
        let oldItems = [
            MenuBarItemID(provider: .codex, metric: .session)
        ]
        defaults.set(
            try JSONEncoder().encode(oldItems),
            forKey: "menuBarItems.v2"
        )
        defaults.set(true, forKey: "menuBarItemsConfigured.v2")

        let preferences = AppPreferences(defaults: defaults)
        preferences.configureDefaultMenuBarProviders(
            availableItemsByProvider: availableItemsByProvider
        )

        XCTAssertEqual(
            preferences.selectedMenuBarMetrics(for: .codex),
            [.weekly]
        )
        XCTAssertTrue(preferences.isProviderShownInMenuBar(.codex))
    }

    @MainActor
    func testV2SelectionSurvivesMigrationWhileToolIsNotInstalled() throws {
        let oldItems = [
            MenuBarItemID(provider: .codex, metric: .credits)
        ]
        defaults.set(
            try JSONEncoder().encode(oldItems),
            forKey: "menuBarItems.v2"
        )
        defaults.set(true, forKey: "menuBarItemsConfigured.v2")

        let preferences = AppPreferences(defaults: defaults)
        preferences.configureDefaultMenuBarProviders(
            availableItemsByProvider: [
                .claude: availableItemsByProvider[.claude]!
            ]
        )

        XCTAssertEqual(
            preferences.selectedMenuBarMetrics(for: .codex),
            [.credits]
        )
        XCTAssertTrue(preferences.isProviderShownInMenuBar(.codex))
    }

    @MainActor
    func testLegacyReleaseCanSkipVersionsAndStillGetsWeeklyForBoth() {
        defaults.set("codex", forKey: "menuBarSelection")
        defaults.set("session", forKey: "menuBarWindow")

        let preferences = AppPreferences(defaults: defaults)
        preferences.configureDefaultMenuBarProviders(
            availableItemsByProvider: [:]
        )

        XCTAssertEqual(
            preferences.visibleMenuBarProviderIDs,
            [.claude, .codex]
        )
        XCTAssertEqual(
            preferences.selectedMenuBarMetrics(for: .claude),
            [.weekly]
        )
        XCTAssertEqual(
            preferences.selectedMenuBarMetrics(for: .codex),
            [.weekly]
        )
    }

    @MainActor
    func testLaterUpdatesPreserveTheUsersExactMenuBarChoices() {
        let firstRun = AppPreferences(defaults: defaults)
        firstRun.configureDefaultMenuBarProviders(
            availableItemsByProvider: availableItemsByProvider
        )

        let claudeItems = availableItemsByProvider[.claude]!
        let codexItems = availableItemsByProvider[.codex]!
        firstRun.setMenuBarMetric(
            true,
            item: claudeItems[0],
            availableItems: claudeItems
        )
        firstRun.setMenuBarMetric(
            false,
            item: claudeItems[1],
            availableItems: claudeItems
        )
        firstRun.setMenuBarMetric(
            false,
            item: codexItems[0],
            availableItems: codexItems
        )

        for _ in 0..<2 {
            let afterUpdate = AppPreferences(defaults: defaults)
            afterUpdate.configureDefaultMenuBarProviders(
                availableItemsByProvider: [:]
            )

            XCTAssertEqual(
                afterUpdate.visibleMenuBarProviderIDs,
                [.claude]
            )
            XCTAssertEqual(
                afterUpdate.selectedMenuBarMetrics(for: .claude),
                [.session]
            )
            XCTAssertEqual(
                afterUpdate.selectedMenuBarMetrics(for: .codex),
                []
            )
        }
    }

    @MainActor
    func testNewProvidersAreSeededOnceWithoutUndoingOptOuts() throws {
        defaults.set(
            try JSONEncoder().encode([ProviderID.claude]),
            forKey: "trackedProviderIDs.v1"
        )

        let firstUpdatedRun = AppPreferences(defaults: defaults)
        XCTAssertEqual(
            firstUpdatedRun.trackedProviderIDs,
            [
                .claude, .cursor, .antigravity, .copilot, .devin, .grok, .kiro, .zai,
                .commandCode, .tokenHarbor, .vibe
            ]
        )

        firstUpdatedRun.setTracking(false, for: .grok)
        let laterRun = AppPreferences(defaults: defaults)

        XCTAssertFalse(laterRun.isTracking(.grok))
        XCTAssertTrue(laterRun.isTracking(.cursor))
    }

    @MainActor
    func testSeededProvidersSurviveARelaunchWithoutChanges() throws {
        defaults.set(
            try JSONEncoder().encode([ProviderID.claude, .codex]),
            forKey: "trackedProviderIDs.v1"
        )

        _ = AppPreferences(defaults: defaults)
        let relaunched = AppPreferences(defaults: defaults)

        XCTAssertEqual(relaunched.trackedProviderIDs, Set(ProviderID.allCases))
    }

    @MainActor
    func testProvidersDroppedByEarlierSeedingAreRestoredOnce() throws {
        // A 0.2.x installation whose seeded providers were lost on relaunch.
        defaults.set(
            try JSONEncoder().encode([ProviderID.claude, .codex]),
            forKey: "trackedProviderIDs.v1"
        )
        defaults.set(true, forKey: "openUsageProvidersAdded.v1")

        let restored = AppPreferences(defaults: defaults)
        XCTAssertTrue(restored.isTracking(.antigravity))
        XCTAssertTrue(restored.isTracking(.cursor))

        restored.setTracking(false, for: .cursor)
        let later = AppPreferences(defaults: defaults)
        XCTAssertFalse(later.isTracking(.cursor))
        XCTAssertTrue(later.isTracking(.antigravity))

        // An installation that kept any of them keeps its choices.
        for provider in [ProviderID.cursor, .antigravity, .copilot, .devin, .grok] {
            later.setTracking(false, for: provider)
        }
        XCTAssertEqual(
            AppPreferences(defaults: defaults).trackedProviderIDs,
            [.claude, .codex, .kiro, .zai, .commandCode, .tokenHarbor, .vibe]
        )
    }

    @MainActor
    func testZaiDroppedAfterAFirstLaunchIsRestoredOnce() throws {
        // A 0.3.0 installation relaunched once: both seeds ran in memory only.
        defaults.set(
            try JSONEncoder().encode([ProviderID.claude, .codex, .antigravity]),
            forKey: "trackedProviderIDs.v1"
        )
        defaults.set(true, forKey: "openUsageProvidersAdded.v1")
        defaults.set(true, forKey: "zaiProviderAdded.v1")

        let restored = AppPreferences(defaults: defaults)
        XCTAssertEqual(
            restored.trackedProviderIDs,
            [.claude, .codex, .antigravity, .kiro, .zai, .commandCode, .tokenHarbor, .vibe]
        )

        restored.setTracking(false, for: .zai)
        XCTAssertFalse(AppPreferences(defaults: defaults).isTracking(.zai))
    }

    @MainActor
    func testKiroIsSeededOnceForExistingInstallations() throws {
        // A 0.3.2 installation: every earlier seed ran and was saved.
        defaults.set(
            try JSONEncoder().encode([ProviderID.claude, .codex]),
            forKey: "trackedProviderIDs.v1"
        )
        defaults.set(true, forKey: "openUsageProvidersAdded.v1")
        defaults.set(true, forKey: "seededProvidersRestored.v1")
        defaults.set(true, forKey: "zaiProviderAdded.v1")

        let updated = AppPreferences(defaults: defaults)
        XCTAssertEqual(
            updated.trackedProviderIDs,
            [.claude, .codex, .kiro, .commandCode, .tokenHarbor, .vibe]
        )

        updated.setTracking(false, for: .kiro)
        XCTAssertFalse(AppPreferences(defaults: defaults).isTracking(.kiro))
    }

    @MainActor
    func testCommandCodeAndTokenHarborAreSeededOnceForExistingInstallations() throws {
        // A 0.5.0 installation: every earlier seed ran and was saved.
        defaults.set(
            try JSONEncoder().encode([ProviderID.claude, .codex]),
            forKey: "trackedProviderIDs.v1"
        )
        defaults.set(true, forKey: "openUsageProvidersAdded.v1")
        defaults.set(true, forKey: "seededProvidersRestored.v1")
        defaults.set(true, forKey: "zaiProviderAdded.v1")
        defaults.set(true, forKey: "kiroProviderAdded.v1")

        let updated = AppPreferences(defaults: defaults)
        XCTAssertEqual(
            updated.trackedProviderIDs,
            [.claude, .codex, .commandCode, .tokenHarbor, .vibe]
        )

        updated.setTracking(false, for: .tokenHarbor)
        let later = AppPreferences(defaults: defaults)
        XCTAssertFalse(later.isTracking(.tokenHarbor))
        XCTAssertTrue(later.isTracking(.commandCode))
    }

    @MainActor
    func testVibeIsSeededOnceForExistingInstallations() throws {
        // An installation where every earlier seed ran and was saved.
        defaults.set(
            try JSONEncoder().encode([ProviderID.claude, .codex]),
            forKey: "trackedProviderIDs.v1"
        )
        defaults.set(true, forKey: "openUsageProvidersAdded.v1")
        defaults.set(true, forKey: "seededProvidersRestored.v1")
        defaults.set(true, forKey: "zaiProviderAdded.v1")
        defaults.set(true, forKey: "kiroProviderAdded.v1")
        defaults.set(true, forKey: "commandCodeProviderAdded.v1")
        defaults.set(true, forKey: "tokenHarborProviderAdded.v1")

        let updated = AppPreferences(defaults: defaults)
        XCTAssertEqual(
            updated.trackedProviderIDs,
            [.claude, .codex, .vibe]
        )

        updated.setTracking(false, for: .vibe)
        XCTAssertFalse(AppPreferences(defaults: defaults).isTracking(.vibe))
    }

    @MainActor
    func testInvalidStoredScalarValuesFallBackSafely() {
        defaults.set("unknown", forKey: "menuBarSelection")
        defaults.set("unknown", forKey: "menuBarWindow")
        defaults.set("unknown", forKey: "usageDisplayMode")
        defaults.set("unknown", forKey: "refreshInterval")

        let preferences = AppPreferences(defaults: defaults)
        preferences.configureDefaultMenuBarProviders(
            availableItemsByProvider: availableItemsByProvider
        )

        XCTAssertEqual(preferences.usageDisplayMode, .remaining)
        XCTAssertEqual(preferences.refreshInterval, .fiveMinutes)
        XCTAssertEqual(
            preferences.selectedMenuBarMetrics(for: .claude),
            [.weekly]
        )
        XCTAssertEqual(
            preferences.selectedMenuBarMetrics(for: .codex),
            [.weekly]
        )
    }

    private var availableItemsByProvider:
        [ProviderID: [MenuBarItemID]] {
        [
            .claude: [
                MenuBarItemID(provider: .claude, metric: .session),
                MenuBarItemID(provider: .claude, metric: .weekly),
                MenuBarItemID(provider: .claude, metric: .fable)
            ],
            .codex: [
                MenuBarItemID(provider: .codex, metric: .weekly),
                MenuBarItemID(provider: .codex, metric: .spark),
                MenuBarItemID(provider: .codex, metric: .credits)
            ]
        ]
    }

    @MainActor
    func testProviderOrderDefaultsToDeclaredOrder() {
        let preferences = AppPreferences(defaults: defaults)
        XCTAssertEqual(preferences.providerOrder, ProviderID.allCases)
    }

    @MainActor
    func testMovingProviderPersistsAcrossRelaunch() {
        let preferences = AppPreferences(defaults: defaults)
        preferences.moveProvider(.zai, to: .claude)

        XCTAssertEqual(preferences.providerOrder.first, .zai)
        XCTAssertEqual(
            AppPreferences(defaults: defaults).providerOrder,
            preferences.providerOrder
        )
    }

    @MainActor
    func testMovingDownPlacesProviderAtTargetPosition() {
        let preferences = AppPreferences(defaults: defaults)
        preferences.moveProvider(.claude, to: .cursor)

        XCTAssertEqual(
            Array(preferences.providerOrder.prefix(3)),
            [.codex, .cursor, .claude]
        )
    }

    @MainActor
    func testMovingByOffsetStopsAtEitherEnd() {
        let preferences = AppPreferences(defaults: defaults)
        preferences.moveProvider(.codex, by: -1)
        XCTAssertEqual(Array(preferences.providerOrder.prefix(2)), [.codex, .claude])

        preferences.moveProvider(.codex, by: -1)
        XCTAssertEqual(preferences.providerOrder.first, .codex)

        preferences.moveProvider(.codex, by: 1)
        XCTAssertEqual(Array(preferences.providerOrder.prefix(2)), [.claude, .codex])

        let last = ProviderID.allCases.last!
        preferences.moveProvider(last, by: 1)
        XCTAssertEqual(preferences.providerOrder.last, last)
        XCTAssertEqual(preferences.providerOrder.count, ProviderID.allCases.count)
    }

    @MainActor
    func testMovingByOffsetSkipsHiddenProviders() {
        let preferences = AppPreferences(defaults: defaults)
        let visible: [ProviderID] = [.claude, .cursor]

        preferences.moveProvider(.claude, by: 1, within: visible)
        XCTAssertEqual(
            preferences.providerOrder.filter(visible.contains),
            [.cursor, .claude]
        )
        let orderAfterFirstMove = preferences.providerOrder

        // At the end of the visible list, moving down does not step past
        // trailing hidden providers.
        preferences.moveProvider(.claude, by: 1, within: visible)
        XCTAssertEqual(preferences.providerOrder, orderAfterFirstMove)

        preferences.moveProvider(.claude, by: -1, within: visible)
        XCTAssertEqual(
            preferences.providerOrder.filter(visible.contains),
            [.claude, .cursor]
        )
    }

    @MainActor
    func testDraggedRowPassesARowOnlyAfterItsMiddle() {
        // A short row above a tall one, as when one provider's metric
        // choices wrap onto a second line.
        let order: [ProviderID] = [.claude, .codex, .cursor]
        let frames: [ProviderID: CGRect] = [
            .claude: CGRect(x: 0, y: 0, width: 500, height: 40),
            .codex: CGRect(x: 0, y: 41, width: 500, height: 80),
            .cursor: CGRect(x: 0, y: 122, width: 500, height: 40)
        ]

        XCTAssertNil(ProviderRowDrag.target(of: .claude, at: 70, order: order, frames: frames))
        XCTAssertEqual(
            ProviderRowDrag.target(of: .claude, at: 90, order: order, frames: frames),
            .codex
        )
        XCTAssertEqual(
            ProviderRowDrag.target(of: .claude, at: 150, order: order, frames: frames),
            .cursor
        )
        XCTAssertEqual(
            ProviderRowDrag.target(of: .cursor, at: 30, order: order, frames: frames),
            .codex
        )
        XCTAssertEqual(
            ProviderRowDrag.target(of: .cursor, at: 10, order: order, frames: frames),
            .claude
        )
    }

    @MainActor
    func testDraggedRowDoesNotSwapBackOverTheRowItPassed() {
        // Claude has just moved below the taller Codex row, and the pointer
        // is still where the swap happened.
        let order: [ProviderID] = [.codex, .claude, .cursor]
        let pointer: CGFloat = 90
        let redrawn: [ProviderID: CGRect] = [
            .codex: CGRect(x: 0, y: 0, width: 500, height: 80),
            .claude: CGRect(x: 0, y: 81, width: 500, height: 40),
            .cursor: CGRect(x: 0, y: 122, width: 500, height: 40)
        ]
        // The frames from before the swap, until the list is redrawn.
        let stale: [ProviderID: CGRect] = [
            .claude: CGRect(x: 0, y: 0, width: 500, height: 40),
            .codex: CGRect(x: 0, y: 41, width: 500, height: 80),
            .cursor: CGRect(x: 0, y: 122, width: 500, height: 40)
        ]

        for frames in [redrawn, stale] {
            XCTAssertNil(
                ProviderRowDrag.target(of: .claude, at: pointer, order: order, frames: frames)
            )
        }
    }

    @MainActor
    func testDraggedRowIgnoresStaleFramesOfHiddenProviders() {
        let frames: [ProviderID: CGRect] = [
            .claude: CGRect(x: 0, y: 0, width: 500, height: 45),
            .codex: CGRect(x: 0, y: 45, width: 500, height: 45),
            .cursor: CGRect(x: 0, y: 90, width: 500, height: 45),
            .antigravity: CGRect(x: 0, y: 135, width: 500, height: 45),
            .copilot: CGRect(x: 0, y: 45, width: 500, height: 45)
        ]

        XCTAssertEqual(
            ProviderRowDrag.target(
                of: .claude,
                at: 75,
                order: [.claude, .copilot],
                frames: frames
            ),
            .copilot
        )

        // After swapping, visible frames update while hidden rows retain stale
        // coordinates; dragging at the same pointer position must not flip back.
        var afterSwap = frames
        afterSwap[.copilot] = CGRect(x: 0, y: 0, width: 500, height: 45)
        afterSwap[.claude] = CGRect(x: 0, y: 45, width: 500, height: 45)
        XCTAssertNil(
            ProviderRowDrag.target(
                of: .claude,
                at: 75,
                order: [.copilot, .claude],
                frames: afterSwap
            )
        )
    }

    @MainActor
    func testNormalizedOrderRepairsStoredValue() {
        let order = AppPreferences.normalizedOrder([.zai, .zai, .claude])
        XCTAssertEqual(Array(order.prefix(2)), [.zai, .claude])
        XCTAssertEqual(Set(order), Set(ProviderID.allCases))
        XCTAssertEqual(order.count, ProviderID.allCases.count)
    }

    @MainActor
    func testMenuBarFollowsProviderOrder() {
        let preferences = AppPreferences(defaults: defaults)
        let items = ProviderID.allCases.map {
            MenuBarItemID(provider: $0, metric: $0.defaultMenuBarMetric)
        }
        for item in items {
            preferences.setMenuBarMetric(
                true,
                item: item,
                availableItems: items
            )
        }
        preferences.moveProvider(.zai, to: .claude)

        XCTAssertEqual(
            preferences.menuBarProviderConfigurations.first?.provider,
            .zai
        )
    }
}
