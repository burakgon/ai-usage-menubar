import Foundation
import Observation
@preconcurrency import UserNotifications

enum NotificationAuthorizationState: Equatable, Sendable {
    case notDetermined
    case authorized
    case denied
}

struct UsageNotification: Equatable, Sendable {
    let identifier: String
    let title: String
    let body: String
}

@MainActor
protocol UsageNotificationDelivering: AnyObject {
    func authorizationStatus() async -> NotificationAuthorizationState
    func requestAuthorization() async -> NotificationAuthorizationState
    func deliver(_ notification: UsageNotification) async
}

@MainActor
final class NoOpNotificationDeliverer: UsageNotificationDelivering {
    func authorizationStatus() async -> NotificationAuthorizationState {
        .notDetermined
    }

    func requestAuthorization() async -> NotificationAuthorizationState {
        .notDetermined
    }

    func deliver(_ notification: UsageNotification) async {}
}

/// Bridges `UNUserNotificationCenter` for native macOS banners, including
/// while the menu bar panel is open.
@MainActor
final class SystemNotificationDeliverer: NSObject, UsageNotificationDelivering {
    private let delegate = ForegroundNotificationDelegate()
    private var hasInstalledDelegate = false

    private var center: UNUserNotificationCenter? {
        guard Bundle.main.bundleURL.pathExtension == "app" else { return nil }
        let center = UNUserNotificationCenter.current()
        if !hasInstalledDelegate {
            center.delegate = delegate
            hasInstalledDelegate = true
        }
        return center
    }

    func authorizationStatus() async -> NotificationAuthorizationState {
        guard let center else { return .notDetermined }
        let settings = await center.notificationSettings()
        return Self.mapStatus(settings.authorizationStatus)
    }

    func requestAuthorization() async -> NotificationAuthorizationState {
        guard let center else { return .notDetermined }
        let current = await center.notificationSettings()
        if current.authorizationStatus != .notDetermined {
            return Self.mapStatus(current.authorizationStatus)
        }
        do {
            let granted = try await center.requestAuthorization(
                options: [.alert, .sound]
            )
            return granted ? .authorized : .denied
        } catch {
            return await authorizationStatus()
        }
    }

    func deliver(_ notification: UsageNotification) async {
        guard let center else { return }
        let content = UNMutableNotificationContent()
        content.title = notification.title
        content.body = notification.body
        content.sound = .default

        let request = UNNotificationRequest(
            identifier: notification.identifier,
            content: content,
            trigger: nil
        )
        try? await center.add(request)
    }

    private static func mapStatus(
        _ status: UNAuthorizationStatus
    ) -> NotificationAuthorizationState {
        switch status {
        case .authorized, .provisional, .ephemeral:
            .authorized
        case .denied:
            .denied
        case .notDetermined:
            .notDetermined
        @unknown default:
            .notDetermined
        }
    }
}

private final class ForegroundNotificationDelegate: NSObject,
    UNUserNotificationCenterDelegate, @unchecked Sendable {
    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .list, .sound]
    }
}

/// Decides which expiring-reset and quota-renewal notifications to send from
/// consecutive provider readings, keeping deduplication pure and testable.
struct UsageNotificationEvaluator {
    struct Configuration: Equatable, Sendable {
        let isExpiringResetEnabled: Bool
        let resetWarningLeadTime: ResetWarningLeadTime
        let isWeeklyRenewalEnabled: Bool
        let isSessionRenewalEnabled: Bool
        let displayMode: UsageDisplayMode
    }

    private struct WindowKey: Hashable {
        let provider: ProviderID
        let kind: QuotaKind
    }

    /// Filters small server clock/rounding jitter on `resetsAt`.
    private static let minimumResetAdvance: TimeInterval = 30 * 60
    /// Allows slight clock skew between this Mac and a provider's clock.
    private static let resetClockSkewAllowance: TimeInterval = 5 * 60
    private static let notifiedExpirationsKey = "notifiedResetExpirations.v1"

    private var previousWindows: [WindowKey: QuotaWindow] = [:]
    private var notifiedExpirations: [String: Date]
    private let defaults: UserDefaults?

    init(defaults: UserDefaults? = nil) {
        self.defaults = defaults
        if let defaults,
           let data = defaults.data(forKey: Self.notifiedExpirationsKey),
           let decoded = try? JSONDecoder().decode([String: Date].self, from: data) {
            notifiedExpirations = decoded
        } else {
            notifiedExpirations = [:]
        }
    }

    mutating func evaluate(
        providers: [ProviderState],
        configuration: Configuration,
        now: Date
    ) -> [UsageNotification] {
        var notifications: [UsageNotification] = []
        pruneExpiredRecords(at: now)
        let activeProviders = Set(providers.map(\.provider))
        previousWindows = previousWindows.filter { activeProviders.contains($0.key.provider) }

        for state in providers {
            if state.snapshot == nil, state.failure?.kind == .authentication {
                clearBaseline(for: state.provider)
                continue
            }
            guard let snapshot = state.snapshot else { continue }

            if configuration.isExpiringResetEnabled,
               let resetAlert = expiringResetNotification(
                for: state.provider,
                resets: snapshot.resets,
                leadTime: configuration.resetWarningLeadTime,
                now: now
               ) {
                notifications.append(resetAlert)
            }

            // Only evaluate quota renewals on fresh readings so stale cached
            // snapshots don't corrupt the baseline or trigger false alerts.
            guard !state.isStale else { continue }

            for window in snapshot.windows {
                let key = WindowKey(provider: state.provider, kind: window.kind)
                if let previous = previousWindows[key],
                   Self.didRenew(from: previous, to: window, now: now),
                   let category = window.kind.renewalCategory,
                   Self.isRenewalEnabled(for: category, configuration: configuration) {
                    notifications.append(Self.renewalNotification(
                        provider: state.provider,
                        window: window,
                        displayMode: configuration.displayMode,
                        now: now
                    ))
                }
                previousWindows[key] = window
            }
        }

        return notifications
    }

    private mutating func expiringResetNotification(
        for provider: ProviderID,
        resets: UsageResets?,
        leadTime: ResetWarningLeadTime,
        now: Date
    ) -> UsageNotification? {
        guard let resets else { return nil }
        let active = resets.active(at: now)
        guard active.availableCount > 0,
              let next = active.nextExpiration else {
            return nil
        }

        let remaining = next.timeIntervalSince(now)
        guard remaining > 0, remaining <= leadTime.interval else {
            return nil
        }

        let expirationMinute = Int(next.timeIntervalSince1970 / 60)
        let dedupeKey = "\(provider.rawValue):\(expirationMinute):\(leadTime.rawValue)"
        guard notifiedExpirations[dedupeKey] == nil else {
            return nil
        }

        notifiedExpirations[dedupeKey] = next
        persistNotifiedExpirations()

        let expiringAtNext = active.expirations.filter {
            abs($0.timeIntervalSince(next)) < 60
        }.count
        let countdown = CompactCountdown.text(until: next, from: now) ?? "soon"
        let title = expiringAtNext > 1
            ? "\(provider.displayName) resets expire soon"
            : "\(provider.displayName) reset expires soon"
        let body: String
        if active.availableCount == 1 {
            body = "1 reset available — expires in \(countdown)."
        } else if expiringAtNext == active.availableCount {
            body = "\(active.availableCount) resets available — expire in \(countdown)."
        } else {
            body = "\(active.availableCount) resets available — next expires in \(countdown)."
        }

        return UsageNotification(
            identifier: "aiusage.reset.expiring.\(dedupeKey)",
            title: title,
            body: body
        )
    }

    private mutating func clearBaseline(for provider: ProviderID) {
        previousWindows = previousWindows.filter { $0.key.provider != provider }
    }

    private mutating func pruneExpiredRecords(at now: Date) {
        let beforeCount = notifiedExpirations.count
        notifiedExpirations = notifiedExpirations.filter { $0.value > now }
        if notifiedExpirations.count != beforeCount {
            persistNotifiedExpirations()
        }
    }

    private func persistNotifiedExpirations() {
        guard let defaults,
              let data = try? JSONEncoder().encode(notifiedExpirations) else {
            return
        }
        defaults.set(data, forKey: Self.notifiedExpirationsKey)
    }

    static func didRenew(
        from previous: QuotaWindow,
        to current: QuotaWindow,
        now: Date
    ) -> Bool {
        // Don't notify when an unused window rolls over.
        guard previous.usedPercent >= 1,
              current.usedPercent < previous.usedPercent else {
            return false
        }

        if let previousReset = previous.resetsAt {
            guard now >= previousReset.addingTimeInterval(-resetClockSkewAllowance) else {
                return false
            }
            if let currentReset = current.resetsAt {
                return currentReset.timeIntervalSince(previousReset) >= minimumResetAdvance
            }
            return true
        }

        return previous.usedPercent >= 10 && current.usedPercent == 0
    }

    private static func isRenewalEnabled(
        for category: QuotaRenewalCategory,
        configuration: Configuration
    ) -> Bool {
        switch category {
        case .weekly: configuration.isWeeklyRenewalEnabled
        case .session: configuration.isSessionRenewalEnabled
        }
    }

    private static func renewalNotification(
        provider: ProviderID,
        window: QuotaWindow,
        displayMode: UsageDisplayMode,
        now: Date
    ) -> UsageNotification {
        let title = "\(provider.displayName) \(window.kind.title) quota renewed"
        let body: String
        if window.usedPercent <= 0 {
            switch displayMode {
            case .remaining:
                body = "\(window.kind.title) limit reset and is back to 100% left."
            case .used:
                body = "\(window.kind.title) limit reset and is back to 0% used."
            }
        } else {
            let value = Int(displayMode.displayedPercent(from: window.usedPercent).rounded())
            body = "\(window.kind.title) limit reset — \(value)% \(displayMode.valueSuffix)."
        }

        return UsageNotification(
            identifier: "aiusage.quota.renewed.\(provider.rawValue).\(window.kind.rawValue).\(Int(now.timeIntervalSince1970))",
            title: title,
            body: body
        )
    }
}

/// Observes usage refreshes and notification preferences, sending native macOS
/// notifications for expiring banked resets and quota renewals.
@MainActor
@Observable
final class UsageNotificationController {
    private(set) var authorizationState: NotificationAuthorizationState = .notDetermined

    var isDenied: Bool { authorizationState == .denied }

    private let store: UsageStore
    private let preferences: AppPreferences
    private let deliverer: any UsageNotificationDelivering
    private let dateProvider: any DateProviding
    @ObservationIgnored private var evaluator: UsageNotificationEvaluator
    @ObservationIgnored private var isStarted = false

    init(
        store: UsageStore,
        preferences: AppPreferences,
        deliverer: any UsageNotificationDelivering = SystemNotificationDeliverer(),
        defaults: UserDefaults? = .standard,
        dateProvider: any DateProviding = SystemDateProvider()
    ) {
        self.store = store
        self.preferences = preferences
        self.deliverer = deliverer
        self.dateProvider = dateProvider
        evaluator = UsageNotificationEvaluator(defaults: defaults)
    }

    func start() {
        guard !isStarted else { return }
        isStarted = true
        Task { [weak self] in
            guard let self else { return }
            if preferences.hasAnyNotificationEnabled {
                authorizationState = await deliverer.requestAuthorization()
            } else {
                authorizationState = await deliverer.authorizationStatus()
            }
        }
        track()
    }

    func stop() {
        isStarted = false
    }

    func refreshAuthorizationStatus() {
        Task { [weak self] in
            guard let self else { return }
            authorizationState = await deliverer.authorizationStatus()
        }
    }

    func requestAuthorizationIfNeeded() {
        guard preferences.hasAnyNotificationEnabled else { return }
        Task { [weak self] in
            guard let self else { return }
            authorizationState = await deliverer.requestAuthorization()
        }
    }

    private func track() {
        guard isStarted else { return }
        let observation = withObservationTracking {
            currentInput()
        } onChange: { [weak self] in
            Task { @MainActor in
                self?.track()
            }
        }
        guard observation.hasRefreshed else { return }
        let notifications = evaluator.evaluate(
            providers: observation.providers,
            configuration: observation.configuration,
            now: dateProvider.now()
        )
        guard !notifications.isEmpty else { return }
        Task { [weak self] in
            guard let self else { return }
            for notification in notifications {
                await deliverer.deliver(notification)
            }
        }
    }

    private struct ObservationInput {
        let hasRefreshed: Bool
        let providers: [ProviderState]
        let configuration: UsageNotificationEvaluator.Configuration
    }

    private func currentInput() -> ObservationInput {
        let hasRefreshed = store.lastAttemptAt != nil
        let providers = preferences.providerOrder
            .filter(store.isProviderVisibleInDashboard)
            .compactMap { store.states[$0] }
        let configuration = UsageNotificationEvaluator.Configuration(
            isExpiringResetEnabled: preferences.isExpiringResetNotificationEnabled,
            resetWarningLeadTime: preferences.resetWarningLeadTime,
            isWeeklyRenewalEnabled: preferences.isWeeklyQuotaRenewalNotificationEnabled,
            isSessionRenewalEnabled: preferences.isSessionQuotaRenewalNotificationEnabled,
            displayMode: preferences.usageDisplayMode
        )
        return ObservationInput(
            hasRefreshed: hasRefreshed,
            providers: providers,
            configuration: configuration
        )
    }
}
