import SwiftUI
import TeXCore

struct ContentView: View {
    let document: TeXDocument
    @State private var workspace: Workspace
    @Environment(\.openWindow) private var openWindow
    @AppStorage(Prefs.showMinimap) private var showMinimap = true
    private var editorSettings = EditorSettingsReader()

    init(document: TeXDocument) {
        self.document = document
        _workspace = State(wrappedValue: Workspace(document: document))
    }

    var body: some View {
        @Bindable var workspace = workspace
        HSplitView {
            if workspace.layout != .preview || workspace.focusMode {
                EditorColumn(workspace: workspace, settings: {
                    var settings = editorSettings.value
                    settings.focus = workspace.focusMode
                    return settings
                }())
                    .frame(minWidth: 360, maxWidth: .infinity, maxHeight: .infinity)
            }
            if workspace.layout != .editor, !workspace.focusMode {
                PreviewPane(workspace: workspace)
                    .frame(minWidth: 300, maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .navigationSubtitle(subtitle)
        .toolbar(id: "document") { toolbar }
        .focusedSceneValue(\.workspace, workspace)
        .task { workspace.start() }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { note in
            if let window = note.object as? NSWindow, window === workspace.textView?.window { workspace.windowBecameActive() }
        }
        .onDisappear { workspace.close() }
        .onChange(of: document.fileURL) { _, _ in workspace.fileURLDidChange() }
        .onChange(of: document.loadCount) { _, _ in workspace.documentDidReload() }
        .onChange(of: document.saveCount) { _, _ in
            if Prefs.defaults.string(forKey: Prefs.changeBars) == "git" { workspace.refreshGitBaseline() } else { workspace.analyze(immediately: true) }
        }
        .overlay(alignment: .top) {
            if workspace.paletteQuery != nil {
                ZStack(alignment: .top) {
                    // Clicking anywhere else puts the palette away.
                    Color.black.opacity(0.001)
                        .ignoresSafeArea()
                        .onTapGesture { workspace.paletteQuery = nil }
                    CommandPalette(workspace: workspace)
                        .padding(.top, 54)
                }
                .transition(.opacity.combined(with: .scale(scale: 0.98, anchor: .top)))
            }
        }
        .animation(.snappy(duration: 0.18), value: workspace.paletteQuery != nil)
        .overlay(alignment: .bottomTrailing) {
            if workspace.assistant.isOpen {
                AssistantPanel(workspace: workspace)
                    .padding(.trailing, 16)
                    .padding(.bottom, 36)
                    .padding(.top, 12)
                    .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .bottomTrailing)))
            }
        }
        .animation(.snappy(duration: 0.2), value: workspace.assistant.isOpen)
        .overlay(alignment: .bottomLeading) {
            if let release = Updater.shared.notice {
                UpdateNotice(release: release)
                    .padding(.leading, 16)
                    .padding(.bottom, 36)
                    .transition(.opacity.combined(with: .move(edge: .bottom)))
            }
        }
        .animation(.snappy(duration: 0.25), value: Updater.shared.notice)
        .sheet(item: $workspace.sheet) { sheet in
            switch sheet {
            case .matrix: MatrixSheet(workspace: workspace)
            case .export: ExportSheet(workspace: workspace)
            case .documentSettings: DocumentSettingsSheet(workspace: workspace)
            case .findInProject: FindInProjectSheet(workspace: workspace)
            }
        }
        .alert("TeXgalley", isPresented: Binding(get: { workspace.alert != nil }, set: { if !$0 { workspace.alert = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(workspace.alert ?? "")
        }
    }

    private var subtitle: String {
        if let root = workspace.rootURL, let file = workspace.fileURL, root != file {
            return "Part of \(root.lastPathComponent)"
        }
        return ""
    }

    @ToolbarContentBuilder
    private var toolbar: some CustomizableToolbarContent {
        ToolbarItem(id: "typeset", placement: .navigation) {
            TypesetButton(workspace: workspace)
        }
        .customizationBehavior(.disabled)

        ToolbarItem(id: "engine", placement: .navigation) {
            EngineMenu(workspace: workspace)
        }

        ToolbarItem(id: "palette", placement: .primaryAction) {
            Button {
                workspace.paletteQuery = ""
            } label: {
                Label("Command Palette", systemImage: "magnifyingglass")
            }
            .help("Jump to a section, insert a symbol or macro, or run a command (⌘K)")
        }

        ToolbarItem(id: "insert", placement: .primaryAction) {
            Menu {
                MacroMenuItems(nodes: AppLibrary.shared.macros) { workspace.run($0) }
                Divider()
                Button("Symbols…", systemImage: "sum") { workspace.showSymbolPicker() }
                Button("Matrix or Table…", systemImage: "tablecells") { workspace.openTableBuilder() }
                Divider()
                Button("Edit Macros…") { openWindow(id: WindowID.macroEditor) }
            } label: {
                Label("Insert", systemImage: "plus")
            }
            .help("Insert a macro, symbol, matrix or table")
        }

        ToolbarItem(id: "assistant", placement: .primaryAction) {
            Button {
                workspace.assistant.toggle()
            } label: {
                Label("Claude", systemImage: "sparkles")
            }
            .help(workspace.assistant.isOpen ? "Hide Claude (⌥⌘A)" : "Ask Claude about this document (⌥⌘A)")
        }

        ToolbarItem(id: "minimap", placement: .primaryAction) {
            Button {
                showMinimap.toggle()
            } label: {
                Label(showMinimap ? "Hide Minimap" : "Show Minimap", systemImage: showMinimap ? "map.fill" : "map")
            }
            .help(showMinimap ? "Hide the minimap (⌃⇧⌘M)" : "Show the minimap (⌃⇧⌘M)")
        }

        ToolbarItem(id: "layout", placement: .primaryAction) {
            Picker("Layout", selection: Bindable(workspace).layout) {
                ForEach(Workspace.Layout.allCases) { layout in
                    Label(layout.label, systemImage: layout.systemImage).tag(layout)
                }
            }
            .pickerStyle(.segmented)
            .labelStyle(.iconOnly)
            .help("Show the source, the preview, or both")
        }
    }
}

enum WindowID {
    static let macroEditor = "macro-editor"
    static let templates = "templates"
}

struct WorkspaceKey: FocusedValueKey {
    typealias Value = Workspace
}

extension FocusedValues {
    var workspace: Workspace? {
        get { self[WorkspaceKey.self] }
        set { self[WorkspaceKey.self] = newValue }
    }
}

/// The primary action: typeset, or stop a run in progress.
struct TypesetButton: View {
    let workspace: Workspace

    var body: some View {
        Button {
            if workspace.isTypesetting { workspace.abort() } else { workspace.typeset() }
        } label: {
            Label(workspace.isTypesetting ? "Stop" : "Typeset", systemImage: workspace.isTypesetting ? "stop.fill" : "play.fill")
                .contentTransition(.symbolEffect(.replace))
        }
        .labelStyle(.iconOnly)
        .buttonStyle(.glassProminent)
        .tint(workspace.isTypesetting ? .red : .accentColor)
        .help(workspace.isTypesetting ? "Stop typesetting (⌘.)" : "Typeset with \(workspace.effectiveEngine.name) (⌘T)")
        .disabled(!workspace.isTeXSource && workspace.magic.root == nil)
    }
}

struct EngineMenu: View {
    let workspace: Workspace

    var body: some View {
        Menu {
            if workspace.engineIsFromMagicComment {
                Section("Set by “% !TEX TS-program” in this file") {
                    Label(workspace.effectiveEngine.name, systemImage: "checkmark")
                }
            }
            EnginePicker(workspace: workspace)
            Divider()
            Button("Document Settings…") { workspace.sheet = .documentSettings }
        } label: {
            Text(workspace.effectiveEngine.name)
                .foregroundStyle(.secondary)
        }
        .help("Typesetting engine")
    }
}

/// Engine choices, shared by the toolbar and the Typeset menu.
struct EnginePicker: View {
    let workspace: Workspace

    var body: some View {
        Picker("Engine", selection: Bindable(workspace).engineID) {
            ForEach(EngineCatalog.builtins) { engine in
                Text(engine.name).tag(engine.id)
            }
            if !AppLibrary.shared.scriptEngines.isEmpty {
                Divider()
                ForEach(AppLibrary.shared.scriptEngines) { engine in
                    Text(engine.name).tag(engine.id)
                }
            }
        }
        .pickerStyle(.inline)
        .labelsHidden()
        .disabled(workspace.engineIsFromMagicComment)
    }
}

/// Recursive Macros menu.
struct MacroMenuItems: View {
    let nodes: [MacroNode]
    let run: (MacroNode) -> Void

    var body: some View {
        ForEach(nodes) { node in
            if node.isSeparator {
                Divider()
            } else if let children = node.children {
                Menu(node.name) { MacroMenuItems(nodes: children, run: run) }
            } else {
                MacroButton(node: node, run: run)
            }
        }
    }
}

struct MacroButton: View {
    let node: MacroNode
    let run: (MacroNode) -> Void

    var body: some View {
        let button = Button(node.name) { run(node) }.disabled(node.targetsTeXShop)
        if let s = node.shortcut {
            var modifiers: EventModifiers = []
            let _ = {
                if s.shift { modifiers.insert(.shift) }
                if s.option { modifiers.insert(.option) }
                if s.control { modifiers.insert(.control) } else { modifiers.insert(.command) }
            }()
            button.keyboardShortcut(KeyEquivalent(s.key), modifiers: modifiers)
        } else {
            button
        }
    }
}

/// The editor with the console beneath it and a quiet status line at the bottom.
struct EditorColumn: View {
    let workspace: Workspace
    let settings: EditorSettings
    @AppStorage("console.height") private var consoleHeight = 220.0
    @State private var dragStart: Double?

    var body: some View {
        VStack(spacing: 0) {
            SourceEditor(workspace: workspace, settings: settings)
                .frame(minHeight: 120, maxHeight: .infinity)
                // Text dissolves as it scrolls up under the toolbar instead of being cut off.
                .overlay(alignment: .top) {
                    LinearGradient(colors: [settings.theme.background.color, settings.theme.background.color.opacity(0)],
                                   startPoint: .top, endPoint: .bottom)
                        .frame(height: 12)
                        .allowsHitTesting(false)
                }
                .overlay(alignment: .topLeading) {
                    if let preview = workspace.equationPreview, workspace.symbolPickerAnchor == nil {
                        GeometryReader { geo in
                            let size = CGSize(width: min(preview.image.size.width, geo.size.width - 40) + 20, height: preview.image.size.height + 16)
                            let above = preview.anchor.y - size.height - 8 >= 8
                            Image(nsImage: preview.image)
                                .resizable()
                                .aspectRatio(contentMode: .fit)
                                .frame(maxWidth: geo.size.width - 40, maxHeight: preview.image.size.height)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 8)
                                .background(.white, in: .rect(cornerRadius: 10))
                                .shadow(color: .black.opacity(0.22), radius: 14, y: 5)
                                .offset(x: max(8, min(preview.anchor.x, geo.size.width - size.width - 8)),
                                        y: above ? preview.anchor.y - size.height - 8 : preview.below + 8)
                                .accessibilityLabel("Equation preview")
                        }
                        .allowsHitTesting(false)
                        .transition(.opacity)
                    }
                }
                .animation(.easeOut(duration: 0.15), value: workspace.equationPreview)
                .overlay(alignment: .topLeading) {
                    if let anchor = workspace.symbolPickerAnchor {
                        GeometryReader { geo in
                            let size = SymbolPicker.size
                            let below = anchor.y + 6 + size.height <= geo.size.height - 8
                            // Clicking anywhere else puts the picker away.
                            Color.black.opacity(0.001)
                                .onTapGesture { workspace.symbolPickerAnchor = nil }
                            SymbolPicker(workspace: workspace)
                                .offset(x: max(8, min(anchor.x - 24, geo.size.width - size.width - 8)),
                                        y: below ? anchor.y + 6 : max(8, anchor.y - size.height - 26))
                        }
                        .transition(.opacity)
                    }
                }
                .animation(.snappy(duration: 0.16), value: workspace.symbolPickerAnchor != nil)
                .overlay(alignment: .topLeading) {
                    if let assist = workspace.inlineAssist {
                        GeometryReader { geo in
                            // Open below the selection when there's room for a full card, above it otherwise.
                            let below = assist.anchor.y + 6 + 300 <= geo.size.height
                            Color.black.opacity(0.001)
                                .onTapGesture { workspace.dismissInlineAssist() }
                            InlineAssistCard(workspace: workspace, state: assist)
                                .frame(maxHeight: .infinity, alignment: below ? .top : .bottom)
                                .padding(.top, below ? assist.anchor.y + 6 : 8)
                                .padding(.bottom, below ? 8 : max(8, geo.size.height - assist.anchor.y + 26))
                                .offset(x: max(8, min(assist.anchor.x - 24, geo.size.width - InlineAssistCard.width - 8)))
                        }
                        .transition(.opacity)
                    }
                }
                .animation(.snappy(duration: 0.16), value: workspace.inlineAssist != nil)
            if workspace.splitEditor, !workspace.focusMode {
                Divider()
                SecondaryEditor(workspace: workspace, settings: settings)
                    .frame(minHeight: 90, idealHeight: 240, maxHeight: 360)
            }
            if workspace.showConsole, !workspace.focusMode {
                resizeHandle
                ConsolePane(workspace: workspace)
                    .frame(height: consoleHeight)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
            if !workspace.focusMode { StatusBar(workspace: workspace) }
        }
        .background(settings.theme.background.color)
        // Semantic colours follow the editor theme, not the system appearance.
        .environment(\.colorScheme, settings.theme.isDark ? .dark : .light)
        .animation(.snappy(duration: 0.22), value: workspace.showConsole)
    }

    private var resizeHandle: some View {
        Rectangle()
            .fill(.separator.opacity(0.6))
            .frame(height: 1)
            .overlay {
                Color.clear.frame(height: 9).contentShape(.rect)
                    .onHover { inside in
                        if inside { NSCursor.resizeUpDown.push() } else { NSCursor.pop() }
                    }
                    .gesture(DragGesture(minimumDistance: 1, coordinateSpace: .global)
                        .onChanged { value in
                            let start = dragStart ?? consoleHeight
                            dragStart = start
                            consoleHeight = min(600, max(90, start - value.translation.height))
                        }
                        .onEnded { _ in dragStart = nil })
            }
    }
}

struct StatusBar: View {
    let workspace: Workspace
    @State private var showIssues = false
    @State private var showFiles = false

    private var currentSection: OutlineItem? {
        workspace.outline.first { $0.id == workspace.currentOutlineID }
    }

    var body: some View {
        HStack(spacing: 14) {
            Button {
                workspace.showConsole.toggle()
            } label: {
                StatusBadge(status: workspace.status).contentShape(.rect)
            }
            .buttonStyle(.plain)
            .help(workspace.showConsole ? "Hide the console (⇧⌘C)" : "Show the console (⇧⌘C)")

            if workspace.visibleIssues.contains(where: { $0.severity != .badBox }) {
                Button { showIssues.toggle() } label: { IssueCounts(issues: workspace.visibleIssues).contentShape(.rect) }
                    .buttonStyle(.plain)
                    .help("Show errors and warnings")
                    .popover(isPresented: $showIssues, arrowEdge: .top) {
                        IssueList(workspace: workspace).frame(width: 380, height: 300)
                    }
            }

            Spacer(minLength: 8)

            if MCPServer.shared.clients > 0, !workspace.assistant.isRunning {
                Label("Claude connected", systemImage: "sparkles")
                    .labelStyle(.titleAndIcon)
                    .foregroundStyle(.secondary)
                    .help("A Claude app is connected to TeXgalley and can read and edit open documents. Turn this off in Settings ▸ Assistant.")
            }

            if !workspace.outline.isEmpty {
                Menu {
                    SectionMenuItems(workspace: workspace)
                } label: {
                    Text(currentSection?.title ?? "Sections").lineLimit(1)
                }
                .menuStyle(.button)
                .buttonStyle(.plain)
                .fixedSize()
                .help("Jump to a section")
            }

            if workspace.stats.words > 0 {
                Button { workspace.showStatistics.toggle() } label: {
                    Text("\(workspace.stats.words.formatted()) words").monospacedDigit().contentTransition(.numericText())
                }
                .buttonStyle(.plain)
                .help("Words a reader sees. Click for more.")
                .popover(isPresented: Bindable(workspace).showStatistics, arrowEdge: .top) {
                    StatisticsView(workspace: workspace)
                }
            }

            if workspace.fileURL != nil {
                Button { showFiles.toggle() } label: { Image(systemName: "folder") }
                    .buttonStyle(.plain)
                    .help("Files in this project")
                    .popover(isPresented: $showFiles, arrowEdge: .top) {
                        FileList(workspace: workspace).frame(width: 300, height: 360)
                    }
            }

            if workspace.document.encoding != .utf8 {
                Text(TextEncodings.choice(for: workspace.document.encoding).name)
                    .help("This file isn’t UTF-8. Change it from Source ▸ Text Encoding.")
            }

            Button {
                workspace.paletteQuery = ":"
            } label: {
                Text(workspace.selectionLength > 0
                     ? "\(workspace.selectionLength) selected"
                     : "\(workspace.cursorLine):\(workspace.cursorColumn)")
                    .monospacedDigit()
            }
            .buttonStyle(.plain)
            .help("Line and column. Click to go to a line (⌘L).")
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .padding(.horizontal, 14)
        .frame(height: 24)
    }
}

/// The document's sections and labels as menu items (TeXShop's Tags and Labels menus).
struct SectionMenuItems: View {
    let workspace: Workspace

    var body: some View {
        ForEach(workspace.outline.prefix(200)) { item in
            Button(String(repeating: "    ", count: min(item.depth, 4)) + (item.title.isEmpty ? "Untitled" : item.title)) {
                workspace.goTo(location: item.location)
            }
        }
        if !workspace.labels.isEmpty {
            Divider()
            Menu("Labels") {
                ForEach(workspace.labels.prefix(200)) { label in
                    Button(label.name) { workspace.goTo(location: label.location) }
                }
            }
        }
    }
}

/// Word and structure counts, shown from the status line.
struct StatisticsView: View {
    let workspace: Workspace

    var body: some View {
        let stats = workspace.statistics
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text((stats.selection ?? stats.document).words.formatted())
                    .font(.system(size: 34, weight: .semibold, design: .rounded)).monospacedDigit()
                Text(stats.selection == nil ? "words" : "words selected").foregroundStyle(.secondary)
            }
            Grid(alignment: .leading, horizontalSpacing: 24, verticalSpacing: 6) {
                if stats.selection != nil {
                    GridRow {
                        Text("")
                        Text("Selection").font(.caption).foregroundStyle(.secondary).gridColumnAlignment(.trailing)
                        Text("Document").font(.caption).foregroundStyle(.secondary).gridColumnAlignment(.trailing)
                    }
                }
                row("Words", stats.selection?.words, stats.document.words, both: stats.selection != nil)
                row("Characters", stats.selection?.characters, stats.document.characters, both: stats.selection != nil)
                row("Without spaces", stats.selection?.charactersNoSpaces, stats.document.charactersNoSpaces, both: stats.selection != nil)
                row("Paragraphs", stats.selection?.paragraphs, stats.document.paragraphs, both: stats.selection != nil)
                row("Lines of source", stats.selection?.lines, stats.document.lines, both: stats.selection != nil)
            }
            Divider()
            HStack(spacing: 18) {
                tally(stats.document.equations, "Equations", "function")
                tally(stats.document.figures, "Figures", "photo")
                tally(stats.document.tables, "Tables", "tablecells")
                tally(stats.document.citations, "Citations", "quote.opening")
            }
            Text("Counts the text a reader sees: commands, comments and maths are left out.")
                .font(.caption).foregroundStyle(.tertiary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(18)
        .frame(width: 320)
    }

    private func row(_ name: String, _ selection: Int?, _ document: Int, both: Bool) -> some View {
        GridRow {
            Text(name).foregroundStyle(.secondary)
            if both { Text((selection ?? 0).formatted()).monospacedDigit().gridColumnAlignment(.trailing) }
            Text(document.formatted()).monospacedDigit().gridColumnAlignment(.trailing)
        }
    }

    private func tally(_ count: Int, _ name: String, _ image: String) -> some View {
        VStack(spacing: 2) {
            Label("\(count)", systemImage: image).labelStyle(.titleAndIcon).monospacedDigit()
            Text(name).font(.caption2).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }
}
