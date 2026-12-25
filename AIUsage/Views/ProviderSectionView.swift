import AppKit
import SwiftUI

struct ProviderSectionView: View {
    let state: ProviderState
    let displayMode: UsageDisplayMode
    let resetWarningInterval: TimeInterval

    @Environment(\.colorScheme)
    private var colorScheme

    @Environment(\.accessibilityReduceTransparency)
    private var reduceTransparency

    init(
        state: ProviderState,
        displayMode: UsageDisplayMode = .used,
        resetWarningInterval: TimeInterval = ResetsPresentation.expiringSoonInterval
    ) {
        self.state = state
        self.displayMode = displayMode
        self.resetWarningInterval = resetWarningInterval
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            providerHeader
            if let snapshot = state.snapshot, snapshot.hasPanelContent {
                if !snapshot.windows.isEmpty {
                    QuotaGrid(
                        windows: snapshot.windows,
                        measuredAt: snapshot.fetchedAt,
                        displayMode: displayMode
                    )
                    .padding(.horizontal, 10)
                    .padding(.bottom, 6)
                }
                if let billingUsage = snapshot.billingUsage {
                    BillingUsageRow(
                        usage: billingUsage,
                        displayMode: displayMode
                    )
                }
                if let resets = snapshot.resets, resets.availableCount > 0 {
                    ResetsRow(
                        resets: resets,
                        warningInterval: resetWarningInterval
                    )
                }
            } else if state.isRefreshing {
                ProviderStatusRow(
                    message: "Checking local login…",
                    showsProgress: true
                )
            } else if let failure = state.failure {
                FailureRow(failure: failure)
                    .padding(.horizontal, 14)
                    .padding(.bottom, 14)
            } else {
                ProviderStatusRow(
                    message: "No quota data yet.",
                    systemImage: "chart.bar.xaxis"
                )
            }

            if state.isStale, let failure = state.failure {
                Label(failure.message, systemImage: "exclamationmark.triangle.fill")
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(UsagePalette.warning)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .background(
                        UsagePalette.warning.opacity(
                            colorScheme == .dark ? 0.14 : 0.11
                        ),
                        in: .rect(cornerRadius: 9)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .strokeBorder(
                                UsagePalette.warning.opacity(
                                    colorScheme == .dark ? 0.32 : 0.30
                                ),
                                lineWidth: 0.75
                            )
                    )
                    .help(failure.message)
                    .padding(.horizontal, 10)
                    .padding(.bottom, 10)
            }
        }
        // Clear glass with a neutral tint avoids .regular's downward shadow
        // clipping at the first card's top corners; Reduce Transparency falls
        // back to .regular so macOS supplies an opaque card surface.
        .glassEffect(
            reduceTransparency
                ? .regular
                : .clear.tint(UsagePalette.cardGlassTint(for: colorScheme)),
            in: .rect(cornerRadius: 18)
        )
    }

    private var providerHeader: some View {
        HStack(spacing: 9) {
            ProviderIcon(provider: state.provider, size: 18)
                .foregroundStyle(.primary)
                .frame(width: 18, height: 18)

            Text(state.provider.displayName)
                .font(.headline.weight(.semibold))

            Spacer(minLength: 8)

            if let plan = state.snapshot?.planName {
                Text(plan)
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    // Reduce Transparency draws clear glass as a dark pill
                    // under black text in light mode, so use a fill there.
                    .background(
                        reduceTransparency ? AnyShapeStyle(.fill.tertiary)
                            : AnyShapeStyle(.clear),
                        in: .capsule
                    )
                    .glassEffect(
                        reduceTransparency ? .identity : .clear,
                        in: .capsule
                    )
                    .accessibilityLabel("Plan \(plan)")
            }
        }
        .padding(.horizontal, 14)
        .padding(.top, 10)
        .padding(.bottom, 6)
    }
}

struct BillingUsagePresentation: Equatable {
    let title: String
    let valueText: String
    let accessibilityValue: String

    init(
        usage: BillingUsage,
        displayMode: UsageDisplayMode,
        locale: Locale = .current
    ) {
        switch usage {
        case let .boundedSpend(usedAmount, limitAmount, currencyCode):
            let displayedAmount: Double
            let suffix: String
            switch displayMode {
            case .used:
                displayedAmount = usedAmount
                suffix = "spent"
            case .remaining:
                displayedAmount = max(limitAmount - usedAmount, 0)
                suffix = "left"
            }
            let displayed = Self.currency(
                displayedAmount,
                code: currencyCode,
                locale: locale
            )
            let limit = Self.currency(
                limitAmount,
                code: currencyCode,
                locale: locale
            )
            title = "Extra usage"
            valueText = "\(displayed) / \(limit) \(suffix)"
            accessibilityValue = "\(displayed) \(suffix), \(limit) monthly limit"

        case let .unboundedSpend(usedAmount, currencyCode):
            let used = Self.currency(
                usedAmount,
                code: currencyCode,
                locale: locale
            )
            title = "Extra usage"
            valueText = "\(used) spent"
            accessibilityValue = "\(used) spent, no monthly limit"

        case let .flexCreditBalance(remainingCredits, usdValue):
            let value = Self.currency(
                usdValue,
                code: "USD",
                locale: locale
            )
            let credits = Self.integer(remainingCredits, locale: locale)
            title = "Credits"
            valueText = "\(value) · \(credits) credits left"
            accessibilityValue =
                "\(credits) Codex credits remaining, worth \(value)"
        }
    }

    private static func currency(
        _ amount: Double,
        code: String,
        locale: Locale
    ) -> String {
        let formatter = NumberFormatter()
        formatter.locale = locale
        formatter.numberStyle = .currency
        formatter.currencyCode = code
        formatter.minimumFractionDigits = 2
        formatter.maximumFractionDigits = 2
        return formatter.string(from: NSNumber(value: amount)) ?? "\(amount)"
    }

    private static func integer(_ value: Int, locale: Locale) -> String {
        let formatter = NumberFormatter()
        formatter.locale = locale
        formatter.numberStyle = .decimal
        formatter.maximumFractionDigits = 0
        return formatter.string(from: NSNumber(value: value)) ?? "\(value)"
    }
}

private struct BillingUsageRow: View {
    let usage: BillingUsage
    let displayMode: UsageDisplayMode

    var body: some View {
        let presentation = BillingUsagePresentation(
            usage: usage,
            displayMode: displayMode
        )

        HStack(spacing: 7) {
            Image(systemName: "creditcard")
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(.tertiary)
                .frame(width: 14, height: 14)

            Text(presentation.title)
                .foregroundStyle(.secondary)

            Spacer(minLength: 8)

            Text(presentation.valueText)
                .monospacedDigit()
                .fontWeight(.medium)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
        .font(.caption)
        .frame(maxWidth: .infinity, minHeight: 24)
        .padding(.horizontal, 14)
        .padding(.bottom, 8)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(presentation.title)
        .accessibilityValue(presentation.accessibilityValue)
    }
}

enum CompactCountdown {
    /// `1d 4h`, `4h 12m`, or `12m`; `nil` once the moment has passed.
    static func text(until date: Date, from now: Date) -> String? {
        let remaining = Int(date.timeIntervalSince(now))
        guard remaining > 0 else { return nil }

        let days = remaining / 86_400
        let hours = (remaining % 86_400) / 3_600
        let minutes = max(1, (remaining % 3_600) / 60)
        if days > 0 {
            return hours > 0 ? "\(days)d \(hours)h" : "\(days)d"
        }
        if hours > 0 {
            return "\(hours)h \(minutes)m"
        }
        return "\(minutes)m"
    }
}

/// The tile's reset line, with when a session runs out at its current pace
/// when that comes first.
struct QuotaTimingPresentation: Equatable {
    let isAtRisk: Bool
    let text: String?
    let compactText: String?
    let accessibilityText: String?

    init(window: QuotaWindow, measuredAt: Date, now: Date) {
        guard let reset = window.resetsAt else {
            isAtRisk = false
            text = nil
            compactText = nil
            accessibilityText = nil
            return
        }
        let resetText = CompactCountdown.text(until: reset, from: now)
            .map { "Reset \($0)" } ?? "Resetting"
        // Once the reset has passed, the reading predates it: no forecast.
        guard now < reset,
              let exhaustion = window.projectedExhaustion(measuredAt: measuredAt) else {
            isAtRisk = false
            text = resetText
            compactText = resetText
            accessibilityText = resetText
            return
        }
        let countdown = CompactCountdown.text(until: exhaustion, from: now)
        isAtRisk = true
        // "Out" reads the same whether the tile shows what is used or what
        // is left, and is short enough to keep the reset beside it.
        let forecastText = "Out \(countdown ?? "soon")"
        let spokenForecast = countdown.map { "runs out in \($0)" }
            ?? "runs out soon"
        compactText = forecastText
        text = "\(forecastText) · \(resetText)"
        accessibilityText = "\(spokenForecast) at this pace, \(resetText)"
    }
}

struct ResetsPresentation: Equatable {
    static let expiringSoonInterval: TimeInterval =
        ResetWarningLeadTime.defaultSelection.interval

    let valueText: String
    let expiryText: String?
    let isExpiringSoon: Bool
    let helpText: String
    let accessibilityValue: String

    init(
        resets: UsageResets,
        now: Date,
        warningInterval: TimeInterval = ResetsPresentation.expiringSoonInterval,
        locale: Locale = .current,
        timeZone: TimeZone = .current
    ) {
        let active = resets.active(at: now)
        valueText = "\(active.availableCount) available"

        if let next = active.nextExpiration,
           let countdown = CompactCountdown.text(until: next, from: now) {
            expiryText = "next expires in \(countdown)"
            isExpiringSoon = next.timeIntervalSince(now) <= warningInterval
        } else {
            expiryText = nil
            isExpiringSoon = false
        }

        var style = Date.FormatStyle(date: .abbreviated, time: .shortened)
        style.locale = locale
        style.timeZone = timeZone
        var details = active.expirations.map { "Expires \($0.formatted(style))" }
        let unknown = active.availableCount - active.expirations.count
        if unknown > 0 {
            details.append(
                unknown == 1
                    ? "1 reset without a known expiration"
                    : "\(unknown) resets without a known expiration"
            )
        }
        helpText = (["Banked usage-limit resets. Redeem them in the provider's app."]
            + details).joined(separator: "\n")
        let urgency = isExpiringSoon ? ["Expiring soon"] : []
        accessibilityValue = ([valueText] + urgency + details).joined(separator: ", ")
    }
}

private struct ResetsRow: View {
    let resets: UsageResets
    let warningInterval: TimeInterval

    @Environment(\.accessibilityReduceTransparency)
    private var reduceTransparency

    var body: some View {
        TimelineView(.periodic(from: .now, by: 60)) { context in
            let presentation = ResetsPresentation(
                resets: resets,
                now: context.date,
                warningInterval: warningInterval
            )

            if presentation.isExpiringSoon {
                rowContent(presentation)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .frame(maxWidth: .infinity, minHeight: 28)
                    .background(
                        UsagePalette.critical.opacity(
                            reduceTransparency ? 0.22 : 0.14
                        ),
                        in: .rect(cornerRadius: 10)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 10)
                            .strokeBorder(
                                UsagePalette.critical.opacity(0.45),
                                lineWidth: 0.75
                            )
                    )
                    .padding(.horizontal, 10)
                    .padding(.bottom, 8)
                    .contentShape(Rectangle())
                    .help(presentation.helpText)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("Usage limit resets")
                    .accessibilityValue(presentation.accessibilityValue)
            } else {
                rowContent(presentation)
                    .frame(maxWidth: .infinity, minHeight: 24)
                    .padding(.horizontal, 14)
                    .padding(.bottom, 8)
                    .contentShape(Rectangle())
                    .help(presentation.helpText)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("Usage limit resets")
                    .accessibilityValue(presentation.accessibilityValue)
            }
        }
    }

    private func rowContent(_ presentation: ResetsPresentation) -> some View {
        let urgent = presentation.isExpiringSoon
        return HStack(spacing: 7) {
            Image(
                systemName: urgent
                    ? "exclamationmark.circle.fill"
                    : "arrow.counterclockwise"
            )
            .symbolRenderingMode(.hierarchical)
            .foregroundStyle(
                urgent ? AnyShapeStyle(UsagePalette.critical) : AnyShapeStyle(.tertiary)
            )
            .frame(width: 14, height: 14)

            Text("Resets")
                .fontWeight(urgent ? .semibold : .regular)
                .foregroundStyle(
                    urgent ? AnyShapeStyle(UsagePalette.critical) : AnyShapeStyle(.secondary)
                )

            Spacer(minLength: 8)

            HStack(spacing: 4) {
                Text(presentation.valueText)
                    .fontWeight(urgent ? .semibold : .medium)
                    .foregroundStyle(
                        urgent ? AnyShapeStyle(UsagePalette.critical) : AnyShapeStyle(.primary)
                    )
                if let expiry = presentation.expiryText {
                    Text("·")
                        .foregroundStyle(
                            urgent
                                ? AnyShapeStyle(UsagePalette.critical.opacity(0.65))
                                : AnyShapeStyle(.tertiary)
                        )
                    Text(expiry)
                        .fontWeight(urgent ? .medium : .regular)
                        .foregroundStyle(
                            urgent
                                ? AnyShapeStyle(UsagePalette.critical)
                                : AnyShapeStyle(.secondary)
                        )
                }
            }
            .monospacedDigit()
            .lineLimit(1)
            .minimumScaleFactor(0.75)
        }
        .font(.caption)
    }
}

private struct QuotaGrid: View {
    let windows: [QuotaWindow]
    let measuredAt: Date
    let displayMode: UsageDisplayMode

    var body: some View {
        VStack(spacing: 0) {
            ForEach(Array(rows.enumerated()), id: \.offset) { rowIndex, row in
                HStack(spacing: 0) {
                    ForEach(Array(row.enumerated()), id: \.element.id) { columnIndex, window in
                        QuotaTile(
                            window: window,
                            measuredAt: measuredAt,
                            displayMode: displayMode
                        )

                        if columnIndex == 0, row.count == 2 {
                            Color(nsColor: .separatorColor)
                                .opacity(0.42)
                                .frame(width: 0.5, height: 48)
                        }
                    }
                }

                if rowIndex < rows.count - 1 {
                    Color(nsColor: .separatorColor)
                        .opacity(0.42)
                        .frame(height: 0.5)
                        .padding(.horizontal, 6)
                }
            }
        }
    }

    private var rows: [[QuotaWindow]] {
        stride(from: 0, to: windows.count, by: 2).map { index in
            Array(windows[index..<min(index + 2, windows.count)])
        }
    }
}

private struct QuotaTile: View {
    let window: QuotaWindow
    let measuredAt: Date
    let displayMode: UsageDisplayMode

    var body: some View {
        TimelineView(.periodic(from: .now, by: 60)) { context in
            let timing = QuotaTimingPresentation(
                window: window,
                measuredAt: measuredAt,
                now: context.date
            )
            VStack(alignment: .leading, spacing: 5) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(window.kind.title)
                        .font(.caption.weight(.medium))
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    HStack(alignment: .firstTextBaseline, spacing: 3) {
                        Text(percentText)
                            .font(.title3.monospacedDigit().weight(.semibold))
                            .foregroundStyle(valueTint)
                        Text(displayMode.valueSuffix)
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(.secondary)
                    }
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                }

                GeometryReader { geometry in
                    ZStack(alignment: .leading) {
                        Capsule()
                            .fill(.primary.opacity(0.1))
                        Capsule()
                            .fill(progressTint)
                            .frame(
                                width: geometry.size.width *
                                    displayMode.renderedFraction(
                                        from: window.usedPercent
                                    )
                            )
                    }
                }
                .frame(height: 4)
                .accessibilityHidden(true)

                if let text = timing.text, let compactText = timing.compactText {
                    HStack(spacing: 5) {
                        if timing.isAtRisk {
                            Image(systemName: "hourglass")
                                .foregroundStyle(UsagePalette.warning)
                        } else {
                            Image(systemName: "clock")
                                .foregroundStyle(.tertiary)
                        }
                        ViewThatFits(in: .horizontal) {
                            Text(text)
                            Text(compactText)
                        }
                        .foregroundStyle(.secondary)
                    }
                    .font(.caption2)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .frame(maxWidth: .infinity, minHeight: 60, alignment: .topLeading)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(window.kind.title)
            .accessibilityValue(accessibilityValue(timing))
        }
    }

    private var percentText: String {
        let value = displayMode.displayedPercent(from: window.usedPercent)
        if value.rounded() == value {
            return "\(Int(value))%"
        }
        return "\(value.formatted(.number.precision(.fractionLength(1))))%"
    }

    private var valueTint: Color {
        switch window.usedPercent {
        case 85...: UsagePalette.critical
        case 60..<85: UsagePalette.warning
        default: Color(nsColor: .labelColor)
        }
    }

    private var progressTint: Color {
        switch window.usedPercent {
        case 85...: UsagePalette.critical
        case 60..<85: UsagePalette.warning
        default: UsagePalette.normalUsage
        }
    }

    private func accessibilityValue(_ timing: QuotaTimingPresentation) -> String {
        let usage = "\(percentText) \(displayMode.valueSuffix)"
        guard let timingText = timing.accessibilityText else {
            return usage
        }
        return "\(usage), \(timingText)"
    }
}

private struct ProviderStatusRow: View {
    let message: String
    var systemImage: String?
    var showsProgress = false

    var body: some View {
        HStack(spacing: 8) {
            if showsProgress {
                ProgressView()
                    .controlSize(.small)
                    .frame(width: 14, height: 14)
            } else if let systemImage {
                Image(systemName: systemImage)
                    .symbolRenderingMode(.hierarchical)
                    .foregroundStyle(.tertiary)
                    .frame(width: 14, height: 14)
            }

            Text(message)
                .foregroundStyle(.secondary)
        }
        .font(.caption)
        .frame(maxWidth: .infinity, minHeight: 32, alignment: .leading)
        .padding(.horizontal, 14)
        .padding(.bottom, 10)
    }
}

private struct FailureRow: View {
    let failure: ProviderFailure

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: symbol)
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(failureTint)
                .frame(width: 14, height: 14)

            VStack(alignment: .leading, spacing: 4) {
                Text(failure.message)
                    .foregroundStyle(failureTint)
                    .fixedSize(horizontal: false, vertical: true)

                if let retryAt = failure.retryAt {
                    HStack(spacing: 3) {
                        Text("Retry")
                        Text(retryAt, style: .relative)
                    }
                    .foregroundStyle(.tertiary)
                }
            }
        }
        .font(.caption)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var failureTint: Color {
        failure.kind == .authentication
            ? Color(nsColor: .secondaryLabelColor)
            : UsagePalette.warning
    }

    private var symbol: String {
        switch failure.kind {
        case .authentication:
            "person.crop.circle.badge.exclamationmark"
        case .rateLimited:
            "hourglass"
        case .transient, .invalidResponse, .storage:
            "exclamationmark.triangle"
        }
    }
}
