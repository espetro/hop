import AppKit
import Foundation
import HopCore

/// One agent harness Hop can register its MCP server with: where the harness
/// lives, the file its MCP servers are kept in, and how to detect an install.
/// The shape follows Lilo's `HarnessDefinition`/`AgentClientConfig` — the
/// catalog is small and hardcoded because every row is a different file
/// format, and a JSON catalog would buy nothing a `switch` does not.
struct AgentHarness: Identifiable {
    enum Kind: Equatable {
        /// `claude mcp add --scope user` owns the file; Hop only shells out.
        case claudeCLI
        /// A JSON file with an `mcpServers`-shaped top-level key.
        case json(path: String, key: String, entry: Entry)
        /// A `[mcp_servers.<name>]` table appended to a TOML file.
        case toml(path: String)
    }

    /// The server object a JSON client wants under Hop's name.
    enum Entry: Equatable {
        /// `{"command": ..., "args": [...]}`
        case commandArgs
        /// `{"type": "local", "command": [...]}` — OpenCode's shape.
        case localCommand
    }

    struct Detect: Equatable {
        var bundleID: String?
        /// Looked up in ~/.local/bin, binaryExtra and the Homebrew prefixes.
        var binary: String?
        var binaryExtra: [String] = []
        /// Folders the tool leaves in the home, for an install elsewhere.
        var folders: [String] = []
    }

    let id: String
    let name: String
    let kind: Kind
    let detect: Detect
    /// The English line shown once the server is registered.
    let addedNote: String
}

/// What the settings page can say about one harness.
enum AgentHarnessStatus: Equatable {
    case notInstalled
    case notConnected
    /// Registered and pointing at this Hop's hopctl.
    case connected
    /// The config file exists but is not strict JSON/TOML Hop can merge —
    /// the page offers the snippet to paste by hand instead.
    case needsManual
}

/// Detection and zeroconf registration of `hopctl mcp` with the agents
/// people actually run — the Lilo pattern: the app writes the client's own
/// configuration file so "use Hop from Claude" is one click, not a doc.
enum AgentHarnessSetup {
    /// hopctl ships inside the bundle, signed with the app it drives.
    static var hopctlPath: String {
        Bundle.main.bundleURL.appendingPathComponent("Contents/MacOS/hopctl").path
    }

    static let serverName = "hop"

    static let all: [AgentHarness] = [
        AgentHarness(id: "claudeCode", name: "Claude Code",
                     kind: .claudeCLI,
                     detect: AgentHarness.Detect(bundleID: nil, binary: "claude",
                                    binaryExtra: [".claude/local/claude"], folders: [".claude"]),
                     addedNote: "added to Claude Code"),
        AgentHarness(id: "claudeDesktop", name: "Claude Desktop",
                     kind: .json(path: "Library/Application Support/Claude/claude_desktop_config.json",
                                 key: "mcpServers", entry: .commandArgs),
                     detect: AgentHarness.Detect(bundleID: "com.anthropic.claudefordesktop"),
                     addedNote: "added to Claude Desktop — quit and reopen it to load"),
        AgentHarness(id: "codex", name: "Codex",
                     kind: .toml(path: ".codex/config.toml"),
                     detect: AgentHarness.Detect(bundleID: "com.openai.codex", binary: "codex", folders: [".codex"]),
                     addedNote: "added to Codex"),
        AgentHarness(id: "cursor", name: "Cursor",
                     kind: .json(path: ".cursor/mcp.json", key: "mcpServers", entry: .commandArgs),
                     detect: AgentHarness.Detect(bundleID: "com.todesktop.230313mzl4w4u92"),
                     addedNote: "added to Cursor"),
        AgentHarness(id: "zed", name: "Zed",
                     kind: .json(path: ".config/zed/settings.json", key: "context_servers", entry: .commandArgs),
                     detect: AgentHarness.Detect(bundleID: "dev.zed.Zed", binary: "zed", folders: [".config/zed"]),
                     addedNote: "added to Zed"),
        AgentHarness(id: "vscode", name: "VS Code",
                     kind: .json(path: ".copilot/mcp-config.json", key: "mcpServers", entry: .commandArgs),
                     detect: AgentHarness.Detect(bundleID: "com.microsoft.VSCode", binary: "code", folders: [".vscode"]),
                     addedNote: "added to VS Code"),
        AgentHarness(id: "opencode", name: "OpenCode",
                     kind: .json(path: ".config/opencode/opencode.json", key: "mcp", entry: .localCommand),
                     detect: AgentHarness.Detect(binary: "opencode", binaryExtra: [".opencode/bin/opencode"],
                                    folders: [".config/opencode"]),
                     addedNote: "added to OpenCode"),
        AgentHarness(id: "gemini", name: "Gemini CLI",
                     kind: .json(path: ".gemini/settings.json", key: "mcpServers", entry: .commandArgs),
                     detect: AgentHarness.Detect(binary: "gemini", folders: [".gemini"]),
                     addedNote: "added to Gemini CLI"),
    ]

    // MARK: - Detection

    /// The home the configs are read from and written to.
    static var home: URL { FileManager.default.homeDirectoryForCurrentUser }

    static func isInstalled(_ harness: AgentHarness) -> Bool {
        let workspace = NSWorkspace.shared
        if let id = harness.detect.bundleID,
           workspace.urlForApplication(withBundleIdentifier: id) != nil { return true }
        if let binary = harness.detect.binary,
           findBinary(binary, extra: harness.detect.binaryExtra) != nil { return true }
        return harness.detect.folders.contains {
            FileManager.default.fileExists(atPath: home.appendingPathComponent($0).path)
        }
    }

    /// The command-line tool's path, or nil: ~/.local/bin first (where Hop's
    /// own installer puts things), then the harness's own spots, then the
    /// Homebrew prefixes — a Finder-launched app has no login-shell PATH.
    static func findBinary(_ name: String, extra: [String] = []) -> String? {
        ([home.appendingPathComponent(".local/bin/\(name)").path]
            + extra.map { home.appendingPathComponent($0).path }
            + ["/opt/homebrew/bin/\(name)", "/usr/local/bin/\(name)"])
            .first(where: { FileManager.default.isExecutableFile(atPath: $0) })
    }

    /// What the page shows for one harness.
    static func status(of harness: AgentHarness) -> AgentHarnessStatus {
        guard isInstalled(harness) else { return .notInstalled }
        switch harness.kind {
        case .claudeCLI:
            return findBinary(harness.detect.binary ?? "", extra: harness.detect.binaryExtra) == nil
                ? .needsManual : .notConnected
        case .json(let path, let key, _):
            let url = home.appendingPathComponent(path)
            guard FileManager.default.fileExists(atPath: url.path) else { return .notConnected }
            guard let data = try? Data(contentsOf: url),
                  let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
            else { return .needsManual }
            let servers = root[key] as? [String: Any]
            guard let entry = servers?[serverName] as? [String: Any] else { return .notConnected }
            return entry["command"] as? String == hopctlPath ? .connected : .notConnected
        case .toml(let path):
            let url = home.appendingPathComponent(path)
            guard FileManager.default.fileExists(atPath: url.path),
                  let text = try? String(contentsOf: url, encoding: .utf8)
            else { return .notConnected }
            return text.contains("[mcp_servers.\(serverName)]")
                || text.contains("[mcp_servers.\"\(serverName)\"]") ? .connected : .notConnected
        }
    }

    // MARK: - Registration

    /// Registers `hopctl mcp` with the harness and returns the line the page
    /// confirms with. Throws an `AgentToolError`-free `HarnessError` whose
    /// message the view shows verbatim.
    @MainActor
    static func connect(_ harness: AgentHarness) async throws -> String {
        switch harness.kind {
        case .claudeCLI:
            // `claude` often lives only on the login-shell PATH.
            var claude = findBinary(harness.detect.binary ?? "", extra: harness.detect.binaryExtra)
            if claude == nil { claude = await shellPathBinary(harness.detect.binary ?? "") }
            guard let claude else {
                throw HarnessError("Claude Code is not installed")
            }
            // `add` refuses a taken name, so a stale entry goes first.
            _ = await run(claude, ["mcp", "remove", "--scope", "user", serverName])
            let added = await run(claude, ["mcp", "add", "--scope", "user", serverName, "--", hopctlPath, "mcp"])
            guard added.status == 0 else { throw HarnessError("Claude Code refused the server") }
        case .json(let path, let key, let entry):
            try registerJSON(path: path, key: key, entry: entry)
        case .toml(let path):
            try registerTOML(path: path)
        }
        return harness.addedNote
    }

    enum HarnessError: LocalizedError {
        case message(String)
        init(_ text: String) { self = .message(text) }
        var errorDescription: String? {
            if case .message(let text) = self { return text }
            return nil
        }
    }

    static func registerJSON(path: String, key: String, entry: AgentHarness.Entry,
                             home: URL = AgentHarnessSetup.home) throws {
        let url = home.appendingPathComponent(path)
        var root: [String: Any] = [:]
        if FileManager.default.fileExists(atPath: url.path) {
            guard let data = try? Data(contentsOf: url),
                  let parsed = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
            else { throw HarnessError("the config file is not readable JSON — paste the snippet by hand") }
            root = parsed
        }
        var servers = root[key] as? [String: Any] ?? [:]
        servers[serverName] = serverObject(entry)
        root[key] = servers
        let data = try JSONSerialization.data(withJSONObject: root, options: [.prettyPrinted, .sortedKeys])
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(),
                                                withIntermediateDirectories: true)
        try data.write(to: url, options: .atomic)
    }

    static func registerTOML(path: String, home: URL = AgentHarnessSetup.home) throws {
        let url = home.appendingPathComponent(path)
        var text = ""
        if FileManager.default.fileExists(atPath: url.path) {
            guard let existing = try? String(contentsOf: url, encoding: .utf8) else {
                throw HarnessError("the config file is not readable — paste the snippet by hand")
            }
            text = existing
        }
        guard !text.contains("[mcp_servers.\(serverName)]") else { return }
        if !text.isEmpty, !text.hasSuffix("\n") { text += "\n" }
        if !text.isEmpty { text += "\n" }
        text += "[mcp_servers.\(serverName)]\ncommand = \"\(hopctlPath)\"\nargs = [\"mcp\"]\n"
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(),
                                                withIntermediateDirectories: true)
        try text.write(to: url, atomically: true, encoding: .utf8)
    }

    /// The JSON object a client keeps under Hop's name.
    static func serverObject(_ entry: AgentHarness.Entry) -> [String: Any] {
        switch entry {
        case .commandArgs:
            return ["command": hopctlPath, "args": ["mcp"]]
        case .localCommand:
            return ["type": "local", "command": [hopctlPath, "mcp"], "enabled": true]
        }
    }

    /// The snippet the page offers where Hop cannot write the file itself.
    static func manualSnippet(for harness: AgentHarness) -> String {
        switch harness.kind {
        case .claudeCLI:
            return "claude mcp add --scope user \(serverName) -- \(hopctlPath) mcp"
        case .json(_, let key, let entry):
            let object = (try? JSONSerialization.data(withJSONObject: serverObject(entry)))
                .flatMap { String(data: $0, encoding: .utf8) } ?? "{}"
            return "{\n  \"\(key)\": {\n    \"\(serverName)\": \(object)\n  }\n}"
        case .toml:
            return "[mcp_servers.\(serverName)]\ncommand = \"\(hopctlPath)\"\nargs = [\"mcp\"]"
        }
    }

    // MARK: - Process helpers

    /// `claude` and friends often live only on the user's shell PATH; a
    /// login shell finds them without dragging the whole environment in.
    private static func shellPathBinary(_ name: String) async -> String? {
        guard !name.isEmpty else { return nil }
        let result = await run("/bin/zsh", ["-lc", "command -v \(name)"])
        guard result.status == 0 else { return nil }
        let path = result.output.trimmingCharacters(in: .whitespacesAndNewlines)
        return path.isEmpty ? nil : path
    }

    private struct RunResult {
        let status: Int32
        let output: String
    }

    @discardableResult
    private static func run(_ path: String, _ args: [String]) async -> RunResult {
        await withCheckedContinuation { continuation in
            DispatchQueue.global().async {
                let process = Process()
                process.executableURL = URL(fileURLWithPath: path)
                process.arguments = args
                let pipe = Pipe()
                process.standardOutput = pipe
                process.standardError = FileHandle.nullDevice
                do {
                    try process.run()
                    process.waitUntilExit()
                    let output = String(data: pipe.fileHandleForReading.readDataToEndOfFile(),
                                        encoding: .utf8) ?? ""
                    continuation.resume(returning: RunResult(status: process.terminationStatus, output: output))
                } catch {
                    continuation.resume(returning: RunResult(status: 1, output: ""))
                }
            }
        }
    }
}
