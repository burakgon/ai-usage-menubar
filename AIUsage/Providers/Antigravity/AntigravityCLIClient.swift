import Foundation

struct AntigravityCLIClient: Sendable {
    var runner: any ProcessRunning = SystemProcessRunner()
    var findExecutable: @Sendable () -> String? = { AntigravityCLIClient.installedExecutable() }

    func snapshot(now: Date) throws -> ProviderSnapshot? {
        guard let executable = findExecutable(),
              supportsUsage(executable)
        else {
            return nil
        }
        let result: ProcessResult
        do {
            result = try runner.run(
                executable: executable,
                arguments: ["--log-file", "/dev/null", "usage", "--json"],
                environment: [:],
                timeout: 15
            )
        } catch {
            throw Self.unavailable
        }
        guard result.succeeded else { throw Self.unavailable }
        guard let snapshot = AntigravityUsageMapper.cliSummary(Data(result.stdout.utf8), now: now) else {
            throw ProviderFailure(.invalidResponse, "Antigravity CLI returned no usable quota.")
        }
        return snapshot
    }

    private func supportsUsage(_ executable: String) -> Bool {
        guard let result = try? runner.run(
            executable: executable,
            arguments: ["--version"],
            environment: [:],
            timeout: 3
        ), result.succeeded else {
            return false
        }
        // Antigravity CLI added the usage subcommand in 1.5.22.
        let version = result.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
        return version.first?.isNumber == true &&
            version.compare("1.5.22", options: .numeric) != .orderedAscending
    }

    private static let unavailable = ProviderFailure(
        .transient,
        "Antigravity CLI couldn't read quota. Run agy usage in Terminal to check."
    )

    private static func installedExecutable() -> String? {
        let defaultPath = expandHome("~/.local/bin/agy")
        if isExecutable(defaultPath) { return defaultPath }

        let searchPath = LoginShellEnvironment.shared.value(for: "PATH")
            ?? ProcessInfo.processInfo.environment["PATH"] ?? ""
        for directory in searchPath.split(separator: ":") {
            let absolutePath = expandHome(String(directory))
            guard absolutePath.hasPrefix("/") else { continue }
            let candidate = URL(fileURLWithPath: absolutePath).appendingPathComponent("agy").path
            if isExecutable(candidate) { return candidate }
        }
        return nil
    }

    private static func isExecutable(_ path: String) -> Bool {
        let files = FileManager.default
        var isDirectory = ObjCBool(false)
        return files.fileExists(atPath: path, isDirectory: &isDirectory) &&
            !isDirectory.boolValue && files.isExecutableFile(atPath: path)
    }
}
