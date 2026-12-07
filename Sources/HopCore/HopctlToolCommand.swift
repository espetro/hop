import Foundation

/// Pure parser for the `hopctl tool <verb>` subcommand family. Like
/// `HopctlCommand`, it produces the command object the agent protocol expects,
/// but only for the tool-management surface. The file-system-only verbs
/// (`install`, `load`, `pack`) are handled directly in `Sources/hopctl/tool.swift`
/// and never reach the agent bridge; `list`, `enable`, `disable`, `remove`,
/// and `validate` do.
public enum HopctlToolCommand {
    public enum ToolVerb: String, CaseIterable {
        case list, enable, disable, install, remove, validate, load, pack

        public var writesAgentRequest: Bool {
            switch self {
            case .list, .enable, .disable, .remove, .validate: true
            case .install, .load, .pack: false
            }
        }
    }

    public struct ParsedToolCommand: Equatable {
        public let verb: ToolVerb
        public let toolID: String?
        public let path: String?
        public let sha256: String?
        public let outputPath: String?
        public let dryRun: Bool
        /// `--json` on `list` and `validate`: emit structured output rather than
        /// human-readable lines.
        public let json: Bool

        public init(verb: ToolVerb, toolID: String? = nil, path: String? = nil,
                    sha256: String? = nil, outputPath: String? = nil,
                    dryRun: Bool = false, json: Bool = false) {
            self.verb = verb
            self.toolID = toolID
            self.path = path
            self.sha256 = sha256
            self.outputPath = outputPath
            self.dryRun = dryRun
            self.json = json
        }
    }

    public enum ParseError: Error, Equatable, CustomStringConvertible {
        case noVerb
        case unknownVerb(String)
        case badArguments(String)

        public var description: String {
            switch self {
            case .noVerb:
                return "no tool verb: hopctl tool <list|enable|disable|install|remove|validate|load|pack> …"
            case .unknownVerb(let verb):
                return "unknown tool verb: \(verb)"
            case .badArguments(let why):
                return why
            }
        }
    }

    /// Parses `[verb, arg…]` after the leading `tool` token. Expands `~` on any
    /// path-shaped value the way the converter's parser does, so `--out` and
    /// `<dir>` accept the same spellings the shell would.
    public static func parse(_ arguments: [String]) throws -> ParsedToolCommand {
        guard let head = arguments.first else { throw ParseError.noVerb }
        guard let verb = ToolVerb(rawValue: head) else { throw ParseError.unknownVerb(head) }
        let tail = Array(arguments.dropFirst())
        var positionals: [String] = []
        var flags: [String: String] = [:]
        var switches: Set<String> = []
        var index = 0
        let valueFlags: Set<String> = ["--sha256", "--out", "--path"]
        let booleanFlags: Set<String> = ["--dry-run", "--json"]
        while index < tail.count {
            let arg = tail[index]
            if arg.hasPrefix("--") {
                if valueFlags.contains(arg) {
                    guard index + 1 < tail.count else { throw ParseError.badArguments("\(arg) wants a value") }
                    flags[arg] = tail[index + 1]
                    index += 1
                } else if booleanFlags.contains(arg) {
                    switches.insert(arg)
                } else {
                    throw ParseError.badArguments("\(verb.rawValue): unknown flag \(arg)")
                }
            } else {
                positionals.append(arg)
            }
            index += 1
        }
        let dryRun = switches.contains("--dry-run")
        let json = switches.contains("--json")
        func expand(_ value: String) -> String { (value as NSString).expandingTildeInPath }
        switch verb {
        case .list:
            guard positionals.isEmpty else { throw ParseError.badArguments("tool list takes no positional arguments") }
            guard flags["--sha256"] == nil, flags["--out"] == nil, flags["--path"] == nil
            else { throw ParseError.badArguments("tool list takes only --json") }
            guard !dryRun else { throw ParseError.badArguments("tool list has no side effects to dry-run") }
            return ParsedToolCommand(verb: verb, json: json)
        case .enable, .disable:
            guard positionals.count == 1, let id = positionals.first, !id.isEmpty
            else { throw ParseError.badArguments("tool \(verb.rawValue) wants the tool id") }
            guard flags.isEmpty, !dryRun, !json
            else { throw ParseError.badArguments("tool \(verb.rawValue) takes only the tool id") }
            return ParsedToolCommand(verb: verb, toolID: id)
        case .remove:
            guard positionals.count == 1, let id = positionals.first, !id.isEmpty
            else { throw ParseError.badArguments("tool remove wants the tool id") }
            guard flags["--sha256"] == nil, flags["--out"] == nil, flags["--path"] == nil
            else { throw ParseError.badArguments("tool remove takes only the tool id") }
            return ParsedToolCommand(verb: verb, toolID: id, dryRun: dryRun, json: json)
        case .install:
            guard positionals.count == 1, let source = positionals.first, !source.isEmpty
            else { throw ParseError.badArguments("tool install wants a path or URL") }
            guard flags["--out"] == nil, flags["--path"] == nil
            else { throw ParseError.badArguments("tool install takes --sha256 only") }
            let sha256 = flags["--sha256"]
            if let sha256 {
                guard isSHA256(sha256) else { throw ParseError.badArguments("--sha256 wants 64 hex characters") }
            }
            return ParsedToolCommand(verb: verb, path: expand(source), sha256: sha256, dryRun: dryRun, json: json)
        case .validate:
            guard positionals.count == 1, let path = positionals.first, !path.isEmpty
            else { throw ParseError.badArguments("tool validate wants a path") }
            guard flags["--sha256"] == nil, flags["--out"] == nil, flags["--path"] == nil
            else { throw ParseError.badArguments("tool validate takes only the path") }
            return ParsedToolCommand(verb: verb, path: expand(path), dryRun: dryRun, json: json)
        case .load:
            guard positionals.isEmpty else { throw ParseError.badArguments("tool load takes --path only") }
            guard let path = flags["--path"], !path.isEmpty
            else { throw ParseError.badArguments("tool load wants --path <dir>") }
            guard flags["--sha256"] == nil, flags["--out"] == nil
            else { throw ParseError.badArguments("tool load takes --path only") }
            return ParsedToolCommand(verb: verb, path: expand(path), dryRun: dryRun, json: json)
        case .pack:
            guard positionals.count == 1, let dir = positionals.first, !dir.isEmpty
            else { throw ParseError.badArguments("tool pack wants a directory") }
            guard let out = flags["--out"], !out.isEmpty
            else { throw ParseError.badArguments("tool pack wants --out <file>") }
            guard flags["--sha256"] == nil, flags["--path"] == nil
            else { throw ParseError.badArguments("tool pack takes --out only") }
            return ParsedToolCommand(verb: verb, path: expand(dir), outputPath: expand(out), dryRun: dryRun, json: json)
        }
    }

    /// Whether a string is a well-formed lowercase SHA-256 digest. Uppercase hex
    /// is accepted and preserved; the manifest verifier normalizes.
    public static func isSHA256(_ value: String) -> Bool {
        guard value.count == 64 else { return false }
        return value.unicodeScalars.allSatisfy { ("0"..."9").contains(Character($0)) || ("a"..."f").contains(Character($0)) || ("A"..."F").contains(Character($0)) }
    }

    /// The agent-protocol command for verbs that go through the bridge, or nil
    /// for the purely local ones (`install`, `load`, `pack`).
    public static func command(_ parsed: ParsedToolCommand) -> [String: Any]? {
        guard parsed.verb.writesAgentRequest else { return nil }
        switch parsed.verb {
        case .list: return ["do": "tool.list"]
        case .enable, .disable:
            guard let id = parsed.toolID else { return nil }
            return ["do": "tool.\(parsed.verb.rawValue)", "id": id]
        case .remove:
            guard let id = parsed.toolID else { return nil }
            var command: [String: Any] = ["do": "tool.remove", "id": id]
            if parsed.dryRun { command["dryRun"] = true }
            return command
        case .validate:
            guard let path = parsed.path else { return nil }
            return ["do": "tool.validate", "path": path, "dryRun": true]
        case .install, .load, .pack: return nil
        }
    }
}
