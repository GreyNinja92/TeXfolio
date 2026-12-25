import AppKit
import PDFKit
import Observation
import TeXCore

/// The state and behaviour of one document window: typesetting, the console, the preview,
/// the outline, and commands that act on the editor.
@Observable
final class Workspace {
    enum Layout: String, CaseIterable, Identifiable {
        case editor, split, preview
        var id: String { rawValue }
        var label: String {
            switch self {
            case .editor: "Source"
            case .split: "Source and Preview"
            case .preview: "Preview"
            }
        }
        var systemImage: String {
            switch self {
            case .editor: "text.alignleft"
            case .split: "rectangle.split.2x1"
            case .preview: "doc.richtext"
            }
        }
    }

    enum Status: Equatable {
        case idle
        case running(String)
        case succeeded(seconds: Double, warnings: Int)
        case failed(errors: Int)
        case cancelled
    }

    enum Sheet: String, Identifiable {
        case matrix, export, documentSettings, findInProject
        var id: String { rawValue }
    }

    let document: TeXDocument

    /// The editor and the PDF view live as long as the window, so switching layouts keeps
    /// the selection, scroll position and undo history.
    @ObservationIgnored private var editorStorage: EditorController?
    @ObservationIgnored private var pdfViewStorage: PreviewPDFView?
    @ObservationIgnored private var pdfObservers: [NSObjectProtocol] = []
    @ObservationIgnored private var started = false
    @ObservationIgnored private var joinedTabs = false

    var editor: EditorController {
        if let e = editorStorage { return e }
        let e = EditorController(workspace: self)
        e.build()
        e.container.minimap.sections = outline
        editorStorage = e
        return e
    }

    var pdfView: PreviewPDFView? {
        if let v = pdfViewStorage { return v }
        let v = PreviewPDFView()
        v.workspace = self
        v.autoScales = Prefs.defaults.bool(forKey: Prefs.previewAutoScale)
        v.displaysPageBreaks = true
        v.pageShadowsEnabled = true
        v.setAccessibilityIdentifier("PDFPreview")
        for name in [Notification.Name.PDFViewPageChanged, .PDFViewScaleChanged, .PDFViewDocumentChanged] {
            pdfObservers.append(NotificationCenter.default.addObserver(forName: name, object: v, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.reportPreviewState() }
            })
        }
        pdfViewStorage = v
        return v
    }

    var textView: SourceTextView? { editorStorage?.textView ?? editor.textView }

    func reportPreviewState() {
        guard let view = pdfViewStorage else { return }
        let count = view.document?.pageCount ?? 0
        let index = view.currentPage.flatMap { view.document?.index(for: $0) } ?? 0
        let percent = Int((view.scaleFactor * 100).rounded())
        if pageCount != count { pageCount = count }
        if pageIndex != index { pageIndex = index }
        if scalePercent != percent { scalePercent = percent }
    }

    // Window
    var layout: Layout = Layout(rawValue: Prefs.defaults.string(forKey: Prefs.layout) ?? "") ?? .split {
        didSet {
            Prefs.defaults.set(layout.rawValue, forKey: Prefs.layout)
            // The PDF view lives in one place: back in the window means the separate one closes.
            if layout != .editor, let window = previewWindow {
                previewWindow = nil
                isPreviewDetached = false
                window.close()
            }
        }
    }
    /// The conversation with Claude for this window.
    @ObservationIgnored private(set) lazy var assistant = Assistant(workspace: self)
    /// A request to Claude being made at the cursor; nil while there is none.
    var inlineAssist: InlineAssist?
    /// Hides everything but the text.
    var focusMode = false
    var splitEditor = false
    var isPreviewDetached = false
    @ObservationIgnored var previewWindow: NSWindow?
    @ObservationIgnored var previewWindowObserver: NSObjectProtocol?
    /// The table under the cursor, handed to the grid editor.
    @ObservationIgnored var pendingTable: PendingTable?
    var showConsole = false
    enum ConsoleTab: String { case issues, log }
    /// The console shows the raw log while TeX runs and the list of problems afterwards.
    var consoleTab = ConsoleTab.issues
    /// What the last typeset produced, for the console's summary line.
    var lastRunSummary = ""
    var sheet: Sheet? { didSet { if sheet != nil { symbolPickerAnchor = nil } } }
    var alert: String?
    /// The command palette's starting text; nil while it's closed.
    var paletteQuery: String? { didSet { if paletteQuery != nil { symbolPickerAnchor = nil } } }
    /// Where the symbol picker opens (top-left origin, in the editor's space); nil while closed.
    var symbolPickerAnchor: CGPoint?
    var showStatistics = false
    /// Counts for the status line, refreshed as you type.
    var stats = TextStatistics()

    // Typesetting
    var engineID: String
    var status: Status = .idle
    var issues: [LogIssue] = []
    /// Problems found by reading the source as you type, without typesetting.
    var lintIssues: [LogIssue] = []
    @ObservationIgnored private var liveCheckTask: Task<Void, Never>?
    @ObservationIgnored private var liveCheckRunning = false
    @ObservationIgnored private lazy var liveCheckFolder = FileManager.default.temporaryDirectory.appendingPathComponent("texgalley-check-\(UUID().uuidString)")

    /// What the status line, issue list, gutter and minimap show: the last typeset's findings
    /// plus the live checks, without saying the same thing twice.
    var visibleIssues: [LogIssue] {
        let reported = Set(issues.filter { isThisFile($0) }.compactMap(\.line))
        return issues + lintIssues.filter { $0.severity == .error || !reported.contains($0.line ?? -1) }
    }
    @ObservationIgnored let console = ConsoleBuffer()
    @ObservationIgnored private var job: TypesetJob?
    @ObservationIgnored private var captured = ""
    @ObservationIgnored private var typesetAfterSave = false
    @ObservationIgnored private var autoTypesetTask: Task<Void, Never>?
    var isTypesetting: Bool { if case .running = status { true } else { false } }

    // Source structure
    var magic = MagicComments()
    var outline: [OutlineItem] = []
    var labels: [LabelItem] = []
    var citationKeys: [String] = []
    /// Bibliography entries offered inside \cite{…}: the declared .bib files first, then any
    /// other .bib file in the document's folder.
    var citations: [BibEntry] = []
    /// The .bib files those entries came from, for ⌘-click on a citation.
    @ObservationIgnored var bibFiles: [URL] = []
    /// The main file that inputs this one, worked out when there's no `% !TEX root`.
    var inferredRoot: URL?
    var todos: [TodoItem] = []
    /// The typeset maths around the caret.
    var equationPreview: EquationPreview?
    @ObservationIgnored var equationCache: [String: NSImage] = [:]
    @ObservationIgnored var equationTask: Task<Void, Never>?
    @ObservationIgnored lazy var equationFolder = FileManager.default.temporaryDirectory.appendingPathComponent("texgalley-equation-\(UUID().uuidString)")
    @ObservationIgnored var gitBaseline: String?
    /// When the preview last read the PDF from disk.
    @ObservationIgnored var previewLoadedAt: Date?
    var cursorLine = 1
    var cursorColumn = 1
    var selectionLength = 0
    var currentOutlineID: Int?
    @ObservationIgnored private var analysisTask: Task<Void, Never>?
    @ObservationIgnored private var ownership: [String: Bool] = [:]
    @ObservationIgnored private var ownershipKey = ""
    /// The last search for a main file that inputs this one, reused while it's fresh.
    @ObservationIgnored private var rootSearch: (file: URL, at: Date, root: URL?)?

    // Preview
    var pdf: PDFDocument?
    var pageIndex = 0
    var pageCount = 0
    var scalePercent = 100
    var previewSearch = ""
    var previewMatches = 0
    var previewMatchIndex = 0
    var previewSearchRequested = 0
    @ObservationIgnored var previewSelections: [PDFSelection] = []

    init(document: TeXDocument) {
        self.document = document
        engineID = document.templateEngine ?? Prefs.defaults.string(forKey: Prefs.defaultEngine) ?? "pdflatex"
    }

    /// Called once the window is on screen.
    func start() {
        guard !started else { return }
        started = true
        AppLibrary.shared.register(self)
        analyze(immediately: true)
        loadExistingPDF()
        if Prefs.defaults.string(forKey: Prefs.changeBars) == "git" { refreshGitBaseline() }
        if let url = fileURL, let line = AppLibrary.shared.takePendingLine(for: url) {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in self?.textView?.goToLine(line) }
        }
    }

    /// Called when the window closes.
    func close() {
        job?.cancel()
        autoTypesetTask?.cancel()
        analysisTask?.cancel()
        liveCheckTask?.cancel()
        equationTask?.cancel()
        assistant.stop()
        inlineAssist?.task?.cancel()
        inlineAssist?.process?.terminate()
        if let window = previewWindow { previewWindow = nil; window.close() }
        try? FileManager.default.removeItem(at: liveCheckFolder)
        try? FileManager.default.removeItem(at: equationFolder)
        pdfObservers.forEach(NotificationCenter.default.removeObserver)
        pdfObservers = []
        editorStorage?.teardown()
        editorStorage = nil
        pdfViewStorage = nil
        console.onAppend = nil
    }

    /// The text was replaced wholesale (revert, or a change made by another app).
    func documentDidReload() {
        editorStorage?.highlightAll()
        editorStorage?.container.gutter.refresh()
        editorStorage?.container.minimap.reload()
        analyze(immediately: true)
    }

    // MARK: Files

    var fileURL: URL? { document.fileURL }
    var rootURL: URL? {
        guard let file = fileURL else { return nil }
        if magic.root != nil { return magic.rootURL(for: file) }
        return inferredRoot ?? file
    }
    var pdfURL: URL? { rootURL?.deletingPathExtension().appendingPathExtension("pdf") }
    var logURL: URL? { rootURL?.deletingPathExtension().appendingPathExtension("log") }
    var displayName: String { fileURL?.lastPathComponent ?? "Untitled" }
    var isTeXSource: Bool {
        guard let ext = fileURL?.pathExtension.lowercased() else { return true }
        return ["tex", "ltx", "latex", "ctx", "dtx", "ins", "texi", ""].contains(ext)
    }

    var nsDocument: NSDocument? {
        if let d = textView?.window?.windowController?.document as? NSDocument { return d }
        if let url = fileURL { return NSDocumentController.shared.document(for: url) }
        return nil
    }

    /// Called when the document gets a URL (first save, Save As, or opening).
    func fileURLDidChange() {
        analyze(immediately: true)
        loadExistingPDF()
        if typesetAfterSave, fileURL != nil {
            typesetAfterSave = false
            typeset()
        }
    }

    func loadExistingPDF() {
        guard pdf == nil, let url = pdfURL, FileManager.default.fileExists(atPath: url.path) else { return }
        pdf = PDFDocument(url: url)
        previewLoadedAt = Date()
    }

    /// Opens another file in its own window, optionally at a line.
    func open(_ url: URL, line: Int? = nil) {
        if let mine = fileURL, mine.standardizedFileURL == url.standardizedFileURL {
            if let line { textView?.goToLine(line) }
            return
        }
        AppLibrary.shared.open(url, line: line)
    }

    // MARK: Engines

    var selectedEngine: Engine {
        AppLibrary.shared.engine(named: engineID) ?? AppLibrary.shared.defaultEngine
    }

    /// The engine a typeset will use: a `% !TEX TS-program` comment wins over the toolbar.
    var effectiveEngine: Engine {
        if let name = magic.program, let e = AppLibrary.shared.engine(named: name) { return e }
        return selectedEngine
    }

    var engineIsFromMagicComment: Bool {
        guard let name = magic.program else { return false }
        return AppLibrary.shared.engine(named: name) != nil
    }

    // MARK: Saving

    private func saveIfNeeded(_ then: @escaping (Bool) -> Void) {
        guard let doc = nsDocument, let url = doc.fileURL, let type = doc.fileType else {
            then(writeDirectly())
            return
        }
        guard doc.isDocumentEdited || !FileManager.default.fileExists(atPath: url.path) else {
            then(true)
            return
        }
        doc.save(to: url, ofType: type, for: .saveOperation) { error in
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    if let error { self.alert = "Couldn’t save before typesetting: \(error.localizedDescription)" }
                    then(error == nil)
                }
            }
        }
    }

    /// Last resort when the window has no NSDocument: write the text ourselves.
    private func writeDirectly() -> Bool {
        guard let url = fileURL, let data = try? TextEncodings.encode(document.text, as: document.encoding) else { return false }
        return (try? data.write(to: url, options: .atomic)) != nil
    }

    private func requestSave() {
        NSApp.sendAction(#selector(NSDocument.save(_:)), to: nil, from: nil)
    }

    // MARK: Typesetting

    func typeset(trashAux: Bool = false, automatic: Bool = false) {
        guard !isTypesetting else { return }
        guard fileURL != nil else {
            if automatic { return }
            typesetAfterSave = true
            requestSave()
            return
        }
        saveIfNeeded { [weak self] ok in
            guard ok, let self else { return }
            self.startTypeset(trashAux: trashAux, automatic: automatic)
        }
    }

    private func startTypeset(trashAux: Bool, automatic: Bool) {
        guard let root = rootURL else { return }
        analyzeNow()
        let engine = effectiveEngine
        if trashAux { trashAuxFiles(report: false) }
        let extra = [Prefs.defaults.string(forKey: Prefs.extraArguments) ?? "", magic.parameter ?? ""]
            .filter { !$0.isEmpty }.joined(separator: " ")
        let mode = Prefs.defaults.string(forKey: Prefs.interaction) ?? "nonstopmode"
        do {
            let command = try EngineCatalog.command(for: engine, root: root, interaction: mode == "errorstopmode" ? nil : mode,
                                                    extra: extra, searchPaths: Prefs.searchPaths)
            run(command, title: engine.name, automatic: automatic) { [weak self] status, started in
                self?.finishTypeset(status: status, started: started, automatic: automatic)
            }
        } catch {
            console.clear()
            console.append(error.localizedDescription + "\n", style: .failure)
            status = .failed(errors: 1)
            issues = [LogIssue(severity: .error, message: error.localizedDescription)]
            showConsole = true
        }
    }

    private func run(_ command: TypesetCommand, title: String, automatic: Bool = false, clear: Bool = true,
                     completion: @escaping (Int32, Date) -> Void) {
        if clear { console.clear() }
        captured = ""
        console.append("\(command.displayString)\n", style: .command)
        status = .running(title)
        consoleTab = .log
        let started = Date()
        let job = TypesetJob()
        self.job = job
        if Prefs.defaults.string(forKey: Prefs.consoleMode) == "always", !automatic { showConsole = true }
        do {
            try job.start(command, onOutput: { [weak self] text in
                self?.captured += text
                self?.console.append(text)
            }, onExit: { [weak self] status in
                guard let self else { return }
                let cancelled = job.wasCancelled
                self.job = nil
                if cancelled {
                    self.console.append("\nCancelled.\n", style: .note)
                    self.status = .cancelled
                } else {
                    completion(status, started)
                }
            })
        } catch {
            self.job = nil
            console.append("Couldn’t start \(command.executable.lastPathComponent): \(error.localizedDescription)\n", style: .failure)
            status = .failed(errors: 1)
            showConsole = true
        }
    }

    private func finishTypeset(status exit: Int32, started: Date, automatic: Bool) {
        // Prefer the .log of the final run; latexmk's console output repeats every pass.
        var logText = captured
        if let logURL, let attrs = try? FileManager.default.attributesOfItem(atPath: logURL.path),
           let modified = attrs[.modificationDate] as? Date, modified >= started.addingTimeInterval(-1),
           let data = try? Data(contentsOf: logURL) {
            logText = TextEncodings.decode(data, fallback: .isoLatin1).text
        }
        var seen = Set<String>()
        issues = LogParser.parse(logText).filter { seen.insert("\($0.severity)|\($0.file ?? "")|\($0.line ?? 0)|\($0.message)").inserted }
        let summary = LogParser.summary(issues)
        let seconds = Date().timeIntervalSince(started)
        reloadPDF(since: started)
        updateGutterMarkers()
        let pages = pdf?.pageCount ?? 0
        lastRunSummary = exit != 0 || summary.errors > 0 ? "" : "\(pages) page\(pages == 1 ? "" : "s") · \(effectiveEngine.name)"
        // Problems read better as a list; a failure TeX didn't explain needs the log.
        consoleTab = issues.contains { $0.severity != .badBox } ? .issues : .log

        let consoleMode = Prefs.defaults.string(forKey: Prefs.consoleMode) ?? "onError"
        if exit != 0 || summary.errors > 0 {
            status = .failed(errors: max(summary.errors, 1))
            console.append("\nTypesetting failed with \(max(summary.errors, 1)) error\(summary.errors == 1 ? "" : "s").\n", style: .failure)
            if consoleMode != "never" { showConsole = true }
            if !automatic, Prefs.defaults.bool(forKey: Prefs.jumpToFirstError), let first = issues.first(where: { $0.severity == .error }) {
                go(to: first)
            }
        } else {
            status = .succeeded(seconds: seconds, warnings: summary.warnings)
            console.append(String(format: "\nFinished in %.1f s", seconds) + (summary.warnings > 0 ? " with \(summary.warnings) warning\(summary.warnings == 1 ? "" : "s").\n" : ".\n"), style: .success)
            if consoleMode == "onError" { showConsole = false }
            if layout == .editor, !automatic { layout = .split }
            if Prefs.defaults.bool(forKey: Prefs.syncAfterTypeset), !automatic { syncToPreview(quiet: true) }
        }
        // Other tabs of this project show the same result.
        for sibling in AppLibrary.shared.siblings(of: self) { sibling.adoptProjectResult(from: self) }
    }

    func abort() {
        job?.cancel()
        autoTypesetTask?.cancel()
    }

    func sendToConsole(_ text: String) {
        console.append(text + "\n", style: .command)
        job?.send(text)
    }

    func runBibTeX() {
        let tool = magic.bibProgram ?? Prefs.defaults.string(forKey: Prefs.bibEngine) ?? "bibtex"
        runTool(tool, title: tool.split(separator: " ").first.map(String.init) ?? "BibTeX")
    }

    func runMakeIndex() { runTool("makeindex", title: "MakeIndex") }

    private func runTool(_ tool: String, title: String) {
        guard !isTypesetting else { return }
        guard fileURL != nil else { requestSave(); return }
        saveIfNeeded { [weak self] ok in
            guard ok, let self, let root = self.rootURL else { return }
            do {
                let command = try EngineCatalog.toolCommand(tool, root: root, searchPaths: Prefs.searchPaths)
                self.showConsole = true
                self.run(command, title: title) { [weak self] status, started in
                    guard let self else { return }
                    if status == 0 {
                        self.status = .succeeded(seconds: Date().timeIntervalSince(started), warnings: 0)
                        self.console.append("\n\(title) finished. Typeset again to update the document.\n", style: .success)
                    } else {
                        self.status = .failed(errors: 1)
                        self.console.append("\n\(title) reported errors.\n", style: .failure)
                    }
                }
            } catch {
                self.console.append(error.localizedDescription + "\n", style: .failure)
                self.showConsole = true
            }
        }
    }

    @discardableResult
    func trashAuxFiles(report: Bool = true) -> Int {
        guard let root = rootURL else { return 0 }
        let files = AuxFiles.files(for: root, wholeFolder: Prefs.defaults.bool(forKey: Prefs.trashAuxWholeFolder))
        var count = 0
        for f in files where (try? FileManager.default.trashItem(at: f, resultingItemURL: nil)) != nil { count += 1 }
        if report {
            console.append(count == 0 ? "No auxiliary files to move to the Trash.\n" : "Moved \(count) auxiliary file\(count == 1 ? "" : "s") to the Trash.\n", style: .note)
            showConsole = true
        }
        return count
    }

    func showLog() {
        guard let logURL, FileManager.default.fileExists(atPath: logURL.path) else {
            alert = "There’s no log file yet. Typeset the document first."
            return
        }
        AppLibrary.shared.open(logURL, line: nil)
    }

    // MARK: Issues

    func go(to issue: LogIssue) {
        guard let root = rootURL else { return }
        let target = issue.resolvedFile(rootDirectory: root.deletingLastPathComponent()) ?? fileURL
        guard let target else { return }
        if let line = issue.line {
            open(target, line: line)
        } else {
            open(target)
        }
    }

    func goToNextError(backwards: Bool = false) {
        let candidates = visibleIssues.filter { $0.severity != .badBox && $0.line != nil }
        guard !candidates.isEmpty else { NSSound.beep(); return }
        let mine = candidates.filter { isThisFile($0) }
        let pool = mine.isEmpty ? candidates : mine
        let sorted = pool.sorted { ($0.line ?? 0) < ($1.line ?? 0) }
        let next = backwards ? sorted.last { ($0.line ?? 0) < cursorLine } ?? sorted.last
            : sorted.first { ($0.line ?? 0) > cursorLine } ?? sorted.first
        if let next { go(to: next) }
    }

    /// Whether an issue belongs to the file in this window. Asked for every issue each time
    /// the lists and markers are drawn, so the answer per file name is remembered.
    func isThisFile(_ issue: LogIssue) -> Bool {
        guard let root = rootURL, let mine = fileURL else { return false }
        guard let name = issue.file else { return true }
        let key = root.path + "\n" + mine.path
        if key != ownershipKey {
            ownershipKey = key
            ownership = [:]
        }
        if let known = ownership[name] { return known }
        let result = issue.resolvedFile(rootDirectory: root.deletingLastPathComponent())
            .map { $0.resolvingSymlinksInPath().path == mine.resolvingSymlinksInPath().path } ?? false
        ownership[name] = result
        return result
    }

    /// Shows this file's issues in the gutter, on the minimap and beside their lines.
    func updateGutterMarkers() {
        var markers: [Int: LogIssue.Severity] = [:]
        var messages: [Int: [String]] = [:]
        var ticks: [(line: Int, severity: LogIssue.Severity, message: String)] = []
        for issue in visibleIssues where isThisFile(issue) && issue.severity != .badBox {
            guard let line = issue.line else { continue }
            markers[line] = max(markers[line] ?? .badBox, issue.severity)
            messages[line, default: []].append(issue.message)
            ticks.append((line, issue.severity, issue.message))
        }
        guard let container = editorStorage?.container else { return }
        container.gutter.markers = markers
        container.gutter.messages = messages
        container.minimap.issues = ticks
        var inline: [Int: (severity: LogIssue.Severity, message: String)] = [:]
        for tick in ticks where (inline[tick.line]?.severity ?? .badBox) < tick.severity || inline[tick.line] == nil {
            inline[tick.line] = (tick.severity, tick.message)
        }
        editorStorage?.textView.inlineIssues = inline
    }

    // MARK: Checking without typesetting

    /// After a pause in typing, runs TeX in draft mode on a scratch copy to find real errors
    /// (an undefined command, a missing package). No PDF is written and nothing in the
    /// document's folder is touched.
    private func scheduleLiveCheck() {
        liveCheckTask?.cancel()
        guard Prefs.defaults.string(forKey: Prefs.liveCheck) == "full" else { return }
        liveCheckTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1.3))
            guard !Task.isCancelled else { return }
            await self?.runLiveCheck()
        }
    }

    private func runLiveCheck() async {
        guard !liveCheckRunning, !isTypesetting, let file = fileURL, rootURL == file, isTeXSource else { return }
        let text = document.text
        guard text.contains("\\begin{document}"), text.utf16.count < 600_000 else { return }
        // Draft mode exists for the TeX programs themselves; engine scripts are left alone.
        let draft: [String: (String, String)] = [
            "pdflatex": ("pdflatex", "-draftmode"), "latexmk": ("pdflatex", "-draftmode"), "latex": ("pdflatex", "-draftmode"),
            "xelatex": ("xelatex", "-no-pdf"), "xelatexmk": ("xelatex", "-no-pdf"),
            "lualatex": ("lualatex", "--draftmode"), "lualatexmk": ("lualatex", "--draftmode"),
        ]
        guard !effectiveEngine.isScript, let (program, flag) = draft[effectiveEngine.id],
              let exe = EngineCatalog.locate(program, searchPaths: Prefs.searchPaths),
              let data = try? TextEncodings.encode(text, as: document.encoding) else { return }
        let revision = document.revision
        let folder = liveCheckFolder
        let directory = file.deletingLastPathComponent()
        let job = file.deletingPathExtension().lastPathComponent
        let fm = FileManager.default
        try? fm.createDirectory(at: folder, withIntermediateDirectories: true)
        guard (try? data.write(to: folder.appendingPathComponent(file.lastPathComponent))) != nil else { return }
        // Borrow the last run's cross-references so they don't all read as undefined.
        for ext in ["aux", "toc", "bbl", "out", "lof", "lot"] {
            let source = directory.appendingPathComponent("\(job).\(ext)")
            let target = folder.appendingPathComponent("\(job).\(ext)")
            try? fm.removeItem(at: target)
            try? fm.copyItem(at: source, to: target)
        }
        var environment = EngineCatalog.environment(searchPaths: Prefs.searchPaths)
        // Files the document inputs are found beside the real file.
        environment["TEXINPUTS"] = directory.path + "//:" + (environment["TEXINPUTS"] ?? "")
        environment["BIBINPUTS"] = directory.path + ":" + (environment["BIBINPUTS"] ?? "")
        let extra = EngineCatalog.splitArguments([Prefs.defaults.string(forKey: Prefs.extraArguments) ?? "", magic.parameter ?? ""].joined(separator: " "))
        liveCheckRunning = true
        let result = await Shell.run(exe, [flag, "-interaction=nonstopmode", "-file-line-error"] + extra + [file.lastPathComponent],
                                     in: folder, environment: environment)
        liveCheckRunning = false
        guard document.revision == revision, !isTypesetting else {
            if document.revision != revision { scheduleLiveCheck() }
            return
        }
        var seen = Set<String>()
        let errors = LogParser.parse(result.output).filter { $0.severity == .error }.map { issue -> LogIssue in
            var issue = issue
            // The scratch copy stands for this file.
            if let f = issue.file, (f as NSString).lastPathComponent == file.lastPathComponent { issue.file = nil }
            return issue
        }.filter { seen.insert("\($0.file ?? "")|\($0.line ?? 0)|\($0.message)").inserted }
        let kept = issues.filter { $0.severity != .error }
        if issues.count != kept.count || !errors.isEmpty {
            issues = kept + errors
            updateGutterMarkers()
        }
    }

    // MARK: Preview

    private func reloadPDF(since: Date? = nil) {
        guard let url = pdfURL, FileManager.default.fileExists(atPath: url.path) else { return }
        if let since, let attrs = try? FileManager.default.attributesOfItem(atPath: url.path),
           let modified = attrs[.modificationDate] as? Date, modified < since.addingTimeInterval(-1), pdf != nil {
            return   // unchanged output
        }
        if let doc = PDFDocument(url: url) {
            pdf = doc
            previewLoadedAt = Date()
        }
    }

    func refreshPreview() {
        guard let url = pdfURL, let doc = PDFDocument(url: url) else { return }
        pdf = doc
        previewLoadedAt = Date()
    }

    /// Source → preview: shows where the line under the caret landed in the PDF.
    func syncToPreview(quiet: Bool = false) {
        guard let file = fileURL, let pdfURL, FileManager.default.fileExists(atPath: pdfURL.path), let tv = textView,
              let synctex = EngineCatalog.locate("synctex", searchPaths: Prefs.searchPaths) else {
            if !quiet { NSSound.beep() }
            return
        }
        let pos = tv.cursorPosition
        Task {
            let result = await Shell.run(synctex, SyncTeX.viewArguments(line: pos.line, column: pos.column, source: file, pdf: pdfURL),
                                         in: pdfURL.deletingLastPathComponent(), environment: EngineCatalog.environment(searchPaths: Prefs.searchPaths))
            guard let location = SyncTeX.parseView(result.output).first else {
                if !quiet { NSSound.beep() }
                return
            }
            if layout == .editor, !quiet { layout = .split }
            pdfView?.showSync(location)
        }
    }

    /// Preview → source: jumps to the line that produced a point in the PDF.
    func syncToSource(page: Int, x: Double, y: Double) {
        guard let pdfURL, let synctex = EngineCatalog.locate("synctex", searchPaths: Prefs.searchPaths) else { NSSound.beep(); return }
        Task {
            let result = await Shell.run(synctex, SyncTeX.editArguments(page: page, x: x, y: y, pdf: pdfURL),
                                         in: pdfURL.deletingLastPathComponent(), environment: EngineCatalog.environment(searchPaths: Prefs.searchPaths))
            guard let location = SyncTeX.parseEdit(result.output) else { NSSound.beep(); return }
            if layout == .preview { layout = .split }
            open(URL(fileURLWithPath: location.file), line: location.line)
        }
    }

    // MARK: Source analysis

    func textDidChange() {
        document.noteEdit()
        analyze(immediately: false)
        scheduleLiveCheck()
        guard Prefs.defaults.bool(forKey: Prefs.autoTypeset), fileURL != nil else { return }
        autoTypesetTask?.cancel()
        autoTypesetTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1.6))
            guard !Task.isCancelled else { return }
            self?.typeset(automatic: true)
        }
    }

    func selectionDidChange() {
        guard let tv = textView else { return }
        let pos = tv.cursorPosition
        cursorLine = pos.line
        cursorColumn = pos.column
        selectionLength = tv.selectedRange().length
        let caret = tv.selectedRange().location
        let current = outline.last { $0.location <= caret && $0.kind.isSectioning }?.id
        if current != currentOutlineID { currentOutlineID = current }
        updateEquationPreview()
    }

    private func analyzeNow() {
        magic = MagicComments.parse(document.text)
    }

    func analyze(immediately: Bool) {
        analysisTask?.cancel()
        analysisTask = Task { [weak self] in
            if !immediately { try? await Task.sleep(for: .milliseconds(350)) }
            // The text is read once typing has paused, not copied on every keystroke.
            guard !Task.isCancelled, let self else { return }
            let text = self.document.text
            let file = self.fileURL
            let bars = Prefs.defaults.string(forKey: Prefs.changeBars) ?? "saved"
            let baseline: String? = bars == "off" || file == nil ? nil : bars == "git" ? (self.gitBaseline ?? self.document.savedText) : self.document.savedText
            // Looking for the main file reads the folder's sources; once every few seconds is plenty.
            var knownRoot: URL??
            if !immediately, let last = self.rootSearch, last.file == file, Date().timeIntervalSince(last.at) < 15 { knownRoot = .some(last.root) }
            let result = await Self.analysis(of: text, file: file, baseline: baseline, knownRoot: knownRoot)
            guard !Task.isCancelled else { return }
            if knownRoot == nil, let file { self.rootSearch = (file, Date(), result.searchedRoot) }
            if self.magic != result.magic { self.magic = result.magic }
            if self.outline != result.outline { self.outline = result.outline }
            self.editorStorage?.container.minimap.sections = result.outline
            if self.labels != result.labels { self.labels = result.labels }
            if self.citationKeys != result.keys { self.citationKeys = result.keys }
            if self.citations != result.citations { self.citations = result.citations }
            self.bibFiles = result.bibFiles
            if self.todos != result.todos { self.todos = result.todos }
            let rootChanged = self.inferredRoot != result.inferredRoot
            if rootChanged { self.inferredRoot = result.inferredRoot }
            if let container = self.editorStorage?.container {
                container.gutter.changed = result.changed
                container.minimap.todos = result.todos.map { ($0.line, $0.text) }
            }
            if rootChanged || !self.joinedTabs {
                self.joinedTabs = true
                if rootChanged { self.loadExistingPDF() }
                self.joinProjectTabs()
            }
            if self.stats != result.stats { self.stats = result.stats }
            let lint = Prefs.defaults.string(forKey: Prefs.liveCheck) == "off" ? [] : result.lint
            if self.lintIssues.map(\.message) != lint.map(\.message) || self.lintIssues.map(\.line) != lint.map(\.line) { self.lintIssues = lint }
            self.updateGutterMarkers()
            self.selectionDidChange()
        }
    }

    private struct Analysis: Sendable {
        var magic: MagicComments
        var outline: [OutlineItem]
        var labels: [LabelItem]
        var keys: [String]
        var citations: [BibEntry]
        var bibFiles: [URL]
        var inferredRoot: URL?
        var todos: [TodoItem]
        var changed: IndexSet
        var stats: TextStatistics
        var lint: [LogIssue]
        /// What the search for a main file found, whether or not this text needs one.
        var searchedRoot: URL?
    }

    @concurrent
    private static func analysis(of text: String, file: URL?, baseline: String?, knownRoot: URL??) async -> Analysis {
        let magic = MagicComments.parse(text)
        var allBibs: [URL] = []
        var inferredRoot: URL?
        var searchedRoot: URL?
        if magic.root == nil, let file, !ProjectExport.hasDocumentClass(text) {
            searchedRoot = knownRoot ?? ProjectExport.inferRoot(for: file, text: text)
            inferredRoot = searchedRoot
        } else if let knownRoot {
            searchedRoot = knownRoot
        }
        let outline = Outline.items(in: text)
        let labels = Outline.labels(in: text)
        var keys: [String] = []
        var entries: [BibEntry] = []
        // \bibitem keys in this file, then keys from the .bib files it names (or its root names).
        if let re = try? NSRegularExpression(pattern: #"\\bibitem(?:\[[^\]]*\])?\{([^}]+)\}"#) {
            let ns = text as NSString
            re.enumerateMatches(in: text, range: NSRange(location: 0, length: ns.length)) { m, _, _ in
                if let m { keys.append(ns.substring(with: m.range(at: 1))) }
            }
        }
        if let file {
            let root = magic.root != nil ? magic.rootURL(for: file) : (inferredRoot ?? file)
            var sources = [text]
            if root != file, let data = try? Data(contentsOf: root) { sources.append(TextEncodings.decode(data).text) }
            var bibs = Set<URL>()
            for s in sources {
                for name in Outline.bibliographyFiles(in: s) {
                    bibs.insert(root.deletingLastPathComponent().appendingPathComponent(name).standardizedFileURL)
                }
            }
            for bib in bibs.sorted(by: { $0.path < $1.path }) { entries += BibCache.shared.entries(at: bib) }
            keys += entries.map(\.key)
            allBibs = bibs.sorted { $0.path < $1.path }
            // Other .bib files beside the document are offered too, so citing works before
            // \bibliography{…} has been written.
            let folder = root.deletingLastPathComponent()
            let nearby = ((try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [])
                .filter { $0.pathExtension.lowercased() == "bib" && !bibs.contains($0.standardizedFileURL) }
                .sorted { $0.lastPathComponent < $1.lastPathComponent }
            allBibs += nearby.prefix(12)
            for bib in nearby.prefix(12) { entries += BibCache.shared.entries(at: bib, sizeLimit: 8_000_000) }
        }
        var seenKeys = Set<String>()
        let citations = (keys.filter { key in !entries.contains { $0.key == key } }.map { BibEntry(key: $0) } + entries)
            .filter { seenKeys.insert($0.key).inserted }
        // Labels and keys can live in other files of a project; only a self-contained file is
        // checked for references that point nowhere.
        let selfContained = magic.root == nil && inferredRoot == nil && !outline.contains { $0.kind == .include }
        let isTeX = ["tex", "ltx", "latex", ""].contains(file?.pathExtension.lowercased() ?? "")
        let lint = !isTeX ? [] : SourceLinter.check(text, citationKeys: selfContained ? Set(keys) : nil, checkReferences: selfContained)
            .map { LogIssue(severity: $0.severity, message: $0.message, file: nil, line: $0.line) }
        return Analysis(magic: magic, outline: outline, labels: labels, keys: keys, citations: citations, bibFiles: allBibs, inferredRoot: inferredRoot,
                        todos: isTeX ? TodoItem.items(in: text) : [], changed: baseline.map { LineDiff.changedLines(old: $0, new: text) } ?? [], stats: TextStatistics.compute(text), lint: lint,
                        searchedRoot: searchedRoot)
    }

    var statistics: (document: TextStatistics, selection: TextStatistics?) {
        let all = TextStatistics.compute(document.text)
        guard let tv = textView, tv.selectedRange().length > 0 else { return (all, nil) }
        let sel = (tv.string as NSString).substring(with: tv.selectedRange())
        return (all, TextStatistics.compute("\\begin{document}" + sel + "\\end{document}"))
    }

    /// Paths, relative to the project folder, of files with one of `extensions`.
    func projectFiles(extensions: [String], keepExtension: Bool) -> [String] {
        guard let folder = rootURL?.deletingLastPathComponent() else { return [] }
        let base = folder.standardizedFileURL.path
        var out: [String] = []
        guard let walker = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles, .skipsPackageDescendants]) else { return [] }
        for case let url as URL in walker {
            if walker.level > 3 { walker.skipDescendants(); continue }
            guard extensions.contains(url.pathExtension.lowercased()) else { continue }
            var path = String(url.standardizedFileURL.path.dropFirst(base.count + 1))
            if !keepExtension { path = (path as NSString).deletingPathExtension }
            // Don't offer a file to itself.
            if url.standardizedFileURL == fileURL?.standardizedFileURL { continue }
            out.append(path)
            if out.count >= 400 { break }
        }
        return out.sorted()
    }

    // MARK: Editing commands

    /// Opens the symbol picker just below the cursor.
    func showSymbolPicker() {
        guard let tv = textView else { return }
        if layout == .preview { layout = .split }
        tv.suggestions.hide()
        inlineAssist = nil
        symbolPickerAnchor = caretAnchor()
    }

    func insert(snippet: String) {
        guard let tv = textView else { NSSound.beep(); return }
        if layout == .preview { layout = .split }
        tv.insertSnippet(snippet)
    }

    func goTo(location: Int) {
        if layout == .preview { layout = .split }
        textView?.goTo(location: location)
    }

    func setEncoding(_ encoding: String.Encoding) {
        guard document.encoding != encoding else { return }
        document.encoding = encoding
        nsDocument?.updateChangeCount(.changeDone)
    }

    func run(_ macro: MacroNode) {
        switch macro.action {
        case .insert:
            insert(snippet: macro.content)
        case .appleScript:
            if macro.targetsTeXShop {
                alert = "“\(macro.name)” is an AppleScript that controls TeXShop, so it can’t run here. Text macros and scripts that don’t address TeXShop work as usual."
                return
            }
            let script = substitutePaths(in: macro.content)
            Task {
                let result = await Shell.run(URL(fileURLWithPath: "/usr/bin/osascript"), ["-e", script])
                if result.status != 0 { alert = "The macro “\(macro.name)” failed:\n\(result.output)" }
            }
        case .shellScript:
            let script = substitutePaths(in: macro.content)
            let url = FileManager.default.temporaryDirectory.appendingPathComponent("texgalley-macro-\(UUID().uuidString).sh")
            guard (try? script.write(to: url, atomically: true, encoding: .utf8)) != nil else { return }
            try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: url.path)
            let dir = fileURL?.deletingLastPathComponent()
            showConsole = true
            console.append("Macro: \(macro.name)\n", style: .command)
            Task {
                let result = await Shell.run(url, [], in: dir, environment: EngineCatalog.environment(searchPaths: Prefs.searchPaths))
                console.append(result.output + "\n")
                try? FileManager.default.removeItem(at: url)
            }
        }
    }

    /// TeXShop's script placeholders.
    private func substitutePaths(in script: String) -> String {
        func q(_ s: String?) -> String { "\"" + (s ?? "").replacingOccurrences(of: "\"", with: "\\\"") + "\"" }
        let root = rootURL
        let base = root?.deletingPathExtension()
        var s = script
        s = s.replacingOccurrences(of: "#FILEPATH#", with: q(root?.path))
        s = s.replacingOccurrences(of: "#PDFPATH#", with: q(pdfURL?.path))
        s = s.replacingOccurrences(of: "#LOGPATH#", with: q(logURL?.path))
        s = s.replacingOccurrences(of: "#AUXPATH#", with: q(base?.appendingPathExtension("aux").path))
        s = s.replacingOccurrences(of: "#INDPATH#", with: q(base?.appendingPathExtension("ind").path))
        s = s.replacingOccurrences(of: "#BBLPATH#", with: q(base?.appendingPathExtension("bbl").path))
        s = s.replacingOccurrences(of: "#NAMEPATH#", with: q(base?.path))
        s = s.replacingOccurrences(of: "#DOCUMENTNAME#", with: q(fileURL?.lastPathComponent))
        return s
    }

    // MARK: Printing

    func printPreview() {
        guard let pdf, let window = pdfView?.window ?? textView?.window,
              let op = pdf.printOperation(for: NSPrintInfo.shared, scalingMode: .pageScaleDownToFit, autoRotate: true) else {
            NSSound.beep()
            return
        }
        op.runModal(for: window, delegate: nil, didRun: nil, contextInfo: nil)
    }

    func printSource() {
        guard let tv = textView, let window = tv.window else { return }
        let info = NSPrintInfo.shared.copy() as! NSPrintInfo
        info.horizontalPagination = .fit
        info.isVerticallyCentered = false
        info.leftMargin = 54; info.rightMargin = 54; info.topMargin = 54; info.bottomMargin = 54
        // Print black on white whatever the editor theme.
        let printable = NSTextView(frame: NSRect(x: 0, y: 0, width: info.paperSize.width - 108, height: 100))
        printable.string = tv.string
        printable.font = .monospacedSystemFont(ofSize: 9.5, weight: .regular)
        printable.textColor = .black
        printable.backgroundColor = .white
        NSPrintOperation(view: printable, printInfo: info).runModal(for: window, delegate: nil, didRun: nil, contextInfo: nil)
    }

    // MARK: Help

    func texdoc(_ package: String) {
        let name = package.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty else { return }
        guard let texdoc = EngineCatalog.locate("texdoc", searchPaths: Prefs.searchPaths) else {
            alert = "texdoc wasn’t found. It’s part of TeX Live and MacTeX."
            return
        }
        Task {
            let result = await Shell.run(texdoc, [name], environment: EngineCatalog.environment(searchPaths: Prefs.searchPaths))
            if result.status != 0 || result.output.lowercased().contains("could not find") || result.output.contains("no documentation found") {
                alert = "No documentation was found for “\(name)”."
            }
        }
    }

    func openStyleFile(_ name: String) {
        var file = name.trimmingCharacters(in: .whitespaces)
        guard !file.isEmpty else { return }
        if (file as NSString).pathExtension.isEmpty { file += ".sty" }
        guard let kpsewhich = EngineCatalog.locate("kpsewhich", searchPaths: Prefs.searchPaths) else {
            alert = "kpsewhich wasn’t found. It’s part of TeX Live and MacTeX."
            return
        }
        let dir = fileURL?.deletingLastPathComponent()
        Task {
            let result = await Shell.run(kpsewhich, [file], in: dir, environment: EngineCatalog.environment(searchPaths: Prefs.searchPaths))
            let path = result.output.trimmingCharacters(in: .whitespacesAndNewlines)
            guard result.status == 0, !path.isEmpty else {
                alert = "“\(file)” wasn’t found in your TeX distribution."
                return
            }
            let url = path.hasPrefix("/") ? URL(fileURLWithPath: path) : (dir ?? URL(fileURLWithPath: "/")).appendingPathComponent(path)
            AppLibrary.shared.open(url, line: nil)
        }
    }
}

/// Parsed `.bib` files, kept until the file changes on disk. A bibliography is read on
/// every analysis of the source that cites it, and it rarely changes between two of them.
nonisolated final class BibCache: @unchecked Sendable {
    static let shared = BibCache()
    private let lock = NSLock()
    private var parsed: [String: (modified: Date, size: Int, entries: [BibEntry])] = [:]

    func entries(at url: URL, sizeLimit: Int? = nil) -> [BibEntry] {
        guard let values = try? url.resourceValues(forKeys: [.contentModificationDateKey, .fileSizeKey]),
              let modified = values.contentModificationDate, let size = values.fileSize else { return [] }
        if let sizeLimit, size >= sizeLimit { return [] }
        lock.lock()
        let known = parsed[url.path]
        lock.unlock()
        if let known, known.modified == modified, known.size == size { return known.entries }
        guard let data = try? Data(contentsOf: url) else { return [] }
        let entries = BibIndex.entries(in: TextEncodings.decode(data).text)
        lock.lock()
        if parsed.count > 64 { parsed.removeAll() }
        parsed[url.path] = (modified, size, entries)
        lock.unlock()
        return entries
    }
}

extension AppLibrary {
    private static var workspaces: [WeakWorkspace] = []
    private static var pendingLines: [String: Int] = [:]

    private struct WeakWorkspace { weak var value: Workspace? }

    var allWorkspaces: [Workspace] { Self.workspaces.compactMap(\.value) }

    func register(_ workspace: Workspace) {
        Self.workspaces.removeAll { $0.value == nil }
        Self.workspaces.append(WeakWorkspace(value: workspace))
    }

    func workspace(for url: URL) -> Workspace? {
        let path = url.resolvingSymlinksInPath().path
        return Self.workspaces.compactMap(\.value).first { $0.fileURL?.resolvingSymlinksInPath().path == path && $0.textView != nil }
    }

    func takePendingLine(for url: URL) -> Int? {
        Self.pendingLines.removeValue(forKey: url.resolvingSymlinksInPath().path)
    }

    /// Opens a file in the app (or the Finder's choice of app when we can't edit it).
    func open(_ url: URL, line: Int?) {
        if let existing = workspace(for: url) {
            existing.textView?.window?.makeKeyAndOrderFront(nil)
            if let line { existing.textView?.goToLine(line) }
            return
        }
        if let line { Self.pendingLines[url.resolvingSymlinksInPath().path] = line }
        NSDocumentController.shared.openDocument(withContentsOf: url, display: true) { _, _, error in
            if error != nil {
                DispatchQueue.main.async { NSWorkspace.shared.open(url) }
            }
        }
    }
}
