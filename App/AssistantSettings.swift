import AppKit
import SwiftUI

/// Settings ▸ Assistant: how Claude is reached from this app, and whether other Claude apps
/// may reach into it.
struct AssistantSettingsPane: View {
    @AppStorage(Prefs.assistantBackend) private var backend = Assistant.Backend.claudeCode.rawValue
    @AppStorage(Prefs.assistantModel) private var model = ""
    @AppStorage(Prefs.assistantEffort) private var effort = "medium"
    @AppStorage(Prefs.assistantWebSearch) private var webSearch = false
    @AppStorage(Prefs.assistantUserServers) private var userServers = false
    @AppStorage(Prefs.mcpServer) private var mcpEnabled = false
    @State private var key = ""
    @State private var hasKey = Keychain.hasStoredKey
    @State private var servers: [RemoteServer] = ClaudeIntegration.remoteServers.map { RemoteServer(name: $0.name, url: $0.url) }
    @State private var setupMessage = ""
    @State private var busy = false
    private let server = MCPServer.shared

    struct RemoteServer: Identifiable {
        let id = UUID()
        var name: String
        var url: String
    }

    private var usesAPI: Bool { backend == Assistant.Backend.api.rawValue }

    var body: some View {
        Form {
            Section {
                Picker("Reach Claude through", selection: $backend) {
                    ForEach(Assistant.Backend.allCases) { Text($0.label).tag($0.rawValue) }
                }
                .pickerStyle(.segmented)
                .onChange(of: backend) { _, _ in model = "" }

                if usesAPI { apiSettings } else { claudeCodeSettings }

                Picker("Effort", selection: $effort) {
                    Text("Low").tag("low")
                    Text("Medium").tag("medium")
                    Text("High").tag("high")
                    Text("Extra high").tag("xhigh")
                }
                .help("How long Claude thinks before it answers. Higher is slower and costs more.")
            } header: {
                Text("Claude")
            } footer: {
                Text("Nothing is sent until you ask. When you do, your question and the parts of your documents Claude reads to answer it go to Anthropic.")
            }

            Section {
                Toggle("Let Claude apps work in TeXgalley", isOn: $mcpEnabled)
                    .onChange(of: mcpEnabled) { _, _ in server.applySetting() }
                LabeledContent("Status") {
                    Text(status).foregroundStyle(.secondary)
                }
                HStack {
                    Button("Add to Claude Code") { addToClaudeCode() }
                        .disabled(ClaudeIntegration.claudeCodeURL == nil || busy)
                    Button("Install in Claude Desktop…") { installExtension() }
                    Button("Copy Configuration") {
                        mcpEnabled = true
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(ClaudeIntegration.mcpConfiguration().serialized(pretty: true), forType: .string)
                        setupMessage = "Copied. Paste it into any MCP client’s configuration."
                    }
                }
                if !setupMessage.isEmpty {
                    Text(setupMessage).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
            } header: {
                Text("Other Claude Apps")
            } footer: {
                Text("TeXgalley is an MCP server: Claude Desktop, Claude Code and other MCP clients on this Mac can read the documents you have open, edit them where you can undo, and typeset. They reach open documents and their project folders, nothing else, and only while TeXgalley is running. It is off until you switch it on or set a client up here. The status line shows when one is connected.")
            }
        }
        .formStyle(.grouped)
    }

    @ViewBuilder
    private var claudeCodeSettings: some View {
        LabeledContent("Claude Code") {
            if let url = ClaudeIntegration.claudeCodeURL {
                Text(url.path.replacingOccurrences(of: NSHomeDirectory(), with: "~")).foregroundStyle(.secondary)
            } else {
                Link("Not installed. Get Claude Code", destination: URL(string: "https://claude.com/claude-code")!)
            }
        }
        Picker("Model", selection: $model) {
            Text("Claude Code’s default").tag("")
            ForEach(Assistant.claudeCodeModels, id: \.id) { Text($0.name).tag($0.id) }
        }
        Toggle("Let Claude search the web", isOn: $webSearch)
        Toggle("Also use the MCP servers set up in Claude Code", isOn: $userServers)
        Text("Uses the Claude Code on this Mac, signed in as you are there, so there is no key to enter. Its tools for running commands and changing files are switched off here: Claude works only through TeXgalley.")
            .font(.callout).foregroundStyle(.secondary)
    }

    @ViewBuilder
    private var apiSettings: some View {
        LabeledContent("API key") {
            HStack {
                SecureField("API key", text: $key, prompt: Text(hasKey ? "Saved in your keychain" : "Paste a key from the Claude Console"))
                    .labelsHidden()
                    .onSubmit(saveKey)
                Button("Save", action: saveKey).disabled(key.trimmingCharacters(in: .whitespaces).isEmpty)
                if hasKey {
                    Button("Remove") {
                        Keychain.apiKey = nil
                        hasKey = false
                    }
                }
            }
        }
        Picker("Model", selection: $model) {
            Text("Claude Opus 5.6").tag("")
            ForEach(Assistant.apiModels.dropFirst(), id: \.id) { Text($0.name).tag($0.id) }
        }
        LabeledContent("Remote MCP servers") {
            VStack(alignment: .trailing, spacing: 6) {
                ForEach($servers) { $entry in
                    HStack {
                        TextField("Name", text: $entry.name, prompt: Text("name")).frame(width: 90)
                        TextField("URL", text: $entry.url, prompt: Text("https://…"))
                        Button("Remove", systemImage: "minus.circle") {
                            servers.removeAll { $0.id == entry.id }
                        }
                        .labelStyle(.iconOnly)
                        .buttonStyle(.borderless)
                    }
                    .labelsHidden()
                }
                Button("Add Server") { servers.append(RemoteServer(name: "", url: "https://")) }
            }
        }
        .onChange(of: servers.map { $0.name + "\n" + $0.url }) { _, _ in
            ClaudeIntegration.remoteServers = servers.map { ($0.name.trimmingCharacters(in: .whitespaces), $0.url.trimmingCharacters(in: .whitespaces)) }
        }
        Text("The key is kept in your login keychain and sent only to api.anthropic.com; usage is billed to its Claude Console organization. Opus 5.6 and Fable 5.2 need an organization that keeps data for 30 days. Remote MCP servers are connected by Anthropic, so they must be reachable from the internet and need no sign-in.")
            .font(.callout).foregroundStyle(.secondary)
    }

    private var status: String {
        if let failure = server.failure { return failure }
        guard server.isRunning else { return "Off" }
        if server.clients == 0 { return "Ready" }
        let tool = server.lastTool.map { ", last used \($0.replacingOccurrences(of: "_", with: " "))" } ?? ""
        return "\(server.clients) connected\(tool)"
    }

    private func saveKey() {
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        Keychain.apiKey = trimmed
        key = ""
        hasKey = Keychain.hasStoredKey
    }

    private func addToClaudeCode() {
        // Setting a client up is also the decision to let it in.
        mcpEnabled = true
        busy = true
        setupMessage = "Adding…"
        Task {
            setupMessage = await ClaudeIntegration.addToClaudeCode().message
            busy = false
        }
    }

    private func installExtension() {
        mcpEnabled = true
        do {
            let bundle = try ClaudeIntegration.makeExtension()
            if NSWorkspace.shared.urlForApplication(toOpen: bundle) != nil {
                NSWorkspace.shared.open(bundle)
                setupMessage = "Claude should now be asking to install TeXgalley."
            } else {
                // Nothing claims the file yet: leave it where it can be found.
                let downloads = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask)[0].appendingPathComponent("TeXgalley.mcpb")
                try? FileManager.default.removeItem(at: downloads)
                try FileManager.default.copyItem(at: bundle, to: downloads)
                NSWorkspace.shared.activateFileViewerSelecting([downloads])
                setupMessage = "No app on this Mac opens Claude extensions yet. TeXgalley.mcpb is in your Downloads folder: once Claude Desktop is installed, open it or drag it into Claude ▸ Settings ▸ Extensions."
            }
        } catch {
            setupMessage = "Couldn’t build the extension: \(error.localizedDescription)"
        }
    }
}
