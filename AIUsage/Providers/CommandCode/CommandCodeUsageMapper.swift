import Foundation

enum CommandCodeUsageMapper {
    private static let windows: [(key: String, kind: QuotaKind, length: TimeInterval)] = [
        ("fiveHour", .session, 5 * 3_600),
        ("weekly", .weekly, 7 * 86_400)
    ]

    /// The organization from `whoami`, so a team member reads the team's
    /// limits. `nil` for a personal account.
    static func organizationID(_ response: HTTPResponse) -> String? {
        guard (200..<300).contains(response.statusCode),
              let body = try? ProviderParsing.object(from: response.body),
              let organization = ProviderParsing.object(body["org"]) else {
            return nil
        }
        return ProviderParsing.string(organization["id"])
    }

    static func map(response: HTTPResponse, now: Date) throws -> ProviderSnapshot {
        guard (200..<300).contains(response.statusCode) else {
            throw ProviderFailure(
                response.statusCode >= 500 ? .transient : .invalidResponse,
                "Command Code usage request failed (\(response.statusCode))."
            )
        }
        let body = try ProviderParsing.object(from: response.body)
        if let value = body["windowLimits"], !(value is NSNull),
           ProviderParsing.object(value) == nil {
            throw ProviderFailure(.invalidResponse, "Command Code usage response changed.")
        }
        let limits = ProviderParsing.object(body["windowLimits"])
        let credits = ProviderParsing.object(body["credits"])

        return ProviderSnapshot(
            provider: .commandCode,
            planName: ProviderParsing.string(credits?["planId"])
                .map(ProviderParsing.titleCaseIdentifier),
            windows: windows.compactMap { window(limits?[$0.key], kind: $0.kind, length: $0.length) },
            fetchedAt: now
        )
    }

    /// A rolling limit measured in usage spent against its cap.
    private static func window(
        _ value: Any?,
        kind: QuotaKind,
        length: TimeInterval
    ) -> QuotaWindow? {
        guard let limit = ProviderParsing.object(value),
              let used = ProviderParsing.double(limit["used"]),
              let cap = ProviderParsing.double(limit["cap"]),
              cap > 0 else {
            return nil
        }
        let reset = ProviderParsing.date(limit["resetAt"])
        return QuotaWindow(
            kind: kind,
            usedPercent: min(max(used / cap * 100, 0), 100),
            resetsAt: reset,
            startsAt: ProviderParsing.windowStart(endingAt: reset, length: length)
        )
    }
}
