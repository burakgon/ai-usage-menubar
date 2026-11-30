import Foundation

/// Finds the API key the Command Code CLI saved with `cmd login`. AI Usage
/// never asks for the key itself.
struct CommandCodeAuthStore: Sendable {
    static let authPath = "~/.commandcode/auth.json"
    static let environmentName = "COMMAND_CODE_API_KEY"

    let environment: EnvironmentReading
    let files: TextFileAccessing

    init(
        environment: EnvironmentReading = ProcessEnvironmentReader(),
        files: TextFileAccessing = LocalTextFileAccessor()
    ) {
        self.environment = environment
        self.files = files
    }

    /// `COMMAND_CODE_API_KEY` overrides the saved login, as it does for the CLI.
    func loadAPIKey() -> String? {
        if let key = Self.nonEmpty(environment.value(for: Self.environmentName)) {
            return key
        }
        guard files.exists(Self.authPath),
              let text = try? files.readText(Self.authPath),
              let data = text.data(using: .utf8),
              let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        else {
            return nil
        }
        return Self.nonEmpty(ProviderParsing.string(root["apiKey"]))
    }

    private static func nonEmpty(_ value: String?) -> String? {
        guard let value = value?.trimmingCharacters(in: .whitespacesAndNewlines),
              !value.isEmpty else {
            return nil
        }
        return value
    }
}
