import SwiftUI
import HopCore
import AppKit

/// The automation page of the settings window: how an agent, a script or a
/// shortcut reaches Hop. The features themselves — the file bridge, hopctl,
/// the MCP server, hop:// links — shipped without a surface anywhere in the
/// app, so they were undiscoverable unless one read the repository. This page
/// is the surface: what each piece is, where it lives, and the exact text to
/// paste, copyable in one click rather than transcribed.
/// SPEC: docs/spec.md — "Agent bridge".
struct AutomationSettingsView: View {
    let lang: AppLanguage

    @State private var copied: String? = nil
    @State private var harnessStatuses: [String: AgentHarnessStatus] = [:]
    @State private var harnessBusy: String? = nil
    @State private var harnessNote: String? = nil
    @State private var cliInstalled = false

    private func t(_ key: L10nKey) -> String { L10n.t(key, lang) }

    /// The harnesses the page lists: installed ones only — a row for an app
    /// that is not there is noise, and "not installed" is what the store
    /// badge already says.
    private var visibleHarnesses: [AgentHarness] {
        AgentHarnessSetup.all.filter { AgentHarnessSetup.isInstalled($0) }
    }

    /// ~/.local/bin/hopctl — where the page offers to link the CLI so agents
    /// and shell scripts find it without a PATH edit.
    private var cliLink: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".local/bin/hopctl")
    }

    private func refreshHarnesses() {
        var statuses: [String: AgentHarnessStatus] = [:]
        for harness in AgentHarnessSetup.all {
            statuses[harness.id] = AgentHarnessSetup.status(of: harness)
        }
        harnessStatuses = statuses
        cliInstalled = FileManager.default.fileExists(atPath: cliLink.path)
    }

    private func connectHarness(_ harness: AgentHarness) {
        harnessBusy = harness.id
        harnessNote = nil
        Task { @MainActor in
            do {
                let note = try await AgentHarnessSetup.connect(harness)
                harnessNote = "\(harness.name): \(note)"
            } catch {
                harnessNote = "\(harness.name): \(error.localizedDescription)"
            }
            harnessBusy = nil
            refreshHarnesses()
        }
    }

    private func installCLI() {
        do {
            let fm = FileManager.default
            try fm.createDirectory(at: cliLink.deletingLastPathComponent(),
                                   withIntermediateDirectories: true)
            if fm.fileExists(atPath: cliLink.path) { try fm.removeItem(at: cliLink) }
            try fm.createSymbolicLink(at: cliLink, withDestinationURL:
                URL(fileURLWithPath: AgentHarnessSetup.hopctlPath))
            cliInstalled = true
        } catch {
            harnessNote = error.localizedDescription
        }
    }

    /// The bridge's directory: the same Application Support folder the todos
    /// store computes, where agent-state.json and agent-commands.json live.
    private var bridgeDirectory: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent(Bundle.storageIdentifier, isDirectory: true)
    }

    /// hopctl ships inside the bundle, signed with the app it drives.
    private var hopctlPath: String {
        Bundle.main.bundleURL.appendingPathComponent("Contents/MacOS/hopctl").path
    }

    private var mcpConfig: String {
        """
        {
          "mcpServers": {
            "hop": {
              "command": "\(hopctlPath)",
              "args": ["mcp"]
            }
          }
        }
        """
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            // The file bridge: what it is and where it lives.
            SettingsCard {
                row(title: t(.automationBridgeTitle), note: t(.automationBridgeNote))
                SettingsRule()
                HStack(spacing: 8) {
                    pathText(bridgeDirectory.path)
                    Spacer()
                    copyButton(bridgeDirectory.path, id: "bridge")
                    Button(t(.automationReveal)) {
                        NSWorkspace.shared.activateFileViewerSelecting([bridgeDirectory])
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
            }

            // hopctl: the CLI, inside the bundle since it shipped nowhere else.
            SettingsCard {
                row(title: t(.automationHopctlTitle), note: t(.automationHopctlNote))
                SettingsRule()
                HStack(spacing: 8) {
                    pathText(hopctlPath)
                    Spacer()
                    copyButton(hopctlPath, id: "hopctl")
                }
                SettingsRule()
                HStack(spacing: 8) {
                    pathText("sudo ln -sf \"\(hopctlPath)\" /usr/local/bin/hopctl")
                    Spacer()
                    copyButton("sudo ln -sf \"\(hopctlPath)\" /usr/local/bin/hopctl", id: "link")
                }
                SettingsNote(text: t(.automationHopctlLinkNote))
            }

            // The MCP server: the exact block the client's config file wants.
            SettingsCard {
                row(title: t(.automationMcpTitle), note: t(.automationMcpNote))
                SettingsRule()
                HStack(alignment: .top, spacing: 8) {
                    Text(mcpConfig)
                        .font(Theme.font(.micro))
                        .foregroundStyle(Theme.textSecondary)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer()
                    copyButton(mcpConfig, id: "mcp")
                }
            }

            // Zeroconf: one click writes the same server into the agent's own
            // config file — the Lilo pattern, so "use Hop from Claude" never
            // becomes a documentation errand.
            if !visibleHarnesses.isEmpty {
                SettingsCard {
                    row(title: t(.automationAgentsTitle), note: t(.automationAgentsNote))
                    ForEach(visibleHarnesses) { harness in
                        SettingsRule()
                        harnessRow(harness)
                    }
                    if let harnessNote {
                        SettingsRule()
                        SettingsNote(text: harnessNote)
                    }
                }
            }

            // hopctl on PATH without sudo: a symlink in ~/.local/bin.
            SettingsCard {
                row(title: t(.automationCliTitle), note: t(.automationCliNote))
                SettingsRule()
                HStack(spacing: 8) {
                    pathText(cliLink.path)
                    Spacer()
                    if cliInstalled {
                        Text(t(.automationCliInstalled))
                            .font(Theme.font(.caption))
                            .foregroundStyle(Theme.textTertiary)
                    } else {
                        Button(t(.automationCliInstall)) { installCLI() }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                    }
                }
            }

            // hop:// links, one line: Shortcuts and scripts open them.
            SettingsCard {
                row(title: t(.automationLinksTitle), note: t(.automationLinksNote))
            }
        }
        .onAppear { refreshHarnesses() }
    }

    /// One harness row: name, what its state is, and the one button that
    /// moves it — Add, a check once connected, or Copy config where the file
    /// is not one Hop can merge safely.
    @ViewBuilder
    private func harnessRow(_ harness: AgentHarness) -> some View {
        let status = harnessStatuses[harness.id] ?? .notConnected
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(harness.name)
                    .font(Theme.font(.callout))
                    .foregroundStyle(Theme.textPrimary)
                switch status {
                case .connected:
                    Text(t(.agentHarnessAdded))
                        .font(Theme.font(.micro))
                        .foregroundStyle(Theme.textTertiary)
                case .needsManual:
                    Text(t(.agentHarnessManual))
                        .font(Theme.font(.micro))
                        .foregroundStyle(Theme.textTertiary)
                default:
                    EmptyView()
                }
            }
            Spacer()
            switch status {
            case .connected:
                Image(systemName: "checkmark")
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.textTertiary)
            case .needsManual:
                copyButton(AgentHarnessSetup.manualSnippet(for: harness),
                           id: "harness-\(harness.id)")
                .help(t(.agentHarnessCopyConfig))
            default:
                Button(harnessBusy == harness.id ? "…" : t(.agentHarnessAdd)) {
                    connectHarness(harness)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(harnessBusy != nil)
            }
        }
        .padding(.vertical, 2)
    }

    private func row(title: String, note: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(Theme.font(.body))
                .foregroundStyle(Theme.textPrimary)
            SettingsNote(text: note)
        }
    }

    private func pathText(_ path: String) -> some View {
        Text(path)
            .font(Theme.font(.micro))
            .foregroundStyle(Theme.textSecondary)
            .textSelection(.enabled)
            .lineLimit(2)
            .truncationMode(.middle)
    }

    private func copyButton(_ text: String, id: String) -> some View {
        Button(copied == id ? t(.automationCopied) : t(.automationCopy)) {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(text, forType: .string)
            copied = id
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                if copied == id { copied = nil }
            }
        }
        .buttonStyle(.bordered)
        .controlSize(.small)
    }
}
