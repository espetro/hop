import Foundation
import HopCore
import HopToolKit

/// The built-in agent verb catalog. Every verb the confirmed agent protocol
/// accepts is registered here with a typed schema and a handler that drives
/// the same controllers the panel drives. The registry pattern mirrors
/// `AgentVerbRegistry` (name-keyed, schema-validated, handler-dispatched)
/// but dispatches synchronously on the main actor so the existing
/// `AgentOperationStore.process` path — which journals and publishes
/// results inline — needs no async plumbing.
///
/// Adding a new verb means adding one entry to `builtIns`; the switch in
/// `AgentBridge+V2.performConfirmed` is gone.
@MainActor
struct AppAgentVerbCatalog {
    struct Entry {
        let verb: AgentVerb
        let handler: @MainActor (AgentArguments) throws -> AgentVerbResult
    }

    let entries: [String: Entry]

    init(model: AppModel, bridge: AgentBridge) {
        var all: [String: Entry] = [:]
        for entry in Self.builtIns(model: model, bridge: bridge) {
            all[entry.verb.name] = entry
        }
        self.entries = all
    }

    /// The verb names the confirmed protocol accepts, in the order the
    /// capabilities file lists them. The discovery file and the catalog must
    /// agree: an agent that reads a verb it cannot run is worse than one that
    /// never saw it.
    static func verbNames() -> [String] {
        AgentCapabilitiesV2.actionNames.filter { !$0.hasPrefix("audio.") }
    }

    func dispatch(_ request: AgentRequestV2, on model: AppModel) -> AgentResultV2 {
        let verbName = request.verbName

        // Audio verbs are deferred — they go through performAudio with a callback.
        if verbName.hasPrefix("audio.") {
            return .rejected("audio_requires_deferred_execution")
        }

        guard let entry = entries[verbName] else { return .rejected("unsupported_command") }

        // Convert the raw request fields to AgentArguments for schema validation.
        var args: AgentArguments = [:]
        if let fields = request.fields {
            for (key, value) in fields {
                if key == "do" { continue } // skip the verb key
                args[key] = AgentValue.fromAny(value)
            }
        }

        do {
            try entry.verb.validateInput(args)
            let result = try entry.handler(args)
            return AgentResultV2(
                status: result.status.rawValue,
                code: result.message ?? defaultCode(result.status),
                entityIDs: result.entityIDs
            )
        } catch let error as ToolError {
            return .rejected(toolErrorCode(error))
        } catch {
            return .rejected("execution_failed")
        }
    }

    private func defaultCode(_ status: AgentVerbResult.Status) -> String {
        switch status {
        case .applied: return "applied_to_current_session"
        case .noChange: return "already_in_requested_state"
        case .rejected: return "rejected"
        case .indeterminate: return "execution_unconfirmed"
        case .conflict: return "request_id_reused"
        }
    }

    private func toolErrorCode(_ error: ToolError) -> String {
        switch error {
        case .unknownVerb: return "unsupported_command"
        case .verbUnavailable: return "verb_unavailable"
        case .invalidInput: return "invalid_input"
        case .inactiveTool: return "module_off"
        default: return "execution_failed"
        }
    }

    // MARK: - Built-in verb definitions

    private static func builtIns(model: AppModel, bridge: AgentBridge) -> [Entry] {
        var entries: [Entry] = []

        func register(
            _ name: String,
            schema: AgentSchema = .objectSchema(properties: [:], required: [], additionalProperties: false),
            tier: AgentConsentTier = .reversibleWrite,
            effect: String,
            scope: String? = nil,
            handler: @escaping @MainActor (AgentArguments) throws -> AgentVerbResult
        ) {
            let verb = AgentVerb(name: name, inputSchema: schema, consentTier: tier, effect: effect, scope: scope)
            entries.append(Entry(verb: verb, handler: handler))
        }

        // Timer
        register("timer.start",
                 schema: .objectSchema(
                     properties: ["seconds": .integer(AgentSchemaConstraints(minimum: 1, maximum: 86400))],
                     required: ["seconds"],
                     additionalProperties: false),
                 effect: "Replaces the current timer or stopwatch and clears its progress") { args in
            let seconds = args["seconds"]?.number ?? 0
            model.engine.reset()
            model.engine.setStopwatch(false)
            model.engine.setDuration(TimeInterval(seconds))
            model.engine.start()
            return AgentVerbResult(status: .applied)
        }

        register("timer.pause", effect: "Pauses countdown mode only; rejects stopwatch mode") { _ in
            guard !model.engine.isStopwatch else {
                return AgentVerbResult(status: .rejected, message: "timer_mode_required")
            }
            guard model.engine.state == .running else { return AgentVerbResult(status: .noChange) }
            model.engine.pause()
            return AgentVerbResult(status: .applied)
        }

        register("timer.reset", effect: "Clears countdown progress and work-rest cycle; rejects stopwatch mode") { _ in
            guard !model.engine.isStopwatch else {
                return AgentVerbResult(status: .rejected, message: "timer_mode_required")
            }
            model.engine.reset()
            return AgentVerbResult(status: .applied)
        }

        register("stopwatch.start", effect: "Starts or resumes the stopwatch; running stopwatch is unchanged; rejects a running or paused countdown") { _ in
            if model.engine.isStopwatch {
                if model.engine.state == .running { return AgentVerbResult(status: .noChange) }
                if model.engine.state == .paused { model.engine.resume(); return AgentVerbResult(status: .applied) }
            } else if model.engine.state == .running || model.engine.state == .paused {
                return AgentVerbResult(status: .rejected, message: "timer_in_progress")
            }
            model.engine.setStopwatch(true)
            model.engine.start()
            return AgentVerbResult(status: .applied)
        }

        register("stopwatch.stop", effect: "Pauses stopwatch mode only; rejects countdown mode") { _ in
            guard model.engine.isStopwatch else {
                return AgentVerbResult(status: .rejected, message: "stopwatch_mode_required")
            }
            guard model.engine.state == .running else { return AgentVerbResult(status: .noChange) }
            model.engine.pause()
            return AgentVerbResult(status: .applied)
        }

        // Todo
        register("todo.add",
                 schema: .objectSchema(
                     properties: [
                         "text": .string(AgentSchemaConstraints(minLength: 1, maxLength: 500)),
                         "note": .string(AgentSchemaConstraints(maxLength: 4000)),
                         "important": .boolean,
                     ],
                     required: ["text"],
                     additionalProperties: false),
                 effect: "Creates a new to-do item") { args in
            let text = args["text"]?.string ?? ""
            let note = args["note"]?.string ?? ""
            let important = args["important"]?.bool ?? false
            let before = Set(model.todos.list.items.map(\.id))
            guard let id = model.todos.add(text: text) else {
                return AgentVerbResult(status: .indeterminate)
            }
            if !note.isEmpty { model.todos.setNote(id, to: note) }
            if important { model.todos.setImportant(id, true) }
            let added = model.todos.list.items.filter { !before.contains($0.id) }.map(\.id)
            return AgentVerbResult(
                status: added.count == 1 ? .applied : .indeterminate,
                entityIDs: added.map { $0.uuidString.lowercased() }
            )
        }

        let todoIDSchema = AgentSchema.objectSchema(
            properties: ["id": .string(AgentSchemaConstraints())],
            required: ["id"],
            additionalProperties: false)

        register("todo.complete", schema: todoIDSchema, effect: "Completes the exact task UUID from state") { args in
            guard let text = args["id"]?.string, let id = UUID(uuidString: text) else {
                return AgentVerbResult(status: .rejected, message: "todo_not_found")
            }
            guard let item = model.todos.list.items.first(where: { $0.id == id }) else {
                return AgentVerbResult(status: .rejected, message: "todo_not_found")
            }
            if item.done { return AgentVerbResult(status: .noChange) }
            model.todos.toggle(id)
            return AgentVerbResult(status: .applied, entityIDs: [id.uuidString.lowercased()])
        }

        register("todo.delete", schema: todoIDSchema, effect: "Deletes the exact task UUID from state") { args in
            guard let text = args["id"]?.string, let id = UUID(uuidString: text) else {
                return AgentVerbResult(status: .rejected, message: "todo_not_found")
            }
            guard model.todos.list.items.contains(where: { $0.id == id }) else {
                return AgentVerbResult(status: .rejected, message: "todo_not_found")
            }
            model.todos.delete(id)
            return AgentVerbResult(status: .applied, entityIDs: [id.uuidString.lowercased()])
        }

        // Tracker
        register("tracker.start",
                 schema: .objectSchema(
                     properties: ["task": .string(AgentSchemaConstraints(minLength: 1, maxLength: 500))],
                     required: ["task"],
                     additionalProperties: false),
                 effect: "Starts tracking a task, creating it if needed") { args in
            let name = args["task"]?.string ?? ""
            let matches = model.tracker.engine.data.tasks.filter {
                $0.name.compare(name, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame
            }
            guard matches.count < 2 else {
                return AgentVerbResult(status: .rejected, message: "ambiguous_tracking_task")
            }
            if let task = matches.first, model.tracker.engine.activeTaskIDs.contains(task.id) {
                return AgentVerbResult(status: .noChange)
            }
            let existing = model.tracker.engine.data.tasks.first {
                $0.name.compare(name, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame
            }
            let id = existing?.id ?? model.tracker.engine.addTask(name: name)
            model.tracker.engine.start(taskID: id)
            let ids = model.tracker.engine.data.tasks.filter {
                $0.name.compare(name, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame
            }.map(\.id)
            return AgentVerbResult(status: .applied, entityIDs: ids.map { $0.uuidString.lowercased() })
        }

        register("tracker.stop", effect: "Ends all active tracking sessions", scope: "all_active_tracking_sessions") { _ in
            let ids = Array(model.tracker.engine.activeTaskIDs)
            if ids.isEmpty { return AgentVerbResult(status: .noChange) }
            model.tracker.engine.stopActive()
            for id in ids { model.tracker.engine.commitRun(taskID: id) }
            return AgentVerbResult(status: .applied, entityIDs: ids.map { $0.uuidString.lowercased() })
        }

        // Prompter
        register("prompter.script.upsert",
                 schema: .objectSchema(
                     properties: [
                         "title": .string(AgentSchemaConstraints(minLength: 1, maxLength: 500)),
                         "text": .string(AgentSchemaConstraints(maxLength: 200000)),
                     ],
                     required: ["title"],
                     additionalProperties: false),
                 effect: "Creates the script or overwrites the one its sanitized title names; does not select or display it") { args in
            let title = args["title"]?.string ?? ""
            let text = args["text"]?.string ?? ""
            let prompter = model.prompter
            let wanted = PrompterLibrary.sanitized(title)
            do {
                if let existing = prompter.scripts.first(where: { $0.id.lowercased() == wanted.lowercased() }) {
                    try prompter.save(id: existing.id, text: text)
                    return AgentVerbResult(status: .applied)
                }
                guard prompter.createScript(title: title, text: text) != nil else {
                    return AgentVerbResult(status: .rejected, message: "script_write_failed")
                }
                return AgentVerbResult(status: .applied)
            } catch {
                return AgentVerbResult(status: .rejected, message: "script_write_failed")
            }
        }

        let prompterTitleSchema = AgentSchema.objectSchema(
            properties: ["title": .string(AgentSchemaConstraints(minLength: 1, maxLength: 500))],
            required: ["title"],
            additionalProperties: false)

        register("prompter.script.delete", schema: prompterTitleSchema,
                 effect: "Deletes the script its sanitized title names; rejects a title no script carries") { args in
            let title = args["title"]?.string ?? ""
            let prompter = model.prompter
            let wanted = PrompterLibrary.sanitized(title)
            guard let existing = prompter.scripts.first(where: { $0.id.lowercased() == wanted.lowercased() }) else {
                return AgentVerbResult(status: .rejected, message: "script_not_found")
            }
            do { try prompter.delete(id: existing.id) } catch {
                return AgentVerbResult(status: .rejected, message: "script_write_failed")
            }
            return AgentVerbResult(status: .applied)
        }

        register("prompter.script.show", schema: prompterTitleSchema,
                 effect: "Selects the script and expands the panel; rejects when the prompter module is off") { args in
            let title = args["title"]?.string ?? ""
            let prompter = model.prompter
            guard ModuleActivation.isOn(PrompterController.moduleID) else {
                return AgentVerbResult(status: .rejected, message: "module_off")
            }
            let wanted = PrompterLibrary.sanitized(title)
            guard let existing = prompter.scripts.first(where: { $0.id.lowercased() == wanted.lowercased() }) else {
                return AgentVerbResult(status: .rejected, message: "script_not_found")
            }
            if prompter.current?.id == existing.id, prompter.state == .expanded {
                return AgentVerbResult(status: .noChange)
            }
            prompter.show(id: existing.id)
            return AgentVerbResult(status: .applied)
        }

        register("prompter.play",
                 effect: "Starts the current script scrolling, expanding the panel when needed; rejects when nothing is selected or the module is off") { _ in
            let prompter = model.prompter
            guard ModuleActivation.isOn(PrompterController.moduleID) else {
                return AgentVerbResult(status: .rejected, message: "module_off")
            }
            guard prompter.current != nil else {
                return AgentVerbResult(status: .rejected, message: "no_script_selected")
            }
            if prompter.state != .expanded { prompter.expand() }
            if prompter.isPlaying { return AgentVerbResult(status: .noChange) }
            prompter.togglePlay()
            return AgentVerbResult(status: .applied)
        }

        // Convert
        register("convert.image",
                 schema: .objectSchema(
                     properties: [
                         "paths": .array(items: .string(AgentSchemaConstraints(minLength: 1, maxLength: 1024)),
                                         constraints: AgentSchemaConstraints(minItems: 1, maxItems: 20)),
                         "format": .string(AgentSchemaConstraints(enumValues: [.string("png"), .string("jpeg"), .string("heic"), .string("tiff"), .string("webp")])),
                         "scale": .number(AgentSchemaConstraints(minimum: 0.05, maximum: 1.0)),
                         "quality": .number(AgentSchemaConstraints(minimum: 0.1, maximum: 1.0)),
                         "out": .string(AgentSchemaConstraints(minLength: 1, maxLength: 1024)),
                     ],
                     required: ["paths"],
                     additionalProperties: false),
                 effect: "Converts images to the specified format with optional scaling and quality") { args in
            let paths = (args["paths"]?.array ?? []).compactMap { $0.string }
            let format = args["format"]?.string ?? "png"
            let scale = args["scale"]?.number ?? 1.0
            let quality = args["quality"]?.number ?? 0.85
            let out = args["out"]?.string
            let fm = FileManager.default
            var outDir: URL?
            if let out {
                var isDir: ObjCBool = false
                guard fm.fileExists(atPath: out, isDirectory: &isDir), isDir.boolValue else {
                    return AgentVerbResult(status: .rejected, message: "output_directory_missing")
                }
                outDir = URL(fileURLWithPath: out)
            }
            var written: [String] = []
            for path in paths {
                let url = URL(fileURLWithPath: path)
                guard fm.fileExists(atPath: path), FileConverter.classify(url) == .image else {
                    return AgentVerbResult(status: .rejected, message: "not_an_image: \(url.lastPathComponent)")
                }
                let dir = outDir ?? url.deletingLastPathComponent()
                guard let result = FileConverter.convertImage(url, to: dir, format: format, scale: scale, quality: quality) else {
                    return AgentVerbResult(status: .rejected, message: "conversion_failed: \(url.lastPathComponent)")
                }
                written.append(result.path)
            }
            return AgentVerbResult(status: .applied, entityIDs: written)
        }

        // Secrets
        register("secret.set",
                 schema: .objectSchema(
                     properties: [
                         "name": .string(AgentSchemaConstraints(minLength: 1, maxLength: 64)),
                         "value": .string(AgentSchemaConstraints(minLength: 1, maxLength: 8192)),
                         "lifetimeHours": .number(AgentSchemaConstraints(minimum: 0.25, maximum: 8760)),
                     ],
                     required: ["name", "value"],
                     additionalProperties: false),
                 tier: .commit,
                 effect: "Stores a named secret in the system keychain") { args in
            let name = args["name"]?.string ?? ""
            let value = args["value"]?.string ?? ""
            let lifetimeHours = args["lifetimeHours"]?.number
            do {
                try SecretStore().set(name: name, value: value, lifetimeHours: lifetimeHours)
                return AgentVerbResult(status: .applied)
            } catch {
                return AgentVerbResult(status: .rejected, message: "secret_write_failed")
            }
        }

        register("secret.delete",
                 schema: .objectSchema(
                     properties: ["name": .string(AgentSchemaConstraints(minLength: 1, maxLength: 64))],
                     required: ["name"],
                     additionalProperties: false),
                 effect: "Deletes a named secret from the keychain") { args in
            let name = args["name"]?.string ?? ""
            do {
                return try SecretStore().delete(name: name)
                    ? AgentVerbResult(status: .applied)
                    : AgentVerbResult(status: .noChange)
            } catch {
                return AgentVerbResult(status: .rejected, message: "secret_delete_failed")
            }
        }

        register("secret.list", tier: .read, effect: "Lists stored secret names") { _ in
            AgentVerbResult(status: .applied, entityIDs: SecretStore().list())
        }

        register("secret.get",
                 schema: .objectSchema(
                     properties: [
                         "name": .string(AgentSchemaConstraints(minLength: 1, maxLength: 64)),
                         "session": .string(AgentSchemaConstraints(minLength: 1, maxLength: 128)),
                     ],
                     required: ["name", "session"],
                     additionalProperties: false),
                 tier: .read,
                 effect: "Retrieves a secret value with approval gating") { args in
            let name = args["name"]?.string ?? ""
            let session = args["session"]?.string ?? ""
            let result = bridge.performSecretGet(name: name, session: session)
            return AgentVerbResult(
                status: AgentVerbResult.Status(rawValue: result.status) ?? .rejected,
                message: result.code,
                entityIDs: result.entityIDs
            )
        }

        // QA (debug/dev only)
        register("qa.state", tier: .read, effect: "Returns the QA harness state") { _ in
            guard QAHarness.enabled else {
                return AgentVerbResult(status: .rejected, message: "qa_unavailable")
            }
            if let data = try? JSONSerialization.data(withJSONObject: QAHarness.state(), options: [.sortedKeys]),
               let text = String(data: data, encoding: .utf8) {
                return AgentVerbResult(status: .applied, message: "qa_state", entityIDs: [text])
            }
            return AgentVerbResult(status: .applied, message: "qa_state")
        }

        register("qa.open", effect: "Opens the panel") { _ in
            guard QAHarness.enabled else {
                return AgentVerbResult(status: .rejected, message: "qa_unavailable")
            }
            bridge.onOpenPanel?()
            return AgentVerbResult(status: .applied)
        }

        register("qa.press",
                 schema: .objectSchema(
                     properties: ["control": .string(AgentSchemaConstraints(minLength: 1, maxLength: 128))],
                     required: ["control"],
                     additionalProperties: false),
                 effect: "Presses a semantic control by identifier") { args in
            guard QAHarness.enabled else {
                return AgentVerbResult(status: .rejected, message: "qa_unavailable")
            }
            let control = args["control"]?.string ?? ""
            let result = QAHarness.press(control, on: model)
            return AgentVerbResult(
                status: AgentVerbResult.Status(rawValue: result.status) ?? .rejected,
                message: result.code,
                entityIDs: result.entityIDs
            )
        }

        register("qa.drag",
                 schema: .objectSchema(
                     properties: [
                         "module": .string(AgentSchemaConstraints(minLength: 1, maxLength: 64)),
                         "tab": .integer(AgentSchemaConstraints(minimum: 0, maximum: 30)),
                         "index": .integer(AgentSchemaConstraints(minimum: 0, maximum: 200)),
                     ],
                     required: ["module", "tab", "index"],
                     additionalProperties: false),
                 effect: "Drags a module chip to a new position") { args in
            guard QAHarness.enabled else {
                return AgentVerbResult(status: .rejected, message: "qa_unavailable")
            }
            let module = args["module"]?.string ?? ""
            let tab = Int(args["tab"]?.number ?? 0)
            let index = Int(args["index"]?.number ?? 0)
            let result = QAHarness.drag(module: module, tab: tab, index: index)
            return AgentVerbResult(
                status: AgentVerbResult.Status(rawValue: result.status) ?? .rejected,
                message: result.code,
                entityIDs: result.entityIDs
            )
        }

        register("qa.capture",
                 schema: .objectSchema(
                     properties: ["path": .string(AgentSchemaConstraints(minLength: 1, maxLength: 1024))],
                     required: ["path"],
                     additionalProperties: false),
                 effect: "Captures the panel window to a PNG file") { args in
            guard QAHarness.enabled else {
                return AgentVerbResult(status: .rejected, message: "qa_unavailable")
            }
            let path = args["path"]?.string ?? ""
            let result = QAHarness.capture(to: path)
            return AgentVerbResult(
                status: AgentVerbResult.Status(rawValue: result.status) ?? .rejected,
                message: result.code,
                entityIDs: result.entityIDs
            )
        }

        return entries
    }
}
