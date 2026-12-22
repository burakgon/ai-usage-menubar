import Foundation

enum VibeUsageMapper {
    /// The plan name from `billing/subscription`, kept as Mistral writes it
    /// unless it arrives in one case, where title case reads better.
    static func planName(_ response: HTTPResponse) -> String? {
        guard (200..<300).contains(response.statusCode),
              let body = try? ProviderParsing.object(from: response.body),
              let name = ProviderParsing.string(body["plan_name"])?
                  .trimmingCharacters(in: .whitespacesAndNewlines),
              !name.isEmpty else {
            return nil
        }
        let letters = name.filter(\.isLetter)
        guard !letters.isEmpty else { return name }
        let isSingleCase = letters.allSatisfy(\.isUppercase)
            || letters.allSatisfy(\.isLowercase)
        return isSingleCase ? ProviderParsing.titleCaseIdentifier(name) : name
    }

    /// The monthly Vibe Code budget. A `403` on the budget endpoint means the
    /// member lacks the usage permission, not a rejected login, so it maps to
    /// no window rather than a failure.
    static func map(
        subscription: HTTPResponse,
        budget: HTTPResponse,
        now: Date
    ) throws -> ProviderSnapshot {
        guard (200..<300).contains(budget.statusCode) || budget.statusCode == 403 else {
            throw ProviderFailure(
                budget.statusCode >= 500 ? .transient : .invalidResponse,
                "Mistral usage request failed (\(budget.statusCode))."
            )
        }

        var windows: [QuotaWindow] = []
        if (200..<300).contains(budget.statusCode) {
            let body = try ProviderParsing.object(from: budget.body)
            if let value = body["vibe_budget"], !(value is NSNull),
               ProviderParsing.object(value) == nil {
                throw ProviderFailure(
                    .invalidResponse,
                    "Mistral usage response changed."
                )
            }
            if let budget = ProviderParsing.object(body["vibe_budget"]),
               let usedPercent = ProviderParsing.double(budget["usage_percentage"]) {
                let reset = ProviderParsing.date(budget["reset_at"])
                windows.append(QuotaWindow(
                    kind: .monthly,
                    usedPercent: min(max(usedPercent, 0), 100),
                    resetsAt: reset,
                    startsAt: ProviderParsing.monthStart(endingAt: reset)
                ))
            }
        }

        return ProviderSnapshot(
            provider: .vibe,
            planName: planName(subscription),
            windows: windows,
            fetchedAt: now
        )
    }
}
