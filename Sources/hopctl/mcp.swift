import Foundation
import HopCore

// hopctl mcp — the same binary serving MCP over stdio. One argument parser,
// one validation path: every tool maps onto the exact verb surface the CLI
// exposes, so a tool call is a thin adapter onto HopCore rather than a
// second implementation. The process is owned by the MCP client, which is
// what makes per-session approval possible: one process is one session,
// and the random session id below never outlives it.
// SPEC: docs/spec.md — "Secrets" and "Agent bridge".

/// One MCP server process is one approval session. The id is random per
/// launch by design: a grant dies with the client that earned it.
let mcpSessionID = UUID().uuidString.lowercased()

struct MCPTool {
    let name: String
    let description: String
    let schema: [String: Any]
    /// Tool arguments to hopctl positional arguments. Nil means the call
    /// is invalid; the error comes back as the tool result, not a crash.
    let map: ([String: Any]) -> [String]?
}

private func str(_ args: [String: Any], _ key: String) -> String? { args[key] as? String }
private func num(_ args: [String: Any], _ key: String) -> Int? {
    if let n = args[key] as? Int { return n }
    if let n = args[key] as? Double { return Int(n) }
    return nil
}

func mcpTools() -> [MCPTool] {
    func object(_ properties: [String: Any], _ required: [String] = []) -> [String: Any] {
        ["type": "object", "properties": properties, "required": required]
    }
    func stringProp(_ description: String) -> [String: Any] { ["type": "string", "description": description] }
    func intProp(_ description: String) -> [String: Any] { ["type": "integer", "description": description] }

    return [
        MCPTool(name: "hop_timer", description: "Timer and stopwatch control",
                schema: object([
                    "action": ["type": "string", "enum": ["start", "pause", "reset", "stopwatch_start", "stopwatch_stop"]],
                    "seconds": intProp("Duration in seconds (for start action)"),
                ], ["action"]),
                map: { args in MCPDomainToolMap.timer(args) }),
        MCPTool(name: "hop_todo", description: "Task management",
                schema: object([
                    "action": ["type": "string", "enum": ["add", "complete", "delete"]],
                    "text": stringProp("Task text (for add)"),
                    "id": stringProp("Task UUID (for complete/delete)"),
                ], ["action"]),
                map: { args in MCPDomainToolMap.todo(args) }),
        MCPTool(name: "hop_tracker", description: "Time tracking",
                schema: object([
                    "action": ["type": "string", "enum": ["start", "stop"]],
                    "task": stringProp("Task name (for start)"),
                ], ["action"]),
                map: { args in MCPDomainToolMap.tracker(args) }),
        MCPTool(name: "hop_convert", description: "File conversion",
                schema: object([
                    "action": ["type": "string", "enum": ["image"]],
                    "paths": ["type": "array", "items": ["type": "string"]],
                    "format": stringProp("Output format: png|jpeg|tiff"),
                ], ["action", "paths"]),
                map: { args in MCPDomainToolMap.convert(args) }),
        MCPTool(name: "hop_secret", description: "Keychain secret management",
                schema: object([
                    "action": ["type": "string", "enum": ["set", "get", "list", "delete"]],
                    "name": stringProp("Key name"),
                    "value": stringProp("Secret value (for set)"),
                    "lifetimeHours": ["type": "number", "description": "Optional expiry in hours"],
                ], ["action"]),
                map: { args in MCPDomainToolMap.secret(args, sessionID: mcpSessionID) }),
        MCPTool(name: "hop_tool", description: "Tool/plugin management",
                schema: object([
                    "action": ["type": "string", "enum": ["list", "enable", "disable", "install", "remove", "validate"]],
                    "toolID": stringProp("Tool identifier"),
                    "path": stringProp("Path to tool package or directory"),
                    "sha256": stringProp("Expected SHA-256 for install verification"),
                ], ["action"]),
                map: { args in MCPDomainToolMap.tool(args) }),
    ]
}

/// Runs one verb through the protocol exactly as the CLI would, and returns
/// the result object. secret.get retries through the approval window: the
/// first answer is approval_required while the user reads the prompt, and
/// the grant — or the denial — is visible within the timeout either way.
func mcpPerform(_ positional: [String], directory: URL) -> [String: Any] {
    // The hop_tool domain tool maps to "tool <verb>" positional args.
    // Handle them via the shared tool command path so MCP and CLI agree.
    if positional.first == "tool" {
        let (outcome, _) = performToolCommand(arguments: Array(positional.dropFirst()), directory: directory, timeout: 15)
        return outcome
    }

    guard let command = try? HopctlCommand.command(arguments: positional) ?? nil else {
        return ["error": ["code": "invalid_invocation", "detail": "tool arguments did not map to a valid hopctl verb"]]
    }
    func attempt() -> (id: UUID, result: [String: Any]?) {
        let id = UUID()
        guard let data = try? AgentRequestBuilder.build(command: command, id: id),
              let _ = try? writeRequest(data, id: id, directory: directory) else { return (id, nil) }
        return (id, awaitResult(id: id, directory: directory, timeout: 15))
    }
    var (id, result) = attempt()
    if (command["do"] as? String) == "secret.get",
       (result?["code"] as? String) == "approval_required" {
        // The user has 60 seconds; poll politely until the answer changes.
        let deadline = Date().addingTimeInterval(70)
        while Date() < deadline {
            Thread.sleep(forTimeInterval: 2)
            (id, result) = attempt()
            if (result?["code"] as? String) != "approval_required" { break }
        }
    }
    var outcome: [String: Any] = result ?? ["status": "unanswered", "code": "result_timeout"]
    outcome["requestId"] = id.uuidString.lowercased()
    // secret.get surfaces its value as the single entityID — lift it into a
    // named field so the tool result reads cleanly, then drop the raw list
    // so nothing downstream treats the value as an identifier.
    if (command["do"] as? String) == "secret.get",
       let ids = outcome["entityIDs"] as? [String], let value = ids.first, !ids.isEmpty,
       (outcome["status"] as? String) == "applied" {
        outcome["value"] = value
        outcome["entityIDs"] = []
    }
    return outcome
}

func runMCPServer(directory: URL) -> Never {
    let tools = mcpTools()
    func reply(_ object: [String: Any]) {
        if let data = try? JSONSerialization.data(withJSONObject: object),
           let line = String(data: data, encoding: .utf8) {
            FileHandle.standardOutput.write(Data((line + "\n").utf8))
        }
    }
    func result(id: Any?, _ payload: [String: Any]) {
        reply(["jsonrpc": "2.0", "id": id ?? NSNull(), "result": payload])
    }
    func error(id: Any?, code: Int, message: String) {
        reply(["jsonrpc": "2.0", "id": id ?? NSNull(), "error": ["code": code, "message": message]])
    }

    while let line = readLine(strippingNewline: true) {
        guard !line.isEmpty,
              let data = line.data(using: .utf8),
              let message = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let method = message["method"] as? String else { continue }
        let id = message["id"]
        switch method {
        case "initialize":
            result(id: id, [
                "protocolVersion": "2024-11-05",
                "serverInfo": ["name": "hop", "version": "1"],
                "capabilities": ["tools": [:]],
            ])
        case "notifications/initialized", "initialized":
            break
        case "ping":
            result(id: id, [:])
        case "tools/list":
            let list: [[String: Any]] = tools.map {
                ["name": $0.name, "description": $0.description, "inputSchema": $0.schema]
            }
            result(id: id, ["tools": list])
        case "tools/call":
            guard let params = message["params"] as? [String: Any],
                  let name = params["name"] as? String,
                  let tool = tools.first(where: { $0.name == name }) else {
                error(id: id, code: -32602, message: "unknown tool")
                continue
            }
            let arguments = params["arguments"] as? [String: Any] ?? [:]
            guard let positional = tool.map(arguments) else {
                result(id: id, ["content": [["type": "text", "text": "invalid arguments for \(name)"]], "isError": true])
                continue
            }
            let outcome = mcpPerform(positional, directory: directory)
            let text: String
            if let data = try? JSONSerialization.data(withJSONObject: outcome, options: [.sortedKeys]),
               let encoded = String(data: data, encoding: .utf8) {
                text = encoded
            } else { text = "{\"error\":\"encoding\"}" }
            let failed = (outcome["status"] as? String).map { !["applied", "no_change"].contains($0) } ?? true
            result(id: id, ["content": [["type": "text", "text": text]], "isError": failed])
        default:
            if id != nil { error(id: id, code: -32601, message: "method not supported: \(method)") }
        }
    }
    exit(0)
}
