import Foundation

enum TokenHarborUsageMapper {
    private static let weekLength: TimeInterval = 7 * 86_400

    /// A Pass has its own allowance; without one, the free models' weekly
    /// allowance is the limit that applies.
    static func map(response: HTTPResponse, now: Date) throws -> ProviderSnapshot {
        guard (200..<300).contains(response.statusCode) else {
            throw ProviderFailure(
                response.statusCode >= 500 ? .transient : .invalidResponse,
                "Token Harbor usage request failed (\(response.statusCode))."
            )
        }
        let body = try ProviderParsing.object(from: response.body)
        let onPlan = body["on_plan"] as? Bool == true
        var used = ProviderParsing.double(body[onPlan ? "plan_used_pct" : "used_pct"])
        if used == nil, body[onPlan ? "plan_exhausted" : "exhausted"] as? Bool == true {
            used = 100
        }
        guard let used else {
            throw ProviderFailure(.invalidResponse, "Token Harbor usage response changed.")
        }
        let reset = ProviderParsing.date(body["reset_at"])

        return ProviderSnapshot(
            provider: .tokenHarbor,
            planName: onPlan
                ? ProviderParsing.string(body["plan_name"])
                : "Pay as you go",
            windows: [
                QuotaWindow(
                    kind: .weekly,
                    usedPercent: min(max(used, 0), 100),
                    resetsAt: reset,
                    startsAt: ProviderParsing.date(body["period_started_at"]) ??
                        ProviderParsing.windowStart(endingAt: reset, length: weekLength)
                )
            ],
            fetchedAt: now
        )
    }
}
