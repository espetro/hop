import XCTest
@testable import HopCore

final class MCPDomainToolMapTests: XCTestCase {

    // MARK: - timer

    func testTimerStartMapsSeconds() {
        let args = MCPDomainToolMap.timer(["action": "start", "seconds": 300])
        XCTAssertEqual(args, ["timer", "start", "300"])
    }

    func testTimerStartAcceptsDoubleSeconds() {
        let args = MCPDomainToolMap.timer(["action": "start", "seconds": 300.0])
        XCTAssertEqual(args, ["timer", "start", "300"])
    }

    func testTimerPauseReset() {
        XCTAssertEqual(MCPDomainToolMap.timer(["action": "pause"]), ["timer", "pause"])
        XCTAssertEqual(MCPDomainToolMap.timer(["action": "reset"]), ["timer", "reset"])
    }

    func testTimerStopwatch() {
        XCTAssertEqual(MCPDomainToolMap.timer(["action": "stopwatch_start"]), ["stopwatch", "start"])
        XCTAssertEqual(MCPDomainToolMap.timer(["action": "stopwatch_stop"]), ["stopwatch", "stop"])
    }

    func testTimerRejectsUnknownAction() {
        XCTAssertNil(MCPDomainToolMap.timer(["action": "explode"]))
        XCTAssertNil(MCPDomainToolMap.timer([:]))
    }

    func testTimerStartWithoutSecondsIsInvalid() {
        XCTAssertNil(MCPDomainToolMap.timer(["action": "start"]))
    }

    // MARK: - todo

    func testTodoAddMapsText() {
        let args = MCPDomainToolMap.todo(["action": "add", "text": "write tests"])
        XCTAssertEqual(args, ["todo", "add", "write tests"])
    }

    func testTodoCompleteAndDeleteMapID() {
        let id = "abc-def"
        XCTAssertEqual(MCPDomainToolMap.todo(["action": "complete", "id": id]), ["todo", "complete", id])
        XCTAssertEqual(MCPDomainToolMap.todo(["action": "delete", "id": id]), ["todo", "delete", id])
    }

    func testTodoRejectsUnknownAction() {
        XCTAssertNil(MCPDomainToolMap.todo(["action": "explode"]))
        XCTAssertNil(MCPDomainToolMap.todo([:]))
    }

    func testTodoAddWithoutTextIsInvalid() {
        XCTAssertNil(MCPDomainToolMap.todo(["action": "add"]))
    }

    func testTodoCompleteWithoutIDIsInvalid() {
        XCTAssertNil(MCPDomainToolMap.todo(["action": "complete"]))
    }

    // MARK: - tracker

    func testTrackerStartMapsTask() {
        let args = MCPDomainToolMap.tracker(["action": "start", "task": "coding"])
        XCTAssertEqual(args, ["tracker", "start", "coding"])
    }

    func testTrackerStop() {
        XCTAssertEqual(MCPDomainToolMap.tracker(["action": "stop"]), ["tracker", "stop"])
    }

    func testTrackerRejectsUnknownAction() {
        XCTAssertNil(MCPDomainToolMap.tracker(["action": "pause"]))
        XCTAssertNil(MCPDomainToolMap.tracker([:]))
    }

    func testTrackerStartWithoutTaskIsInvalid() {
        XCTAssertNil(MCPDomainToolMap.tracker(["action": "start"]))
    }

    // MARK: - convert

    func testConvertImageMapsPaths() {
        let args = MCPDomainToolMap.convert(["action": "image", "paths": ["/a.png", "/b.png"]])
        XCTAssertEqual(args, ["convert", "image", "/a.png", "/b.png"])
    }

    func testConvertImageAppendsFormat() {
        let args = MCPDomainToolMap.convert(["action": "image", "paths": ["/a.png"], "format": "jpeg"])
        XCTAssertEqual(args, ["convert", "image", "/a.png", "--format", "jpeg"])
    }

    func testConvertRejectsUnknownAction() {
        XCTAssertNil(MCPDomainToolMap.convert(["action": "video", "paths": ["/a.mov"]]))
        XCTAssertNil(MCPDomainToolMap.convert([:]))
    }

    func testConvertImageRequiresPaths() {
        XCTAssertNil(MCPDomainToolMap.convert(["action": "image"]))
        XCTAssertNil(MCPDomainToolMap.convert(["action": "image", "paths": []]))
    }

    // MARK: - secret

    func testSecretSetMapsNameValueAndLifetime() {
        let args = MCPDomainToolMap.secret(["action": "set", "name": "api", "value": "token", "lifetimeHours": 4.0])
        XCTAssertEqual(args, ["secret", "set", "api", "--value", "token", "--lifetime", "4.0"])
    }

    func testSecretSetWithoutLifetime() {
        let args = MCPDomainToolMap.secret(["action": "set", "name": "api", "value": "token"])
        XCTAssertEqual(args, ["secret", "set", "api", "--value", "token"])
    }

    func testSecretGetIncludesSession() {
        let args = MCPDomainToolMap.secret(["action": "get", "name": "api"], sessionID: "session-1")
        XCTAssertEqual(args, ["secret", "get", "api", "--session", "session-1"])
    }

    func testSecretListAndDelete() {
        XCTAssertEqual(MCPDomainToolMap.secret(["action": "list"]), ["secret", "list"])
        XCTAssertEqual(MCPDomainToolMap.secret(["action": "delete", "name": "api"]), ["secret", "delete", "api"])
    }

    func testSecretRejectsUnknownAction() {
        XCTAssertNil(MCPDomainToolMap.secret(["action": "rotate"]))
        XCTAssertNil(MCPDomainToolMap.secret([:]))
    }

    func testSecretSetRequiresNameAndValue() {
        XCTAssertNil(MCPDomainToolMap.secret(["action": "set", "name": "api"]))
        XCTAssertNil(MCPDomainToolMap.secret(["action": "set", "value": "token"]))
    }

    // MARK: - tool

    func testToolListMaps() {
        XCTAssertEqual(MCPDomainToolMap.tool(["action": "list"]), ["tool", "list"])
    }

    func testToolEnableDisableMapID() {
        XCTAssertEqual(MCPDomainToolMap.tool(["action": "enable", "toolID": "hop.demo"]), ["tool", "enable", "hop.demo"])
        XCTAssertEqual(MCPDomainToolMap.tool(["action": "disable", "toolID": "hop.demo"]), ["tool", "disable", "hop.demo"])
    }

    func testToolInstallMapsPathAndSHA() {
        let sha = String(repeating: "a", count: 64)
        let args = MCPDomainToolMap.tool(["action": "install", "path": "/tmp/pkg", "sha256": sha])
        XCTAssertEqual(args, ["tool", "install", "/tmp/pkg", "--sha256", sha])
    }

    func testToolInstallWithoutSHA() {
        let args = MCPDomainToolMap.tool(["action": "install", "path": "/tmp/pkg"])
        XCTAssertEqual(args, ["tool", "install", "/tmp/pkg"])
    }

    func testToolRemoveMapsID() {
        XCTAssertEqual(MCPDomainToolMap.tool(["action": "remove", "toolID": "hop.demo"]), ["tool", "remove", "hop.demo"])
    }

    func testToolValidateMapsPath() {
        XCTAssertEqual(MCPDomainToolMap.tool(["action": "validate", "path": "/tmp/pkg"]), ["tool", "validate", "/tmp/pkg"])
    }

    func testToolRejectsUnknownAction() {
        XCTAssertNil(MCPDomainToolMap.tool(["action": "load"]))
        XCTAssertNil(MCPDomainToolMap.tool([:]))
    }

    func testToolEnableWithoutIDIsInvalid() {
        XCTAssertNil(MCPDomainToolMap.tool(["action": "enable"]))
    }

    func testToolInstallWithoutPathIsInvalid() {
        XCTAssertNil(MCPDomainToolMap.tool(["action": "install"]))
    }

    // MARK: - dispatcher

    func testPositionalArgsDispatchesToDomain() {
        let args = MCPDomainToolMap.positionalArgs(domain: .timer, args: ["action": "pause"])
        XCTAssertEqual(args, ["timer", "pause"])
    }

    func testPositionalArgsPassesSessionIDToSecret() {
        let args = MCPDomainToolMap.positionalArgs(domain: .secret, args: ["action": "get", "name": "api"], sessionID: "abc")
        XCTAssertEqual(args, ["secret", "get", "api", "--session", "abc"])
    }

    func testAllDomainsHaveCases() {
        XCTAssertEqual(MCPDomainToolMap.Domain.allCases.count, 6)
        XCTAssertEqual(Set(MCPDomainToolMap.Domain.allCases.map(\.rawValue)),
                       ["timer", "todo", "tracker", "convert", "secret", "tool"])
    }
}
