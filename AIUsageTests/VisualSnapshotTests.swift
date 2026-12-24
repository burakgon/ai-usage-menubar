import AppKit
import SwiftUI
import XCTest
@testable import AIUsage

@MainActor
final class VisualSnapshotTests: XCTestCase {
    private let panelWidth: CGFloat = 392

    func testProviderIconsAreTemplateImagesAtMenuBarSize() {
        for provider in ProviderID.allCases {
            let image = ProviderIcon.templateImage(for: provider, size: 15)

            XCTAssertEqual(image.size.width, 15)
            XCTAssertEqual(image.size.height, 15)
            XCTAssertTrue(image.isTemplate)
        }
    }

    func testUsagePaletteAdaptsToLightAndDarkAppearances() {
        var light = EnvironmentValues()
        light.colorScheme = .light
        var dark = EnvironmentValues()
        dark.colorScheme = .dark

        let colors: [(String, Color)] = [
            ("accent", UsagePalette.accent),
            ("normalUsage", UsagePalette.normalUsage),
            ("success", UsagePalette.success),
            ("warning", UsagePalette.warning),
            ("critical", UsagePalette.critical)
        ]

        for (name, color) in colors {
            let lightValue = color.resolve(in: light)
            let darkValue = color.resolve(in: dark)

            XCTAssertNotEqual(
                lightValue,
                darkValue,
                "\(name) must use the system's appearance-aware variant"
            )
            XCTAssertEqual(lightValue.opacity, 1, accuracy: 0.001)
            XCTAssertEqual(darkValue.opacity, 1, accuracy: 0.001)
        }
    }

    func testGlassPaletteMaintainsTwoTierHierarchyInLightAndDark() {
        for scheme in [ColorScheme.light, .dark] {
            var env = EnvironmentValues()
            env.colorScheme = scheme

            let card = UsagePalette.cardGlassTint(for: scheme).resolve(in: env)
            let control = UsagePalette.floatingControlGlassTint(for: scheme)
                .resolve(in: env)

            XCTAssertGreaterThan(card.opacity, 0)
            XCTAssertGreaterThan(control.opacity, card.opacity)
        }
    }

    func testRefreshFeedbackStaysInsideTheFooterButton() {
        let idleSize = measuredSize(
            of: RefreshButtonLabel(isRefreshing: false),
            width: 100
        )
        let refreshingSize = measuredSize(
            of: RefreshButtonLabel(isRefreshing: true),
            width: 100
        )
        let settingsSize = measuredSize(
            of: SettingsButtonLabel(),
            width: 100
        )

        XCTAssertEqual(idleSize, refreshingSize)
        XCTAssertEqual(idleSize, settingsSize)
        XCTAssertEqual(idleSize.width, RefreshButtonLabel.size, accuracy: 0.5)
        XCTAssertEqual(idleSize.height, RefreshButtonLabel.size, accuracy: 0.5)
    }

    func testMenuBarLabelKeepsUsageMeaningOutOfVisibleText() {
        for displayMode in UsageDisplayMode.allCases {
            let size = measuredSize(
                of: MenuBarProviderLabelView(
                    group: MenuBarProviderReadings(
                        provider: .codex,
                        selectedMetrics: [.weekly],
                        readings: [
                            MenuBarReading(
                                provider: .codex,
                                metric: .weekly,
                                value: .percentage(62),
                                displayMode: displayMode,
                                isStale: false
                            )
                        ]
                    )
                ),
                width: 200
            )

            XCTAssertLessThan(size.width, 75)
        }
    }

    func testDashboardFitsCompactPanelInLightAndDark() async {
        let store = await makePopulatedStore()
        let configurations: [(ColorScheme, Bool)] = [
            (.light, false),
            (.dark, false),
            (.light, true)
        ]

        for (colorScheme, reducesTransparency) in configurations {
            let view = DashboardView(
                store: store,
                launchAtLogin: LaunchAtLoginController(service: SnapshotLoginService()),
                usageDisplayMode: .constant(.used),
                refreshInterval: .constant(.fiveMinutes),
                availableUpdateVersion: nil,
                isCheckingForUpdates: false
            )
            .environment(\.colorScheme, colorScheme)
            .environment(\._accessibilityReduceTransparency, reducesTransparency)

            let size = measuredSize(of: view, width: panelWidth)
            XCTAssertEqual(size.width, panelWidth, accuracy: 0.5)
            XCTAssertLessThan(size.height, 500)
            XCTAssertGreaterThan(size.height, 250)
        }
    }

    func testDashboardStaysCompactWithRemainingUsageAndUpdateAction() async {
        let store = await makePopulatedStore()
        let view = DashboardView(
            store: store,
            launchAtLogin: LaunchAtLoginController(service: SnapshotLoginService()),
            usageDisplayMode: .constant(.remaining),
            refreshInterval: .constant(.fifteenMinutes),
            availableUpdateVersion: "0.2.0",
            isCheckingForUpdates: false
        )
        .environment(\.colorScheme, .dark)

        let size = measuredSize(of: view, width: panelWidth)

        XCTAssertEqual(size.width, panelWidth, accuracy: 0.5)
        XCTAssertLessThan(size.height, 500)
        XCTAssertGreaterThan(size.height, 250)
    }

    func testDashboardGrowsWithProvidersUpToItsMaximumHeight() async {
        let store = await makeFullyPopulatedStore()
        func dashboard(
            providers: [ProviderID] = ProviderID.allCases,
            maxHeight: CGFloat?
        ) -> some View {
            DashboardView(
                store: store,
                launchAtLogin: LaunchAtLoginController(service: SnapshotLoginService()),
                usageDisplayMode: .constant(.used),
                refreshInterval: .constant(.fiveMinutes),
                availableUpdateVersion: nil,
                isCheckingForUpdates: false,
                providerOrder: providers,
                maxHeight: maxHeight
            )
        }

        let threeProvidersHeight = measuredSize(
            of: dashboard(providers: [.claude, .codex, .cursor], maxHeight: nil),
            width: panelWidth
        ).height
        let fullHeight = measuredSize(
            of: dashboard(maxHeight: nil),
            width: panelWidth
        ).height
        let roomyHeight = measuredSize(
            of: dashboard(maxHeight: fullHeight + 200),
            width: panelWidth
        ).height
        let cappedHeight = measuredSize(
            of: dashboard(maxHeight: 400),
            width: panelWidth
        ).height

        // Every provider adds its own height, rather than scrolling within a
        // fixed one.
        XCTAssertGreaterThan(fullHeight, threeProvidersHeight + 500)
        XCTAssertEqual(roomyHeight, fullHeight, accuracy: 0.5)
        XCTAssertEqual(cappedHeight, 400, accuracy: 0.5)
    }

    func testSettingsFitsBelowTheMenuBarWithEveryToolInstalled() async {
        let store = await makeFullyPopulatedStore()

        for colorScheme in [ColorScheme.light, .dark] {
            let height = settingsHeight(store: store, colorScheme: colorScheme)
            // The panel has to open in full below the menu bar of a 1440x900
            // display, so with every tool installed the provider list scrolls.
            XCTAssertLessThan(height, 800)
            XCTAssertGreaterThan(height, 620)
        }
    }

    func testSettingsListsOnlyInstalledToolsAndShrinksToFit() async {
        let two = await makeFullyPopulatedStore(installed: [.claude, .codex])
        let three = await makeFullyPopulatedStore(
            installed: [.claude, .codex, .cursor]
        )
        let all = await makeFullyPopulatedStore()

        let twoHeight = settingsHeight(store: two)
        let threeHeight = settingsHeight(store: three)

        // Each installed tool adds one row; missing tools add nothing, and a
        // short list doesn't reserve the scroll area's full height.
        XCTAssertGreaterThan(threeHeight - twoHeight, 30)
        XCTAssertLessThan(twoHeight, settingsHeight(store: all) - 200)
    }

    func testSettingsMetricChoicesWrapInsteadOfTruncating() {
        let choices = WrappingHStack(spacing: 8, lineSpacing: 4) {
            ForEach(0..<6, id: \.self) { _ in
                Color.clear.frame(width: 60, height: 16)
            }
        }

        let size = measuredSize(of: choices, width: 200)

        XCTAssertEqual(size.height, 36, accuracy: 0.5)
        XCTAssertLessThanOrEqual(size.width, 200)
    }

    func testProviderSurfaceKeepsOddQuotaCountCompact() {
        let snapshot = ProviderSnapshot(
            provider: .claude,
            planName: "Pro",
            windows: [
                QuotaWindow(kind: .session, usedPercent: 28, resetsAt: Date().addingTimeInterval(3_600)),
                QuotaWindow(kind: .weekly, usedPercent: 52, resetsAt: Date().addingTimeInterval(86_400)),
                QuotaWindow(kind: .sonnet, usedPercent: 76, resetsAt: nil)
            ],
            fetchedAt: Date()
        )
        let state = ProviderState(provider: .claude, snapshot: snapshot)
        let size = measuredSize(of: ProviderSectionView(state: state), width: panelWidth - 20)

        XCTAssertEqual(size.width, panelWidth - 20, accuracy: 0.5)
        XCTAssertLessThan(size.height, 200)
        XCTAssertGreaterThan(size.height, 130)
    }

    func testAtRiskTileStaysCompact() {
        let now = Date()
        let snapshot = ProviderSnapshot(
            provider: .claude,
            planName: "Pro",
            windows: [
                QuotaWindow(
                    kind: .session,
                    usedPercent: 80,
                    resetsAt: now.addingTimeInterval(4 * 3_600 - 600),
                    startsAt: now.addingTimeInterval(-3_600 - 600)
                ),
                QuotaWindow(
                    kind: .weekly,
                    usedPercent: 90,
                    resetsAt: now.addingTimeInterval(5 * 86_400 + 7_200),
                    startsAt: now.addingTimeInterval(-2 * 86_400 + 7_200)
                ),
                QuotaWindow(kind: .sonnet, usedPercent: 76, resetsAt: nil)
            ],
            fetchedAt: now
        )
        XCTAssertNotNil(snapshot.windows[0].projectedExhaustion(measuredAt: now))
        XCTAssertNil(snapshot.windows[1].projectedExhaustion(measuredAt: now))
        let state = ProviderState(provider: .claude, snapshot: snapshot)
        let size = measuredSize(of: ProviderSectionView(state: state), width: panelWidth - 20)

        XCTAssertEqual(size.width, panelWidth - 20, accuracy: 0.5)
        XCTAssertLessThan(size.height, 200)
        XCTAssertGreaterThan(size.height, 130)
    }

    func testExpiringResetAlertRowStaysCompactInLightAndDark() {
        let now = Date()
        let snapshot = ProviderSnapshot(
            provider: .claude,
            planName: "Max",
            windows: [
                QuotaWindow(kind: .session, usedPercent: 38, resetsAt: now.addingTimeInterval(3_600)),
                QuotaWindow(kind: .weekly, usedPercent: 64, resetsAt: now.addingTimeInterval(2 * 86_400))
            ],
            resets: UsageResets(
                availableCount: 2,
                expirations: [
                    now.addingTimeInterval(18 * 3_600),
                    now.addingTimeInterval(10 * 86_400)
                ]
            ),
            fetchedAt: now
        )
        let state = ProviderState(provider: .claude, snapshot: snapshot)

        for (colorScheme, reduceTransparency) in [(ColorScheme.light, false), (.dark, false), (.light, true)] {
            let urgentSize = measuredSize(
                of: ProviderSectionView(
                    state: state,
                    displayMode: .remaining,
                    resetWarningInterval: ResetWarningLeadTime.oneDay.interval
                )
                .environment(\.colorScheme, colorScheme)
                .environment(\._accessibilityReduceTransparency, reduceTransparency),
                width: panelWidth - 20
            )
            XCTAssertEqual(urgentSize.width, panelWidth - 20, accuracy: 0.5)
            XCTAssertLessThan(urgentSize.height, 190)
            XCTAssertGreaterThan(urgentSize.height, 120)
        }
    }

    func testBillingUsagePresentationKeepsProviderSemanticsDistinct() {
        let locale = Locale(identifier: "en_US")
        let bounded = BillingUsage.boundedSpend(
            usedAmount: 5,
            limitAmount: 10,
            currencyCode: "USD"
        )
        let used = BillingUsagePresentation(
            usage: bounded,
            displayMode: .used,
            locale: locale
        )
        let remaining = BillingUsagePresentation(
            usage: bounded,
            displayMode: .remaining,
            locale: locale
        )
        let uncapped = BillingUsagePresentation(
            usage: .unboundedSpend(
                usedAmount: 1234.56,
                currencyCode: "USD"
            ),
            displayMode: .remaining,
            locale: locale
        )
        let credits = BillingUsagePresentation(
            usage: .flexCreditBalance(
                remainingCredits: 820,
                usdValue: 32.8
            ),
            displayMode: .used,
            locale: locale
        )

        XCTAssertEqual(used.title, "Extra usage")
        XCTAssertEqual(used.valueText, "$5.00 / $10.00 spent")
        XCTAssertEqual(remaining.valueText, "$5.00 / $10.00 left")
        XCTAssertEqual(uncapped.valueText, "$1,234.56 spent")
        XCTAssertEqual(credits.title, "Credits")
        XCTAssertEqual(credits.valueText, "$32.80 · 820 credits left")
        XCTAssertTrue(credits.accessibilityValue.contains("remaining"))
    }

    func testProviderLoadingAndTransientFailureStatesStayInsideOneCompactSurface() {
        var loadingState = ProviderState(provider: .claude)
        loadingState.isRefreshing = true
        let loadingSize = measuredSize(
            of: ProviderSectionView(state: loadingState),
            width: panelWidth - 20
        )

        let failureState = ProviderState(
            provider: .codex,
            failure: ProviderFailure(.transient, "Codex could not be reached.")
        )
        let failureSize = measuredSize(
            of: ProviderSectionView(state: failureState),
            width: panelWidth - 20
        )

        XCTAssertLessThan(loadingSize.height, 110)
        XCTAssertLessThan(failureSize.height, 120)
        XCTAssertGreaterThan(loadingSize.height, 55)
        XCTAssertGreaterThan(failureSize.height, 55)
    }

    func testToolAvailabilityControlsVisibilityIndependentlyOfLogin() {
        let missingTool = ProviderState(
            provider: .claude,
            failure: ProviderFailure(.authentication, "Not logged in."),
            isToolInstalled: false
        )
        let loggedOut = ProviderState(
            provider: .codex,
            failure: ProviderFailure(.authentication, "Not logged in."),
            isToolInstalled: true
        )

        XCTAssertFalse(missingTool.isVisibleInDashboard)
        XCTAssertTrue(loggedOut.isVisibleInDashboard)
    }

    private func makePopulatedStore() async -> UsageStore {
        let now = Date()
        let claude = SequencedProvider(
            id: .claude,
            results: [.success(ProviderSnapshot(
                provider: .claude,
                planName: "Ultra",
                windows: [
                    QuotaWindow(
                        kind: .session,
                        usedPercent: 62,
                        resetsAt: now.addingTimeInterval(2_400)
                    ),
                    QuotaWindow(
                        kind: .weekly,
                        usedPercent: 37,
                        resetsAt: now.addingTimeInterval(172_800)
                    ),
                    QuotaWindow(
                        kind: .sonnet,
                        usedPercent: 86,
                        resetsAt: now.addingTimeInterval(259_200)
                    ),
                    QuotaWindow(
                        kind: .fable,
                        usedPercent: 14,
                        resetsAt: now.addingTimeInterval(345_600)
                    )
                ],
                billingUsage: .boundedSpend(
                    usedAmount: 5,
                    limitAmount: 10,
                    currencyCode: "USD"
                ),
                fetchedAt: now
            ))]
        )
        let codex = SequencedProvider(
            id: .codex,
            results: [.success(ProviderSnapshot(
                provider: .codex,
                planName: "Pro 100",
                windows: [
                    QuotaWindow(
                        kind: .session,
                        usedPercent: 28,
                        resetsAt: now.addingTimeInterval(7_200)
                    ),
                    QuotaWindow(
                        kind: .weekly,
                        usedPercent: 74,
                        resetsAt: now.addingTimeInterval(345_600)
                    ),
                    QuotaWindow(
                        kind: .sparkSession,
                        usedPercent: 11,
                        resetsAt: now.addingTimeInterval(10_800)
                    ),
                    QuotaWindow(
                        kind: .sparkWeekly,
                        usedPercent: 52,
                        resetsAt: now.addingTimeInterval(432_000)
                    )
                ],
                billingUsage: .flexCreditBalance(
                    remainingCredits: 820,
                    usdValue: 32.8
                ),
                fetchedAt: now
            ))]
        )
        let store = UsageStore(
            providers: [claude, codex],
            availabilityChecker: FixedProviderAvailabilityChecker(
                installed: [.claude, .codex]
            )
        )
        await store.refresh()
        return store
    }

    private func makeFullyPopulatedStore(
        installed: Set<ProviderID> = Set(ProviderID.allCases)
    ) async -> UsageStore {
        let now = Date()
        let snapshots: [ProviderID: ProviderSnapshot] = [
            .claude: ProviderSnapshot(
                provider: .claude,
                planName: "Ultra",
                windows: [
                    QuotaWindow(kind: .session, usedPercent: 62, resetsAt: nil),
                    QuotaWindow(kind: .weekly, usedPercent: 37, resetsAt: nil),
                    QuotaWindow(kind: .sonnet, usedPercent: 86, resetsAt: nil),
                    QuotaWindow(kind: .fable, usedPercent: 14, resetsAt: nil)
                ],
                billingUsage: .boundedSpend(
                    usedAmount: 5,
                    limitAmount: 10,
                    currencyCode: "USD"
                ),
                fetchedAt: now
            ),
            .codex: ProviderSnapshot(
                provider: .codex,
                planName: "Pro 100",
                windows: [
                    QuotaWindow(kind: .weekly, usedPercent: 74, resetsAt: nil),
                    QuotaWindow(
                        kind: .sparkSession,
                        usedPercent: 11,
                        resetsAt: nil
                    ),
                    QuotaWindow(
                        kind: .sparkWeekly,
                        usedPercent: 52,
                        resetsAt: nil
                    )
                ],
                billingUsage: .flexCreditBalance(
                    remainingCredits: 820,
                    usdValue: 32.8
                ),
                fetchedAt: now
            ),
            .cursor: ProviderSnapshot(
                provider: .cursor,
                planName: "Pro",
                windows: [
                    QuotaWindow(
                        kind: .totalUsage,
                        usedPercent: 25,
                        resetsAt: nil
                    ),
                    QuotaWindow(
                        kind: .autoUsage,
                        usedPercent: 40,
                        resetsAt: nil
                    ),
                    QuotaWindow(
                        kind: .apiUsage,
                        usedPercent: 12,
                        resetsAt: nil
                    )
                ],
                fetchedAt: now
            ),
            .antigravity: ProviderSnapshot(
                provider: .antigravity,
                planName: "Pro",
                windows: [
                    QuotaWindow(kind: .weekly, usedPercent: 34, resetsAt: nil),
                    QuotaWindow(
                        kind: .claudePool,
                        usedPercent: 48,
                        resetsAt: nil
                    )
                ],
                fetchedAt: now
            ),
            .copilot: ProviderSnapshot(
                provider: .copilot,
                planName: "Individual Pro",
                windows: [
                    QuotaWindow(kind: .credits, usedPercent: 25, resetsAt: nil),
                    QuotaWindow(kind: .chat, usedPercent: 20, resetsAt: nil),
                    QuotaWindow(
                        kind: .completions,
                        usedPercent: 8,
                        resetsAt: nil
                    )
                ],
                fetchedAt: now
            ),
            .devin: ProviderSnapshot(
                provider: .devin,
                planName: "Teams",
                windows: [
                    QuotaWindow(kind: .daily, usedPercent: 20, resetsAt: nil),
                    QuotaWindow(kind: .weekly, usedPercent: 65, resetsAt: nil)
                ],
                fetchedAt: now
            ),
            .grok: ProviderSnapshot(
                provider: .grok,
                planName: "SuperGrok",
                windows: [
                    QuotaWindow(kind: .weekly, usedPercent: 48, resetsAt: nil)
                ],
                fetchedAt: now
            ),
            .zai: ProviderSnapshot(
                provider: .zai,
                planName: "Pro",
                windows: [
                    QuotaWindow(kind: .session, usedPercent: 27, resetsAt: nil),
                    QuotaWindow(kind: .weekly, usedPercent: 21, resetsAt: nil)
                ],
                fetchedAt: now
            ),
            .commandCode: ProviderSnapshot(
                provider: .commandCode,
                planName: "Pro",
                windows: [
                    QuotaWindow(kind: .session, usedPercent: 40, resetsAt: nil),
                    QuotaWindow(kind: .weekly, usedPercent: 18, resetsAt: nil)
                ],
                fetchedAt: now
            ),
            .tokenHarbor: ProviderSnapshot(
                provider: .tokenHarbor,
                planName: "Agent Pass",
                windows: [
                    QuotaWindow(kind: .weekly, usedPercent: 64, resetsAt: nil)
                ],
                fetchedAt: now
            )
        ]
        let providers = ProviderID.allCases.compactMap { provider in
            snapshots[provider].map {
                SequencedProvider(id: provider, results: [.success($0)])
            }
        }
        let store = UsageStore(
            providers: providers,
            availabilityChecker: FixedProviderAvailabilityChecker(
                installed: installed
            )
        )
        await store.refresh()
        return store
    }

    private func settingsHeight(
        store: UsageStore,
        colorScheme: ColorScheme = .light
    ) -> CGFloat {
        let suiteName = "VisualSnapshotTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let preferences = AppPreferences(defaults: defaults)
        preferences.configureDefaultMenuBarProviders(
            availableItemsByProvider: store.availableMenuBarItemsByProvider
        )
        let view = SettingsView(
            store: store,
            preferences: preferences,
            launchAtLogin: LaunchAtLoginController(
                service: SnapshotLoginService()
            ),
            updateController: UpdateController(startingUpdater: false)
        )
        .environment(\.colorScheme, colorScheme)

        let width = MenuBarPanelRoute.settings.width
        let size = measuredSize(of: view, width: width)
        XCTAssertEqual(size.width, width, accuracy: 0.5)
        return size.height
    }

    private func measuredSize<Content: View>(
        of view: Content,
        width: CGFloat
    ) -> CGSize {
        let controller = NSHostingController(rootView: view)
        return controller.sizeThatFits(
            in: CGSize(width: width, height: .greatestFiniteMagnitude)
        )
    }
}

@MainActor
private struct SnapshotLoginService: LaunchAtLoginServicing {
    var status: LaunchAtLoginStatus { .notRegistered }
    func register() throws {}
    func unregister() throws {}
}
