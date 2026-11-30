import Foundation

struct TokenHarborCredential: Equatable, Sendable {
    enum Source: Equatable, Sendable {
        case environment
        case tokenHarbor
        case claudeCodeSettings
    }

    let apiKey: String
    let source: Source
}

/// Finds a Token Harbor key another tool on this Mac already uses. AI Usage
/// never asks for the key itself.
struct TokenHarborAuthStore: Sendable {
    static let configPath = "~/.tokenharbor/config.json"
    static let environmentName = "TOKENHARBOR_API_KEY"

    let environment: EnvironmentReading
    let files: TextFileAccessing

    init(
        environment: EnvironmentReading = ProcessEnvironmentReader(),
        files: TextFileAccessing = LocalTextFileAccessor()
    ) {
        self.environment = environment
        self.files = files
    }

    func loadCredential() -> TokenHarborCredential? {
        if let key = Self.nonEmpty(environment.value(for: Self.environmentName)) {
            return TokenHarborCredential(apiKey: key, source: .environment)
        }
        return loadTokenHarborConfig() ?? loadClaudeCodeSettings()
    }

    /// The key `tokenharbor connect` saved.
    func loadTokenHarborConfig() -> TokenHarborCredential? {
        guard let root = jsonObject(at: Self.configPath),
              let key = Self.nonEmpty(ProviderParsing.string(root["key"])) else {
            return nil
        }
        return TokenHarborCredential(apiKey: key, source: .tokenHarbor)
    }

    /// Claude Code pointed at Token Harbor through `env.ANTHROPIC_BASE_URL`
    /// and `env.ANTHROPIC_AUTH_TOKEN`, the setup Token Harbor documents.
    func loadClaudeCodeSettings() -> TokenHarborCredential? {
        for path in claudeSettingsPaths() {
            guard let root = jsonObject(at: path),
                  let env = root["env"] as? [String: Any],
                  Self.isTokenHarborURL(ProviderParsing.string(env["ANTHROPIC_BASE_URL"])),
                  let key = Self.nonEmpty(
                      ProviderParsing.string(env["ANTHROPIC_AUTH_TOKEN"])
                          ?? ProviderParsing.string(env["ANTHROPIC_API_KEY"])
                  ) else {
                continue
            }
            return TokenHarborCredential(apiKey: key, source: .claudeCodeSettings)
        }
        return nil
    }

    static func isTokenHarborURL(_ value: String?) -> Bool {
        guard let value,
              let host = URL(string: value.trimmingCharacters(
                  in: .whitespacesAndNewlines
              ))?.host?.lowercased() else {
            return false
        }
        return host == "tokenharbor.ai" || host.hasSuffix(".tokenharbor.ai")
    }

    private func claudeSettingsPaths() -> [String] {
        let override = environment.value(for: "CLAUDE_CONFIG_DIR")?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        var directories: [String] = []
        if let override, !override.isEmpty {
            directories.append(override)
        }
        directories.append("~/.claude")
        return directories.map { "\($0)/settings.json" }
    }

    private func jsonObject(at path: String) -> [String: Any]? {
        guard files.exists(path),
              let text = try? files.readText(path),
              let data = text.data(using: .utf8) else {
            return nil
        }
        return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
    }

    private static func nonEmpty(_ value: String?) -> String? {
        guard let value = value?.trimmingCharacters(in: .whitespacesAndNewlines),
              !value.isEmpty else {
            return nil
        }
        return value
    }
}
