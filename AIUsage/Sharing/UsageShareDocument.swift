import Foundation

/// The reading AI Usage shares with other apps when "Share with other apps"
/// is on. This is a public contract, documented in `docs/sharing.md`: these
/// types map the app's models field by field, so renaming an internal type
/// never changes the file. Adding a field keeps `schema` at 1; removing or
/// changing the meaning of one requires a new schema number.
struct UsageShareDocument: Encodable, Equatable, Sendable {
    static let schemaVersion = 1

    /// When AI Usage wrote the file. It's written after every refresh, so a
    /// value older than about twice `refreshIntervalSeconds` means AI Usage
    /// stopped updating it (it crashed, or the Mac was asleep).
    let generatedAt: Date
    let content: Content

    struct Content: Equatable, Sendable {
        let appVersion: String
        let refreshIntervalSeconds: Int
        let lastRefreshAt: Date?
        let displayMode: String
        let providers: [Provider]
    }

    struct Provider: Encodable, Equatable, Sendable {
        let id: String
        let name: String
        let plan: String?
        /// `ok`, `stale` (the last reading, kept after a failed refresh),
        /// `error` (no reading), or `loading` (not read yet).
        let status: String
        let fetchedAt: Date?
        let error: Failure?
        let limits: [Limit]
        let extraUsage: ExtraUsage?
        let creditBalance: CreditBalance?
        let resets: Resets?

        private enum CodingKeys: String, CodingKey {
            case id, name, plan, status, fetchedAt, error, limits
            case extraUsage, creditBalance, resets
        }

        func encode(to encoder: Encoder) throws {
            var container = encoder.container(keyedBy: CodingKeys.self)
            try container.encode(id, forKey: .id)
            try container.encode(name, forKey: .name)
            try container.encode(plan, forKey: .plan)
            try container.encode(status, forKey: .status)
            try container.encode(fetchedAt, forKey: .fetchedAt)
            try container.encode(error, forKey: .error)
            try container.encode(limits, forKey: .limits)
            try container.encode(extraUsage, forKey: .extraUsage)
            try container.encode(creditBalance, forKey: .creditBalance)
            try container.encode(resets, forKey: .resets)
        }
    }

    struct Failure: Encodable, Equatable, Sendable {
        /// `authentication`, `rateLimited`, `temporary`,
        /// `unexpectedResponse`, or `storage`.
        let kind: String
        let message: String
        let retryAt: Date?

        private enum CodingKeys: String, CodingKey {
            case kind, message, retryAt
        }

        func encode(to encoder: Encoder) throws {
            var container = encoder.container(keyedBy: CodingKeys.self)
            try container.encode(kind, forKey: .kind)
            try container.encode(message, forKey: .message)
            try container.encode(retryAt, forKey: .retryAt)
        }
    }

    struct Limit: Encodable, Equatable, Sendable {
        let id: String
        let title: String
        /// As the provider reports it; it can fall outside 0...100.
        let usedPercent: Double
        /// `100 - usedPercent`, kept within 0...100.
        let leftPercent: Double
        let resetsAt: Date?
        let startsAt: Date?
        /// When a session runs out at its average pace since it started,
        /// only when that comes before its reset. Windows of a day or longer
        /// never get one.
        let runsOutAt: Date?
        /// Whether the person put this limit in AI Usage's menu bar: the
        /// ones they watch most.
        let inMenuBar: Bool

        private enum CodingKeys: String, CodingKey {
            case id, title, usedPercent, leftPercent
            case resetsAt, startsAt, runsOutAt, inMenuBar
        }

        func encode(to encoder: Encoder) throws {
            var container = encoder.container(keyedBy: CodingKeys.self)
            try container.encode(id, forKey: .id)
            try container.encode(title, forKey: .title)
            try container.encode(usedPercent, forKey: .usedPercent)
            try container.encode(leftPercent, forKey: .leftPercent)
            try container.encode(resetsAt, forKey: .resetsAt)
            try container.encode(startsAt, forKey: .startsAt)
            try container.encode(runsOutAt, forKey: .runsOutAt)
            try container.encode(inMenuBar, forKey: .inMenuBar)
        }
    }

    /// Pay-as-you-go spend beyond the plan, in the account's currency.
    struct ExtraUsage: Encodable, Equatable, Sendable {
        let used: Double
        /// Null when the account has no monthly cap.
        let limit: Double?
        let currency: String

        private enum CodingKeys: String, CodingKey {
            case used, limit, currency
        }

        func encode(to encoder: Encoder) throws {
            var container = encoder.container(keyedBy: CodingKeys.self)
            try container.encode(used, forKey: .used)
            try container.encode(limit, forKey: .limit)
            try container.encode(currency, forKey: .currency)
        }
    }

    /// Prepaid credits left, such as Codex's flex credits.
    struct CreditBalance: Encodable, Equatable, Sendable {
        let remaining: Int
        let usdValue: Double
    }

    /// Banked usage-limit resets. `expiresAt` lists the known expirations,
    /// soonest first, and can be shorter than `available`.
    struct Resets: Encodable, Equatable, Sendable {
        let available: Int
        let expiresAt: [Date]
    }

    private enum CodingKeys: String, CodingKey {
        case schema, generatedAt, app, refreshIntervalSeconds
        case lastRefreshAt, displayMode, providers
    }

    private enum AppKeys: String, CodingKey {
        case name, version
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(Self.schemaVersion, forKey: .schema)
        try container.encode(generatedAt, forKey: .generatedAt)
        var app = container.nestedContainer(keyedBy: AppKeys.self, forKey: .app)
        try app.encode("AI Usage", forKey: .name)
        try app.encode(content.appVersion, forKey: .version)
        try container.encode(
            content.refreshIntervalSeconds,
            forKey: .refreshIntervalSeconds
        )
        try container.encode(content.lastRefreshAt, forKey: .lastRefreshAt)
        try container.encode(content.displayMode, forKey: .displayMode)
        try container.encode(content.providers, forKey: .providers)
    }

    func encodedText() throws -> String {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        let data = try encoder.encode(self)
        return String(decoding: data, as: UTF8.self) + "\n"
    }
}

extension UsageShareDocument.Content {
    /// `providers` are the states to share, in the order the panel shows
    /// them; `menuBar` holds each provider's limits shown in the menu bar.
    /// `now` decides which banked resets have expired and whether a
    /// session's reset is still ahead.
    init(
        providers: [ProviderState],
        menuBar: [ProviderID: Set<QuotaKind>] = [:],
        lastRefreshAt: Date?,
        refreshInterval: RefreshIntervalOption,
        displayMode: UsageDisplayMode,
        appVersion: String,
        now: Date
    ) {
        self.init(
            appVersion: appVersion,
            refreshIntervalSeconds: Int(refreshInterval.duration.components.seconds),
            lastRefreshAt: lastRefreshAt,
            displayMode: Self.name(of: displayMode),
            providers: providers.map {
                Self.provider($0, menuBar: menuBar[$0.provider] ?? [], now: now)
            }
        )
    }

    private static func provider(
        _ state: ProviderState,
        menuBar: Set<QuotaKind>,
        now: Date
    ) -> UsageShareDocument.Provider {
        let snapshot = state.snapshot
        return UsageShareDocument.Provider(
            id: name(of: state.provider),
            name: state.provider.displayName,
            plan: snapshot?.planName,
            status: status(of: state),
            fetchedAt: snapshot?.fetchedAt,
            error: state.failure.map {
                UsageShareDocument.Failure(
                    kind: name(of: $0.kind),
                    message: $0.message,
                    retryAt: $0.retryAt
                )
            },
            limits: snapshot.map { snapshot in
                snapshot.windows.map {
                    limit(
                        $0,
                        measuredAt: snapshot.fetchedAt,
                        inMenuBar: menuBar.contains($0.kind),
                        now: now
                    )
                }
            } ?? [],
            extraUsage: snapshot?.billingUsage.flatMap(extraUsage),
            creditBalance: snapshot?.billingUsage.flatMap(creditBalance),
            resets: snapshot?.resets.map { resets in
                let active = resets.active(at: now)
                return UsageShareDocument.Resets(
                    available: active.availableCount,
                    expiresAt: active.expirations
                )
            }
        )
    }

    private static func limit(
        _ window: QuotaWindow,
        measuredAt: Date,
        inMenuBar: Bool,
        now: Date
    ) -> UsageShareDocument.Limit {
        var runsOutAt: Date?
        if let reset = window.resetsAt, now < reset {
            runsOutAt = window.projectedExhaustion(measuredAt: measuredAt)
        }
        return UsageShareDocument.Limit(
            id: name(of: window.kind),
            title: window.kind.title,
            usedPercent: window.usedPercent,
            leftPercent: min(max(100 - window.usedPercent, 0), 100),
            resetsAt: window.resetsAt,
            startsAt: window.startsAt,
            runsOutAt: runsOutAt,
            inMenuBar: inMenuBar
        )
    }

    private static func extraUsage(
        _ billing: BillingUsage
    ) -> UsageShareDocument.ExtraUsage? {
        switch billing {
        case let .boundedSpend(used, limit, currency):
            UsageShareDocument.ExtraUsage(used: used, limit: limit, currency: currency)
        case let .unboundedSpend(used, currency):
            UsageShareDocument.ExtraUsage(used: used, limit: nil, currency: currency)
        case .flexCreditBalance:
            nil
        }
    }

    private static func creditBalance(
        _ billing: BillingUsage
    ) -> UsageShareDocument.CreditBalance? {
        guard case let .flexCreditBalance(remaining, usdValue) = billing else {
            return nil
        }
        return UsageShareDocument.CreditBalance(remaining: remaining, usdValue: usdValue)
    }

    private static func status(of state: ProviderState) -> String {
        switch (state.snapshot != nil, state.failure != nil) {
        case (true, false): "ok"
        case (true, true): "stale"
        case (false, true): "error"
        case (false, false): "loading"
        }
    }

    // The names below are part of the file's contract. They're spelled out
    // instead of using raw values so that renaming a case in the app can't
    // change what other apps read.

    private static func name(of provider: ProviderID) -> String {
        switch provider {
        case .claude: "claude"
        case .codex: "codex"
        case .cursor: "cursor"
        case .antigravity: "antigravity"
        case .copilot: "copilot"
        case .devin: "devin"
        case .grok: "grok"
        case .kiro: "kiro"
        case .zai: "zai"
        case .commandCode: "commandcode"
        case .tokenHarbor: "tokenharbor"
        case .vibe: "vibe"
        }
    }

    private static func name(of kind: QuotaKind) -> String {
        switch kind {
        case .session: "session"
        case .weekly: "weekly"
        case .daily: "daily"
        case .sonnet: "sonnet"
        case .fable: "fable"
        case .sparkSession: "sparkSession"
        case .sparkWeekly: "sparkWeekly"
        case .totalUsage: "totalUsage"
        case .autoUsage: "autoUsage"
        case .apiUsage: "apiUsage"
        case .credits: "credits"
        case .chat: "chat"
        case .completions: "completions"
        case .claudePool: "claudePool"
        case .claudePoolWeekly: "claudePoolWeekly"
        case .argonWeekly: "argonWeekly"
        case .webSearches: "webSearches"
        case .freeTrial: "freeTrial"
        case .monthly: "monthly"
        }
    }

    private static func name(of kind: ProviderFailureKind) -> String {
        switch kind {
        case .authentication: "authentication"
        case .rateLimited: "rateLimited"
        case .transient: "temporary"
        case .invalidResponse: "unexpectedResponse"
        case .storage: "storage"
        }
    }

    private static func name(of mode: UsageDisplayMode) -> String {
        switch mode {
        case .remaining: "left"
        case .used: "used"
        }
    }
}
