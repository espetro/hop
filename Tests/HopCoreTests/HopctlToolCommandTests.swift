import XCTest
@testable import HopCore

final class HopctlToolCommandTests: XCTestCase {

    private func parse(_ args: [String]) throws -> HopctlToolCommand.ParsedToolCommand {
        try HopctlToolCommand.parse(args)
    }

    // MARK: - happy paths

    func testListParsesWithNoArguments() throws {
        let parsed = try parse(["list"])
        XCTAssertEqual(parsed.verb, .list)
        XCTAssertNil(parsed.toolID)
        XCTAssertFalse(parsed.dryRun)
        XCTAssertFalse(parsed.json)
    }

    func testListAcceptsJSONFlag() throws {
        let parsed = try parse(["list", "--json"])
        XCTAssertTrue(parsed.json)
    }

    func testEnableParsesToolID() throws {
        let parsed = try parse(["enable", "hop.demo"])
        XCTAssertEqual(parsed.verb, .enable)
        XCTAssertEqual(parsed.toolID, "hop.demo")
    }

    func testDisableParsesToolID() throws {
        let parsed = try parse(["disable", "hop.demo"])
        XCTAssertEqual(parsed.verb, .disable)
        XCTAssertEqual(parsed.toolID, "hop.demo")
    }

    func testRemoveParsesToolIDAndDryRun() throws {
        let parsed = try parse(["remove", "hop.demo", "--dry-run"])
        XCTAssertEqual(parsed.verb, .remove)
        XCTAssertEqual(parsed.toolID, "hop.demo")
        XCTAssertTrue(parsed.dryRun)
    }

    func testInstallParsesPathAndSHA256() throws {
        let sha = String(repeating: "a", count: 64)
        let parsed = try parse(["install", "/tmp/hop.demo", "--sha256", sha])
        XCTAssertEqual(parsed.verb, .install)
        XCTAssertEqual(parsed.path, "/tmp/hop.demo")
        XCTAssertEqual(parsed.sha256, sha)
    }

    func testInstallAcceptsDryRun() throws {
        let parsed = try parse(["install", "/tmp/hop.demo", "--dry-run"])
        XCTAssertTrue(parsed.dryRun)
    }

    func testValidateParsesPath() throws {
        let parsed = try parse(["validate", "/tmp/hop.demo"])
        XCTAssertEqual(parsed.verb, .validate)
        XCTAssertEqual(parsed.path, "/tmp/hop.demo")
    }

    func testLoadParsesPathFlag() throws {
        let parsed = try parse(["load", "--path", "/tmp/hop.demo"])
        XCTAssertEqual(parsed.verb, .load)
        XCTAssertEqual(parsed.path, "/tmp/hop.demo")
    }

    func testPackParsesDirectoryAndOutput() throws {
        let parsed = try parse(["pack", "/tmp/hop.demo", "--out", "/tmp/hop.demo.hoptool"])
        XCTAssertEqual(parsed.verb, .pack)
        XCTAssertEqual(parsed.path, "/tmp/hop.demo")
        XCTAssertEqual(parsed.outputPath, "/tmp/hop.demo.hoptool")
    }

    func testTildePathsAreExpanded() throws {
        let parsed = try parse(["validate", "~/Developer/hop.demo"])
        let home = NSHomeDirectory()
        XCTAssertEqual(parsed.path, "\(home)/Developer/hop.demo")
    }

    // MARK: - argument rejection

    func testNoVerbThrows() {
        XCTAssertThrowsError(try parse([])) { error in
            XCTAssertEqual(error as? HopctlToolCommand.ParseError, .noVerb)
        }
    }

    func testUnknownVerbThrows() {
        XCTAssertThrowsError(try parse(["nonsense"])) { error in
            guard case .unknownVerb(let verb) = error as? HopctlToolCommand.ParseError else {
                return XCTFail("wrong error: \(error)")
            }
            XCTAssertEqual(verb, "nonsense")
        }
    }

    func testEnableWithoutIDThrows() {
        XCTAssertThrowsError(try parse(["enable"]))
    }

    func testEnableWithExtraPositionalThrows() {
        XCTAssertThrowsError(try parse(["enable", "a", "b"]))
    }

    func testEnableRejectsFlags() {
        XCTAssertThrowsError(try parse(["enable", "a", "--json"]))
    }

    func testDisableWithoutIDThrows() {
        XCTAssertThrowsError(try parse(["disable"]))
    }

    func testRemoveWithoutIDThrows() {
        XCTAssertThrowsError(try parse(["remove"]))
    }

    func testListRejectsPositionals() {
        XCTAssertThrowsError(try parse(["list", "extra"]))
    }

    func testListRejectsDryRun() {
        XCTAssertThrowsError(try parse(["list", "--dry-run"]))
    }

    func testInstallRejectsShortSHA() {
        XCTAssertThrowsError(try parse(["install", "/tmp/hop.demo", "--sha256", "abc"]))
    }

    func testInstallRejectsNonHexSHA() {
        let bad = String(repeating: "g", count: 64)
        XCTAssertThrowsError(try parse(["install", "/tmp/hop.demo", "--sha256", bad]))
    }

    func testInstallRejectsOutFlag() {
        XCTAssertThrowsError(try parse(["install", "/tmp/hop.demo", "--out", "/tmp/x"]))
    }

    func testValidateWithoutPathThrows() {
        XCTAssertThrowsError(try parse(["validate"]))
    }

    func testValidateRejectsSHA256Flag() {
        XCTAssertThrowsError(try parse(["validate", "/tmp/hop.demo", "--sha256", String(repeating: "a", count: 64)]))
    }

    func testLoadWithoutPathFlagThrows() {
        XCTAssertThrowsError(try parse(["load"]))
    }

    func testLoadRejectsPositionalDirectory() {
        XCTAssertThrowsError(try parse(["load", "/tmp/hop.demo", "--path", "/tmp/other"]))
    }

    func testPackWithoutOutThrows() {
        XCTAssertThrowsError(try parse(["pack", "/tmp/hop.demo"]))
    }

    func testPackWithoutDirectoryThrows() {
        XCTAssertThrowsError(try parse(["pack", "--out", "/tmp/x"]))
    }

    func testUnknownFlagThrows() {
        XCTAssertThrowsError(try parse(["list", "--faster"]))
    }

    func testFlagWithoutValueThrows() {
        XCTAssertThrowsError(try parse(["install", "/tmp/hop.demo", "--sha256"]))
    }

    // MARK: - command shape

    func testListBuildsToolListCommand() throws {
        let parsed = try parse(["list"])
        let command = try XCTUnwrap(HopctlToolCommand.command(parsed))
        XCTAssertEqual(command["do"] as? String, "tool.list")
    }

    func testEnableBuildsToolEnableCommand() throws {
        let parsed = try parse(["enable", "hop.demo"])
        let command = try XCTUnwrap(HopctlToolCommand.command(parsed))
        XCTAssertEqual(command["do"] as? String, "tool.enable")
        XCTAssertEqual(command["id"] as? String, "hop.demo")
    }

    func testDisableBuildsToolDisableCommand() throws {
        let parsed = try parse(["disable", "hop.demo"])
        let command = try XCTUnwrap(HopctlToolCommand.command(parsed))
        XCTAssertEqual(command["do"] as? String, "tool.disable")
        XCTAssertEqual(command["id"] as? String, "hop.demo")
    }

    func testRemoveBuildsToolRemoveCommand() throws {
        let parsed = try parse(["remove", "hop.demo"])
        let command = try XCTUnwrap(HopctlToolCommand.command(parsed))
        XCTAssertEqual(command["do"] as? String, "tool.remove")
        XCTAssertEqual(command["id"] as? String, "hop.demo")
        XCTAssertNil(command["dryRun"])
    }

    func testRemoveDryRunIsReflectedInCommand() throws {
        let parsed = try parse(["remove", "hop.demo", "--dry-run"])
        let command = try XCTUnwrap(HopctlToolCommand.command(parsed))
        XCTAssertEqual(command["dryRun"] as? Bool, true)
    }

    func testValidateBuildsDryRunCommand() throws {
        let parsed = try parse(["validate", "/tmp/hop.demo"])
        let command = try XCTUnwrap(HopctlToolCommand.command(parsed))
        XCTAssertEqual(command["do"] as? String, "tool.validate")
        XCTAssertEqual(command["path"] as? String, "/tmp/hop.demo")
        XCTAssertEqual(command["dryRun"] as? Bool, true)
    }

    func testInstallHasNoAgentCommand() throws {
        let parsed = try parse(["install", "/tmp/hop.demo"])
        XCTAssertNil(HopctlToolCommand.command(parsed))
    }

    func testLoadHasNoAgentCommand() throws {
        let parsed = try parse(["load", "--path", "/tmp/hop.demo"])
        XCTAssertNil(HopctlToolCommand.command(parsed))
    }

    func testPackHasNoAgentCommand() throws {
        let parsed = try parse(["pack", "/tmp/hop.demo", "--out", "/tmp/x"])
        XCTAssertNil(HopctlToolCommand.command(parsed))
    }

    // MARK: - SHA-256 helper

    func testSHA256HelperAcceptsValidDigests() {
        XCTAssertTrue(HopctlToolCommand.isSHA256(String(repeating: "a", count: 64)))
        XCTAssertTrue(HopctlToolCommand.isSHA256(String(repeating: "F", count: 64)))
        XCTAssertTrue(HopctlToolCommand.isSHA256("0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef"))
    }

    func testSHA256HelperRejectsInvalidDigests() {
        XCTAssertFalse(HopctlToolCommand.isSHA256(""))
        XCTAssertFalse(HopctlToolCommand.isSHA256("abc"))
        XCTAssertFalse(HopctlToolCommand.isSHA256(String(repeating: "g", count: 64)))
        XCTAssertFalse(HopctlToolCommand.isSHA256(String(repeating: "a", count: 63)))
        XCTAssertFalse(HopctlToolCommand.isSHA256(String(repeating: "a", count: 65)))
    }

    // MARK: - verb metadata

    func testBridgeVerbsWriteRequests() {
        for verb: HopctlToolCommand.ToolVerb in [.list, .enable, .disable, .remove, .validate] {
            XCTAssertTrue(verb.writesAgentRequest, "\(verb.rawValue) should write an agent request")
        }
    }

    func testLocalVerbsDoNotWriteRequests() {
        for verb: HopctlToolCommand.ToolVerb in [.install, .load, .pack] {
            XCTAssertFalse(verb.writesAgentRequest, "\(verb.rawValue) should be purely local")
        }
    }

    func testAllVerbsHaveRawValues() {
        XCTAssertEqual(HopctlToolCommand.ToolVerb.allCases.count, 8)
        for verb in HopctlToolCommand.ToolVerb.allCases {
            XCTAssertFalse(verb.rawValue.isEmpty)
        }
    }
}
