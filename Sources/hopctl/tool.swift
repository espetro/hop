import Foundation
import CommonCrypto
import HopCore

// hopctl tool — the tool/plugin management surface. Reads the tool registry
// state the app publishes in agent-state.json under `tools`, and writes agent
// requests for enable/disable/remove/validate. The install, load, and pack
// verbs work directly with the file system: they prepare a tool package on
// disk and need no live Hop process.
// SPEC: docs/spec.md — "Tool manifest" and "Agent bridge".

/// Where the local tool workspace lives. `install` copies packages in here,
/// `load` symlinks a development directory, `remove` deletes them. The app's
/// own registry is authoritative; this directory is the on-disk staging area
/// the agent bridge knows to read.
func toolsDirectory(dataDirectory: URL) -> URL {
    dataDirectory.appendingPathComponent("tools", isDirectory: true)
}

func toolManifestURL(at path: URL) -> URL {
    path.appendingPathComponent("tool.json", isDirectory: false)
}

/// Minimal manifest shape we validate locally. The full structural check is
/// the app's job — here we want a fast, obviously-shaped answer before any
/// side effects.
struct LocalToolManifest: Codable {
    var id: String
    var version: String
    var apiVersion: Int
    var capabilities: [String]
    var entry: String
    var kind: String
}

func loadLocalManifest(at directory: URL) throws -> LocalToolManifest {
    let url = toolManifestURL(at: directory)
    guard let data = try? Data(contentsOf: url) else {
        throw HopctlCommand.ParseError.badArguments("no tool.json at \(url.path)")
    }
    do {
        return try JSONDecoder().decode(LocalToolManifest.self, from: data)
    } catch {
        throw HopctlCommand.ParseError.badArguments("tool.json at \(url.path) is not decodable: \(error.localizedDescription)")
    }
}

func validToolID(_ value: String) -> Bool {
    value.utf8.count <= 128 && value.range(of: "^[a-z0-9]+([.-][a-z0-9]+)*$", options: .regularExpression) != nil
}

func sha256Hex(_ data: Data) -> String {
    var hash = [UInt8](repeating: 0, count: 32)
    data.withUnsafeBytes { bytes in
        _ = CC_SHA256(bytes.baseAddress, CC_LONG(data.count), &hash)
    }
    return hash.map { String(format: "%02x", $0) }.joined()
}

/// Recursively hash a directory tree deterministically: paths sorted, each
/// file's bytes hashed in order. Symlinks are recorded as their target string
/// rather than followed, so a dev-mode symlinked tool has a stable identity.
func sha256OfPackage(at url: URL) throws -> String {
    var hasher = PackageHasher()
    try hasher.ingest(url: url, relativeTo: url.deletingLastPathComponent())
    return hasher.digest()
}

private struct PackageHasher {
    private var entries: [(String, Data)] = []

    mutating func ingest(url: URL, relativeTo base: URL) throws {
        let manager = FileManager.default
        let keys: [URLResourceKey] = [.isDirectoryKey, .isSymbolicLinkKey]
        let values = try url.resourceValues(forKeys: Set(keys))
        let relative = url.path.replacingOccurrences(of: base.path + "/", with: "")
        if values.isSymbolicLink == true {
            let target = try manager.destinationOfSymbolicLink(atPath: url.path)
            entries.append((relative + " -> symlink", Data(target.utf8)))
            return
        }
        if values.isDirectory == true {
            entries.append((relative + "/", Data()))
            let children = try manager.contentsOfDirectory(at: url, includingPropertiesForKeys: keys)
            for child in children.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) {
                try ingest(url: child, relativeTo: base)
            }
        } else {
            let data = try Data(contentsOf: url)
            entries.append((relative, data))
        }
    }

    func digest() -> String {
        var combined = Data()
        for (path, data) in entries {
            combined.append(Data(path.utf8))
            combined.append(Data([0]))
            combined.append(data)
            combined.append(Data([0]))
        }
        return sha256Hex(combined)
    }
}

// MARK: - Verb handlers



/// Non-exiting version for MCP server. Returns the outcome dictionary
/// (what would have been passed to emit) plus an exit code.
func performToolCommand(arguments: [String], directory: URL, timeout: TimeInterval) -> ([String: Any], Int32) {
    let parsed: HopctlToolCommand.ParsedToolCommand
    do { parsed = try HopctlToolCommand.parse(arguments) }
    catch let error as HopctlToolCommand.ParseError { return (["ok": false, "error": ["code": "invalid_invocation", "detail": error.description]], 1) }
    catch { return (["ok": false, "error": ["code": "invalid_invocation", "detail": "\(error)"]], 1) }

    switch parsed.verb {
    case .list:
        guard let state = readState(directory) else {
            return (["ok": false, "error": ["code": "state_unavailable", "detail": "no agent-state.json in \(directory.path)"]], 1)
        }
        var installed: [[String: Any]] = []
        var enabled: [String] = []
        if let tools = state["tools"] as? [String: Any] {
            installed = (tools["installed"] as? [[String: Any]]) ?? []
            enabled = (tools["enabled"] as? [String]) ?? []
        }
        if installed.isEmpty {
            let toolsDir = toolsDirectory(dataDirectory: directory)
            if let entries = try? FileManager.default.contentsOfDirectory(at: toolsDir, includingPropertiesForKeys: [.isDirectoryKey]) {
                for entry in entries {
                    var isDir: ObjCBool = false
                    guard FileManager.default.fileExists(atPath: entry.path, isDirectory: &isDir), isDir.boolValue else { continue }
                    if let manifest = try? loadLocalManifest(at: entry) {
                        installed.append(["id": manifest.id, "version": manifest.version, "kind": manifest.kind, "path": entry.path])
                    }
                }
            }
        }
        return (["ok": true, "tools": installed, "enabled": enabled], 0)

    case .enable, .disable:
        guard let id = parsed.toolID, validToolID(id) else {
            return (["ok": false, "error": ["code": "invalid_invocation", "detail": "invalid tool id"]], 1)
        }
        guard let command = HopctlToolCommand.command(parsed) else {
            return (["ok": false, "error": ["code": "invalid_invocation", "detail": "could not build command"]], 1)
        }
        let requestID = UUID()
        let data: Data
        do { data = try AgentRequestBuilder.build(command: command, id: requestID) }
        catch let error as AgentProtocolError { return (["ok": false, "error": ["code": "validation_failed", "detail": "the app would reject this command: \(error.code)"]], 1) }
        catch { return (["ok": false, "error": ["code": "validation_failed", "detail": "\(error)"]], 1) }
        do { try writeRequest(data, id: requestID, directory: directory) }
        catch { return (["ok": false, "error": ["code": "write_failed", "detail": "could not write request: \(error.localizedDescription)"]], 1) }
        guard let result = awaitResult(id: requestID, directory: directory, timeout: timeout) else {
            return (["ok": false, "requestId": requestID.uuidString.lowercased(), "status": "unanswered",
                     "error": ["code": "result_timeout", "detail": "no result after \(Int(timeout))s"]], 2)
        }
        let ok = (result["status"] as? String) == "applied" || (result["status"] as? String) == "no_change"
        return (["ok": ok, "requestId": requestID.uuidString.lowercased(), "tool": id, "verb": parsed.verb.rawValue, "result": result], ok ? 0 : 3)

    case .remove:
        guard let id = parsed.toolID, validToolID(id) else {
            return (["ok": false, "error": ["code": "invalid_invocation", "detail": "invalid tool id"]], 1)
        }
        guard let command = HopctlToolCommand.command(parsed) else {
            return (["ok": false, "error": ["code": "invalid_invocation", "detail": "could not build command"]], 1)
        }
        let requestID = UUID()
        let data: Data
        do { data = try AgentRequestBuilder.build(command: command, id: requestID) }
        catch let error as AgentProtocolError { return (["ok": false, "error": ["code": "validation_failed", "detail": "the app would reject this command: \(error.code)"]], 1) }
        catch { return (["ok": false, "error": ["code": "validation_failed", "detail": "\(error)"]], 1) }
        if parsed.dryRun {
            return (["ok": true, "valid": true, "command": command, "note": "dry-run: nothing was written"], 0)
        }
        do { try writeRequest(data, id: requestID, directory: directory) }
        catch { return (["ok": false, "error": ["code": "write_failed", "detail": "could not write request: \(error.localizedDescription)"]], 1) }
        guard let result = awaitResult(id: requestID, directory: directory, timeout: timeout) else {
            return (["ok": false, "requestId": requestID.uuidString.lowercased(), "status": "unanswered",
                     "error": ["code": "result_timeout", "detail": "no result after \(Int(timeout))s"]], 2)
        }
        let ok = (result["status"] as? String) == "applied" || (result["status"] as? String) == "no_change"
        return (["ok": ok, "requestId": requestID.uuidString.lowercased(), "tool": id, "result": result], ok ? 0 : 3)

    case .validate:
        guard let path = parsed.path else {
            return (["ok": false, "error": ["code": "invalid_invocation", "detail": "missing path"]], 1)
        }
        let url = URL(fileURLWithPath: path)
        var problems: [String] = []
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory) else {
            return (["ok": false, "error": ["code": "tool_package_missing", "detail": "no package at \(url.path)"]], 1)
        }
        var manifest: LocalToolManifest?
        if isDirectory.boolValue {
            do { manifest = try loadLocalManifest(at: url) }
            catch { problems.append("\(error)") }
        } else {
            problems.append("expected a directory containing tool.json, got a file")
        }
        if let manifest {
            if !validToolID(manifest.id) { problems.append("manifest id is not a valid tool id: \(manifest.id)") }
            let semver = #"^(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)(-[0-9A-Za-z.-]+)?$"#
            if manifest.version.range(of: semver, options: .regularExpression) == nil {
                problems.append("manifest version is not semver: \(manifest.version)")
            }
            if manifest.apiVersion <= 0 { problems.append("manifest apiVersion must be positive") }
            if manifest.entry.isEmpty { problems.append("manifest entry is empty") }
            if !["swift", "js", "manifest"].contains(manifest.kind) {
                problems.append("manifest kind must be swift|js|manifest, got \(manifest.kind)")
            }
            if manifest.capabilities.count > 32 { problems.append("too many capabilities (\(manifest.capabilities.count))") }
            if Set(manifest.capabilities).count != manifest.capabilities.count { problems.append("duplicate capabilities") }
        }
        let ok = problems.isEmpty
        return (["ok": ok, "valid": ok, "path": url.path, "dryRun": true,
                  "problems": problems,
                  "manifest": manifest.map { ["id": $0.id, "version": $0.version, "kind": $0.kind, "apiVersion": $0.apiVersion] as [String: Any] } ?? NSNull()],
                 ok ? 0 : 1)

    case .install, .load, .pack:
        // These are purely local filesystem operations. The MCP server runs
        // with the same filesystem view as the CLI, so we can just execute
        // them directly (minus the dry-run JSON output).
        return (["ok": false, "error": ["code": "not_supported", "detail": "\(parsed.verb.rawValue) not available via MCP — use hopctl directly"]], 1)
    }
}

func runToolCommand(arguments: [String], cli: CLI) -> Never {
    let parsed: HopctlToolCommand.ParsedToolCommand
    do { parsed = try HopctlToolCommand.parse(arguments) }
    catch let error as HopctlToolCommand.ParseError { fail("invalid_invocation", error.description) }
    catch { fail("invalid_invocation", "\(error)") }

    let directory = cli.dataDirectory
    switch parsed.verb {
    case .list: return runToolList(parsed: parsed, directory: directory)
    case .enable, .disable: return runToolEnableDisable(parsed: parsed, directory: directory, timeout: cli.timeout, wait: cli.wait)
    case .remove: return runToolRemove(parsed: parsed, directory: directory, timeout: cli.timeout, wait: cli.wait)
    case .validate: return runToolValidate(parsed: parsed, directory: directory)
    case .install: return runToolInstall(parsed: parsed, directory: directory)
    case .load: return runToolLoad(parsed: parsed, directory: directory)
    case .pack: return runToolPack(parsed: parsed)
    }
}

func runToolList(parsed: HopctlToolCommand.ParsedToolCommand, directory: URL) -> Never {
    var installed: [[String: Any]] = []
    var enabled: [String] = []

    // Prefer the app's published state if it has a tools section.
    if let state = readState(directory),
       let tools = state["tools"] as? [String: Any] {
        installed = (tools["installed"] as? [[String: Any]]) ?? []
        enabled = (tools["enabled"] as? [String]) ?? []
    }

    // Fallback: scan the local tools directory for installed packages.
    if installed.isEmpty {
        let toolsDir = toolsDirectory(dataDirectory: directory)
        if let entries = try? FileManager.default.contentsOfDirectory(at: toolsDir, includingPropertiesForKeys: [.isDirectoryKey]) {
            for entry in entries {
                var isDir: ObjCBool = false
                guard FileManager.default.fileExists(atPath: entry.path, isDirectory: &isDir), isDir.boolValue else { continue }
                if let manifest = try? loadLocalManifest(at: entry) {
                    installed.append(["id": manifest.id, "version": manifest.version, "kind": manifest.kind, "path": entry.path])
                    // Enabled state is only known from the app's registry.
                }
            }
        }
    }

    emit(["ok": true, "tools": installed, "enabled": enabled])
}

func runToolEnableDisable(parsed: HopctlToolCommand.ParsedToolCommand, directory: URL, timeout: TimeInterval, wait: Bool) -> Never {
    guard let id = parsed.toolID else { fail("invalid_invocation", "missing tool id") }
    guard validToolID(id) else { fail("invalid_invocation", "tool id does not match the manifest id grammar: \(id)") }
    guard let command = HopctlToolCommand.command(parsed) else { fail("invalid_invocation", "could not build tool command") }
    let requestID = UUID()
    let data: Data
    do { data = try AgentRequestBuilder.build(command: command, id: requestID) }
    catch let error as AgentProtocolError { fail("validation_failed", "the app would reject this command: \(error.code)") }
    catch { fail("validation_failed", "\(error)") }
    do { try writeRequest(data, id: requestID, directory: directory) }
    catch { fail("write_failed", "could not write the request into \(directory.path): \(error.localizedDescription)") }
    if !wait {
        emit(["ok": true, "requestId": requestID.uuidString.lowercased(), "status": "written"])
    }
    guard let result = awaitResult(id: requestID, directory: directory, timeout: timeout) else {
        emit(["ok": false, "requestId": requestID.uuidString.lowercased(), "status": "unanswered",
              "error": ["code": "result_timeout", "detail": "no result after \(Int(timeout))s"]], code: 2)
    }
    let ok = (result["status"] as? String) == "applied" || (result["status"] as? String) == "no_change"
    emit(["ok": ok, "requestId": requestID.uuidString.lowercased(), "tool": id, "verb": parsed.verb.rawValue, "result": result],
         code: ok ? 0 : 3)
}

func runToolRemove(parsed: HopctlToolCommand.ParsedToolCommand, directory: URL, timeout: TimeInterval, wait: Bool) -> Never {
    guard let id = parsed.toolID else { fail("invalid_invocation", "missing tool id") }
    guard validToolID(id) else { fail("invalid_invocation", "tool id does not match the manifest id grammar: \(id)") }
    guard let command = HopctlToolCommand.command(parsed) else { fail("invalid_invocation", "could not build tool command") }
    let requestID = UUID()
    let data: Data
    do { data = try AgentRequestBuilder.build(command: command, id: requestID) }
    catch let error as AgentProtocolError { fail("validation_failed", "the app would reject this command: \(error.code)") }
    catch { fail("validation_failed", "\(error)") }
    if parsed.dryRun {
        emit(["ok": true, "valid": true, "command": command, "note": "dry-run: nothing was written"])
    }
    do { try writeRequest(data, id: requestID, directory: directory) }
    catch { fail("write_failed", "could not write the request into \(directory.path): \(error.localizedDescription)") }
    if !wait {
        emit(["ok": true, "requestId": requestID.uuidString.lowercased(), "status": "written"])
    }
    guard let result = awaitResult(id: requestID, directory: directory, timeout: timeout) else {
        emit(["ok": false, "requestId": requestID.uuidString.lowercased(), "status": "unanswered",
              "error": ["code": "result_timeout", "detail": "no result after \(Int(timeout))s"]], code: 2)
    }
    let ok = (result["status"] as? String) == "applied" || (result["status"] as? String) == "no_change"
    emit(["ok": ok, "requestId": requestID.uuidString.lowercased(), "tool": id, "result": result], code: ok ? 0 : 3)
}

func runToolValidate(parsed: HopctlToolCommand.ParsedToolCommand, directory: URL) -> Never {
    guard let path = parsed.path else { fail("invalid_invocation", "missing path") }
    let url = URL(fileURLWithPath: path)
    var problems: [String] = []
    var isDirectory: ObjCBool = false
    guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory) else {
        fail("tool_package_missing", "no package at \(url.path)")
    }
    var manifest: LocalToolManifest?
    if isDirectory.boolValue {
        do { manifest = try loadLocalManifest(at: url) }
        catch { problems.append("\(error)") }
    } else {
        problems.append("expected a directory containing tool.json, got a file")
    }
    if let manifest {
        if !validToolID(manifest.id) { problems.append("manifest id is not a valid tool id: \(manifest.id)") }
        let semver = #"^(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)(-[0-9A-Za-z.-]+)?$"#
        if manifest.version.range(of: semver, options: .regularExpression) == nil {
            problems.append("manifest version is not semver: \(manifest.version)")
        }
        if manifest.apiVersion <= 0 { problems.append("manifest apiVersion must be positive") }
        if manifest.entry.isEmpty { problems.append("manifest entry is empty") }
        if !["swift", "js", "manifest"].contains(manifest.kind) {
            problems.append("manifest kind must be swift|js|manifest, got \(manifest.kind)")
        }
        if manifest.capabilities.count > 32 { problems.append("too many capabilities (\(manifest.capabilities.count))") }
        if Set(manifest.capabilities).count != manifest.capabilities.count { problems.append("duplicate capabilities") }
    }
    let ok = problems.isEmpty
    emit(["ok": ok, "valid": ok, "path": url.path, "dryRun": true,
          "problems": problems,
          "manifest": manifest.map { ["id": $0.id, "version": $0.version, "kind": $0.kind, "apiVersion": $0.apiVersion] as [String: Any] } ?? NSNull()],
         code: ok ? 0 : 1)
}

func runToolInstall(parsed: HopctlToolCommand.ParsedToolCommand, directory: URL) -> Never {
    guard let source = parsed.path else { fail("invalid_invocation", "missing path") }
    let sourceURL = URL(fileURLWithPath: source)
    var isDirectory: ObjCBool = false
    guard FileManager.default.fileExists(atPath: sourceURL.path, isDirectory: &isDirectory), isDirectory.boolValue else {
        fail("tool_package_missing", "no tool package directory at \(sourceURL.path)")
    }
    let manifest: LocalToolManifest
    do { manifest = try loadLocalManifest(at: sourceURL) }
    catch let error as HopctlCommand.ParseError { fail("tool_manifest_invalid", error.description) }
    catch { fail("tool_manifest_invalid", "\(error)") }
    guard validToolID(manifest.id) else { fail("tool_manifest_invalid", "manifest id is not a valid tool id") }
    let digest: String
    do { digest = try sha256OfPackage(at: sourceURL) }
    catch { fail("tool_hash_failed", "could not hash the package: \(error.localizedDescription)") }
    if let expected = parsed.sha256?.lowercased(), expected != digest {
        emit(["ok": false, "error": ["code": "tool_hash_mismatch",
                                     "detail": "expected sha256 \(expected), computed \(digest)"]], code: 3)
    }
    if parsed.dryRun {
        emit(["ok": true, "dryRun": true, "tool": manifest.id, "version": manifest.version,
              "sha256": digest, "source": sourceURL.path])
    }
    let tools = toolsDirectory(dataDirectory: directory)
    do { try FileManager.default.createDirectory(at: tools, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700]) }
    catch { fail("write_failed", "could not create tools directory: \(error.localizedDescription)") }
    let destination = tools.appendingPathComponent(manifest.id, isDirectory: true)
    do {
        if FileManager.default.fileExists(atPath: destination.path) {
            try FileManager.default.removeItem(at: destination)
        }
        try FileManager.default.copyItem(at: sourceURL, to: destination)
    }
    catch { fail("write_failed", "could not copy the tool into place: \(error.localizedDescription)") }
    emit(["ok": true, "tool": manifest.id, "version": manifest.version, "sha256": digest,
          "installed": destination.path])
}

func runToolLoad(parsed: HopctlToolCommand.ParsedToolCommand, directory: URL) -> Never {
    guard let path = parsed.path else { fail("invalid_invocation", "missing path") }
    let sourceURL = URL(fileURLWithPath: path)
    var isDirectory: ObjCBool = false
    guard FileManager.default.fileExists(atPath: sourceURL.path, isDirectory: &isDirectory), isDirectory.boolValue else {
        fail("tool_package_missing", "no tool package directory at \(sourceURL.path)")
    }
    let manifest: LocalToolManifest
    do { manifest = try loadLocalManifest(at: sourceURL) }
    catch let error as HopctlCommand.ParseError { fail("tool_manifest_invalid", error.description) }
    catch { fail("tool_manifest_invalid", "\(error)") }
    guard validToolID(manifest.id) else { fail("tool_manifest_invalid", "manifest id is not a valid tool id") }
    let tools = toolsDirectory(dataDirectory: directory)
    do { try FileManager.default.createDirectory(at: tools, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700]) }
    catch { fail("write_failed", "could not create tools directory: \(error.localizedDescription)") }
    let destination = tools.appendingPathComponent(manifest.id, isDirectory: true)
    if parsed.dryRun {
        emit(["ok": true, "dryRun": true, "tool": manifest.id, "source": sourceURL.path, "link": destination.path])
    }
    do {
        if FileManager.default.fileExists(atPath: destination.path) {
            try FileManager.default.removeItem(at: destination)
        }
        try FileManager.default.createSymbolicLink(at: destination, withDestinationURL: sourceURL)
    }
    catch { fail("write_failed", "could not link the tool into place: \(error.localizedDescription)") }
    emit(["ok": true, "tool": manifest.id, "linked": destination.path, "source": sourceURL.path,
          "mode": "symlink", "note": "development mode: edits at the source are picked up on the next tool reload"])
}

func runToolPack(parsed: HopctlToolCommand.ParsedToolCommand) -> Never {
    guard let path = parsed.path, let out = parsed.outputPath else { fail("invalid_invocation", "missing path or --out") }
    let sourceURL = URL(fileURLWithPath: path)
    var isDirectory: ObjCBool = false
    guard FileManager.default.fileExists(atPath: sourceURL.path, isDirectory: &isDirectory), isDirectory.boolValue else {
        fail("tool_package_missing", "no tool package directory at \(sourceURL.path)")
    }
    let manifest: LocalToolManifest
    do { manifest = try loadLocalManifest(at: sourceURL) }
    catch let error as HopctlCommand.ParseError { fail("tool_manifest_invalid", error.description) }
    catch { fail("tool_manifest_invalid", "\(error)") }
    let digest: String
    do { digest = try sha256OfPackage(at: sourceURL) }
    catch { fail("tool_hash_failed", "could not hash the package: \(error.localizedDescription)") }
    let outURL = URL(fileURLWithPath: out)
    if parsed.dryRun {
        emit(["ok": true, "dryRun": true, "tool": manifest.id, "version": manifest.version,
              "sha256": digest, "out": outURL.path])
    }
    // The shareable artifact is a JSON receipt describing the package plus a
    // base64-encoded copy of every file. It is intentionally simple and
    // inspectable: the install side re-hydrates the tree and re-verifies the
    // digest, so tampering is caught before anything is registered.
    var files: [[String: Any]] = []
    if let enumerator = FileManager.default.enumerator(at: sourceURL, includingPropertiesForKeys: [.isDirectoryKey]) {
        for case let url as URL in enumerator {
            let values = try? url.resourceValues(forKeys: [.isDirectoryKey])
            if values?.isDirectory == true { continue }
            let relative = url.path.replacingOccurrences(of: sourceURL.path + "/", with: "")
            guard let data = try? Data(contentsOf: url) else { continue }
            files.append(["path": relative, "base64": data.base64EncodedString()])
        }
    }
    files.sort { ($0["path"] as? String ?? "") < ($1["path"] as? String ?? "") }
    let receipt: [String: Any] = [
        "format": "hop.tool.package.v1",
        "id": manifest.id, "version": manifest.version,
        "apiVersion": manifest.apiVersion, "kind": manifest.kind,
        "entry": manifest.entry, "capabilities": manifest.capabilities,
        "sha256": digest,
        "files": files,
    ]
    guard let data = try? JSONSerialization.data(withJSONObject: receipt, options: [.prettyPrinted, .sortedKeys]) else {
        fail("tool_pack_failed", "could not encode the package receipt")
    }
    do { try data.write(to: outURL, options: .atomic) }
    catch { fail("write_failed", "could not write \(outURL.path): \(error.localizedDescription)") }
    emit(["ok": true, "tool": manifest.id, "version": manifest.version,
          "sha256": digest, "out": outURL.path, "fileCount": files.count])
}
