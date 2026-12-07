import XCTest
import HopCore
import HopToolKit
@testable import Hop

/// SPEC: the agent bridge dispatches through the verb catalog, not a closed
/// switch. Every verb the confirmed protocol accepts has a handler in the
/// catalog, and the catalog re-validates input against the declared schema
/// before calling the handler.
@MainActor
final class AppAgentVerbCatalogTests: XCTestCase {
    private var model: AppModel!
    private var bridge: AgentBridge!
    private var catalog: AppAgentVerbCatalog!
    private var savedTabs: Any?
    private var savedModel: AppModel?

    override func setUp() async throws {
        try await super.setUp()
        savedTabs = UserDefaults.standard.object(forKey: SettingsKey.panelTabs)
        savedModel = AppModel.sharedModel
        UserDefaults.standard.removeObject(forKey: SettingsKey.panelTabs)
        model = AppModel(preview: true)
        bridge = AgentBridge(directory: FileManager.default.temporaryDirectory)
        catalog = AppAgentVerbCatalog(model: model, bridge: bridge)
    }

    override func tearDown() async throws {
        if let savedTabs { UserDefaults.standard.set(savedTabs, forKey: SettingsKey.panelTabs) }
        else { UserDefaults.standard.removeObject(forKey: SettingsKey.panelTabs) }
        AppModel.sharedModel = savedModel
        model = nil
        bridge = nil
        catalog = nil
        try await super.tearDown()
    }

    // MARK: - Catalog completeness

    func testEveryConfirmedVerbHasACatalogEntry() {
        let confirmedVerbs = AgentCapabilitiesV2.actionNames.filter { !$0.hasPrefix("audio.") }
        for name in confirmedVerbs {
            XCTAssertNotNil(catalog.entries[name], "missing catalog entry for \(name)")
        }
    }

    func testCatalogEntriesHaveValidSchemas() {
        for (name, entry) in catalog.entries {
            // The verb descriptor must carry a non-empty effect and an object schema.
            XCTAssertFalse(entry.verb.effect.isEmpty, "empty effect for \(name)")
            guard case .object = entry.verb.inputSchema else {
                XCTFail("non-object schema for \(name)")
                continue
            }
        }
    }

    // MARK: - Dispatch correctness

    func testTimerStartDispatchesThroughCatalog() throws {
        let data = try request(["do": "timer.start", "seconds": 60])
        let parsed = try AgentRequestV2.parse(data, now: Date())
        let result = catalog.dispatch(parsed, on: model)
        XCTAssertEqual(result.status, "applied")
        XCTAssertEqual(model.engine.duration, 60)
        XCTAssertEqual(model.engine.state, .running)
        model.engine.pause()
    }

    func testTimerPauseRejectsStopwatchMode() throws {
        model.engine.setStopwatch(true)
        let data = try request(["do": "timer.pause"])
        let parsed = try AgentRequestV2.parse(data, now: Date())
        let result = catalog.dispatch(parsed, on: model)
        XCTAssertEqual(result.status, "rejected")
        XCTAssertEqual(result.code, "timer_mode_required")
    }

    func testUnknownVerbReturnsUnsupported() throws {
        let data = try request(["do": "timer.pause"])
        var parsed = try AgentRequestV2.parse(data, now: Date())
        // Override the verb name to something no catalog entry has.
        parsed = AgentRequestV2(id: parsed.id, verbName: "nonexistent.verb", fields: parsed.fields, command: parsed.command)
        let result = catalog.dispatch(parsed, on: model)
        XCTAssertEqual(result.status, "rejected")
        XCTAssertEqual(result.code, "unsupported_command")
    }

    func testAudioVerbReturnsDeferred() throws {
        let data = try request(["do": "audio.master.volume", "direction": "output", "value": 0.5])
        let parsed = try AgentRequestV2.parse(data, now: Date())
        let result = catalog.dispatch(parsed, on: model)
        XCTAssertEqual(result.status, "rejected")
        XCTAssertEqual(result.code, "audio_requires_deferred_execution")
    }

    // MARK: - Result mapping

    func testAppliedResultMapsCorrectly() throws {
        let data = try request(["do": "todo.add", "text": "catalog test"])
        let parsed = try AgentRequestV2.parse(data, now: Date())
        let result = catalog.dispatch(parsed, on: model)
        XCTAssertEqual(result.status, "applied")
        XCTAssertEqual(result.entityIDs.count, 1)
    }

    func testNoChangeResultMapsCorrectly() throws {
        model.engine.setStopwatch(true)
        model.engine.start()
        let data = try request(["do": "stopwatch.start"])
        let parsed = try AgentRequestV2.parse(data, now: Date())
        let result = catalog.dispatch(parsed, on: model)
        XCTAssertEqual(result.status, "no_change")
        XCTAssertEqual(result.code, "already_in_requested_state")
        model.engine.pause()
    }

    func testRejectedResultCarriesErrorCode() throws {
        let data = try request(["do": "todo.complete", "id": UUID().uuidString])
        let parsed = try AgentRequestV2.parse(data, now: Date())
        let result = catalog.dispatch(parsed, on: model)
        XCTAssertEqual(result.status, "rejected")
        XCTAssertEqual(result.code, "todo_not_found")
    }

    func testEntityIDsPassThrough() throws {
        let data = try request(["do": "todo.add", "text": "entity test"])
        let parsed = try AgentRequestV2.parse(data, now: Date())
        let result = catalog.dispatch(parsed, on: model)
        XCTAssertEqual(result.entityIDs.count, 1)
        XCTAssertNotNil(UUID(uuidString: result.entityIDs[0]))
    }

    // MARK: - Tracker

    func testTrackerStartCreatesTask() throws {
        let data = try request(["do": "tracker.start", "task": "catalog tracker test"])
        let parsed = try AgentRequestV2.parse(data, now: Date())
        let result = catalog.dispatch(parsed, on: model)
        XCTAssertEqual(result.status, "applied")
        XCTAssertFalse(result.entityIDs.isEmpty)
    }

    func testTrackerStopWithNoActiveTasksIsNoChange() throws {
        let data = try request(["do": "tracker.stop"])
        let parsed = try AgentRequestV2.parse(data, now: Date())
        let result = catalog.dispatch(parsed, on: model)
        XCTAssertEqual(result.status, "no_change")
    }

    // MARK: - Secrets

    func testSecretListReturnsNames() throws {
        let data = try request(["do": "secret.list"])
        let parsed = try AgentRequestV2.parse(data, now: Date())
        let result = catalog.dispatch(parsed, on: model)
        XCTAssertEqual(result.status, "applied")
    }

    // MARK: - Prompter

    func testPrompterUpsertCreatesScript() throws {
        let data = try request(["do": "prompter.script.upsert", "title": "catalog test script", "text": "hello"])
        let parsed = try AgentRequestV2.parse(data, now: Date())
        let result = catalog.dispatch(parsed, on: model)
        XCTAssertEqual(result.status, "applied")
    }

    // MARK: - Helpers

    private func request(_ command: [String: Any]) throws -> Data {
        let now = Date()
        let iso = ISO8601DateFormatter()
        return try JSONSerialization.data(withJSONObject: [
            "schemaVersion": 2, "id": UUID().uuidString.lowercased(),
            "createdAt": iso.string(from: now.addingTimeInterval(-10)),
            "expiresAt": iso.string(from: now.addingTimeInterval(300)),
            "confirmation": ["method": "client_agent_attestation", "confirmedAt": iso.string(from: now.addingTimeInterval(-5))],
            "command": command
        ], options: .sortedKeys)
    }
}
