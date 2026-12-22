import Foundation

enum ProviderID: String, CaseIterable, Codable, Identifiable, Sendable {
    case claude
    case codex
    case cursor
    case antigravity
    case copilot
    case devin
    case grok
    case kiro
    case zai
    case commandCode
    case tokenHarbor
    case vibe

    var id: Self { self }

    var displayName: String {
        switch self {
        case .claude: "Claude Code"
        case .codex: "Codex"
        case .cursor: "Cursor"
        case .antigravity: "Antigravity"
        case .copilot: "GitHub Copilot"
        case .devin: "Devin"
        case .grok: "Grok"
        case .kiro: "Kiro"
        case .zai: "Z.ai"
        case .commandCode: "Command Code"
        case .tokenHarbor: "Token Harbor"
        case .vibe: "Mistral Vibe"
        }
    }

    var iconAssetName: String {
        switch self {
        case .claude: "ProviderClaude"
        case .codex: "ProviderCodex"
        case .cursor: "ProviderCursor"
        case .antigravity: "ProviderAntigravity"
        case .copilot: "ProviderCopilot"
        case .devin: "ProviderDevin"
        case .grok: "ProviderGrok"
        case .kiro: "ProviderKiro"
        case .zai: "ProviderZAI"
        case .commandCode: "ProviderCommandCode"
        case .tokenHarbor: "ProviderTokenHarbor"
        case .vibe: "ProviderVibe"
        }
    }

    /// Z.ai and Token Harbor have no app or CLI of their own to detect. They
    /// count as installed while another coding tool on this Mac holds a key
    /// for them.
    var isDetectedByCredential: Bool {
        self == .zai || self == .tokenHarbor
    }

    var descriptor: ProviderDescriptor {
        ProviderDescriptor(
            id: self,
            displayName: displayName,
            iconAssetName: iconAssetName,
            executableNames: executableNames,
            installationIndicators: installationIndicators,
            defaultMenuBarMetric: defaultMenuBarMetric
        )
    }

    private var executableNames: [String] {
        switch self {
        case .claude: ["claude"]
        case .codex: ["codex"]
        case .cursor: ["cursor"]
        case .antigravity: ["antigravity", "agy"]
        case .copilot: ["copilot", "github-copilot"]
        case .devin: ["devin"]
        case .grok: ["grok"]
        case .kiro: ["kiro", "kiro-cli"]
        case .zai: []
        // The `command-code` package installs `cmd`, `commandcode`, and
        // `command-code` together. `cmd` alone is too generic a name to
        // count as Command Code, and the other two always come with it.
        case .commandCode: ["commandcode", "command-code"]
        case .tokenHarbor: []
        case .vibe: ["vibe"]
        }
    }

    private var installationIndicators: [String] {
        switch self {
        case .claude:
            ["~/.claude", "~/.config/claude"]
        case .codex:
            ["~/.codex", "~/.config/codex"]
        case .cursor:
            [
                "/Applications/Cursor.app",
                "~/Applications/Cursor.app",
                "~/Library/Application Support/Cursor"
            ]
        case .antigravity:
            [
                "/Applications/Antigravity.app",
                "~/Applications/Antigravity.app",
                "~/Library/Application Support/Antigravity",
                "~/.local/bin/agy"
            ]
        case .copilot:
            [
                "~/.config/github-copilot/apps.json",
                "~/.config/github-copilot/hosts.json"
            ]
        case .devin:
            [
                "~/.local/share/devin",
                "/Applications/Devin.app",
                "~/Applications/Devin.app",
                "~/Library/Application Support/Devin"
            ]
        case .grok:
            ["~/.grok"]
        case .kiro:
            [
                "~/.aws/sso/cache/kiro-auth-token.json",
                "~/.kiro",
                "/Applications/Kiro.app",
                "~/Applications/Kiro.app",
                "~/Library/Application Support/Kiro",
                "~/.local/bin/kiro-cli"
            ]
        case .zai:
            []
        case .commandCode:
            ["~/.commandcode"]
        case .tokenHarbor:
            []
        case .vibe:
            ["~/.vibe"]
        }
    }

    var defaultMenuBarMetric: MenuBarMetricID {
        switch self {
        case .cursor: .totalUsage
        case .copilot, .kiro: .credits
        case .claude, .codex, .antigravity, .devin, .grok, .zai, .commandCode,
             .tokenHarbor: .weekly
        case .vibe: .monthly
        }
    }
}

enum QuotaKind: String, Codable, Hashable, Sendable {
    case session
    case weekly
    case daily
    case sonnet
    case fable
    case sparkSession
    case sparkWeekly
    case totalUsage
    case autoUsage
    case apiUsage
    case credits
    case chat
    case completions
    case claudePool
    case claudePoolWeekly
    case argonWeekly
    case webSearches
    case freeTrial
    case monthly

    var title: String {
        switch self {
        case .session: "Session"
        case .weekly: "Weekly"
        case .daily: "Daily"
        case .sonnet: "Sonnet"
        case .fable: "Fable"
        case .sparkSession: "Spark"
        case .sparkWeekly: "Spark Weekly"
        case .totalUsage: "Total Usage"
        case .autoUsage: "Auto Usage"
        case .apiUsage: "API Usage"
        case .credits: "Credits"
        case .chat: "Chat"
        case .completions: "Completions"
        case .claudePool: "Claude"
        case .claudePoolWeekly: "Claude Weekly"
        case .argonWeekly: "Argon Weekly"
        case .webSearches: "Web Searches"
        case .freeTrial: "Free Trial"
        case .monthly: "Monthly"
        }
    }

    var menuBarMetric: MenuBarMetricID {
        switch self {
        case .session: .session
        case .weekly: .weekly
        case .daily: .daily
        case .sonnet: .sonnet
        case .fable: .fable
        case .sparkSession: .spark
        case .sparkWeekly: .sparkWeekly
        case .totalUsage: .totalUsage
        case .autoUsage: .autoUsage
        case .apiUsage: .apiUsage
        case .credits: .credits
        case .chat: .chat
        case .completions: .completions
        case .claudePool: .claudePool
        case .claudePoolWeekly: .claudePoolWeekly
        case .argonWeekly: .argonWeekly
        case .webSearches: .webSearches
        case .freeTrial: .freeTrial
        case .monthly: .monthly
        }
    }

    /// Classifies recurring quota windows for renewal notifications so users
    /// can opt in separately to weekly and short-window (hourly/session)
    /// resets.
    var renewalCategory: QuotaRenewalCategory? {
        switch self {
        case .weekly, .sonnet, .fable, .sparkWeekly, .claudePoolWeekly,
             .argonWeekly:
            .weekly
        case .session, .sparkSession, .claudePool:
            .session
        case .daily, .totalUsage, .autoUsage, .apiUsage, .credits, .chat,
             .completions, .webSearches, .freeTrial, .monthly:
            nil
        }
    }
}

enum QuotaRenewalCategory: Equatable, Sendable {
    case weekly
    case session
}

enum MenuBarMetricID: String, CaseIterable, Codable, Identifiable, Sendable {
    case session
    case weekly
    case daily
    case sonnet
    case fable
    case spark
    case sparkWeekly
    case totalUsage
    case autoUsage
    case apiUsage
    case chat
    case completions
    case claudePool
    case claudePoolWeekly
    case argonWeekly
    case webSearches
    case freeTrial
    case extraUsage
    case credits
    case resets
    case monthly

    var id: Self { self }

    var title: String {
        switch self {
        case .session: "Session"
        case .weekly: "Weekly"
        case .daily: "Daily"
        case .sonnet: "Sonnet"
        case .fable: "Fable"
        case .spark: "Spark"
        case .sparkWeekly: "Spark Weekly"
        case .totalUsage: "Total Usage"
        case .autoUsage: "Auto Usage"
        case .apiUsage: "API Usage"
        case .chat: "Chat"
        case .completions: "Completions"
        case .claudePool: "Claude"
        case .claudePoolWeekly: "Claude Weekly"
        case .argonWeekly: "Argon Weekly"
        case .webSearches: "Web Searches"
        case .freeTrial: "Free Trial"
        case .extraUsage: "Extra Usage"
        case .credits: "Credits"
        case .resets: "Resets"
        case .monthly: "Monthly"
        }
    }

    var systemImage: String {
        switch self {
        case .session: "clock"
        case .weekly: "calendar"
        case .daily: "sun.max"
        case .sonnet: "waveform"
        case .fable: "book.closed"
        case .spark: "sparkles"
        case .sparkWeekly: "calendar.badge.clock"
        case .totalUsage: "gauge.with.dots.needle.50percent"
        case .autoUsage: "wand.and.sparkles"
        case .apiUsage: "terminal"
        case .chat: "bubble.left.and.bubble.right"
        case .completions: "text.badge.checkmark"
        case .claudePool: "brain"
        case .claudePoolWeekly: "calendar.badge.clock"
        case .argonWeekly: "atom"
        case .webSearches: "magnifyingglass"
        case .freeTrial: "gift"
        case .extraUsage: "dollarsign.circle"
        case .credits: "creditcard"
        case .resets: "arrow.counterclockwise"
        case .monthly: "calendar.circle"
        }
    }

    var compactLabel: String {
        switch self {
        case .session: "S"
        case .weekly: "W"
        case .daily: "D"
        case .sonnet: "So"
        case .fable: "F"
        case .spark: "Sp"
        case .sparkWeekly: "SpW"
        case .totalUsage: "T"
        case .autoUsage: "A"
        case .apiUsage: "API"
        case .chat: "Ch"
        case .completions: "Co"
        case .claudePool: "Cl"
        case .claudePoolWeekly: "ClW"
        case .argonWeekly: "ArW"
        case .webSearches: "WS"
        case .freeTrial: "FT"
        case .extraUsage: "E"
        case .credits: "C"
        case .resets: "R"
        case .monthly: "M"
        }
    }

    var quotaKind: QuotaKind? {
        switch self {
        case .session: .session
        case .weekly: .weekly
        case .daily: .daily
        case .sonnet: .sonnet
        case .fable: .fable
        case .spark: .sparkSession
        case .sparkWeekly: .sparkWeekly
        case .totalUsage: .totalUsage
        case .autoUsage: .autoUsage
        case .apiUsage: .apiUsage
        case .chat: .chat
        case .completions: .completions
        case .claudePool: .claudePool
        case .claudePoolWeekly: .claudePoolWeekly
        case .argonWeekly: .argonWeekly
        case .webSearches: .webSearches
        case .freeTrial: .freeTrial
        case .credits: .credits
        case .extraUsage, .resets: nil
        case .monthly: .monthly
        }
    }
}

struct MenuBarItemID: Codable, Hashable, Identifiable, Sendable {
    let provider: ProviderID
    let metric: MenuBarMetricID

    var id: String { "\(provider.rawValue).\(metric.rawValue)" }
    var title: String { "\(provider.displayName) · \(metric.title)" }
}

struct MenuBarProviderConfiguration:
    Codable,
    Equatable,
    Identifiable,
    Sendable
{
    let provider: ProviderID
    let metrics: [MenuBarMetricID]

    var id: ProviderID { provider }
}

struct ProviderDescriptor: Identifiable, Sendable {
    let id: ProviderID
    let displayName: String
    let iconAssetName: String
    let executableNames: [String]
    let installationIndicators: [String]
    let defaultMenuBarMetric: MenuBarMetricID
}

enum ProviderCatalog {
    static let all = ProviderID.allCases.map(\.descriptor)

    static func descriptor(for provider: ProviderID) -> ProviderDescriptor {
        provider.descriptor
    }
}

struct QuotaWindow: Identifiable, Equatable, Sendable {
    let kind: QuotaKind
    let usedPercent: Double
    let resetsAt: Date?
    /// When the window began, from the provider or its known length.
    var startsAt: Date? = nil

    /// The share of a window that has to pass before its pace is trusted.
    static let minimumElapsedFraction = 0.1
    /// A window this long or longer has no forecast. The pace is the average
    /// since the window started, and that is the pace of the work only while
    /// the window fits in one sitting. Over a week or a month, nights and
    /// days off slow the average and still count as time left, so a limit
    /// that is never reached would look as if it were running out.
    static let forecastLengthLimit: TimeInterval = 24 * 60 * 60

    var id: QuotaKind { kind }
    var renderedFraction: Double { min(max(usedPercent / 100, 0), 1) }

    /// When a session runs out at its average pace since it started,
    /// measured when `usedPercent` was read; `nil` unless that comes before
    /// the reset, and for every window of a day or longer.
    func projectedExhaustion(measuredAt: Date) -> Date? {
        guard let start = startsAt, let reset = resetsAt,
              usedPercent > 0, usedPercent < 100,
              start < measuredAt, measuredAt < reset else { return nil }
        let length = reset.timeIntervalSince(start)
        guard length < Self.forecastLengthLimit else { return nil }
        let elapsed = measuredAt.timeIntervalSince(start)
        guard elapsed >= length * Self.minimumElapsedFraction else { return nil }
        let exhaustion = measuredAt.addingTimeInterval(
            (100 - usedPercent) * elapsed / usedPercent
        )
        return exhaustion < reset ? exhaustion : nil
    }
}

enum BillingUsage: Equatable, Sendable {
    case boundedSpend(
        usedAmount: Double,
        limitAmount: Double,
        currencyCode: String
    )
    case unboundedSpend(
        usedAmount: Double,
        currencyCode: String
    )
    case flexCreditBalance(
        remainingCredits: Int,
        usdValue: Double
    )

    var menuBarMetric: MenuBarMetricID {
        switch self {
        case .boundedSpend, .unboundedSpend: .extraUsage
        case .flexCreditBalance: .credits
        }
    }

    func menuBarValue(
        displayMode: UsageDisplayMode
    ) -> MenuBarReadingValue {
        switch self {
        case let .boundedSpend(usedAmount, limitAmount, currencyCode):
            let amount = displayMode == .used
                ? usedAmount
                : max(limitAmount - usedAmount, 0)
            return .money(amount: amount, currencyCode: currencyCode)
        case let .unboundedSpend(usedAmount, currencyCode):
            return .money(amount: usedAmount, currencyCode: currencyCode)
        case let .flexCreditBalance(remainingCredits, usdValue):
            return .credits(
                remaining: remainingCredits,
                usdValue: usdValue
            )
        }
    }
}

enum MenuBarReadingValue: Equatable, Sendable {
    case percentage(Double)
    case money(amount: Double, currencyCode: String)
    case credits(remaining: Int, usdValue: Double)
    case resets(available: Int)
}

/// Banked usage-limit resets a provider has granted the account, such as
/// Claude's reset grants or Codex's rate-limit reset credits. Read-only:
/// AI Usage never redeems them.
struct UsageResets: Equatable, Sendable {
    let availableCount: Int
    /// Known expiration of each available reset, soonest first. Holds fewer
    /// entries than `availableCount` when the provider omits some details.
    let expirations: [Date]

    init(availableCount: Int, expirations: [Date] = []) {
        self.availableCount = max(availableCount, 0)
        self.expirations = Array(expirations.sorted().prefix(self.availableCount))
    }

    var nextExpiration: Date? { expirations.first }

    var hasUnknownExpirations: Bool { expirations.count < availableCount }

    /// The resets still usable at `now`, without the ones that have expired
    /// since the provider was last read.
    func active(at now: Date) -> UsageResets {
        let expired = expirations.filter { $0 <= now }.count
        return UsageResets(
            availableCount: availableCount - expired,
            expirations: expirations.filter { $0 > now }
        )
    }
}

struct ProviderSnapshot: Equatable, Sendable {
    let provider: ProviderID
    let planName: String?
    let windows: [QuotaWindow]
    let billingUsage: BillingUsage?
    let resets: UsageResets?
    let fetchedAt: Date

    init(
        provider: ProviderID,
        planName: String?,
        windows: [QuotaWindow],
        billingUsage: BillingUsage? = nil,
        resets: UsageResets? = nil,
        fetchedAt: Date
    ) {
        self.provider = provider
        self.planName = planName
        self.windows = windows
        self.billingUsage = billingUsage
        self.resets = resets
        self.fetchedAt = fetchedAt
    }

    /// Whether the panel has anything to show beyond the provider header.
    var hasPanelContent: Bool {
        !windows.isEmpty ||
            billingUsage != nil ||
            (resets?.availableCount ?? 0) > 0
    }

    var sessionWindow: QuotaWindow? {
        windows.first { $0.kind == .session }
    }

    func window(for metric: MenuBarMetricID) -> QuotaWindow? {
        guard let quotaKind = metric.quotaKind else { return nil }
        return windows.first { $0.kind == quotaKind }
    }

    /// The metric's session runs out before its reset at its current pace,
    /// and that reset is still ahead of `now`.
    func isAtRisk(_ metric: MenuBarMetricID, now: Date) -> Bool {
        guard let window = window(for: metric),
              let reset = window.resetsAt, now < reset else { return false }
        return window.projectedExhaustion(measuredAt: fetchedAt) != nil
    }

    var availableMenuBarItems: [MenuBarItemID] {
        var items = windows.map {
            MenuBarItemID(provider: provider, metric: $0.kind.menuBarMetric)
        }
        if let billingUsage {
            items.append(MenuBarItemID(
                provider: provider,
                metric: billingUsage.menuBarMetric
            ))
        }
        if resets != nil {
            items.append(MenuBarItemID(provider: provider, metric: .resets))
        }
        var seen: Set<MenuBarItemID> = []
        return items.filter { seen.insert($0).inserted }
    }

    func menuBarValue(
        for metric: MenuBarMetricID,
        displayMode: UsageDisplayMode
    ) -> MenuBarReadingValue? {
        if let window = window(for: metric) {
            return .percentage(
                displayMode.displayedPercent(from: window.usedPercent)
            )
        }
        if metric == .resets, let resets {
            return .resets(available: resets.availableCount)
        }
        guard billingUsage?.menuBarMetric == metric else { return nil }
        return billingUsage?.menuBarValue(displayMode: displayMode)
    }

    func primaryWindow(for selection: MenuBarWindow) -> QuotaWindow? {
        switch selection {
        case .session:
            windows.first { $0.kind == .session }
        case .weekly:
            windows.first { $0.kind == .weekly }
        }
    }

    func primaryWindowWithFallback(
        for selection: MenuBarWindow
    ) -> QuotaWindow? {
        if let selected = primaryWindow(for: selection) {
            return selected
        }
        let fallback: MenuBarWindow =
            selection == .session ? .weekly : .session
        return primaryWindow(for: fallback)
    }
}

enum ProviderFailureKind: String, Sendable {
    case authentication
    case transient
    case rateLimited
    case invalidResponse
    case storage
}

struct ProviderFailure: LocalizedError, Equatable, Sendable {
    let kind: ProviderFailureKind
    let message: String
    let retryAt: Date?

    init(_ kind: ProviderFailureKind, _ message: String, retryAt: Date? = nil) {
        self.kind = kind
        self.message = message
        self.retryAt = retryAt
    }

    var errorDescription: String? { message }

    var preservesLastGood: Bool {
        switch kind {
        case .transient, .rateLimited, .invalidResponse:
            true
        case .authentication, .storage:
            false
        }
    }
}

struct ProviderState: Equatable, Sendable {
    let provider: ProviderID
    var snapshot: ProviderSnapshot?
    var failure: ProviderFailure?
    var isRefreshing = false
    var isToolInstalled: Bool?

    var isStale: Bool { snapshot != nil && failure != nil }

    var isVisibleInDashboard: Bool {
        isToolInstalled != false
    }
}

enum MenuBarSelection: String, CaseIterable, Identifiable, Sendable {
    case automatic
    case all
    case claude
    case codex

    var id: Self { self }

    var title: String {
        switch self {
        case .automatic: "Auto — Highest usage"
        case .all: "All providers"
        case .claude: "Claude Code"
        case .codex: "Codex"
        }
    }

    var provider: ProviderID? {
        switch self {
        case .automatic, .all: nil
        case .claude: .claude
        case .codex: .codex
        }
    }
}

enum MenuBarWindow: String, CaseIterable, Identifiable, Sendable {
    case session
    case weekly

    var id: Self { self }

    var title: String {
        switch self {
        case .session: "Session"
        case .weekly: "Weekly"
        }
    }
}

enum UsageDisplayMode: String, CaseIterable, Identifiable, Sendable {
    case remaining
    case used

    static let defaultSelection: Self = .remaining

    var id: Self { self }

    var title: String {
        switch self {
        case .used: "Used"
        case .remaining: "Left"
        }
    }

    var valueSuffix: String {
        switch self {
        case .used: "used"
        case .remaining: "left"
        }
    }

    func displayedPercent(from usedPercent: Double) -> Double {
        switch self {
        case .used:
            usedPercent
        case .remaining:
            100 - min(max(usedPercent, 0), 100)
        }
    }

    func renderedFraction(from usedPercent: Double) -> Double {
        min(max(displayedPercent(from: usedPercent) / 100, 0), 1)
    }
}

enum RefreshIntervalOption: String, CaseIterable, Identifiable, Sendable {
    case oneMinute
    case fiveMinutes
    case fifteenMinutes
    case thirtyMinutes
    case oneHour

    var id: Self { self }

    var title: String {
        switch self {
        case .oneMinute: "Every minute"
        case .fiveMinutes: "Every 5 minutes"
        case .fifteenMinutes: "Every 15 minutes"
        case .thirtyMinutes: "Every 30 minutes"
        case .oneHour: "Every hour"
        }
    }

    var duration: Duration {
        switch self {
        case .oneMinute: .seconds(60)
        case .fiveMinutes: .seconds(300)
        case .fifteenMinutes: .seconds(900)
        case .thirtyMinutes: .seconds(1_800)
        case .oneHour: .seconds(3_600)
        }
    }
}

/// How far ahead of a banked reset's expiration AI Usage warns in the panel
/// and sends a notification.
enum ResetWarningLeadTime: Int, CaseIterable, Codable, Identifiable, Sendable {
    case oneDay = 1
    case twoDays = 2
    case threeDays = 3
    case fiveDays = 5
    case sevenDays = 7

    static let defaultSelection: Self = .oneDay

    var id: Int { rawValue }

    var title: String {
        rawValue == 1 ? "1 day before" : "\(rawValue) days before"
    }

    var interval: TimeInterval {
        TimeInterval(rawValue) * 86_400
    }
}

protocol UsageProvider: Sendable {
    var id: ProviderID { get }
    func fetch() async throws -> ProviderSnapshot
}

protocol DateProviding: Sendable {
    func now() -> Date
}

struct SystemDateProvider: DateProviding {
    func now() -> Date { Date() }
}
