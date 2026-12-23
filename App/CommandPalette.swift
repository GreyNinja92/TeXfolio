import AppKit
import SwiftUI
import TeXCore

/// One row in the command palette.
struct PaletteItem: Identifiable {
    enum Kind: String { case jump = "Go to", symbol = "Symbol", macro = "Macro", action = "Command", file = "File", engine = "Engine" }

    let id: String
    var title: String
    var subtitle: String = ""
    var kind: Kind
    /// A character to show instead of an icon (symbols show themselves).
    var glyph: String?
    var systemImage: String = "command"
    var keywords: String = ""
    var run: () -> Void
}

/// ⌘K: one field to jump to a section or line, insert a symbol or macro, run a command, or
/// open a project file. It stands in for TeXShop's Tags and Labels menus, the LaTeX Panel's
/// search, the Macros menu, and the Go to Line and package-help dialogs.
struct CommandPalette: View {
    let workspace: Workspace
    @Environment(\.openWindow) private var openWindow
    @Environment(\.openSettings) private var openSettings
    @State private var query = ""
    @State private var selected = 0
    @FocusState private var focused: Bool
    @AppStorage(Prefs.showMinimap) private var showMinimap = true
    @AppStorage(Prefs.showLineNumbers) private var showLineNumbers = true
    @AppStorage(Prefs.wrapLines) private var wrapLines = true
    @AppStorage(Prefs.autoTypeset) private var autoTypeset = false

    private var results: [PaletteItem] { Self.rank(items, query: query) }

    var body: some View {
        let results = results
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary).font(.title3)
                TextField("Jump to, insert or run…", text: $query)
                    .textFieldStyle(.plain)
                    .font(.title3)
                    .focused($focused)
                    .onSubmit { run(results) }
                    .onKeyPress(.downArrow) { move(1, count: results.count); return .handled }
                    .onKeyPress(.upArrow) { move(-1, count: results.count); return .handled }
                    .onKeyPress(.escape) { close(); return .handled }
            }
            .padding(.horizontal, 16)
            .frame(height: 48)

            if !results.isEmpty {
                Divider().opacity(0.5)
                ScrollViewReader { proxy in
                    ScrollView {
                        VStack(spacing: 1) {
                            ForEach(Array(results.enumerated()), id: \.element.id) { index, item in
                                row(item, selected: index == selected)
                                    .id(index)
                                    .onTapGesture {
                                        selected = index
                                        run(results)
                                    }
                            }
                        }
                        .padding(6)
                    }
                    .frame(maxHeight: 340)
                    .onChange(of: selected) { _, new in proxy.scrollTo(new) }
                }
            } else if !query.isEmpty {
                Divider().opacity(0.5)
                Text("No matches").foregroundStyle(.secondary).padding(.vertical, 18)
            }

            Divider().opacity(0.5)
            HStack(spacing: 16) {
                hint(":42", "go to line")
                hint("doc geometry", "package help")
                hint("sty article.cls", "open from TeX")
                Spacer()
            }
            .font(.caption)
            .foregroundStyle(.tertiary)
            .lineLimit(1)
            .padding(.horizontal, 16)
            .frame(height: 28)
        }
        .frame(width: 560)
        .glassEffect(.regular, in: .rect(cornerRadius: 18))
        .shadow(color: .black.opacity(0.22), radius: 30, y: 12)
        .onAppear {
            query = workspace.paletteQuery ?? ""
            focused = true
        }
        .onChange(of: query) { _, _ in selected = 0 }
    }

    private func hint(_ example: String, _ meaning: String) -> some View {
        HStack(spacing: 4) {
            Text(example).font(.caption.monospaced()).foregroundStyle(.secondary)
            Text(meaning)
        }
    }

    private func row(_ item: PaletteItem, selected: Bool) -> some View {
        HStack(spacing: 10) {
            Group {
                if let glyph = item.glyph {
                    Text(glyph).font(.system(size: glyph.count > 2 ? 10 : 16, design: .serif)).lineLimit(1).minimumScaleFactor(0.5)
                } else {
                    Image(systemName: item.systemImage).font(.callout)
                }
            }
            .frame(width: 26, height: 26)
            .background(selected ? AnyShapeStyle(.white.opacity(0.18)) : AnyShapeStyle(.quaternary.opacity(0.6)), in: .rect(cornerRadius: 7))
            Text(item.title).lineLimit(1)
            if !item.subtitle.isEmpty {
                Text(item.subtitle)
                    .font(.callout.monospaced())
                    .foregroundStyle(selected ? AnyShapeStyle(.white.opacity(0.75)) : AnyShapeStyle(.secondary))
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            Text(item.kind.rawValue)
                .font(.caption)
                .foregroundStyle(selected ? AnyShapeStyle(.white.opacity(0.75)) : AnyShapeStyle(.tertiary))
        }
        .foregroundStyle(selected ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
        .padding(.horizontal, 8)
        .frame(height: 36)
        .background { if selected { RoundedRectangle(cornerRadius: 10).fill(.tint) } }
        .contentShape(.rect)
    }

    private func move(_ delta: Int, count: Int) {
        guard count > 0 else { return }
        selected = (selected + delta + count) % count
    }

    private func close() {
        workspace.paletteQuery = nil
        workspace.textView?.window?.makeFirstResponder(workspace.textView)
    }

    private func run(_ results: [PaletteItem]) {
        guard results.indices.contains(selected) else { return }
        let item = results[selected]
        close()
        item.run()
    }

    // MARK: Items

    private var items: [PaletteItem] {
        var out: [PaletteItem] = []
        let ws = workspace
        let q = query.trimmingCharacters(in: .whitespaces)

        // Typed forms: a line number, package help, a file in the TeX tree.
        let digits = q.hasPrefix(":") ? String(q.dropFirst()) : q
        if let line = Int(digits), line > 0 {
            out.append(PaletteItem(id: "line", title: "Go to line \(line)", kind: .jump, systemImage: "arrow.right.to.line", keywords: q) {
                ws.textView?.goToLine(line)
            })
        }
        for (prefix, title, image) in [("doc ", "Show documentation for", "book"), ("sty ", "Open from TeX distribution:", "doc.text.magnifyingglass")] {
            if q.lowercased().hasPrefix(prefix), q.count > prefix.count {
                let name = String(q.dropFirst(prefix.count)).trimmingCharacters(in: .whitespaces)
                out.append(PaletteItem(id: prefix + name, title: "\(title) \(name)", kind: .action, systemImage: image, keywords: q) {
                    if prefix == "doc " { ws.texdoc(name) } else { ws.openStyleFile(name) }
                })
            }
        }

        // Places in the document.
        for item in ws.outline where item.kind.isSectioning || item.kind == .tag || item.kind == .frame {
            out.append(PaletteItem(id: "sec\(item.location)", title: item.title.isEmpty ? "Untitled" : item.title, subtitle: "line \(item.line)",
                                   kind: .jump, systemImage: item.kind == .tag ? "flag" : "number", keywords: item.kind.rawValue) {
                ws.goTo(location: item.location)
            })
        }
        for label in ws.labels {
            out.append(PaletteItem(id: "lab\(label.location)", title: label.name, subtitle: "label", kind: .jump, systemImage: "tag", keywords: "label ref") {
                ws.goTo(location: label.location)
            })
        }

        for todo in ws.todos {
            out.append(PaletteItem(id: "todo\(todo.location)", title: todo.text, subtitle: "line \(todo.line)", kind: .jump,
                                   systemImage: "checklist", keywords: "todo fixme") {
                ws.goTo(location: todo.location)
            })
        }

        // Commands.
        func action(_ title: String, _ image: String, keywords: String = "", _ run: @escaping () -> Void) {
            out.append(PaletteItem(id: "act" + title, title: title, kind: .action, systemImage: image, keywords: keywords, run: run))
        }
        action("Typeset", "play.fill", keywords: "compile build run") { ws.typeset() }
        action("Trash Aux Files and Typeset", "arrow.clockwise", keywords: "clean rebuild") { ws.typeset(trashAux: true) }
        action("Run BibTeX", "books.vertical", keywords: "bibliography biber references") { ws.runBibTeX() }
        action("Run MakeIndex", "list.bullet.indent", keywords: "index") { ws.runMakeIndex() }
        action("Show Source Line in Preview", "scope", keywords: "sync synctex") { ws.syncToPreview() }
        action(ws.showConsole ? "Hide Console" : "Show Console", "terminal", keywords: "log output") { ws.showConsole.toggle() }
        action("Open Log File", "doc.plaintext", keywords: "log") { ws.showLog() }
        action("Go to Next Error", "exclamationmark.triangle", keywords: "issue warning") { ws.goToNextError() }
        action("Trash Aux Files", "trash", keywords: "clean auxiliary") { ws.trashAuxFiles() }
        action("Statistics", "textformat.123", keywords: "word count") { ws.showStatistics = true }
        action("Insert Matrix or Table…", "tablecells", keywords: "tabular array pmatrix") { ws.openTableBuilder() }
        action("Insert Symbol…", "sum", keywords: "latex panel greek palette") { ws.showSymbolPicker() }
        action("Edit Macros…", "curlybraces") { openWindow(id: WindowID.macroEditor) }
        action("New from Template…", "doc.badge.plus", keywords: "welcome stationery") { openWindow(id: WindowID.templates) }
        action("Settings…", "gearshape", keywords: "preferences") { openSettings() }
        action("TeXfolio Help", "questionmark.circle", keywords: "manual guide shortcuts") { openWindow(id: HelpContent.windowID) }
        action("Check for Updates…", "arrow.down.circle", keywords: "version new release") {
            openWindow(id: Updater.windowID)
            Task { await Updater.shared.check() }
        }
        action("Show Source Only", "text.alignleft", keywords: "layout") { ws.layout = .editor }
        action("Show Source and Preview", "rectangle.split.2x1", keywords: "layout split") { ws.layout = .split }
        action("Show Preview Only", "doc.richtext", keywords: "layout pdf") { ws.layout = .preview }
        action(showMinimap ? "Hide Minimap" : "Show Minimap", "map") { showMinimap.toggle() }
        action(showLineNumbers ? "Hide Line Numbers" : "Show Line Numbers", "list.number") { showLineNumbers.toggle() }
        action(wrapLines ? "Don’t Wrap Lines" : "Wrap Lines", "arrow.turn.down.left") { wrapLines.toggle() }
        action(autoTypeset ? "Stop Typesetting Automatically" : "Typeset Automatically While Editing", "bolt", keywords: "live preview") { autoTypeset.toggle() }
        action("Comment or Uncomment Lines", "percent") { ws.textView?.toggleComment() }
        action("Format Document", "text.alignleft", keywords: "indent tidy") { ws.formatDocument() }
        action("Rename Label…", "tag", keywords: "refactor") { ws.renameLabel() }
        action("Close Current Environment", "arrow.uturn.left", keywords: "end") { ws.textView?.closeEnvironment() }
        action("Find in PDF…", "magnifyingglass", keywords: "search preview") { ws.beginPreviewSearch() }
        action("Print…", "printer") { ws.printPreview() }
        action("Document Settings…", "slider.horizontal.3", keywords: "engine root encoding directive") { ws.sheet = .documentSettings }
        action("Find in Project…", "doc.text.magnifyingglass", keywords: "search replace grep") { ws.sheet = .findInProject }
        action(ws.focusMode ? "Leave Focus Mode" : "Focus Mode", "moon", keywords: "zen distraction") { ws.focusMode.toggle() }
        action(ws.splitEditor ? "Close Split Editor" : "Split Editor", "rectangle.split.1x2") { ws.splitEditor.toggle() }
        action(ws.isPreviewDetached ? "Return Preview to Window" : "Preview in Separate Window", "macwindow.on.rectangle", keywords: "detach second display") { ws.togglePreviewWindow() }
        action("Go to Definition", "arrow.turn.down.right", keywords: "label cite jump") {
            if let tv = ws.textView { _ = ws.goToDefinition(at: tv.selectedRange().location) }
        }
        action("Show Citation in BibStudio", "books.vertical") { ws.showCitationInBibStudio() }
        action("Export…", "square.and.arrow.up", keywords: "share zip archive pdf flatten arxiv") { ws.sheet = .export }

        for engine in AppLibrary.shared.engines where engine.id != ws.effectiveEngine.id {
            out.append(PaletteItem(id: "eng" + engine.id, title: "Typeset with \(engine.name)", subtitle: engine.summary == "Engine script" ? "script" : "",
                                   kind: .engine, systemImage: "gearshape.2", keywords: "engine \(engine.id)") {
                ws.engineID = engine.id
                ws.typeset()
            })
        }

        // Things to insert, only once something is typed (there are hundreds).
        guard !q.isEmpty else { return out }
        for group in SymbolGroup.all {
            for symbol in group.symbols {
                let latex = symbol.latex.replacingOccurrences(of: "#SEL#", with: "").replacingOccurrences(of: "#INS#", with: "")
                out.append(PaletteItem(id: "sym" + group.name + symbol.latex, title: latex, kind: .symbol, glyph: symbol.glyph,
                                       keywords: group.name + " " + symbol.glyph) {
                    ws.insert(snippet: symbol.latex)
                })
            }
        }
        func addMacros(_ nodes: [MacroNode], path: String) {
            for node in nodes where !node.isSeparator {
                if let children = node.children {
                    addMacros(children, path: path.isEmpty ? node.name : path + " ▸ " + node.name)
                } else if !node.targetsTeXShop {
                    out.append(PaletteItem(id: "mac" + path + node.name, title: node.name, subtitle: path, kind: .macro,
                                           systemImage: node.action == .insert ? "text.insert" : "applescript", keywords: path) {
                        ws.run(node)
                    })
                }
            }
        }
        addMacros(AppLibrary.shared.macros, path: "")
        if let dir = ws.rootURL?.deletingLastPathComponent() {
            for node in FileList.scan(dir, depth: 2) where !node.isDirectory && FileList.sourceExtensions.contains(node.url.pathExtension.lowercased()) {
                out.append(PaletteItem(id: "file" + node.url.path, title: node.url.lastPathComponent, kind: .file, systemImage: "doc.text") {
                    ws.open(node.url)
                })
            }
        }
        return out
    }

    /// Orders items by how well they match: a prefix beats a word start beats a scattered match.
    static func rank(_ items: [PaletteItem], query: String) -> [PaletteItem] {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        guard !q.isEmpty else { return Array(items.prefix(40)) }
        var scored: [(Int, Int, PaletteItem)] = []
        for (index, item) in items.enumerated() {
            if item.keywords == query.trimmingCharacters(in: .whitespaces) { scored.append((1000, index, item)); continue }
            let title = item.title.lowercased()
            let bare = title.hasPrefix("\\") ? String(title.dropFirst()) : title
            var score = 0
            if bare == q || title == q { score = 120 }
            else if bare.hasPrefix(q) || title.hasPrefix(q) { score = 90 - min(30, title.count / 2) }
            else if title.contains(" " + q) { score = 60 }
            else if title.contains(q) { score = 45 }
            else if item.keywords.lowercased().contains(q) || item.subtitle.lowercased().contains(q) { score = 30 }
            else if q.count >= 3, isSubsequence(q, of: title) { score = 12 }
            if score > 0 { scored.append((score, index, item)) }
        }
        return scored.sorted { $0.0 != $1.0 ? $0.0 > $1.0 : $0.1 < $1.1 }.prefix(40).map(\.2)
    }

    static func isSubsequence(_ needle: String, of haystack: String) -> Bool {
        var it = haystack.makeIterator()
        for ch in needle {
            var found = false
            while let c = it.next() { if c == ch { found = true; break } }
            if !found { return false }
        }
        return true
    }
}
