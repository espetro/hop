import XCTest
@testable import Hop

/// The zeroconf half of the automation page: `hopctl mcp` lands in each
/// agent's own config file, and a file Hop cannot parse is left alone.
final class AgentHarnessSetupTests: XCTestCase {
    private var home: URL!

    override func setUpWithError() throws {
        home = FileManager.default.temporaryDirectory
            .appendingPathComponent("hop-harness-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: home)
    }

    func testJSONRegistrationCreatesTheFileAndMerges() throws {
        // A client that already has servers keeps them: only Hop's entry is added.
        let existing = home.appendingPathComponent(".cursor/mcp.json")
        try FileManager.default.createDirectory(at: existing.deletingLastPathComponent(),
                                                withIntermediateDirectories: true)
        try #"{"mcpServers":{"other":{"command":"/bin/true"}}}"#
            .write(to: existing, atomically: true, encoding: .utf8)

        try AgentHarnessSetup.registerJSON(path: ".cursor/mcp.json", key: "mcpServers",
                                           entry: .commandArgs, home: home)

        let written = try JSONSerialization.jsonObject(
            with: Data(contentsOf: existing)) as? [String: Any]
        let servers = written?["mcpServers"] as? [String: Any]
        XCTAssertNotNil(servers?["other"], "the client's own server survives")
        let hop = servers?["hop"] as? [String: Any]
        XCTAssertEqual(hop?["command"] as? String, AgentHarnessSetup.hopctlPath)
        XCTAssertEqual(hop?["args"] as? [String], ["mcp"])
    }

    func testJSONRegistrationRefusesAnUnparseableFile() {
        let existing = home.appendingPathComponent(".config/zed/settings.json")
        try? FileManager.default.createDirectory(at: existing.deletingLastPathComponent(),
                                                  withIntermediateDirectories: true)
        try? "// jsonc with a comment".write(to: existing, atomically: true, encoding: .utf8)

        XCTAssertThrowsError(
            try AgentHarnessSetup.registerJSON(path: ".config/zed/settings.json",
                                               key: "context_servers",
                                               entry: .commandArgs, home: home))
    }

    func testTOMLRegistrationAppendsTheTableOnce() throws {
        let url = home.appendingPathComponent(".codex/config.toml")
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(),
                                                withIntermediateDirectories: true)
        try "model = \"gpt-5\"\n".write(to: url, atomically: true, encoding: .utf8)

        try AgentHarnessSetup.registerTOML(path: ".codex/config.toml", home: home)
        var text = try String(contentsOf: url, encoding: .utf8)
        XCTAssertTrue(text.contains("model = \"gpt-5\""), "existing config survives")
        XCTAssertTrue(text.contains("[mcp_servers.hop]"))
        XCTAssertTrue(text.contains("command = \"\(AgentHarnessSetup.hopctlPath)\""))

        // A second connect does not stack a duplicate table.
        try AgentHarnessSetup.registerTOML(path: ".codex/config.toml", home: home)
        text = try String(contentsOf: url, encoding: .utf8)
        XCTAssertEqual(text.components(separatedBy: "[mcp_servers.hop]").count - 1, 1)
    }

    func testManualSnippetMatchesEachClientShape() {
        let codex = AgentHarnessSetup.all.first { $0.id == "codex" }!
        XCTAssertTrue(AgentHarnessSetup.manualSnippet(for: codex).contains("[mcp_servers.hop]"))
        let opencode = AgentHarnessSetup.all.first { $0.id == "opencode" }!
        let snippet = AgentHarnessSetup.manualSnippet(for: opencode)
        XCTAssertTrue(snippet.contains("\"mcp\""))
        XCTAssertTrue(snippet.contains("hopctl"))
    }
}
