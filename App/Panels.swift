import AppKit
import SwiftUI
import TeXCore

/// TeXShop's LaTeX Panel, reimagined as a picker that opens at the cursor, like the system's
/// emoji picker: type to search, click or press Return to insert, Esc to close.
struct SymbolPicker: View {
    let workspace: Workspace
    @State private var query = ""
    @State private var group = ""
    @AppStorage("symbols.recent") private var recentRaw = ""
    @FocusState private var focused: Bool

    static let size = CGSize(width: 324, height: 318)
    private static let separator = "\u{1F}"

    private var recents: [SymbolGroup.Symbol] {
        let all = SymbolGroup.all.flatMap(\.symbols)
        return recentRaw.components(separatedBy: Self.separator).compactMap { latex in all.first { $0.latex == latex } }
    }

    private var groups: [(id: String, image: String)] {
        (recents.isEmpty ? [] : [("Recent", "clock")]) + SymbolGroup.all.map { ($0.name, $0.systemImage) }
    }

    private var activeGroup: String { groups.contains { $0.id == group } ? group : (groups.first?.id ?? "") }

    private var symbols: [SymbolGroup.Symbol] {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        if !q.isEmpty {
            let all = SymbolGroup.all.flatMap(\.symbols)
            let starts = all.filter { $0.latex.lowercased().hasPrefix("\\" + q) }
            let contains = all.filter { ($0.latex.lowercased().contains(q) || $0.glyph.lowercased().contains(q)) && !starts.contains($0) }
            return starts + contains
        }
        if activeGroup == "Recent" { return recents }
        return SymbolGroup.all.first { $0.name == activeGroup }?.symbols ?? []
    }

    var body: some View {
        let symbols = symbols
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Search symbols", text: $query)
                    .textFieldStyle(.plain)
                    .focused($focused)
                    .onSubmit {
                        if let first = symbols.first {
                            insert(first)
                            close()
                        }
                    }
                    .onKeyPress(.escape) { close(); return .handled }
            }
            .padding(.horizontal, 12)
            .frame(height: 38)

            if query.isEmpty {
                HStack(spacing: 2) {
                    ForEach(groups, id: \.id) { g in
                        Button { group = g.id } label: {
                            Image(systemName: g.image)
                                .font(.callout)
                                .frame(maxWidth: .infinity, minHeight: 26)
                                .background(activeGroup == g.id ? AnyShapeStyle(.tint.opacity(0.22)) : AnyShapeStyle(.clear), in: .rect(cornerRadius: 7))
                                .contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(activeGroup == g.id ? .primary : .secondary)
                        .help(g.id)
                        .accessibilityLabel(g.id)
                    }
                }
                .padding(.horizontal, 8)
                .padding(.bottom, 6)
            }
            Divider().opacity(0.5)

            if symbols.isEmpty {
                Text("No symbols match “\(query)”").font(.callout).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 40), spacing: 4)], spacing: 4) {
                        ForEach(symbols) { symbol in
                            Button { insert(symbol) } label: {
                                Text(symbol.glyph)
                                    .font(.system(size: symbol.glyph.count > 2 ? 11 : 18, design: .serif))
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.6)
                                    .frame(maxWidth: .infinity, minHeight: 34)
                                    .contentShape(.rect(cornerRadius: 8))
                            }
                            .buttonStyle(PaletteButtonStyle())
                            .help(symbol.latex.replacingOccurrences(of: "#SEL#", with: "").replacingOccurrences(of: "#INS#", with: ""))
                        }
                    }
                    .padding(8)
                }
            }
        }
        .frame(width: Self.size.width, height: Self.size.height)
        .glassEffect(.regular, in: .rect(cornerRadius: 16))
        .shadow(color: .black.opacity(0.2), radius: 24, y: 10)
        .onAppear { focused = true }
    }

    private func insert(_ symbol: SymbolGroup.Symbol) {
        var list = recentRaw.components(separatedBy: Self.separator).filter { !$0.isEmpty && $0 != symbol.latex }
        list.insert(symbol.latex, at: 0)
        recentRaw = list.prefix(24).joined(separator: Self.separator)
        workspace.insert(snippet: symbol.latex)
    }

    private func close() {
        workspace.symbolPickerAnchor = nil
        workspace.textView?.window?.makeFirstResponder(workspace.textView)
    }
}

struct PaletteButtonStyle: ButtonStyle {
    @State private var hovering = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(configuration.isPressed ? AnyShapeStyle(.tint.opacity(0.35)) : hovering ? AnyShapeStyle(.quaternary) : AnyShapeStyle(.clear),
                        in: .rect(cornerRadius: 8))
            .onHover { hovering = $0 }
    }
}

/// TeXShop's Matrix Panel as a sheet on the document: choose a size, fill in or paste the
/// cells, and insert the source for a matrix or table.
struct MatrixSheet: View {
    let workspace: Workspace
    @Environment(\.dismiss) private var dismiss
    @State private var rows = 3
    @State private var columns = 3
    @State private var cells: [[String]] = Array(repeating: Array(repeating: "", count: 3), count: 3)
    @State private var style = MatrixBuilder.Style.pmatrix
    @State private var alignment = "c"
    @State private var headerRow = true
    @State private var wrapInMath = false
    @State private var showSizePicker = false
    /// Set when the sheet opened on a table already in the source.
    @State private var replacing: NSRange?

    /// Spreadsheet cells arrive as tab-separated rows; CSV is accepted too.
    private func pasteCells() {
        guard let text = NSPasteboard.general.string(forType: .string) else { return }
        let lines = text.split(whereSeparator: \.isNewline).map(String.init)
        guard !lines.isEmpty else { return }
        let separator: Character = lines[0].contains("\t") ? "\t" : ","
        let table = lines.prefix(20).map { $0.split(separator: separator, omittingEmptySubsequences: false).prefix(12).map { cell in
            // TeX's special characters would break the row.
            cell.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "&", with: "\\&").replacingOccurrences(of: "%", with: "\\%")
        } }
        let width = table.map(\.count).max() ?? 1
        cells = table.map { $0 + Array(repeating: "", count: width - $0.count) }
        rows = cells.count
        columns = width
    }

    private var source: String {
        var s = MatrixBuilder.source(cells: cells, style: style, alignment: Character(alignment), headerRow: headerRow)
        if wrapInMath, !style.isTable { s = "\\[\n" + s + "\n\\]" }
        return s
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 14) {
                Picker("Kind", selection: $style) {
                    ForEach(MatrixBuilder.Style.allCases) { Text($0.label).tag($0) }
                }
                .frame(maxWidth: 220)
                Button {
                    showSizePicker.toggle()
                } label: {
                    Label("\(rows) × \(columns)", systemImage: "square.grid.3x3")
                }
                .help("Choose the number of rows and columns")
                .popover(isPresented: $showSizePicker, arrowEdge: .bottom) {
                    GridSizePicker(rows: $rows, columns: $columns) { showSizePicker = false }
                }
                Spacer()
                Button("Paste Cells", systemImage: "doc.on.clipboard") { pasteCells() }
                    .help("Fill the grid from cells copied in Numbers, Excel or a CSV file")
            }
            HStack(spacing: 14) {
                if style.isTable || style == .array {
                    Picker("Align", selection: $alignment) {
                        Image(systemName: "text.alignleft").tag("l")
                        Image(systemName: "text.aligncenter").tag("c")
                        Image(systemName: "text.alignright").tag("r")
                    }
                    .pickerStyle(.segmented)
                    .fixedSize()
                }
                if style == .booktabs { Toggle("Header row", isOn: $headerRow) }
                if !style.isTable { Toggle("Wrap in display math", isOn: $wrapInMath) }
                Spacer()
            }

            ScrollView([.horizontal, .vertical]) {
                Grid(horizontalSpacing: 6, verticalSpacing: 6) {
                    ForEach(0..<rows, id: \.self) { r in
                        GridRow {
                            ForEach(0..<columns, id: \.self) { c in
                                TextField("", text: binding(r, c))
                                    .textFieldStyle(.roundedBorder)
                                    .font(.system(.body, design: .monospaced))
                                    .frame(width: 70)
                            }
                        }
                    }
                }
                .padding(4)
            }
            .frame(minHeight: 110, maxHeight: 260)

            GroupBox {
                ScrollView {
                    Text(source)
                        .font(.system(.callout, design: .monospaced))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(4)
                }
                .frame(height: 96)
            }

            HStack {
                Button("Clear") { cells = Array(repeating: Array(repeating: "", count: columns), count: rows) }
                Button("Copy Source") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(source, forType: .string)
                }
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button(replacing == nil ? "Insert" : "Update") {
                    let text = source
                    dismiss()
                    if let range = replacing, let tv = workspace.textView, NSMaxRange(range) <= (tv.string as NSString).length {
                        tv.replaceText(in: range, with: text)
                    } else {
                        workspace.insert(snippet: text.replacingOccurrences(of: "#", with: "\\#"))
                    }
                }
                .buttonStyle(.glassProminent)
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 600)
        .onAppear {
            guard let table = workspace.pendingTable else { return }
            workspace.pendingTable = nil
            replacing = table.range
            style = table.style
            alignment = table.alignment
            cells = table.cells
            rows = table.cells.count
            columns = table.cells.first?.count ?? 1
        }
        .onChange(of: rows) { _, _ in resize() }
        .onChange(of: columns) { _, _ in resize() }
    }

    private func binding(_ r: Int, _ c: Int) -> Binding<String> {
        Binding(get: { r < cells.count && c < cells[r].count ? cells[r][c] : "" },
                set: { if r < cells.count, c < cells[r].count { cells[r][c] = $0 } })
    }

    private func resize() {
        guard cells.count != rows || cells.first?.count != columns else { return }
        var new = Array(repeating: Array(repeating: "", count: columns), count: rows)
        for r in 0..<min(rows, cells.count) {
            for c in 0..<min(columns, cells[r].count) { new[r][c] = cells[r][c] }
        }
        cells = new
    }
}

/// Pick a table size by sweeping over a grid, as in a word processor.
struct GridSizePicker: View {
    @Binding var rows: Int
    @Binding var columns: Int
    let done: () -> Void
    @State private var hover: (r: Int, c: Int)?

    var body: some View {
        let r = hover?.r ?? rows, c = hover?.c ?? columns
        VStack(spacing: 8) {
            Grid(horizontalSpacing: 3, verticalSpacing: 3) {
                ForEach(1...8, id: \.self) { row in
                    GridRow {
                        ForEach(1...8, id: \.self) { column in
                            RoundedRectangle(cornerRadius: 3)
                                .fill(row <= r && column <= c ? AnyShapeStyle(.tint) : AnyShapeStyle(.quaternary))
                                .frame(width: 18, height: 18)
                                .onHover { inside in if inside { hover = (row, column) } }
                                .onTapGesture {
                                    rows = row
                                    columns = column
                                    done()
                                }
                        }
                    }
                }
            }
            Text("\(r) × \(c)").font(.callout).monospacedDigit().foregroundStyle(.secondary)
        }
        .padding(12)
        .onHover { inside in if !inside { hover = nil } }
    }
}

/// Click, then press the keys: a shortcut recorder that stores TeXShop's `b+ControlKey` form.
struct ShortcutRecorder: View {
    @Binding var key: String
    @State private var recording = false
    @State private var monitor: Any?

    var body: some View {
        HStack(spacing: 8) {
            Button {
                recording ? stop() : start()
            } label: {
                Text(recording ? "Press keys…" : (key.isEmpty ? "Record Shortcut" : Self.display(key)))
                    .frame(minWidth: 110)
            }
            .buttonStyle(.glass)
            .tint(recording ? .accentColor : nil)
            if !key.isEmpty, !recording {
                Button { key = "" } label: { Image(systemName: "xmark.circle.fill") }
                    .buttonStyle(.plain).foregroundStyle(.secondary).help("Remove the shortcut")
            }
        }
        .onDisappear(perform: stop)
    }

    private func start() {
        recording = true
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            if event.keyCode == 53 { stop(); return nil }   // Esc cancels
            guard let chars = event.charactersIgnoringModifiers, let ch = chars.first, ch.isLetter || ch.isNumber || ch.isPunctuation || ch.isSymbol else { return nil }
            var value = String(ch).lowercased()
            if event.modifierFlags.contains(.shift) { value += "+ShiftKey" }
            if event.modifierFlags.contains(.option) { value += "+OptionKey" }
            if event.modifierFlags.contains(.control) { value += "+ControlKey" }
            key = value
            stop()
            return nil
        }
    }

    private func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        recording = false
    }

    /// `b+ControlKey` → ⌃B. Shortcuts without Control use Command, as in TeXShop.
    static func display(_ key: String) -> String {
        let parts = key.split(separator: "+").map(String.init)
        guard let first = parts.first else { return "" }
        var out = ""
        if parts.contains("ControlKey") { out += "⌃" }
        if parts.contains("OptionKey") { out += "⌥" }
        if parts.contains("ShiftKey") || first.first?.isUppercase == true { out += "⇧" }
        if !parts.contains("ControlKey") { out += "⌘" }
        return out + first.uppercased()
    }
}

/// The welcome window and New from Template: recent documents on the left, a gallery of
/// templates on the right.
struct TemplateChooser: View {
    @Environment(\.dismissWindow) private var dismissWindow
    @State private var selection: Template.ID?
    @State private var recents: [URL] = []
    private let library = AppLibrary.shared

    private var categories: [(String, [Template])] {
        var order: [String] = []
        var map: [String: [Template]] = [:]
        for t in library.templates {
            if map[t.category] == nil { order.append(t.category) }
            map[t.category, default: []].append(t)
        }
        return order.map { ($0, map[$0] ?? []) }
    }

    private var selected: Template? { library.templates.first { $0.id == selection } }

    var body: some View {
        HStack(spacing: 0) {
            recentsColumn
                .frame(width: 250)
                .background(.background.secondary)
            Divider()
            VStack(spacing: 0) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 22) {
                        ForEach(categories, id: \.0) { category, templates in
                            VStack(alignment: .leading, spacing: 12) {
                                Text(category == "Built-in" ? "New Document" : category)
                                    .font(category == "Built-in" ? .title2.weight(.semibold) : .headline)
                                LazyVGrid(columns: [GridItem(.adaptive(minimum: 118, maximum: 140), spacing: 16)], alignment: .leading, spacing: 18) {
                                    ForEach(templates) { t in
                                        TemplateCard(template: t, selected: t.id == selection)
                                            .onTapGesture(count: 2) { create(t) }
                                            .simultaneousGesture(TapGesture().onEnded { selection = t.id })
                                    }
                                }
                            }
                        }
                    }
                    .padding(24)
                }
                Divider()
                HStack {
                    Text(selected?.summary ?? "").font(.callout).foregroundStyle(.secondary).lineLimit(1)
                    Spacer()
                    Button("Cancel", role: .cancel) { dismissWindow(id: WindowID.templates) }
                        .keyboardShortcut(.cancelAction)
                    Button("Create") { if let t = selected { create(t) } }
                        .buttonStyle(.glassProminent)
                        .keyboardShortcut(.defaultAction)
                        .disabled(selected == nil)
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 12)
            }
        }
        .frame(minWidth: 820, minHeight: 520)
        .onAppear {
            library.reload()
            recents = NSDocumentController.shared.recentDocumentURLs.filter { FileManager.default.fileExists(atPath: $0.path) }
            if selection == nil { selection = library.templates.first?.id }
        }
    }

    private var recentsColumn: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 2) {
                Text("TeXgalley").font(.title2.weight(.semibold))
                Text("Version \(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "")")
                    .font(.caption).foregroundStyle(.secondary)
            }
            .padding(.horizontal, 20)
            .padding(.top, 24)
            .padding(.bottom, 16)

            Text("Recent").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                .padding(.horizontal, 20).padding(.bottom, 4)
            if recents.isEmpty {
                Text("Documents you open appear here.")
                    .font(.callout).foregroundStyle(.tertiary)
                    .padding(.horizontal, 20).padding(.top, 4)
                Spacer()
            } else {
                ScrollView {
                    VStack(spacing: 1) {
                        ForEach(recents.prefix(14), id: \.self) { url in
                            Button { open(url) } label: {
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(url.lastPathComponent).lineLimit(1)
                                    Text(url.deletingLastPathComponent().path.replacingOccurrences(of: NSHomeDirectory(), with: "~"))
                                        .font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.head)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .contentShape(.rect(cornerRadius: 8))
                            }
                            .buttonStyle(RecentRowStyle())
                        }
                    }
                    .padding(.horizontal, 10)
                }
            }
            Divider()
            Button {
                dismissWindow(id: WindowID.templates)
                NSDocumentController.shared.openDocument(nil)
            } label: {
                Label("Open…", systemImage: "folder").frame(maxWidth: .infinity, alignment: .leading)
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
        }
    }

    private func create(_ template: Template) {
        library.pendingTemplate = template
        dismissWindow(id: WindowID.templates)
        NSDocumentController.shared.newDocument(nil)
    }

    private func open(_ url: URL) {
        dismissWindow(id: WindowID.templates)
        AppLibrary.shared.open(url, line: nil)
    }
}

struct RecentRowStyle: ButtonStyle {
    @State private var hovering = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(configuration.isPressed ? AnyShapeStyle(.tint.opacity(0.22)) : hovering ? AnyShapeStyle(.quaternary) : AnyShapeStyle(.clear),
                        in: .rect(cornerRadius: 8))
            .onHover { hovering = $0 }
    }
}

/// A template shown as a miniature page of its own source.
struct TemplateCard: View {
    let template: Template
    let selected: Bool

    var body: some View {
        VStack(spacing: 8) {
            ZStack(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: 8).fill(.white)
                if template.content.isEmpty {
                    Image(systemName: "plus").font(.title2).foregroundStyle(.gray.opacity(0.5))
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    Text(String(template.content.prefix(700)))
                        .font(.system(size: 4.2, design: .monospaced))
                        .foregroundStyle(.black.opacity(0.62))
                        .lineSpacing(1)
                        .padding(9)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                }
            }
            .aspectRatio(0.77, contentMode: .fit)
            .clipShape(.rect(cornerRadius: 8))
            .overlay {
                RoundedRectangle(cornerRadius: 8)
                    .strokeBorder(selected ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary.opacity(0.1)), lineWidth: selected ? 3 : 1)
            }
            .shadow(color: .black.opacity(0.1), radius: 4, y: 2)
            Text(template.name)
                .font(.callout)
                .fontWeight(selected ? .semibold : .regular)
                .lineLimit(1)
        }
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(template.name)
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
    }
}

/// Edits the Macros menu: a tree of text snippets and scripts, stored in TeXShop's format.
struct MacroEditor: View {
    @State private var nodes: [MacroNode] = AppLibrary.shared.macros
    @State private var selection: MacroNode.ID?
    @State private var confirmReset = false
    @State private var importFailed = false

    var body: some View {
        NavigationSplitView {
            List(selection: $selection) {
                OutlineGroup(nodes, children: \.children) { node in
                    if node.isSeparator {
                        Divider()
                    } else {
                        Label {
                            HStack {
                                Text(node.name.isEmpty ? "Untitled" : node.name).lineLimit(1)
                                Spacer(minLength: 4)
                                if !node.key.isEmpty {
                                    Text(ShortcutRecorder.display(node.key)).font(.caption).foregroundStyle(.tertiary)
                                }
                            }
                        } icon: {
                            Image(systemName: node.isGroup ? "folder" : node.action == .insert ? "text.insert" : "applescript")
                        }
                    }
                }
            }
            .navigationSplitViewColumnWidth(min: 230, ideal: 270, max: 400)
        } detail: {
            if let id = selection, let node = find(id, in: nodes), !node.isSeparator {
                MacroDetail(node: node) { updated in
                    replace(id, with: updated)
                }
                .id(id)
            } else {
                ContentUnavailableView("Select a Macro", systemImage: "curlybraces",
                                       description: Text("Macros insert text or run scripts from the Insert and Macros menus, and from ⌘K."))
            }
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Menu("Add", systemImage: "plus") {
                    Button("New Macro", systemImage: "text.insert") { add(MacroNode(name: "New Macro", content: "#SEL##INS#")) }
                    Button("New Submenu", systemImage: "folder.badge.plus") { add(MacroNode(name: "New Submenu", children: [])) }
                    Button("New Separator", systemImage: "minus") { add(MacroNode(name: "Separator")) }
                }
                .help("Add a macro, submenu or separator")
            }
            ToolbarItemGroup(placement: .primaryAction) {
                Button("Move Up", systemImage: "arrow.up") { move(-1) }.disabled(selection == nil)
                Button("Move Down", systemImage: "arrow.down") { move(1) }.disabled(selection == nil)
            }
            ToolbarItem(placement: .primaryAction) {
                Button("Delete", systemImage: "trash") { remove() }.disabled(selection == nil)
            }
            ToolbarItem(placement: .secondaryAction) {
                Menu("More", systemImage: "ellipsis") {
                    if AppLibrary.shared.hasTeXShopFolder {
                        Button("Import TeXShop’s Macros") {
                            if AppLibrary.shared.importTeXShopMacros() { nodes = AppLibrary.shared.macros } else { importFailed = true }
                        }
                    }
                    Button("Restore Default Macros…") { confirmReset = true }
                }
            }
        }
        .frame(minWidth: 760, minHeight: 480)
        .onChange(of: nodes) { _, new in
            AppLibrary.shared.macros = new
            AppLibrary.shared.saveMacros()
        }
        .confirmationDialog("Restore the default macros?", isPresented: $confirmReset) {
            Button("Restore Defaults", role: .destructive) {
                AppLibrary.shared.resetMacros()
                nodes = AppLibrary.shared.macros
                selection = nil
            }
        } message: {
            Text("Your changes to the Macros menu will be lost.")
        }
        .alert("TeXShop’s macros couldn’t be read.", isPresented: $importFailed) { Button("OK", role: .cancel) {} }
    }

    private func find(_ id: MacroNode.ID, in list: [MacroNode]) -> MacroNode? {
        for n in list {
            if n.id == id { return n }
            if let c = n.children, let f = find(id, in: c) { return f }
        }
        return nil
    }

    /// Applies `change` to the sibling array that contains `id`.
    private func mutateSiblings(of id: MacroNode.ID, in list: inout [MacroNode], _ change: (inout [MacroNode], Int) -> Void) -> Bool {
        if let i = list.firstIndex(where: { $0.id == id }) {
            change(&list, i)
            return true
        }
        for i in list.indices {
            if var c = list[i].children, mutateSiblings(of: id, in: &c, change) {
                list[i].children = c
                return true
            }
        }
        return false
    }

    private func replace(_ id: MacroNode.ID, with node: MacroNode) {
        _ = mutateSiblings(of: id, in: &nodes) { list, i in list[i] = node }
    }

    private func add(_ node: MacroNode) {
        if let id = selection {
            // Into a selected submenu, otherwise after the selected item.
            if let target = find(id, in: nodes), target.isGroup {
                var t = target
                t.children = (t.children ?? []) + [node]
                replace(id, with: t)
            } else {
                _ = mutateSiblings(of: id, in: &nodes) { list, i in list.insert(node, at: i + 1) }
            }
        } else {
            nodes.append(node)
        }
        selection = node.id
    }

    private func remove() {
        guard let id = selection else { return }
        _ = mutateSiblings(of: id, in: &nodes) { list, i in list.remove(at: i) }
        selection = nil
    }

    private func move(_ delta: Int) {
        guard let id = selection else { return }
        _ = mutateSiblings(of: id, in: &nodes) { list, i in
            let j = i + delta
            guard j >= 0, j < list.count else { return }
            list.swapAt(i, j)
        }
    }
}

struct MacroDetail: View {
    @State var node: MacroNode
    let onChange: (MacroNode) -> Void

    var body: some View {
        Form {
            Section {
                TextField("Name", text: $node.name)
                if !node.isGroup {
                    LabeledContent("Shortcut") { ShortcutRecorder(key: $node.key) }
                }
            }
            if !node.isGroup {
                Section {
                    TextEditor(text: $node.content)
                        .font(.system(.body, design: .monospaced))
                        .frame(minHeight: 150)
                } header: {
                    Text(node.action == .insert ? "Inserts" : "Script")
                } footer: {
                    Text(footer).font(.caption).foregroundStyle(.secondary)
                }
                if node.action == .insert, !node.content.isEmpty {
                    Section("Result, with “selection” selected") {
                        Text(preview)
                            .font(.system(.callout, design: .monospaced))
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
        }
        .formStyle(.grouped)
        .onChange(of: node) { _, new in onChange(new) }
    }

    /// What the macro produces, with ▏ where the cursor lands.
    private var preview: String {
        let expansion = Snippet.expand(node.content, selection: "selection")
        guard let sel = expansion.selection else { return expansion.text + "▏" }
        let ns = expansion.text as NSString
        return ns.replacingCharacters(in: NSRange(location: min(sel.location, ns.length), length: 0), with: "▏")
    }

    private var footer: String {
        switch node.action {
        case .insert: "#SEL# is replaced by the selected text and #INS# marks where the cursor ends up."
        case .appleScript: node.targetsTeXShop
            ? "This AppleScript controls TeXShop, so it can’t run in TeXgalley."
            : "Runs as AppleScript. #FILEPATH#, #PDFPATH# and #NAMEPATH# are replaced with the document’s paths."
        case .shellScript: "Runs as a shell script in the document’s folder; output appears in the console."
        }
    }
}
