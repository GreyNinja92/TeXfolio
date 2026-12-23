import AppKit
import FoundationModels
import SwiftUI
import TeXCore

/// Explains a TeX error in plain language with the on-device model (Apple Intelligence).
/// Nothing leaves the Mac.
enum ErrorExplainer {
    static var isAvailable: Bool {
        if case .available = SystemLanguageModel.default.availability { return true }
        return false
    }

    struct Answer {
        var explanation: String
        /// A corrected version of the offending line, when changing that line alone fixes it.
        var fix: String?
    }

    static func explain(message: String, lineNumber: Int, line: String, context: String) async throws -> Answer {
        let session = LanguageModelSession(instructions: """
            You help people fix LaTeX documents. Be brief and concrete. Never invent packages or commands.
            """)
        let prompt = """
            A LaTeX document failed to typeset.
            Error: \(message)
            Line \(lineNumber): \(line)
            Nearby source:
            \(context)

            In one or two plain sentences, say what is wrong and how to fix it. Then, on a new line, write \
            "FIX:" followed by the corrected line \(lineNumber) if changing only that line fixes the problem, \
            or "FIX: NONE" if it does not.
            """
        let response = try await session.respond(to: prompt)
        let text = response.content
        guard let marker = text.range(of: "FIX:") else { return Answer(explanation: text.trimmingCharacters(in: .whitespacesAndNewlines), fix: nil) }
        let explanation = text[..<marker.lowerBound].trimmingCharacters(in: .whitespacesAndNewlines)
        var fix = text[marker.upperBound...].trimmingCharacters(in: .whitespacesAndNewlines)
        fix = fix.trimmingCharacters(in: CharacterSet(charactersIn: "`"))
        if let newline = fix.firstIndex(of: "\n") { fix = String(fix[..<newline]) }
        let usable = !fix.isEmpty && fix.uppercased() != "NONE" && fix.trimmingCharacters(in: .whitespaces) != line.trimmingCharacters(in: .whitespaces)
        return Answer(explanation: explanation, fix: usable ? fix : nil)
    }
}

/// What a gutter mark shows when clicked: the messages, and ways to act on them.
struct IssuePopover: View {
    let workspace: Workspace
    let line: Int
    let messages: [String]
    @State private var answer: ErrorExplainer.Answer?
    @State private var busy = false
    @State private var failure: String?
    @Environment(\.dismiss) private var dismiss

    private var missingPackage: String? {
        for m in messages {
            if let r = m.range(of: #"File `([^']+)\.(sty|cls)' not found"#, options: .regularExpression) {
                let quoted = m[r]
                return quoted.split(separator: "`").last.flatMap { $0.split(separator: ".").first }.map(String.init)
            }
        }
        return nil
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(messages, id: \.self) { message in
                Text(message).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
            }
            if let package = missingPackage {
                Button("Install “\(package)” with tlmgr", systemImage: "arrow.down.circle") {
                    dismiss()
                    workspace.installPackage(package)
                }
            }
            if let answer {
                Divider()
                Label(answer.explanation, systemImage: "sparkles")
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                if let fix = answer.fix {
                    Text(fix)
                        .font(.system(.callout, design: .monospaced))
                        .textSelection(.enabled)
                        .padding(8)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(.quaternary.opacity(0.6), in: .rect(cornerRadius: 7))
                    Button("Replace Line \(line)") {
                        dismiss()
                        workspace.replaceLine(line, with: fix)
                    }
                    .buttonStyle(.glassProminent)
                }
            } else if busy {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text("Thinking…").foregroundStyle(.secondary)
                }
            } else if ErrorExplainer.isAvailable {
                Button("Explain", systemImage: "sparkles", action: explain)
                    .help("Uses Apple Intelligence on this Mac. Nothing is sent anywhere.")
            }
            Button("Fix with Claude", systemImage: "wrench.and.screwdriver") {
                dismiss()
                workspace.assistant.ask("Fix this problem on line \(line) of \(workspace.displayName): \(messages.joined(separator: " / ")). Then typeset to confirm it is gone.")
            }
            .help("Claude reads the lines around the problem, edits the document and typesets to check")
            if let failure { Text(failure).font(.caption).foregroundStyle(.secondary) }
        }
        .padding(14)
        .frame(width: 360, alignment: .leading)
    }

    private func explain() {
        busy = true
        failure = nil
        let lines = workspace.document.text.components(separatedBy: "\n")
        let index = min(max(0, line - 1), max(0, lines.count - 1))
        let nearby = lines[max(0, index - 4)...min(lines.count - 1, index + 3)].joined(separator: "\n")
        let source = lines.isEmpty ? "" : lines[index]
        Task {
            do {
                answer = try await ErrorExplainer.explain(message: messages.joined(separator: " / "), lineNumber: line, line: source, context: nearby)
            } catch {
                failure = "Couldn’t get an explanation: \(error.localizedDescription)"
            }
            busy = false
        }
    }
}

/// Engine, root file, encoding and friends for this document, written as `% !TEX` lines so
/// they travel with the file and TeXShop understands them too.
struct DocumentSettingsSheet: View {
    let workspace: Workspace
    @Environment(\.dismiss) private var dismiss
    @State private var engine = ""
    @State private var root = ""
    @State private var bib = ""
    @State private var parameter = ""
    @State private var spellcheck = ""
    @State private var encoding = String.Encoding.utf8

    var body: some View {
        VStack(spacing: 0) {
            Form {
                Section {
                    Picker("Engine", selection: $engine) {
                        Text("App default (\(AppLibrary.shared.defaultEngine.name))").tag("")
                        Divider()
                        ForEach(AppLibrary.shared.engines) { Text($0.name).tag($0.id) }
                    }
                    Picker("Bibliography", selection: $bib) {
                        Text("App default").tag("")
                        Text("BibTeX").tag("bibtex")
                        Text("Biber").tag("biber")
                    }
                    TextField("Extra arguments", text: $parameter, prompt: Text("e.g. --shell-escape"))
                } header: {
                    Text("Typesetting")
                }
                Section {
                    LabeledContent("Main file") {
                        HStack {
                            Text(root.isEmpty ? (workspace.inferredRoot.map { "\($0.lastPathComponent) (detected)" } ?? "This file") : root)
                                .foregroundStyle(root.isEmpty ? .secondary : .primary).lineLimit(1).truncationMode(.middle)
                            Button("Choose…") { chooseRoot() }
                            if !root.isEmpty { Button("Clear") { root = "" } }
                        }
                    }
                } header: {
                    Text("Project")
                } footer: {
                    Text("For a chapter that is \\input by another file: typesetting runs the main file.")
                }
                Section("Text") {
                    Picker("Encoding", selection: $encoding) {
                        ForEach(TextEncodings.choices) { Text($0.name).tag($0.encoding) }
                    }
                    TextField("Spelling language", text: $spellcheck, prompt: Text("e.g. en_GB"))
                }
            }
            .formStyle(.grouped)
            HStack {
                Text("Saved in the file as “% !TEX” lines.").font(.callout).foregroundStyle(.secondary)
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Done") { apply(); dismiss() }.buttonStyle(.glassProminent).keyboardShortcut(.defaultAction)
            }
            .padding(16)
        }
        .frame(width: 520, height: 470)
        .onAppear {
            let m = workspace.magic
            engine = m.program.flatMap { AppLibrary.shared.engine(named: $0)?.id } ?? ""
            root = m.root ?? ""
            bib = m.bibProgram?.lowercased() ?? ""
            parameter = m.parameter ?? ""
            spellcheck = m.spellcheck ?? ""
            encoding = workspace.document.encoding
        }
    }

    private func chooseRoot() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.tex, .plainText]
        panel.directoryURL = workspace.fileURL?.deletingLastPathComponent()
        panel.prompt = "Use as Main File"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        root = workspace.fileURL.map { Workspace.relativePath(from: $0.deletingLastPathComponent(), to: url) } ?? url.path
    }

    private func apply() {
        let m = workspace.magic
        workspace.setDirective("% !TEX TS-program", value: engine.isEmpty ? nil : engine, was: m.program)
        workspace.setDirective("% !TEX root", value: root.isEmpty ? nil : root, was: m.root)
        workspace.setDirective("% !BIB TS-program", value: bib.isEmpty ? nil : bib, was: m.bibProgram)
        workspace.setDirective("% !TEX parameter", value: parameter.isEmpty ? nil : parameter, was: m.parameter)
        workspace.setDirective("% !TEX spellcheck", value: spellcheck.isEmpty ? nil : spellcheck, was: m.spellcheck)
        if encoding != workspace.document.encoding {
            workspace.setEncoding(encoding)
            workspace.setDirective("% !TEX encoding", value: TextEncodings.choice(for: encoding).magicName, was: m.encoding)
        }
        workspace.analyze(immediately: true)
    }
}

/// A second view onto the same source, for looking at one place while writing in another.
struct SecondaryEditor: NSViewRepresentable {
    let workspace: Workspace
    let settings: EditorSettings

    func makeNSView(context: Context) -> NSScrollView {
        let storage = workspace.document.storage
        let lm = SourceLayoutManager()
        lm.allowsNonContiguousLayout = true
        storage.addLayoutManager(lm)
        let tc = NSTextContainer(size: NSSize(width: 0, height: CGFloat.greatestFiniteMagnitude))
        tc.widthTracksTextView = true
        tc.lineFragmentPadding = 6
        lm.addTextContainer(tc)
        let tv = SourceTextView(frame: NSRect(x: 0, y: 0, width: 400, height: 200), textContainer: tc)
        tv.workspace = workspace
        // One line index for both views of the text; the main editor keeps it current.
        if let main = workspace.textView { tv.lineIndex = main.lineIndex }
        tv.isRichText = false
        tv.allowsUndo = true
        tv.usesFindBar = true
        tv.isAutomaticQuoteSubstitutionEnabled = false
        tv.isAutomaticDashSubstitutionEnabled = false
        tv.isAutomaticTextReplacementEnabled = false
        tv.suggestsWhileTyping = false
        tv.textContainerInset = NSSize(width: 8, height: 10)
        tv.isVerticallyResizable = true
        tv.autoresizingMask = [.width]
        tv.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        tv.setAccessibilityIdentifier("SecondaryEditor")
        let scroll = NSScrollView()
        scroll.documentView = tv
        scroll.hasVerticalScroller = true
        scroll.borderType = .noBorder
        context.coordinator.layoutManager = lm
        style(scroll, tv)
        workspace.editor.highlightAll()
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        if let tv = scroll.documentView as? SourceTextView { style(scroll, tv) }
    }

    private func style(_ scroll: NSScrollView, _ tv: SourceTextView) {
        let theme = settings.theme
        tv.theme = theme
        tv.backgroundColor = theme.background.nsColor
        tv.insertionPointColor = theme.insertionPoint.nsColor
        tv.highlightsCurrentLine = settings.highlightCurrentLine
        tv.typingAttributes = [.font: settings.font, .foregroundColor: theme.text.nsColor]
        scroll.backgroundColor = theme.background.nsColor
        scroll.appearance = NSAppearance(named: theme.isDark ? .darkAqua : .aqua)
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    static func dismantleNSView(_ view: NSScrollView, coordinator: Coordinator) {
        if let lm = coordinator.layoutManager { lm.textStorage?.removeLayoutManager(lm) }
    }

    final class Coordinator { var layoutManager: NSLayoutManager? }
}

extension Workspace {
    func replaceLine(_ line: Int, with text: String) {
        guard let tv = textView else { return }
        let ns = tv.string as NSString
        let start = tv.lineIndex.location(ofLine: line, in: ns)
        var range = ns.lineRange(for: NSRange(location: start, length: 0))
        if range.length > 0, ns.character(at: NSMaxRange(range) - 1) == 10 { range.length -= 1 }
        tv.replaceText(in: range, with: text, select: NSRange(location: 0, length: (text as NSString).length))
        tv.undoManager?.setActionName("Fix Line")
    }

    /// Tries `tlmgr install`. System-wide TeX Live usually needs an administrator, in which
    /// case the command is put on the clipboard to run in Terminal.
    func installPackage(_ name: String) {
        guard let tlmgr = EngineCatalog.locate("tlmgr", searchPaths: Prefs.searchPaths) else {
            alert = "tlmgr wasn’t found. It’s part of TeX Live and MacTeX."
            return
        }
        showConsole = true
        consoleTab = .log
        console.append("tlmgr install \(name)\n", style: .command)
        Task {
            let result = await Shell.run(tlmgr, ["install", name], environment: EngineCatalog.environment(searchPaths: Prefs.searchPaths))
            console.append(result.output + "\n")
            if result.status == 0 {
                console.append("Installed \(name). Typeset again.\n", style: .success)
            } else {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString("sudo tlmgr install \(name)", forType: .string)
                alert = "tlmgr couldn’t install “\(name)” from here, most likely because TeX Live needs an administrator. The command “sudo tlmgr install \(name)” is on the clipboard: paste it into Terminal."
            }
        }
    }

    /// Writes, replaces or removes one `% !TEX key = value` line near the top of the file.
    func setDirective(_ key: String, value: String?, was: String?) {
        guard value != was, let tv = textView else { return }
        guard let value else {
            let ns = tv.string as NSString
            let wanted = key.replacingOccurrences(of: " ", with: "").lowercased()
            var scanned = 0, count = 0
            while scanned < ns.length, count < MagicComments.scanLimit {
                let r = ns.lineRange(for: NSRange(location: scanned, length: 0))
                let head = ns.substring(with: r).components(separatedBy: "=")[0].replacingOccurrences(of: " ", with: "").lowercased()
                // "%!TEXTS-program" and "%!TEXprogram" both name the engine.
                if head == wanted || head == wanted.replacingOccurrences(of: "ts-", with: "") {
                    tv.replaceText(in: r, with: "", select: NSRange(location: 0, length: 0))
                    return
                }
                scanned = NSMaxRange(r)
                count += 1
            }
            return
        }
        insertDirective("\(key) = \(value)")
    }

    /// Opens the grid editor on the matrix or table around the cursor, or an empty one.
    func openTableBuilder() {
        pendingTable = nil
        if let tv = textView, let found = MatrixBuilder.enclosingEnvironment(in: tv.string as NSString, at: tv.selectedRange().location),
           let parsed = MatrixBuilder.parse(found.source) {
            pendingTable = PendingTable(range: found.range, style: parsed.style, cells: parsed.cells, alignment: String(parsed.alignment))
        }
        sheet = .matrix
    }

    /// Moves the preview into a window of its own, for a second display.
    func togglePreviewWindow() {
        if let window = previewWindow {
            window.close()
            return
        }
        layout = .editor
        let host = NSHostingController(rootView: PreviewPane(workspace: self).frame(minWidth: 360, minHeight: 320))
        let window = NSWindow(contentViewController: host)
        window.title = "\(displayName) — Preview"
        window.styleMask = [.titled, .closable, .miniaturizable, .resizable]
        window.isReleasedWhenClosed = false
        window.setContentSize(NSSize(width: 720, height: 920))
        window.center()
        previewWindowObserver = NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: window, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.previewWindow != nil else { return }
                self.previewWindow = nil
                self.isPreviewDetached = false
                if self.layout == .editor { self.layout = .split }
            }
        }
        previewWindow = window
        isPreviewDetached = true
        window.makeKeyAndOrderFront(nil)
    }

    /// Shows the citation under the cursor in BibStudio, or opens its `.bib` file.
    func showCitationInBibStudio() {
        guard let tv = textView, let found = tv.key(at: tv.selectedRange().location), found.kind == .citation else {
            alert = "Put the cursor inside a \\cite{…} first."
            return
        }
        if NSWorkspace.shared.urlForApplication(withBundleIdentifier: "dev.bibstudio.BibStudio") != nil {
            let pb = NSPasteboard.withUniqueName()
            pb.setString(found.key, forType: .string)
            if NSPerformService("BibStudio/Show Reference With Cite Key", pb) { return }
        }
        _ = goToDefinition(at: tv.selectedRange().location)
    }
}

struct PendingTable {
    var range: NSRange
    var style: MatrixBuilder.Style
    var cells: [[String]]
    var alignment: String
}
