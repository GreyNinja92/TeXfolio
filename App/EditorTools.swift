import AppKit
import TeXCore

/// What Claude can do in the editor. The same tools serve the assistant panel and the MCP
/// server, so Claude behaves the same whether it is asked here or from another Claude app.
///
/// Everything is scoped to the documents that are open and the folder of the project they
/// belong to: a path that leads outside that folder is refused. Edits go through the text
/// view, so each one is in the document's undo history.
enum EditorTools {
    private nonisolated static let documentArgument: JSONValue = [
        "type": "string",
        "description": "File name or path of an open document. Leave out for the frontmost document.",
    ]

    nonisolated static let specs: [ToolSpec] = [
        ToolSpec(name: "list_documents", title: "List Open Documents",
                 description: "Lists the documents open in TeXgalley: name, path, line count, whether each has unsaved changes, and which one is frontmost. Call this first when it isn't clear which document the user means.",
                 readOnly: true),
        ToolSpec(name: "read_document", title: "Read Document",
                 description: "Returns the current text of an open document, including edits that haven't been saved, with line numbers. Each line starts with its number and a tab; these are not part of the text. Read the relevant lines before editing them. Long documents come back in parts: use start_line and end_line.",
                 properties: ["document": documentArgument,
                              "start_line": ["type": "integer", "description": "First line to return (1-based). Default 1."],
                              "end_line": ["type": "integer", "description": "Last line to return. Default: as many as fit."]],
                 readOnly: true),
        ToolSpec(name: "get_selection", title: "Get Selection",
                 description: "Returns the text the user has selected and where the cursor is, with the lines around it. Call this when the user says “this”, “here”, “the selection” or “this paragraph”.",
                 properties: ["document": documentArgument], readOnly: true),
        ToolSpec(name: "get_outline", title: "Get Outline",
                 description: "Returns the document's structure: parts, chapters and sections with their line numbers, plus its labels and TODO notes. Use it to find where something is before reading a long document.",
                 properties: ["document": documentArgument], readOnly: true),
        ToolSpec(name: "get_issues", title: "Get Errors and Warnings",
                 description: "Returns the errors and warnings from the last typeset and from the editor's live checks, each with its file and line. Call this when the user asks what is wrong, and after typesetting to confirm a fix worked.",
                 properties: ["document": documentArgument], readOnly: true),
        ToolSpec(name: "get_log", title: "Get Typesetting Log",
                 description: "Returns the end of the console output from the last typeset. Use it when get_issues doesn't explain a failure.",
                 properties: ["document": documentArgument,
                              "max_lines": ["type": "integer", "description": "How many lines from the end. Default 120."]],
                 readOnly: true),
        ToolSpec(name: "get_bibliography", title: "Get Bibliography",
                 description: "Lists the entries of the project's .bib files (key, authors, year, title). Use it to cite a work with the right key, or to check that a key exists.",
                 properties: ["document": documentArgument,
                              "query": ["type": "string", "description": "Only entries whose key, author, title or year contains this text."]],
                 readOnly: true),
        ToolSpec(name: "get_statistics", title: "Get Word Count",
                 description: "Returns the word, character, paragraph, equation, figure, table and citation counts of a document, leaving out commands and comments.",
                 properties: ["document": documentArgument], readOnly: true),
        ToolSpec(name: "list_project_files", title: "List Project Files",
                 description: "Lists the files in the folder of the document's project (sources, bibliographies, styles, figures), marking the main file and the ones that are open.",
                 properties: ["document": documentArgument], readOnly: true),
        ToolSpec(name: "read_project_file", title: "Read Project File",
                 description: "Returns the text of a file in the project folder, with line numbers, whether or not it is open. Only files inside the project folder can be read.",
                 properties: ["path": ["type": "string", "description": "Path relative to the project folder, such as chapters/intro.tex."],
                              "document": documentArgument,
                              "start_line": ["type": "integer", "description": "First line to return. Default 1."],
                              "end_line": ["type": "integer", "description": "Last line to return."]],
                 required: ["path"], readOnly: true),
        ToolSpec(name: "search_project", title: "Search Project",
                 description: "Searches the project's source files (.tex, .bib, .sty, .cls) and returns matching lines as path:line: text. Use it to find where a command, label or phrase is used.",
                 properties: ["query": ["type": "string", "description": "Text to look for, or a regular expression when regex is true."],
                              "regex": ["type": "boolean", "description": "Treat query as a regular expression. Default false."],
                              "case_sensitive": ["type": "boolean", "description": "Default false."],
                              "document": documentArgument],
                 required: ["query"], readOnly: true),
        ToolSpec(name: "edit_document", title: "Edit Document",
                 description: "Replaces text in an open document. old_text must match the document exactly, including white space and line breaks, and must occur exactly once unless replace_all is true; include a line or two of context to make it unique. To insert, use the text before the insertion point as old_text and repeat it at the start of new_text. The change appears in the editor straight away and the user can undo it; it is saved when the document is next saved or typeset.",
                 properties: ["old_text": ["type": "string", "description": "The exact text to replace."],
                              "new_text": ["type": "string", "description": "What to put in its place. Empty deletes old_text."],
                              "replace_all": ["type": "boolean", "description": "Replace every occurrence. Default false."],
                              "document": documentArgument],
                 required: ["old_text", "new_text"], readOnly: false),
        ToolSpec(name: "replace_selection", title: "Replace Selection",
                 description: "Replaces the user's current selection with text, or inserts it at the cursor when nothing is selected. Use it when the user asks to insert something “here” or to rewrite what they selected.",
                 properties: ["text": ["type": "string", "description": "The text to insert."], "document": documentArgument],
                 required: ["text"], readOnly: false),
        ToolSpec(name: "open_document", title: "Open Document",
                 description: "Opens a file from the project folder in the editor so it can be edited, optionally at a line. Files that are already open are brought to the front.",
                 properties: ["path": ["type": "string", "description": "Path relative to the project folder."],
                              "line": ["type": "integer", "description": "Line to show."],
                              "document": documentArgument],
                 required: ["path"], readOnly: false),
        ToolSpec(name: "create_project_file", title: "Create Project File",
                 description: "Creates a new text file in the project folder, such as a chapter or a bibliography. It never overwrites: if the file exists the call fails. Change existing files with open_document and edit_document.",
                 properties: ["path": ["type": "string", "description": "Path relative to the project folder."],
                              "content": ["type": "string", "description": "The file's text."],
                              "document": documentArgument],
                 required: ["path", "content"], readOnly: false),
        ToolSpec(name: "go_to_line", title: "Go to Line",
                 description: "Scrolls the editor to a line and selects it, to show the user where something is.",
                 properties: ["line": ["type": "integer", "description": "1-based line number."], "document": documentArgument],
                 required: ["line"], readOnly: false),
        ToolSpec(name: "typeset", title: "Typeset",
                 description: "Saves the document and typesets it with its engine (a `% !TEX` directive or the one chosen in the toolbar), waits for TeX to finish, and returns the result with any errors and warnings. Call it after making changes to check that the document still compiles.",
                 properties: ["document": documentArgument], readOnly: false),
    ]

    nonisolated static let instructions = """
        TeXgalley is a LaTeX editor on the user's Mac. These tools act on the documents the user has open and on the files in the folder of the project those documents belong to; nothing outside that folder can be read or written. Read the relevant lines before editing. Edits are applied to the open document at once and the user can undo each one; they reach the disk when the document is saved or typeset. After changing a document, typeset it and check get_issues before saying it works.
        """

    nonisolated static let prompts: [MCPServerCore.Prompt] = [
        .init(name: "fix-errors", title: "Fix Errors", description: "Find and fix what stops the document typesetting.",
              text: "Look at the errors and warnings in the frontmost TeXgalley document with get_issues, read the lines they point at, fix them with edit_document, then typeset and confirm they are gone. Tell me what you changed."),
        .init(name: "proofread", title: "Proofread", description: "Check spelling, grammar and clarity without changing the meaning.",
              text: "Proofread the frontmost TeXgalley document. Fix spelling and grammar and tighten unclear sentences with edit_document, leaving LaTeX commands, maths and my wording choices alone. List what you changed by line."),
        .init(name: "review-structure", title: "Review Structure", description: "Comment on how the document is organised.",
              text: "Read the outline and text of the frontmost TeXgalley document and tell me how its structure could be clearer: sections that are too long or thin, missing transitions, labels that are never referenced, and TODO notes still open. Don't change anything yet."),
    ]

    // MARK: Dispatch

    /// Runs a tool. `target` is the window the request came from, when there is one.
    static func call(_ name: String, _ arguments: JSONValue, target: Workspace? = nil) async -> ToolOutput {
        func string(_ key: String) -> String? { arguments[key]?.stringValue }
        func int(_ key: String) -> Int? { arguments[key]?.intValue }
        func bool(_ key: String) -> Bool { arguments[key]?.boolValue ?? false }

        if name == "list_documents" { return listDocuments(target: target) }
        let workspace: Workspace
        switch resolve(string("document"), target: target) {
        case .success(let found): workspace = found
        case .failure(let failure): return failure.output
        }

        switch name {
        case "read_document":
            return numbered(workspace.document.text, name: workspace.displayName, from: int("start_line"), to: int("end_line"))
        case "get_selection": return selection(in: workspace)
        case "get_outline": return outline(of: workspace)
        case "get_issues": return issues(in: workspace)
        case "get_log": return log(of: workspace, lines: int("max_lines") ?? 120)
        case "get_bibliography": return bibliography(of: workspace, query: string("query") ?? "")
        case "get_statistics": return statistics(of: workspace)
        case "list_project_files": return projectFiles(of: workspace)
        case "read_project_file": return readFile(string("path") ?? "", in: workspace, from: int("start_line"), to: int("end_line"))
        case "search_project": return search(string("query") ?? "", regex: bool("regex"), caseSensitive: bool("case_sensitive"), in: workspace)
        case "edit_document": return edit(workspace, old: string("old_text") ?? "", new: string("new_text") ?? "", replaceAll: bool("replace_all"))
        case "replace_selection": return replaceSelection(in: workspace, with: string("text") ?? "")
        case "open_document": return await open(string("path") ?? "", line: int("line"), from: workspace)
        case "create_project_file": return createFile(string("path") ?? "", content: string("content") ?? "", in: workspace)
        case "go_to_line":
            guard let tv = workspace.textView else { return .failure("The editor isn't showing this document.") }
            tv.goToLine(max(1, int("line") ?? 1))
            return ToolOutput("Showing line \(max(1, int("line") ?? 1)) of \(workspace.displayName).")
        case "typeset": return await typeset(workspace)
        default: return .failure("Unknown tool: \(name)")
        }
    }

    // MARK: Finding documents and files

    private struct Refusal: Error {
        var output: ToolOutput
        init(_ message: String) { output = .failure(message) }
    }

    private static func resolve(_ name: String?, target: Workspace?) -> Result<Workspace, Refusal> {
        let all = AppLibrary.shared.allWorkspaces
        guard let name, !name.isEmpty else {
            if let workspace = target ?? AppLibrary.shared.activeWorkspace ?? all.first { return .success(workspace) }
            return .failure(Refusal("No document is open in TeXgalley. Ask the user to open one."))
        }
        let wanted = (name as NSString).expandingTildeInPath
        let matches = all.filter { workspace in
            guard let url = workspace.fileURL else { return workspace.displayName == name }
            return url.path == wanted || url.lastPathComponent == name || url.path.hasSuffix("/" + name)
        }
        if let workspace = matches.first { return .success(workspace) }
        let open = all.map(\.displayName).joined(separator: ", ")
        return .failure(Refusal("“\(name)” isn't open in TeXgalley. Open documents: \(open.isEmpty ? "none" : open). Use open_document to open a file from the project."))
    }

    private static func folder(of workspace: Workspace) -> URL? {
        (workspace.rootURL ?? workspace.fileURL)?.deletingLastPathComponent()
    }

    /// A path inside the project folder, or the reason it isn't allowed.
    private static func projectURL(_ path: String, in workspace: Workspace) -> Result<URL, Refusal> {
        guard let folder = folder(of: workspace) else {
            return .failure(Refusal("\(workspace.displayName) hasn't been saved yet, so it has no project folder."))
        }
        let trimmed = path.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return .failure(Refusal("The path is empty.")) }
        let expanded = (trimmed as NSString).expandingTildeInPath
        let url = (expanded.hasPrefix("/") ? URL(fileURLWithPath: expanded) : folder.appendingPathComponent(expanded)).standardizedFileURL
        let base = folder.standardizedFileURL.resolvingSymlinksInPath().path
        // The folder a new file would go in is what must be inside the project.
        let existing = FileManager.default.fileExists(atPath: url.path) ? url : url.deletingLastPathComponent()
        let resolved = existing.resolvingSymlinksInPath().path
        guard resolved == base || resolved.hasPrefix(base + "/"), url.path == base || url.path.hasPrefix(base + "/") else {
            return .failure(Refusal("“\(path)” is outside the project folder (\(folder.lastPathComponent)). Only files inside it can be used."))
        }
        return .success(url)
    }

    private static func relativePath(_ url: URL, in workspace: Workspace) -> String {
        guard let base = folder(of: workspace)?.standardizedFileURL.path, url.standardizedFileURL.path.hasPrefix(base + "/") else { return url.lastPathComponent }
        return String(url.standardizedFileURL.path.dropFirst(base.count + 1))
    }

    static let sourceExtensions: Set<String> = ["tex", "ltx", "latex", "bib", "sty", "cls", "bst", "tikz", "dtx", "ins", "def", "txt", "md"]
    private static let hiddenExtensions: Set<String> = ["aux", "log", "out", "toc", "lof", "lot", "bbl", "blg", "fls", "fdb_latexmk", "gz", "idx", "ind", "ilg", "nav", "snm", "vrb", "xdv", "bcf", "xml"]

    private static func files(in workspace: Workspace, limit: Int = 600) -> [URL] {
        guard let folder = folder(of: workspace),
              let walker = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: [.isRegularFileKey], options: [.skipsHiddenFiles, .skipsPackageDescendants]) else { return [] }
        var out: [URL] = []
        for case let url as URL in walker {
            if walker.level > 4 { walker.skipDescendants(); continue }
            guard (try? url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true, !hiddenExtensions.contains(url.pathExtension.lowercased()) else { continue }
            out.append(url)
            if out.count >= limit { break }
        }
        return out.sorted { $0.path < $1.path }
    }

    /// The current text of a file: the editor's when it is open, the disk's otherwise.
    private static func text(of url: URL) -> String? {
        if let open = AppLibrary.shared.workspace(for: url) { return open.document.text }
        guard let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize, size < 4_000_000, let data = try? Data(contentsOf: url) else { return nil }
        // A zero byte in the first stretch means this isn't text.
        if data.prefix(2048).contains(0) { return nil }
        return TextEncodings.decode(data).text
    }

    // MARK: Reading

    private static func numbered(_ text: String, name: String, from: Int?, to: Int?) -> ToolOutput {
        let lines = text.components(separatedBy: "\n")
        let first = max(1, from ?? 1)
        guard first <= lines.count else { return .failure("\(name) has \(lines.count) lines; line \(first) doesn't exist.") }
        var last = min(lines.count, max(first, to ?? lines.count))
        var out = ""
        var budget = 90_000
        for number in first...last {
            let line = String(number) + "\t" + lines[number - 1] + "\n"
            budget -= line.utf8.count
            if budget < 0, number > first { last = number - 1; break }
            out += line
        }
        var header = "\(name): lines \(first)–\(last) of \(lines.count)"
        if last < lines.count, to == nil || last < (to ?? 0) { header += ". More follows: read again with start_line \(last + 1)." }
        return ToolOutput(header + "\n" + out)
    }

    private static func listDocuments(target: Workspace?) -> ToolOutput {
        let all = AppLibrary.shared.allWorkspaces
        guard !all.isEmpty else { return ToolOutput("No documents are open in TeXgalley.") }
        let front = target ?? AppLibrary.shared.activeWorkspace
        let rows = all.map { workspace -> String in
            var notes: [String] = []
            if workspace === front { notes.append("frontmost") }
            if workspace.nsDocument?.isDocumentEdited == true { notes.append("unsaved changes") }
            if let root = workspace.rootURL, let file = workspace.fileURL, root != file { notes.append("part of \(root.lastPathComponent)") }
            let lines = workspace.textView.map { $0.lineIndex.lineCount(in: $0.string as NSString) } ?? 0
            return "\(workspace.fileURL?.path ?? workspace.displayName + " (not saved yet)") — \(lines) lines" + (notes.isEmpty ? "" : " (" + notes.joined(separator: ", ") + ")")
        }
        return ToolOutput(rows.joined(separator: "\n"))
    }

    private static func selection(in workspace: Workspace) -> ToolOutput {
        guard let tv = workspace.textView else { return .failure("The editor isn't showing this document.") }
        let text = tv.string as NSString
        let range = tv.selectedRange()
        let position = tv.cursorPosition
        var out = "\(workspace.displayName): cursor at line \(position.line), column \(position.column).\n"
        if range.length > 0 {
            let endLine = tv.lineIndex.lineNumber(at: NSMaxRange(range), in: text)
            let selected = text.substring(with: range)
            out += "Selected (lines \(position.line)–\(endLine), \(range.length) characters):\n"
            out += selected.count > 40_000 ? String(selected.prefix(40_000)) + "\n… (selection cut short; use read_document for the rest)" : selected
        } else {
            out += "Nothing is selected. The lines around the cursor:\n"
            let lines = tv.string.components(separatedBy: "\n")
            for number in max(1, position.line - 3)...min(lines.count, position.line + 3) { out += "\(number)\t\(lines[number - 1])\n" }
        }
        return ToolOutput(out)
    }

    private static func outline(of workspace: Workspace) -> ToolOutput {
        var out = workspace.outline.isEmpty ? "\(workspace.displayName) has no sections yet.\n" : "Structure of \(workspace.displayName):\n"
        for item in workspace.outline {
            out += String(repeating: "  ", count: min(item.depth, 6)) + "line \(item.line): \(item.kind.rawValue) — \(item.title)\n"
        }
        if !workspace.labels.isEmpty {
            out += "\nLabels: " + workspace.labels.prefix(300).map { "\($0.name) (line \($0.line))" }.joined(separator: ", ") + "\n"
        }
        if !workspace.todos.isEmpty {
            out += "\nTo do:\n" + workspace.todos.prefix(100).map { "line \($0.line): \($0.text)" }.joined(separator: "\n") + "\n"
        }
        return ToolOutput(out)
    }

    private static func statusLine(_ workspace: Workspace) -> String {
        switch workspace.status {
        case .idle: "It hasn't been typeset in this session."
        case .running(let engine): "\(engine) is running."
        case .succeeded(let seconds, let warnings): String(format: "The last typeset succeeded in %.1f s with %d warning%@.", seconds, warnings, warnings == 1 ? "" : "s")
        case .failed(let errors): "The last typeset failed with \(errors) error\(errors == 1 ? "" : "s")."
        case .cancelled: "The last typeset was cancelled."
        }
    }

    private static func issues(in workspace: Workspace) -> ToolOutput {
        let all = workspace.visibleIssues.filter { $0.severity != .badBox }
        let boxes = workspace.visibleIssues.count - all.count
        var out = statusLine(workspace) + "\n"
        if all.isEmpty {
            out += "There are no errors or warnings."
        } else {
            let sorted = all.sorted { ($0.severity == .error ? 0 : 1, $0.line ?? 0) < ($1.severity == .error ? 0 : 1, $1.line ?? 0) }
            for issue in sorted.prefix(120) {
                let file = issue.file.map { ($0 as NSString).lastPathComponent } ?? workspace.displayName
                out += "\(issue.severity == .error ? "error" : "warning") \(file)\(issue.line.map { ":\($0)" } ?? ""): \(issue.message)\n"
            }
            if sorted.count > 120 { out += "… and \(sorted.count - 120) more.\n" }
        }
        if boxes > 0 { out += "\n\(boxes) overfull or underfull box\(boxes == 1 ? "" : "es") not listed." }
        return ToolOutput(out)
    }

    private static func log(of workspace: Workspace, lines: Int) -> ToolOutput {
        let all = workspace.console.storage.string.components(separatedBy: "\n")
        guard all.contains(where: { !$0.isEmpty }) else { return ToolOutput("The console is empty: nothing has been typeset in this window yet.") }
        return ToolOutput(all.suffix(max(1, min(lines, 600))).joined(separator: "\n"))
    }

    private static func bibliography(of workspace: Workspace, query: String) -> ToolOutput {
        let needle = query.lowercased()
        let entries = workspace.citations.filter { needle.isEmpty || $0.key.lowercased().contains(needle) || $0.searchText.contains(needle) }
        guard !entries.isEmpty else {
            return ToolOutput(workspace.citations.isEmpty ? "No bibliography entries were found for this project." : "No entry matches “\(query)”. There are \(workspace.citations.count) entries in all.")
        }
        var out = entries.prefix(120).map { entry in entry.summary.isEmpty ? entry.key : "\(entry.key) — \(entry.summary)" }.joined(separator: "\n")
        if entries.count > 120 { out += "\n… and \(entries.count - 120) more. Narrow it down with query." }
        return ToolOutput(out)
    }

    private static func statistics(of workspace: Workspace) -> ToolOutput {
        let s = TextStatistics.compute(workspace.document.text)
        return ToolOutput("\(workspace.displayName): \(s.words) words, \(s.characters) characters (\(s.charactersNoSpaces) without spaces), \(s.paragraphs) paragraphs, \(s.lines) lines, \(s.equations) equations, \(s.figures) figures, \(s.tables) tables, \(s.citations) citations.")
    }

    private static func projectFiles(of workspace: Workspace) -> ToolOutput {
        guard let folder = folder(of: workspace) else { return .failure("\(workspace.displayName) hasn't been saved yet, so it has no project folder.") }
        let list = files(in: workspace)
        let root = workspace.rootURL?.standardizedFileURL
        let rows = list.map { url -> String in
            var notes: [String] = []
            if url.standardizedFileURL == root { notes.append("main file") }
            if AppLibrary.shared.workspace(for: url) != nil { notes.append("open") }
            let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
            return relativePath(url, in: workspace) + " (" + ByteCountFormatter.string(fromByteCount: Int64(size), countStyle: .file) + (notes.isEmpty ? "" : ", " + notes.joined(separator: ", ")) + ")"
        }
        return ToolOutput("Project folder: \(folder.path)\n" + rows.joined(separator: "\n") + (list.count >= 600 ? "\n… (list cut short)" : ""))
    }

    private static func readFile(_ path: String, in workspace: Workspace, from: Int?, to: Int?) -> ToolOutput {
        switch projectURL(path, in: workspace) {
        case .failure(let refusal): return refusal.output
        case .success(let url):
            guard FileManager.default.fileExists(atPath: url.path) else { return .failure("There is no file at \(path). Use list_project_files to see what exists.") }
            guard let text = text(of: url) else { return .failure("\(path) isn't a text file, or is too large to read.") }
            return numbered(text, name: relativePath(url, in: workspace), from: from, to: to)
        }
    }

    private static func search(_ query: String, regex: Bool, caseSensitive: Bool, in workspace: Workspace) -> ToolOutput {
        guard !query.isEmpty else { return .failure("The query is empty.") }
        var pattern: NSRegularExpression?
        if regex {
            do { pattern = try NSRegularExpression(pattern: query, options: caseSensitive ? [] : [.caseInsensitive]) } catch { return .failure("That isn't a valid regular expression: \(error.localizedDescription)") }
        }
        var sources = files(in: workspace).filter { sourceExtensions.contains($0.pathExtension.lowercased()) }
        if sources.isEmpty, let own = workspace.fileURL { sources = [own] }
        var matches: [String] = []
        search: for url in sources {
            let content = url.standardizedFileURL == workspace.fileURL?.standardizedFileURL ? workspace.document.text : (text(of: url) ?? "")
            var number = 0
            for line in content.components(separatedBy: "\n") {
                number += 1
                let hit = pattern.map { $0.firstMatch(in: line, range: NSRange(location: 0, length: (line as NSString).length)) != nil }
                    ?? (line.range(of: query, options: caseSensitive ? [] : [.caseInsensitive]) != nil)
                guard hit else { continue }
                let shown = line.trimmingCharacters(in: .whitespaces)
                matches.append("\(relativePath(url, in: workspace)):\(number): \(shown.count > 240 ? String(shown.prefix(240)) + "…" : shown)")
                if matches.count >= 200 { break search }
            }
        }
        if matches.isEmpty { return ToolOutput("No match for “\(query)” in \(sources.count) file\(sources.count == 1 ? "" : "s").") }
        return ToolOutput(matches.joined(separator: "\n") + (matches.count >= 200 ? "\n… (first 200 matches)" : ""))
    }

    // MARK: Changing

    private static func edit(_ workspace: Workspace, old: String, new: String, replaceAll: Bool) -> ToolOutput {
        guard let tv = workspace.textView, tv.isEditable else { return .failure("\(workspace.displayName) can't be edited right now.") }
        let text = tv.string as NSString
        switch TextEdit.plan(old: old, new: new, in: text, replaceAll: replaceAll) {
        case .failure(let failure):
            return .failure(failure.explanation)
        case .success(let ranges):
            let firstLine = tv.lineIndex.lineNumber(at: ranges[0].location, in: text)
            let newLength = (new as NSString).length
            tv.undoManager?.beginUndoGrouping()
            for range in ranges.reversed() {
                guard tv.shouldChangeText(in: range, replacementString: new) else { continue }
                tv.textStorage?.replaceCharacters(in: range, with: new)
                tv.didChangeText()
            }
            tv.undoManager?.endUndoGrouping()
            tv.undoManager?.setActionName("Claude’s Edit")
            // Show the user what changed without taking their cursor.
            let shown = NSRange(location: ranges[0].location, length: newLength)
            if ranges.count == 1 {
                tv.scrollRangeToVisible(shown)
                if newLength > 0 { tv.showFindIndicator(for: shown) }
            }
            let after = tv.string as NSString
            let lastLine = tv.lineIndex.lineNumber(at: min(NSMaxRange(shown), after.length), in: after)
            let place = ranges.count == 1 ? (firstLine == lastLine ? "line \(firstLine)" : "lines \(firstLine)–\(lastLine)") : "\(ranges.count) places"
            return ToolOutput("Changed \(place) of \(workspace.displayName). The user can undo it; it isn't saved to disk until the document is saved or typeset.")
        }
    }

    private static func replaceSelection(in workspace: Workspace, with text: String) -> ToolOutput {
        guard let tv = workspace.textView, tv.isEditable else { return .failure("\(workspace.displayName) can't be edited right now.") }
        let range = tv.selectedRange()
        let line = tv.cursorPosition.line
        tv.replaceText(in: range, with: text)
        tv.undoManager?.setActionName("Claude’s Edit")
        return ToolOutput(range.length > 0 ? "Replaced the selection (from line \(line)) in \(workspace.displayName)." : "Inserted the text at line \(line) of \(workspace.displayName).")
    }

    private static func open(_ path: String, line: Int?, from workspace: Workspace) async -> ToolOutput {
        switch projectURL(path, in: workspace) {
        case .failure(let refusal): return refusal.output
        case .success(let url):
            guard FileManager.default.fileExists(atPath: url.path) else { return .failure("There is no file at \(path). Use list_project_files to see what exists, or create_project_file to make it.") }
            AppLibrary.shared.open(url, line: line)
            // The window takes a moment to appear; wait so the next call can use it.
            for _ in 0..<40 where AppLibrary.shared.workspace(for: url) == nil { try? await Task.sleep(for: .milliseconds(100)) }
            guard AppLibrary.shared.workspace(for: url) != nil else { return .failure("TeXgalley couldn't open \(path) for editing.") }
            return ToolOutput("\(relativePath(url, in: workspace)) is open. Pass “\(url.lastPathComponent)” as document to work on it.")
        }
    }

    private static func createFile(_ path: String, content: String, in workspace: Workspace) -> ToolOutput {
        switch projectURL(path, in: workspace) {
        case .failure(let refusal): return refusal.output
        case .success(let url):
            let fm = FileManager.default
            let relative = relativePath(url, in: workspace)
            guard !relative.split(separator: "/").contains(where: { $0.hasPrefix(".") }) else { return .failure("Hidden files and folders can't be created.") }
            guard !fm.fileExists(atPath: url.path) else { return .failure("\(relative) already exists. Open it with open_document and change it with edit_document.") }
            do {
                try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
                try Data(content.utf8).write(to: url, options: .withoutOverwriting)
            } catch {
                return .failure("Couldn't create \(relative): \(error.localizedDescription)")
            }
            return ToolOutput("Created \(relative) (\(content.components(separatedBy: "\n").count) lines).")
        }
    }

    private static func typeset(_ workspace: Workspace) async -> ToolOutput {
        guard workspace.fileURL != nil else { return .failure("\(workspace.displayName) hasn't been saved yet. Ask the user to save it (⌘S) first.") }
        guard workspace.isTeXSource || workspace.rootURL != workspace.fileURL else { return .failure("\(workspace.displayName) isn't a TeX source file.") }
        // Wait out a run that's already going, then start ours.
        for _ in 0..<600 where workspace.isTypesetting { try? await Task.sleep(for: .milliseconds(200)) }
        let before = workspace.status
        workspace.typeset()
        // Saving comes first and is asynchronous, so the run takes a moment to begin.
        var began = false
        for _ in 0..<50 {
            if workspace.isTypesetting || workspace.status != before { began = true; break }
            try? await Task.sleep(for: .milliseconds(100))
        }
        guard began else { return .failure("Typesetting didn't start. \(workspace.alert ?? "The document may need to be saved by the user first.")") }
        for _ in 0..<1500 where workspace.isTypesetting { try? await Task.sleep(for: .milliseconds(200)) }
        guard !workspace.isTypesetting else { return .failure("TeX is still running after five minutes. It may be waiting for input; the user can stop it with ⌘.") }
        let pages = workspace.pdf?.pageCount ?? 0
        var out = issues(in: workspace).text
        if case .succeeded = workspace.status { out = "Typeset with \(workspace.effectiveEngine.name): \(pages) page\(pages == 1 ? "" : "s").\n" + out }
        if case .failed = workspace.status { return .failure(out) }
        return ToolOutput(out)
    }
}
