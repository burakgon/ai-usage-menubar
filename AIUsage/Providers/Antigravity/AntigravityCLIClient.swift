import Foundation

enum AntigravityCLIOutcome: Equatable, Sendable {
    /// `agy` is not installed or is older than 1.5.22.
    case unavailable
    /// `agy` supports `usage` but reports that the account is not signed in.
    case signedOut
    case snapshot(ProviderSnapshot)
    case failure(ProviderFailure)
}

struct AntigravityCLIClient: Sendable {
    var runner: any ProcessRunning = SystemProcessRunner()
    var findExecutable: @Sendable () -> String? = { AntigravityCLIClient.installedExecutable() }

    func snapshot(planName: String? = nil, now: Date) async -> AntigravityCLIOutcome {
        let client = self
        return await Task.detached(priority: .utility) {
            client.readSnapshot(planName: planName, now: now)
        }.value
    }

    func readSnapshot(planName: String? = nil, now: Date) -> AntigravityCLIOutcome {
        guard let executable = findExecutable(),
              supportsUsage(executable)
        else {
            return .unavailable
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
            return .failure(Self.readFailed)
        }
        guard result.succeeded else {
            if Self.isSignedOut(stderr: result.stderr, stdout: result.stdout) {
                return .signedOut
            }
            return .failure(Self.readFailed)
        }
        if let snapshot = AntigravityUsageMapper.cliSummary(
            Data(result.stdout.utf8),
            planName: planName,
            now: now
        ) {
            return .snapshot(snapshot)
        }
        if Self.isSignedOut(stderr: result.stderr, stdout: result.stdout) {
            return .signedOut
        }
        return .failure(ProviderFailure(
            .invalidResponse,
            "Antigravity CLI returned no usable quota."
        ))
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
        return Self.supportsUsageVersion(result.stdout)
    }

    /// Antigravity CLI added the `usage` subcommand in 1.5.22.
    static func supportsUsageVersion(_ rawOutput: String) -> Bool {
        let tokens = rawOutput
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .split(whereSeparator: \.isWhitespace)
        for token in tokens {
            let cleaned = (token.hasPrefix("v") || token.hasPrefix("V"))
                ? token.dropFirst()
                : token[...]
            guard cleaned.first?.isNumber == true else { continue }
            let coreEnd = cleaned.firstIndex { $0 == "-" || $0 == "+" } ?? cleaned.endIndex
            let rawParts = cleaned[..<coreEnd].split(separator: ".")
            let parts = rawParts.compactMap { Int($0) }
            guard rawParts.count >= 2, parts.count == rawParts.count else { continue }
            let version = (parts[0], parts[1], parts.count >= 3 ? parts[2] : 0)
            return version >= (1, 5, 22)
        }
        return false
    }

    private static func isSignedOut(stderr: String, stdout: String) -> Bool {
        let output = "\(stderr)\n\(stdout)".lowercased()
        return output.contains("please sign in")
            || output.contains("not signed in")
            || output.contains("not logged in")
            || output.contains("sign in to view")
            || output.contains("run `agy login`")
            || output.contains("run agy login")
    }

    private static let readFailed = ProviderFailure(
        .transient,
        "Antigravity CLI couldn't read quota. Run `agy usage` in Terminal to check."
    )

    private static func installedExecutable() -> String? {
        let defaultPath = expandHome("~/.local/bin/agy")
        if isExecutable(defaultPath) { return defaultPath }

        let searchPaths = [
            LoginShellEnvironment.shared.value(for: "PATH"),
            ProcessInfo.processInfo.environment["PATH"]
        ]
        for searchPath in searchPaths {
            guard let searchPath, !searchPath.isEmpty else { continue }
            for directory in searchPath.split(separator: ":") {
                let absolutePath = expandHome(String(directory))
                guard absolutePath.hasPrefix("/") else { continue }
                let candidate = URL(fileURLWithPath: absolutePath)
                    .appendingPathComponent("agy").path
                if isExecutable(candidate) { return candidate }
            }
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
