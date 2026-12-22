import Foundation

/// Finds the Mistral API key Vibe already holds. AI Usage never asks for the
/// key itself: it reuses the one Vibe resolves for its own billing reads, in
/// the same order — the environment, `$VIBE_HOME/.env`, then the OS keyring.
struct VibeAuthStore: Sendable {
    static let environmentName = "MISTRAL_API_KEY"
    static let homeEnvironmentName = "VIBE_HOME"
    static let defaultHomePath = "~/.vibe"
    static let keychainService = "ai.mistral.vibe"
    static let legacyKeychainServices = ["vibe"]

    let environment: EnvironmentReading
    let files: TextFileAccessing
    let keychain: KeychainAccessing

    init(
        environment: EnvironmentReading = ProcessEnvironmentReader(),
        files: TextFileAccessing = LocalTextFileAccessor(),
        keychain: KeychainAccessing = SecurityKeychainAccessor()
    ) {
        self.environment = environment
        self.files = files
        self.keychain = keychain
    }

    /// `MISTRAL_API_KEY` overrides the saved copies, as it does for Vibe.
    func loadAPIKey() -> String? {
        if let key = Self.nonEmpty(environment.value(for: Self.environmentName)) {
            return key
        }
        if let key = loadEnvFileKey() {
            return key
        }
        for service in [Self.keychainService] + Self.legacyKeychainServices {
            guard let value = try? keychain.readGenericPassword(service: service),
                  let key = Self.nonEmpty(value) else {
                continue
            }
            return key
        }
        return nil
    }

    /// The key in `$VIBE_HOME/.env`, the dotenv file Vibe loads on startup.
    private func loadEnvFileKey() -> String? {
        let home = Self.nonEmpty(environment.value(for: Self.homeEnvironmentName))
            ?? Self.defaultHomePath
        let path = home.hasSuffix("/") ? home + ".env" : home + "/.env"
        guard files.exists(path),
              let text = try? files.readText(path) else {
            return nil
        }
        return Self.dotenvValue(named: Self.environmentName, in: text)
    }

    /// A dotenv `NAME=value` line, with an optional `export` prefix,
    /// full-line or inline comments, or quotes around the value.
    static func dotenvValue(named name: String, in text: String) -> String? {
        for rawLine in text.split(separator: "\n") {
            var line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            if line.hasPrefix("#") { continue }
            if line.hasPrefix("export ") {
                line = String(line.dropFirst("export ".count))
                    .trimmingCharacters(in: .whitespacesAndNewlines)
            }
            guard let separator = line.firstIndex(of: "=") else { continue }
            let key = line[..<separator].trimmingCharacters(in: .whitespaces)
            guard key == name else { continue }
            let rawValue = line[line.index(after: separator)...]
                .trimmingCharacters(in: .whitespacesAndNewlines)

            // A quoted value ends at its closing quote; anything after it,
            // such as an inline comment, is not part of the value.
            if let quote = rawValue.first, quote == "\"" || quote == "'" {
                let rest = rawValue.dropFirst()
                guard let closing = rest.firstIndex(of: quote) else { return nil }
                return nonEmpty(String(rest[..<closing]))
            }

            // An unquoted value ends at an inline comment.
            var value = rawValue
            if let comment = value.range(of: #"\s+#"#, options: .regularExpression) {
                value = String(value[..<comment.lowerBound])
                    .trimmingCharacters(in: .whitespacesAndNewlines)
            }
            return nonEmpty(value)
        }
        return nil
    }

    private static func nonEmpty(_ value: String?) -> String? {
        guard let value = value?.trimmingCharacters(in: .whitespacesAndNewlines),
              !value.isEmpty else {
            return nil
        }
        return value
    }
}
