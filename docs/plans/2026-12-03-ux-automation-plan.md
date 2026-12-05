# UX overhaul and QA automation: multi-stage plan

## Status (2026-12-04)

Shipped upstream as minimal PRs, each with a linked issue, all merged to the fork's `develop`:

- clipboard shift-click open: PR #32 / issue #31
- stage 1a add-space cap affordance: PR #34 / issue #33
- stage 1b hotkey opt-in for fresh installs: PR #36 / issue #35 (with the follow-up hardening: install class captured once, absent keys seeded every launch so future modules inherit it)
- stage 5 hopctl CLI with validate/verify: PR #38 / issue #37
- stage 6 prompter agent verbs: PR #40 / issue #39
- stage 7a file shelf (files and folders park beside apps): PR #42 / issue #41
- stage 2 (partial) position memory in PanelTabsModel: PR #44 / issue #43 — the shared catalog UI component half remains
- stage 8 (partial) secrets substitution/scrubbing core: PR #46 / issue #45 — listener, approval flow and keychain wiring remain
- stage 9 (partial) drum physics + streak math: PR #48 / issue #47 — drum UI, heatmap rendering, timer-to-task linkage remain. NOTE: DateComponents isLeapMonth nil-vs-false hash trap fixed in StreakMath.components

Fork releases: `2.6.0-20261204-1` (stages 1a/1b + clipboard), `2.6.0-20261204-2` (stages 5/6/7a), both installed to ~/Applications/Hop.app. NOTE: fork-release.sh only installs when `--install` is the FIRST argument; release 2 was installed manually from the zip.

Remaining: stage 2 catalog UI component, stage 3 organizer, stage 4 onboarding, stage 0 QA harness, stage 8 secrets broker, stage 9 timer/streak. PanelView.swift organizer structure: modulesTable at ~4548 renders one column per tab plus addColumnStub; chips drag via chipDragGesture -> applyChipDrop -> placeModule -> applyDrop/move; deactivation is hidden-in-place (setModuleHidden), the inactive bucket is legacy-only (liftInactiveIntoHidden).

Fork release process: `scripts/fork-release.sh [--install]` — tags `<version>-<yyyymmdd>-<iteration>`, builds the release-optimized dev bundle ad hoc (no Developer ID on this machine: hardware service and network filter are not embedded), pushes the tag, creates the GitHub release on espetro/hop with the zip artifact, and refreshes ~/Applications/Hop.app (first install keeps the previous app as Hop-upstream-backup.app). First release: `2.6.0-20261204-1`.


Basis: research rounds of 2026-12-03 (onboarding friction, organizer, shortcut defaults, agent control plane, file shelf, vortex/daily-notch imports). Stage: planning, no implementation approved beyond what each stage gates say. Owner decisions in docs/spec.md that conflict with a stage are listed in it explicitly; the stage starts only after Anton signs off on the reversal.

## Status (2026-12-05, final)

All stages shipped. Upstream PRs: #32 clipboard shift-open, #34 add-space affordance, #36 hotkey opt-in, #38 hopctl, #40 prompter verbs, #42 file shelf, #44 placement memory, #46 secrets scrubbing core, #48 drum/streak logic, #50 catalog component, #52 organizer, #54 onboarding compression, #56 convert verb, #58 secrets broker, #60 drum/heatmap UI, #62 QA harness — each with a linked issue.
The XCUITest spike resolved as outcome two: semantic driving is the regression net, real-event chain is a scoped manual checklist once per release.
Final release 2.6.0-20261205-6 installed and verified end to end on the dev machine: convert wrote a real jpeg, qa.press set the timer, qa.capture produced a correctly-oriented panel PNG, the secrets approval surfaced approval_required, and the app survived the crash-guard window.
Two live-caught defects shipped fixed in that release: hidden-module sets crash JSONSerialization (uncatchable ObjC exception), and a default-mode timer never fires inside a modal runloop — the approval timeout now sits in common modes.

## Stage 0: QA automation infrastructure

Everything after this stage is verified through it, so it comes first and is small on purpose.

### 0.1 In-app capture (window → PNG/frames)

What Lilo's `window_capture` proves: an app can render its own windows to PNG from inside, with no Screen Recording permission and no `screencapture`. Hop's `--snapshot` already renders offline, but only fixed scenarios in a fresh process.

Build: a debug-only `qa.capture` command that renders a named live surface (panel space, settings tab, onboarding step, converter window) to a PNG path, plus `qa.record start/stop` writing frames at 10–15 fps while a scenario runs. Frames join to GIF/mp4 in the harness with ffmpeg; the app itself never shells out.

### 0.2 Semantic driving and state dump

What vortex's `OnboardingQA` proves: for a native SwiftUI app there is no DOM, but there is a semantic layer — commands that "do only what the user could" (the window must be visible, the button must exist) plus a machine-readable state dump. SwiftUI intent handlers are already separate from view rendering in most of Hop.

Build: a `qa` verb namespace on the existing protocol-2 file bridge, gated to debug/dev bundle builds only:

- `qa.open` — panel on a space, settings on a section, onboarding at a step.
- `qa.press` — a semantic control id (module switch, preset chip, tab header, add-space tile). Pressing throws when the control is not there or not enabled, exactly what a user would hit.
- `qa.drag` — move a module chip to a column/position through the same model mutations the gesture recognizer calls.
- `qa.state` — JSON dump: tabs and module placement, hidden set, onboarding step, timer state, clipboard count. The verification half of every test.
- `qa.capture` / `qa.record` — from 0.1.

Views get stable accessibility identifiers as part of this — they double as QA ids and improve VoiceOver, which the onboarding redesign needs anyway.

### 0.3 XCUITest spike, timeboxed

One question only: can XCUITest on this macOS drive the real event chain of a menu-bar app — open the status-item panel, hover a row, hold shift, drag a chip — without an Accessibility grant dance on every machine. Timebox to a day. Three outcomes:

- Works: a thin smoke suite (five to ten cases) covers the real event chain for riskiest gestures (shift-hover open, chip drag, panel open). Everything else stays semantic.
- Fragile: semantic driving becomes the regression net, real-event testing becomes a flagged manual pass once per release, scoped to a checklist of gestures.
- Grant friction but works on this machine: the suite runs as pre-release evidence on the dev machine only, never in CI.

### 0.4 Harness runner

A script (node or shell, next to `scripts/`) that: boots a QA build with an isolated Application Support directory (the `.dev` bundle id already isolates storage), writes protocol-2 requests, waits for results, captures screenshots/frames per scenario, and emits one artifact folder per run. This runner is a dev-machine tool, not part of `check-release` — the release gate's mandatory sandbox forbids real GUI driving, and that split is deliberate: check-release stays the correctness gate, the harness produces interaction evidence.

### 0.5 ffmpeg dependency for video

Frames→video needs ffmpeg. Check availability; if absent, GIF assembly through ImageIO in a small Swift helper instead. Decide in the spike.

## Stage 1: Truth fixes (small, high friction relief)

### 1a. Add-space discoverability

The four-space cap consumed by the canonical default makes the add tile invisible. Decide one: render a disabled plus tile explaining the cap, or seed three canonical spaces leaving one slot open, or raise the cap with horizontal scrolling. Recommendation: disabled tile with explanation now (one day), cap model rethink with the organizer redesign in stage 3.

Verification: unit tests on `PanelTabsModel` cap behavior (exist partly), screenshot of the organizer at cap, semantic `qa.press` on the disabled tile asserting the explanation shows.

Manual residue: none.

### 1b. Shortcut default policy reversal

Spec conflict: the 2026-09-08 decision (every module ships a mnemonic key) must be explicitly superseded. Implementation: tri-state hotkey storage (missing key no longer means default-on for fresh installs), migration writing current effective combos for existing users so nothing silently changes for them, zone hotkeys off by default for fresh installs, per-module "Shortcut: off" control appearing in the catalog rows (used in stages 2–4).

Verification: migration logic is pure UserDefaults work — full unit coverage, including upgrade paths (fresh, pre-change user with/without custom combos). Carbon conflict registration is testable in-process. Screenshots of shortcut settings states.

Manual residue, flagged: one pass confirming no regression with the user's actual global shortcuts on their machine — inherently machine-specific, ten minutes, once.

## Stage 2: Shared module catalog component

The single component both the organizer redesign and the onboarding compression need: grouped catalog rows (grouping already exists in `ModuleCatalog.onboardingGroups`), each row with a compact preview hook, enable state, permission cost chip, shortcut opt-in control, automation-availability note. Position memory (`lastPlacement` per module) added to `PanelTabsModel` so leaving the spatial view loses nothing.

Verification: pure placement/memory logic fully unit-tested. Component screenshots in all density states. This stage is mostly invisible on its own — it ships behind the existing UIs.

Manual residue: none.

## Stage 3: Android-pattern organizer

Visible-only columns on top, categorized catalog tray below, tap-to-add/remove beside drag, shelves get their own row type. The stale "inactive column" comment goes; the spec gets the new truth.

Verification: drop resolver and placement logic are already substantially pure — extend coverage to every reorder/hide/show path. Semantic `qa.drag` scenarios cover arrangement end-to-end with state-dump assertions. Video evidence: recorded drag scenarios. Real-pointer drag of the insertion indicator — one XCUITest smoke if the spike succeeded, else flagged manual once per release.

Manual residue: drag feel signoff, once, at design review.

## Stage 4: Onboarding compression

Five steps instead of fifteen: start / choose tools (the stage-2 catalog with expandable previews) / arrange panel (optional) / adaptive permissions / done. Adaptive means only permissions of enabled modules appear — the vortex permission-derivation model. No-close policy revisited: closing keeps the page and offers continue-setup, the vortex pattern, instead of a forced watertight wizard.

Spec conflicts to supersede explicitly: full-picture rows on every module screen (replaced by selected-preview), the no-close rule, seeding everything on before consent.

Verification: onboarding is the most automatable surface in the app — deterministic window, demo data everywhere. Semantic drive-throughs of every path (skip everything, enable all, mixed, close-and-resume, permission-skipped) with state dumps, screenshots of every step in every language (extends make-screens), video of the golden path. Permission system dialogs themselves are not automatable; permission *states* are simulated through the QA shell the way vortex does (`sim shell`), and real grants are the one manual residue.

Manual residue, flagged: one real-permission pass per release (mic/screen/accessibility grant and deny paths), fifteen minutes — macOS TCC state cannot be automated or reset cleanly. Everything else automated.

## Stage 5: Agent CLI (`hopctl`) with validate/verify

Shared command construction/validation in HopCore, CLI driving protocol-2 files, `--wait`, `--timeout`, machine-readable JSON output with verification re-reads, `validate` as a first-class dry-run verb. Covers todos, timer, tracker, audio first — the existing confirmed surface.

Verification: this stage needs no UI testing at all — CLI in/out tests against a running QA instance, plus the validation matrix as unit tests. Highest automation ratio in the plan.

Manual residue: none.

## Stage 6: Prompter agent actions

`prompter.script.upsert/list/delete/show/play` through protocol 2 with validation (title sanitization, collision, size, module-enabled state) and verification reporting distinguishing written/selected/displaying.

Verification: same as stage 5, plus screenshots of prompter states driven by scripts. Manual residue: none.

## Stage 7: File shelf phase 1 + converter quick path

Generalize the shelf model beyond `.app` (drop the extension guard, `NSWorkspace.open` for non-apps, Quick Look thumbnails, copy-rule for temp files the way vortex does). Panel drop overlay routing files to file-capable enabled tools. `hopctl convert image` for the agent use case — the actor best placed to compress for token budget is often the agent itself. Menu-bar-icon drop is investigated, not committed: vortex documents drops never reaching the app on macOS 26 because Control Center draws the icon — this needs a ten-minute manual spike on the target OS before any UX is built on it, and it is flagged as the one manual item here precisely because automation cannot answer it.

Verification: shelf model tests, drop-resolution tests, CLI conversion tests, screenshots of shelf/drop overlay states, video of a drag-into-panel scenario. Drag-out into other apps is manual-flagged once per release (cross-app drags are beyond practical automation).

Manual residue: the macOS 26/27 menu-bar drop spike (once, blocks design); drag-out pass per release.

## Stage 8: Secrets broker MCP

The one justified loopback listener: keys in the login keychain, `{{name}}` substitution into shell variables never command text, output scrubbing including base64/URL-encoded/JSON-escaped forms, per-key per-session approval with timeout-denial, key lifetimes, no usage log. Onboarding/connect flow that finds and configures the agent CLI itself, the vortex connect-step pattern.

Verification: substitution and scrubbing are pure functions with adversarial test vectors — the security core is the most testable part. Approval flow through QA-simulated notifications. Keychain operations run in the test process fine. Manual residue: one end-to-end pass with a real agent client (Claude Code) per release — the interoperability surface is the part no simulation proves.

## Stage 9: Timer drum + streak heatmap (lower priority, independent)

Drum: linear minute control with haptic ticks, quick starts, `+5 min` on the expiry notification, resets to 5 on show. Hop's digit-scrubbing stays for precision. Heatmap: streak visualization on tracker data, timer-to-task linkage is the invasive part and can be descoped independently.

Verification: drum physics (snapping, coasting, end behavior) as pure logic; haptic feel is design signoff once, not regression testing. Heatmap is pure date math plus snapshot rendering in all sizes. Manual residue: feel signoff once each.

## Automation assessment summary

What this plan automates away: every regression pass of every flow above, in every language, with screenshot and video artifacts produced by the harness itself. The residual manual surface, all of it flagged in the stages rather than discovered late:

1. Real permission grants/denials — macOS TCC cannot be automated or cleanly reset. Once per release, fifteen minutes.
2. Drag-out into other applications — cross-app synthetic drags are unreliable by nature. Once per release where shelf/converter changed.
3. Menu-bar drop spike — once ever, before stage 7 design commits.
4. Real-agent interoperability for secrets — once per release after stage 8.
5. Feel signoffs (drum haptics, drag physics) — once each at design review, never regression.
6. Shortcut conflict smoke on the real machine — once after stage 1b.

Everything else — onboarding paths, organizer arrangements, catalog states, migrations, agent protocol roundtrips, prompter scripting, conversion, scrubbing security, heatmap math — runs unattended and produces its own visual evidence. The XCUITest spike in stage 0 decides whether even the real-event chain (true hovers, true drags, true modifier holds) joins the automated net or stays a scoped manual checklist; either way the plan names it in advance rather than discovering it.

## Architecture decisions (2026-12-04 review)

### One binary, two front-ends: `hopctl` with an `mcp` subcommand

Assessment outcome: adopt a single CLI rather than a separate CLI plus MCP server. `hopctl` carries the verb surface (`todo add`, `prompter script upsert`, `convert image`, `validate`, `exec`, `capabilities`, `state`); `hopctl mcp` is the same binary serving MCP over stdio, exposing the same verbs as MCP tools.

Why, in maintenance terms:

- One argument parser, one validation path, one machine-readable output layer. MCP tools are thin adapters mapping tool calls onto the same HopCore library the CLI verbs use, so a new verb becomes a new tool by declaration, not by a second implementation.
- One release artifact versioned with the app. Two binaries drift; a stdio child cannot drift from itself.
- MCP's schema discovery is the machine-facing front-end, the CLI is the human/script-facing one. Neither is a superset; both project one capability model in HopCore, which is where the tests live.
- Exceptions are human-only verbs (interactive wizards, if any) that declare themselves non-MCP. Nothing the other way around.

The secrets broker (stage 8) fits the same shape, which was the deciding test: `hopctl mcp` IS a live long-lived process owned by the MCP client, so per-session approval state can live in it, while approval prompts round-trip to the running Hop.app through protocol 2. What the broker must NOT become is a listener inside the GUI app — the no-network-listener principle survives intact. The one rejected shape is a separate broker daemon: a third process lifetime to reason about, for no capability the stdio process lacks.

Lilo is the local precedent: `lilo-mcp` speaks stdio JSON-RPC and `agent_call.mjs` drives it. Hop goes one step simpler by folding CLI and MCP into one binary.

### Feature slicing: evolutionary vertical slices on the existing two-layer pattern

Assessment outcome: feature-based vertical slicing, applied incrementally — not a restructure. The reasoning is constrained by one fact: every change ships upstream as a minimal PR Anton can review, so any big-bang architecture move is dead on arrival regardless of merit.

What Hop already has is a working two-layer pattern: pure, testable logic in HopCore (`ClipboardRules`, `TimerEngine`, `AgentCommandParser`), thin AppKit/SwiftUI shell in Hop. This is most of what vertical slice architecture buys — independent feature testability — so the marginal value of imported frameworks is low. What is missing is slice cohesion in the shell: `PanelView.swift` (5k+ lines) hosts many modules' UI and `App.swift` wires everything centrally, so each new feature touches shared files and each upstream PR becomes invasive by necessity.

The adopted rules:

1. Every NEW feature of this plan lands as a vertical slice: co-located controller/view files, a pure HopCore core with tests, registration in one place. File shelf, secrets, drum, heatmap all start sliced.
2. `ModuleCatalog` becomes the single registration point incrementally: onboarding grouping, settings sections, hotkeys, agent capabilities and catalog rows derive from module declarations rather than parallel lists. This is the highest-ROI structural change in the plan because stages 2–7 each add or reshape features, and it converts future PRs from invasive to additive. It lands in slices, one derived consumer at a time, never as a rewrite.
3. Existing code gets sliced only when a feature PR touches it (boy-scout rule). No dedicated refactoring PRs — they have no user-visible ROI, cannot be measured, and are unmergeable upstream.
4. Explicitly rejected: full VSA restructure (unmergeable diff, no measurable ROI), Clean Architecture taxonomy (the two-layer pattern already works; foreign vocabulary is pure cost), a composable-architecture framework dependency (vortex's TCA works for vortex; importing it means rewriting working code and a permanent dependency).

### ROI/TTV discipline per PR

Following the Lilo contribution culture, every upstream PR carries measured impact, not taste: onboarding step count 15→5, fresh-install claimed global hotkeys ~30→0, minutes-to-first-panel-value, converter output bytes for the agent-token use case, test counts added. PRs that cannot state a measurement say so explicitly and name who decides. Each PR is minimal and independently mergeable; fork `develop` integrates everything regardless of upstream merge pace, so upstream latency never blocks the user's own install.

## Sequencing rationale

Stage 0 first because every later stage's verification depends on it. Stage 1 because it is small, high-friction, and its migration semantics must exist before any UI exposes shortcut toggles. Stage 2 before 3 and 4 because both consume the catalog. Stage 5 before 6 and 7 because the CLI/validate surface is their foundation. Stage 8 isolated because it is the only networking-adjacent security surface and deserves undivided review. Stage 9 last because nothing depends on it.

Each stage is independently shippable behind the existing UI where possible, so a pause anywhere leaves the app coherent.
