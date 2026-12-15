import Darwin
import Foundation

/// Finder's PATH often omits Homebrew. Look for both desktop and standalone
/// installs, keeping an explicit executable override authoritative.
enum CodexRuntime {
    static func candidates(
        userDefaults: UserDefaults = .standard,
        environment: [String: String] = ProcessInfo.processInfo.environment,
        fileManager: FileManager = .default
    ) throws -> [URL] {
        var searched: [String] = []
        func executable(_ path: String) -> URL? {
            if !searched.contains(path) { searched.append(path) }
            guard fileManager.isExecutableFile(atPath: path) else { return nil }
            let url = URL(fileURLWithPath: path).standardizedFileURL
            return url.hasDirectoryPath ? nil : url
        }

        if let override = userDefaults.string(forKey: CodexAppServerClient.executableOverrideDefaultsKey),
           !override.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
           let url = executable((override as NSString).expandingTildeInPath) {
            return [url]
        }

        var urls: [URL] = []
        for app in ["ChatGPT", "Codex"] {
            let resources = "/Applications/\(app).app/Contents/Resources"
            for path in ["\(resources)/codex-cli/bin/codex", "\(resources)/codex"] {
                if let url = executable(path) { urls.append(url) }
            }
        }

        // Only consider the codex that an absolute PATH lookup would run.
        for directory in (environment["PATH"] ?? "").split(separator: ":") where directory.hasPrefix("/") {
            let path = URL(fileURLWithPath: String(directory)).appendingPathComponent("codex").path
            if let url = executable(path) {
                urls.append(url)
                break
            }
        }

        for path in [
            "/opt/homebrew/bin/codex", "/usr/local/bin/codex", "/usr/bin/codex",
            "~/.local/bin/codex", "~/.codex/bin/codex"
        ] {
            if let url = executable((path as NSString).expandingTildeInPath) { urls.append(url) }
        }

        guard !urls.isEmpty else { throw CodexAppServerError.executableNotFound(searchedPaths: searched) }
        var seen = Set<URL>()
        return urls.filter { seen.insert($0.resolvingSymlinksInPath()).inserted }
    }

    /// Probe concurrently so an unresponsive wrapper costs at most one timeout.
    /// Stable sorting preserves the bundled preference for equal versions.
    static func newestFirst(_ urls: [URL], environment: [String: String]) async -> [URL] {
        guard urls.count > 1 else { return urls }
        return await withTaskGroup(of: (URL, String).self) { group in
            for url in urls {
                group.addTask { (url, await version(of: url, environment: environment) ?? "") }
            }
            var versions: [URL: String] = [:]
            for await (url, version) in group { versions[url] = version }
            return urls.sorted {
                versions[$0, default: ""].compare(versions[$1, default: ""], options: .numeric) == .orderedDescending
            }
        }
    }

    private static func version(of url: URL, environment: [String: String]) async -> String? {
        let process = Process()
        let output = Pipe()
        process.executableURL = url
        process.arguments = ["--version"]
        process.environment = environment
        process.standardInput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        process.standardOutput = output
        do {
            try process.run()
            defer { if process.isRunning { process.terminate() } }
            let deadline = ContinuousClock.now + .seconds(2)
            while process.isRunning {
                guard ContinuousClock.now < deadline else { return nil }
                try await Task.sleep(for: .milliseconds(20))
            }
            // A wrapper may exit leaving another process holding stdout open.
            let handle = output.fileHandleForReading
            guard process.terminationStatus == 0,
                  fcntl(handle.fileDescriptor, F_SETFL, O_NONBLOCK) == 0,
                  let data = try handle.read(upToCount: 256),
                  let text = String(data: data, encoding: .utf8),
                  let match = text.firstMatch(of: #/^(?:codex(?:-cli)?\s+)?v?([0-9]+(?:\.[0-9]+)+)/#)
            else { return nil }
            return String(match.1)
        } catch {
            return nil
        }
    }
}
