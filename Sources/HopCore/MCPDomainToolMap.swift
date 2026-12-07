import Foundation

/// The six domain tools the MCP server exposes. Each takes a typed `action`
/// enum and maps its arguments onto the same positional-argument surface the
/// CLI verb parser consumes. Pure and testable; the stdio server in
/// `Sources/hopctl/mcp.swift` wraps these with the MCP JSON-RPC wire format.
public enum MCPDomainToolMap {

    public enum Domain: String, CaseIterable {
        case timer, todo, tracker, convert, secret, tool
    }

    public static func str(_ args: [String: Any], _ key: String) -> String? {
        args[key] as? String
    }

    public static func num(_ args: [String: Any], _ key: String) -> Int? {
        if let n = args[key] as? Int { return n }
        if let n = args[key] as? Double { return Int(n) }
        return nil
    }

    /// The session id `secret.get` is tagged with. The MCP server supplies its
    /// own per-process UUID; the default here keeps the mapping testable.
    public static func positionalArgs(domain: Domain, args: [String: Any], sessionID: String = "mcp") -> [String]? {
        switch domain {
        case .timer: return timer(args)
        case .todo: return todo(args)
        case .tracker: return tracker(args)
        case .convert: return convert(args)
        case .secret: return secret(args, sessionID: sessionID)
        case .tool: return tool(args)
        }
    }

    public static func timer(_ args: [String: Any]) -> [String]? {
        guard let action = str(args, "action") else { return nil }
        switch action {
        case "start": return num(args, "seconds").map { ["timer", "start", String($0)] }
        case "pause": return ["timer", "pause"]
        case "reset": return ["timer", "reset"]
        case "stopwatch_start": return ["stopwatch", "start"]
        case "stopwatch_stop": return ["stopwatch", "stop"]
        default: return nil
        }
    }

    public static func todo(_ args: [String: Any]) -> [String]? {
        guard let action = str(args, "action") else { return nil }
        switch action {
        case "add": return str(args, "text").map { ["todo", "add", $0] }
        case "complete", "delete": return str(args, "id").map { ["todo", action, $0] }
        default: return nil
        }
    }

    public static func tracker(_ args: [String: Any]) -> [String]? {
        guard let action = str(args, "action") else { return nil }
        switch action {
        case "start": return str(args, "task").map { ["tracker", "start", $0] }
        case "stop": return ["tracker", "stop"]
        default: return nil
        }
    }

    public static func convert(_ args: [String: Any]) -> [String]? {
        guard str(args, "action") == "image", let paths = args["paths"] as? [String], !paths.isEmpty else { return nil }
        var out = ["convert", "image"] + paths
        if let format = str(args, "format") { out += ["--format", format] }
        return out
    }

    public static func secret(_ args: [String: Any], sessionID: String = "mcp") -> [String]? {
        guard let action = str(args, "action") else { return nil }
        switch action {
        case "set":
            guard let name = str(args, "name"), let value = str(args, "value") else { return nil }
            var out = ["secret", "set", name, "--value", value]
            if let hours = args["lifetimeHours"] as? Double { out += ["--lifetime", String(hours)] }
            return out
        case "get":
            guard let name = str(args, "name") else { return nil }
            return ["secret", "get", name, "--session", sessionID]
        case "list": return ["secret", "list"]
        case "delete":
            guard let name = str(args, "name") else { return nil }
            return ["secret", "delete", name]
        default: return nil
        }
    }

    public static func tool(_ args: [String: Any]) -> [String]? {
        guard let action = str(args, "action") else { return nil }
        switch action {
        case "list": return ["tool", "list"]
        case "enable", "disable":
            guard let id = str(args, "toolID") else { return nil }
            return ["tool", action, id]
        case "install":
            guard let path = str(args, "path") else { return nil }
            var out = ["tool", "install", path]
            if let sha = str(args, "sha256") { out += ["--sha256", sha] }
            return out
        case "remove":
            guard let id = str(args, "toolID") else { return nil }
            return ["tool", "remove", id]
        case "validate":
            guard let path = str(args, "path") else { return nil }
            return ["tool", "validate", path]
        default: return nil
        }
    }
}
