import AppKit
import SwiftUI
import TeXCore

/// The menu bar, modelled on TeXShop's: Source, Typeset, Preview and Macros alongside the
/// standard File, Edit, View and Window menus.
struct AppCommands: Commands {
    @FocusedValue(\.workspace) private var ws
    @Environment(\.openWindow) private var openWindow
    @AppStorage(Prefs.showLineNumbers) private var showLineNumbers = true
    @AppStorage(Prefs.showMinimap) private var showMinimap = true
    @AppStorage(Prefs.syntaxColoring) private var syntaxColoring = true
    @AppStorage(Prefs.expl3Syntax) private var expl3 = false
    @AppStorage(Prefs.highlightCurrentLine) private var highlightCurrentLine = true
    @AppStorage(Prefs.showInvisibles) private var showInvisibles = false
    @AppStorage(Prefs.wrapLines) private var wrapLines = true
    @AppStorage(Prefs.keyBindings) private var keyBindings = true
    @AppStorage(Prefs.spellCheck) private var spellCheck = true
    @AppStorage(Prefs.autoTypeset) private var autoTypeset = false
    @AppStorage(Prefs.displayMode) private var displayMode = "continuous"
    @AppStorage(Prefs.previewMatchesAppearance) private var darkPages = false
    @AppStorage(Prefs.hardWrapWidth) private var hardWrapWidth = 80
    @AppStorage(Prefs.fontSize) private var fontSize = 13.0

    private var none: Bool { ws == nil }

    /// Shortcuts come from the catalogue, so Settings ▸ Shortcuts can change them.
    private var keys: Shortcuts { Shortcuts.shared }
    @AppStorage(Shortcuts.versionKey) private var shortcutsVersion = 0

    var body: some Commands {
        let _ = { AppLibrary.shared.openWindow = openWindow }()
        let _ = shortcutsVersion
        // App menu
        CommandGroup(after: .appInfo) {
            Button("Check for Updates…") {
                openWindow(id: Updater.windowID)
                Task { await Updater.shared.check() }
            }
        }
        CommandGroup(after: .appSettings) {
            Button("Open TeXfolio Folder") { NSWorkspace.shared.open(AppLibrary.supportFolder) }
            if AppLibrary.shared.hasTeXShopFolder {
                Button("Open ~/Library/TeXShop") { NSWorkspace.shared.open(AppLibrary.texShopFolder) }
            }
            Button("Reload Engines, Macros and Templates") { AppLibrary.shared.reload() }
        }

        // File
        CommandGroup(after: .newItem) {
            Button("New from Template…") { openWindow(id: WindowID.templates) }
                .keyboardShortcut(keys["new-from-template"])
        }
        CommandGroup(replacing: .printItem) {
            Button("Print…") { ws?.printPreview() }
                .keyboardShortcut(keys["print"]).disabled(ws?.pdf == nil)
            Button("Print Source…") { ws?.printSource() }
                .keyboardShortcut(keys["print-source"]).disabled(none)
        }
        CommandGroup(after: .saveItem) {
            Button("Export…") { ws?.sheet = .export }
                .keyboardShortcut(keys["export"]).disabled(ws?.fileURL == nil)
            Divider()
            Button("Show in Finder") { if let url = ws?.fileURL { NSWorkspace.shared.activateFileViewerSelecting([url]) } }
                .disabled(ws?.fileURL == nil)
            Button("Open PDF in Preview") { if let url = ws?.pdfURL { NSWorkspace.shared.open(url) } }
                .disabled(ws?.pdf == nil)
        }

        // Edit
        CommandGroup(after: .pasteboard) {
            Button("Paste as Comment") { ws?.textView?.pasteAsComment() }
                .keyboardShortcut(keys["paste-as-comment"]).disabled(none)
        }
        CommandGroup(after: .textEditing) {
            Divider()
            Button("Statistics…") { ws?.showStatistics = true }
                .keyboardShortcut(keys["statistics"]).disabled(none)
        }

        // View
        CommandGroup(before: .sidebar) {
            Picker("Layout", selection: Binding(get: { ws?.layout ?? .split }, set: { ws?.layout = $0 })) {
                Text("Source Only").tag(Workspace.Layout.editor).keyboardShortcut(keys["source-only"])
                Text("Source and Preview").tag(Workspace.Layout.split).keyboardShortcut(keys["source-and-preview"])
                Text("Preview Only").tag(Workspace.Layout.preview).keyboardShortcut(keys["preview-only"])
            }
            .pickerStyle(.inline)
            .labelsHidden()
            .disabled(none)
            Toggle("Show Console", isOn: Binding(get: { ws?.showConsole ?? false }, set: { ws?.showConsole = $0 }))
                .keyboardShortcut(keys["show-console"]).disabled(none)
            Divider()
            Toggle("Focus Mode", isOn: Binding(get: { ws?.focusMode ?? false }, set: { ws?.focusMode = $0 }))
                .keyboardShortcut(keys["focus-mode"]).disabled(none)
            Toggle("Split Editor", isOn: Binding(get: { ws?.splitEditor ?? false }, set: { ws?.splitEditor = $0 }))
                .keyboardShortcut(keys["split-editor"]).disabled(none)
            Toggle("Show Minimap", isOn: $showMinimap).keyboardShortcut(keys["show-minimap"])
            Toggle("Show Line Numbers", isOn: $showLineNumbers).keyboardShortcut(keys["show-line-numbers"])
            Toggle("Highlight Current Line", isOn: $highlightCurrentLine)
            Toggle("Show Invisible Characters", isOn: $showInvisibles).keyboardShortcut(keys["show-invisible-characters"])
            Toggle("Wrap Lines", isOn: $wrapLines)
            Toggle("Syntax Colouring", isOn: $syntaxColoring)
            Toggle("Colour expl3 Code", isOn: $expl3).disabled(!syntaxColoring)
            Divider()
            Button("Bigger Text") { fontSize = min(48, fontSize + 1) }.keyboardShortcut(keys["bigger-text"])
            Button("Smaller Text") { fontSize = max(8, fontSize - 1) }.keyboardShortcut(keys["smaller-text"])
            Button("Default Text Size") { fontSize = 13 }.keyboardShortcut(keys["default-text-size"])
            Divider()
        }

        // Go: TeXShop's Tags and Labels menus, and error navigation
        CommandMenu("Go") {
            Button("Command Palette…") { ws?.paletteQuery = "" }
                .keyboardShortcut(keys["command-palette"]).disabled(none)
            Button("Go to Line…") { ws?.paletteQuery = ":" }
                .keyboardShortcut(keys["go-to-line"]).disabled(none)
            Button("Go to Definition") {
                if let tv = ws?.textView, ws?.goToDefinition(at: tv.selectedRange().location) != true { NSSound.beep() }
            }
            .keyboardShortcut(keys["go-to-definition"]).disabled(none)
            Button("Show Citation in BibStudio") { ws?.showCitationInBibStudio() }.disabled(none)
            Button("Find in Project…") { ws?.sheet = .findInProject }
                .keyboardShortcut(keys["find-in-project"]).disabled(ws?.fileURL == nil)
            Divider()
            Button("Next Error") { ws?.goToNextError() }
                .keyboardShortcut(keys["next-error"]).disabled(ws?.visibleIssues.isEmpty ?? true)
            Button("Previous Error") { ws?.goToNextError(backwards: true) }
                .keyboardShortcut(keys["previous-error"]).disabled(ws?.visibleIssues.isEmpty ?? true)
            if let ws, !ws.outline.isEmpty {
                Divider()
                SectionMenuItems(workspace: ws)
            }
        }

        // Source
        CommandMenu("Source") {
            Group {
            Button("Comment or Uncomment") { ws?.textView?.toggleComment() }.keyboardShortcut(keys["comment-or-uncomment"])
            Button("Comment") { ws?.textView?.commentSelection(uncomment: false) }.keyboardShortcut(keys["comment"])
            Button("Uncomment") { ws?.textView?.commentSelection(uncomment: true) }.keyboardShortcut(keys["uncomment"])
            Button("Indent") { ws?.textView?.shiftLines(outdent: false) }.keyboardShortcut(keys["indent"])
            Button("Unindent") { ws?.textView?.shiftLines(outdent: true) }.keyboardShortcut(keys["unindent"])
            Divider()
            Button("Close Current Environment") { ws?.textView?.closeEnvironment() }
                .keyboardShortcut(keys["close-current-environment"])
            Button("Hard Wrap at \(hardWrapWidth) Columns") { ws?.textView?.hardWrapSelection(width: hardWrapWidth) }
            Button("Format Document") { ws?.formatDocument() }
                .keyboardShortcut(keys["format-document"])
            Button("Rename Label…") { ws?.renameLabel() }
            Button("Document Settings…") { ws?.sheet = .documentSettings }
            Divider()
            Menu("Command Completion") {
                Button("Show Suggestions") { ws?.textView?.complete(nil) }.keyboardShortcut(keys["show-suggestions"])
                Button("Add Word to Dictionary") {
                    if let word = ws?.textView?.wordForCompletionDictionary { AppLibrary.shared.addCompletion(word) }
                }
                .keyboardShortcut(keys["add-word-to-dictionary"])
                Divider()
                Button("Next Mark") { if ws?.textView?.selectMark(backwards: false) != true { NSSound.beep() } }
                    .keyboardShortcut(keys["next-mark"])
                Button("Next Mark (Delete)") { ws?.textView?.selectMark(backwards: false, delete: true) }
                    .keyboardShortcut(keys["next-mark-delete"])
                Button("Previous Mark") { if ws?.textView?.selectMark(backwards: true) != true { NSSound.beep() } }
                    .keyboardShortcut(keys["previous-mark"])
                Button("Previous Mark (Delete)") { ws?.textView?.selectMark(backwards: true, delete: true) }
                    .keyboardShortcut(keys["previous-mark-delete"])
                Button("Insert Mark") { ws?.insert(snippet: "•") }.keyboardShortcut(keys["insert-mark"])
                Divider()
                Button("Edit Command Completion File…") { AppLibrary.shared.open(AppLibrary.shared.ensureCompletionFile(), line: nil) }
            }
            Menu("Key Bindings") {
                Toggle("Replace Typed Characters", isOn: $keyBindings)
                Button("Edit Key Bindings File…") { NSWorkspace.shared.open(AppLibrary.shared.ensureKeyBindingsFile()) }
            }
            Divider()
            Toggle("Check Spelling While Typing", isOn: $spellCheck)
            Menu("Text Encoding") {
                Picker("Encoding", selection: Binding(get: { ws?.document.encoding ?? .utf8 }, set: { ws?.setEncoding($0) })) {
                    ForEach(TextEncodings.choices) { Text($0.name).tag($0.encoding) }
                }
                .pickerStyle(.inline)
                .labelsHidden()
            }
            Divider()
            Menu("Insert Directive") {
                Button("Typesetting Program") { ws?.insertDirective("% !TEX TS-program = \(ws?.selectedEngine.id ?? "pdflatex")") }
                Button("Root File…") { ws?.chooseRootFile() }
                Button("Encoding") { ws?.insertDirective("% !TEX encoding = \(TextEncodings.choice(for: ws?.document.encoding ?? .utf8).magicName)") }
                Button("Bibliography Program") { ws?.insertDirective("% !BIB TS-program = biber") }
                Button("Spell Check Language") { ws?.insertDirective("% !TEX spellcheck = en_GB") }
            }
            }
            .disabled(none)
        }

        // Typeset
        CommandMenu("Assistant") {
            Button(ws?.assistant.isOpen == true ? "Hide Claude" : "Show Claude") { ws?.assistant.toggle() }
                .keyboardShortcut(keys["show-assistant"]).disabled(none)
            Button("Ask Claude…") { ws?.showInlineAssist() }
                .keyboardShortcut(keys["ask-claude"]).disabled(none)
            Button("New Conversation") { ws?.assistant.newConversation() }
                .keyboardShortcut(keys["new-conversation"]).disabled(ws?.assistant.items.isEmpty ?? true)
            Divider()
            Button("Fix Errors") { ws?.assistant.ask("Fix the errors in this document, then typeset to confirm they are gone.") }
                .disabled(none)
            Button("Proofread") {
                ws?.assistant.ask((ws?.selectionLength ?? 0) > 0 ? "Proofread the selected text: fix spelling and grammar, and tell me what you changed."
                    : "Proofread this document: fix spelling and grammar, and tell me what you changed.")
            }
            .disabled(none)
            Button("Explain Selection") { ws?.assistant.ask("Explain what the selected LaTeX does.") }
                .disabled((ws?.selectionLength ?? 0) == 0)
            Divider()
            SettingsLink { Text("Assistant Settings…") }
        }

        CommandMenu("Typeset") {
            Group {
            Button("Typeset") { ws?.typeset() }
                .keyboardShortcut(keys["typeset"]).disabled(ws?.isTypesetting ?? true)
            Button("Trash Aux Files and Typeset") { ws?.typeset(trashAux: true) }
                .keyboardShortcut(keys["trash-aux-files-and-typeset"]).disabled(ws?.isTypesetting ?? true)
            Button("Stop Typesetting") { ws?.abort() }
                .keyboardShortcut(keys["stop-typesetting"]).disabled(!(ws?.isTypesetting ?? false))
            Divider()
            if let ws {
                Section(ws.engineIsFromMagicComment ? "Engine (set by a directive in this file)" : "Engine") {
                    EnginePicker(workspace: ws)
                }
            }
            Divider()
            Button("BibTeX") { ws?.runBibTeX() }.keyboardShortcut(keys["bibtex"])
            Button("MakeIndex") { ws?.runMakeIndex() }.keyboardShortcut(keys["makeindex"])
            Divider()
            Toggle("Typeset Automatically While Editing", isOn: $autoTypeset)
            Divider()
            Button("Trash Aux Files") { ws?.trashAuxFiles() }.keyboardShortcut(keys["trash-aux-files"])
            Button("Show Log File") { ws?.showLog() }
            }
            .disabled(none)
        }

        // Preview
        CommandMenu("Preview") {
            Group {
            Button("Show Source Line in Preview") { ws?.syncToPreview() }
                .keyboardShortcut(keys["show-source-line-in-preview"])
            Button("Find in PDF…") { ws?.beginPreviewSearch() }
                .keyboardShortcut(keys["find-in-pdf"])
            Toggle("Preview in Separate Window", isOn: Binding(get: { ws?.isPreviewDetached ?? false }, set: { _ in ws?.togglePreviewWindow() }))
            Button("Reload PDF") { ws?.refreshPreview() }
            Divider()
            Button("Previous Page") { ws?.pdfView?.goToPreviousPage(nil) }.keyboardShortcut(keys["previous-page"])
            Button("Next Page") { ws?.pdfView?.goToNextPage(nil) }.keyboardShortcut(keys["next-page"])
            Button("First Page") { ws?.pdfView?.goToFirstPage(nil) }
            Button("Last Page") { ws?.pdfView?.goToLastPage(nil) }
            Button("Back") { ws?.pdfView?.goBack(nil) }.keyboardShortcut(keys["back"])
            Button("Forward") { ws?.pdfView?.goForward(nil) }.keyboardShortcut(keys["forward"])
            Divider()
            Button("Zoom In") { ws?.pdfView?.zoomIn(nil) }.keyboardShortcut(keys["zoom-in"])
            Button("Zoom Out") { ws?.pdfView?.zoomOut(nil) }.keyboardShortcut(keys["zoom-out"])
            Button("Actual Size") { ws?.pdfView?.scaleFactor = 1 }.keyboardShortcut(keys["actual-size"])
            Button("Fit to Width") { ws?.pdfView?.autoScales = true }.keyboardShortcut(keys["fit-to-width"])
            Divider()
            Picker("Display", selection: $displayMode) {
                Text("Continuous Scroll").tag("continuous")
                Text("Single Page").tag("single")
                Text("Two Pages").tag("twoUp")
                Text("Two Pages Continuous").tag("twoUpContinuous")
            }
            .pickerStyle(.inline)
            Toggle("Dark Pages in Dark Mode", isOn: $darkPages)
            Divider()
            Button("Rotate Left") { ws?.pdfView?.rotate(by: -90) }
            Button("Rotate Right") { ws?.pdfView?.rotate(by: 90) }
            Divider()
            Button("Copy Selection or Page") { ws?.pdfView?.copySelectionOrPage() }
                .keyboardShortcut(keys["copy-selection-or-page"])
            Button("Save Page As…") { ws?.savePreviewSelection() }
            }
            .disabled(ws?.pdf == nil)
        }

        // Macros
        CommandMenu("Macros") {
            MacroMenuItems(nodes: AppLibrary.shared.macros) { ws?.run($0) }
                .disabled(none)
            Divider()
            Button("Edit Macros…") { openWindow(id: WindowID.macroEditor) }
        }

        // Window
        CommandGroup(before: .windowList) {
            Button("Symbols…") { ws?.showSymbolPicker() }
                .keyboardShortcut(keys["symbols"])
            Button("Matrix or Table…") { ws?.openTableBuilder() }
                .keyboardShortcut(keys["matrix-or-table"])
            Divider()
        }

        // Help
        CommandGroup(replacing: .help) {
            Button("TeXfolio Help") { openWindow(id: HelpContent.windowID) }
                .keyboardShortcut(keys["texfolio-help"])
            Divider()
            Button("Show Help for Package…") { ws?.paletteQuery = "doc " }
                .keyboardShortcut(keys["show-help-for-package"]).disabled(none)
            Button("Open Style File…") { ws?.paletteQuery = "sty " }.disabled(none)
            Button("TeX Live Documentation") {
                if let url = URL(string: "https://www.tug.org/texlive/doc.html") { NSWorkspace.shared.open(url) }
            }
        }
    }
}

extension Workspace {
    /// Adds a `% !TEX` line at the top of the file, replacing one of the same kind.
    func insertDirective(_ line: String) {
        guard let tv = textView else { return }
        let ns = tv.string as NSString
        let key = line.components(separatedBy: "=")[0].replacingOccurrences(of: " ", with: "").lowercased()
        var replaced = false
        var scanned = 0
        var lineNo = 0
        while scanned < ns.length, lineNo < MagicComments.scanLimit {
            let r = ns.lineRange(for: NSRange(location: scanned, length: 0))
            let existing = ns.substring(with: r)
            if existing.components(separatedBy: "=")[0].replacingOccurrences(of: " ", with: "").lowercased() == key {
                tv.replaceText(in: r, with: line + "\n", select: NSRange(location: 0, length: (line as NSString).length))
                replaced = true
                break
            }
            scanned = NSMaxRange(r)
            lineNo += 1
        }
        if !replaced { tv.replaceText(in: NSRange(location: 0, length: 0), with: line + "\n", select: NSRange(location: 0, length: (line as NSString).length)) }
        tv.scrollRangeToVisible(NSRange(location: 0, length: 0))
    }

    func chooseRootFile() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.tex, .plainText]
        panel.directoryURL = fileURL?.deletingLastPathComponent()
        panel.message = "Choose the main file of this project. Typesetting this file will typeset the main file instead."
        panel.prompt = "Use as Root"
        panel.begin { [weak self] response in
            guard response == .OK, let url = panel.url, let self else { return }
            var path = url.path
            if let dir = self.fileURL?.deletingLastPathComponent() {
                path = Self.relativePath(from: dir, to: url)
            }
            self.insertDirective("% !TEX root = \(path)")
        }
    }

    static func relativePath(from base: URL, to target: URL) -> String {
        let b = base.standardizedFileURL.pathComponents
        let t = target.standardizedFileURL.pathComponents
        var i = 0
        while i < b.count, i < t.count, b[i] == t[i] { i += 1 }
        let ups = Array(repeating: "..", count: b.count - i)
        return (ups + t[i...]).joined(separator: "/")
    }
}
