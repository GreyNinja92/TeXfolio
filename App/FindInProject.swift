import AppKit
import AppIntents
import SwiftUI
import TeXCore
import UniformTypeIdentifiers

/// Search (and replace) across every source file of the project: the root and what it inputs.
struct FindInProjectSheet: View {
    struct Match: Identifiable {
        let id = UUID()
        var url: URL
        var line: Int
        var text: String
    }

    let workspace: Workspace
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var replacement = ""
    @State private var caseSensitive = false
    @State private var matches: [Match] = []
    @State private var searched = false
    @State private var confirmReplace = false
    @FocusState private var queryFocused: Bool

    private var files: [URL] {
        guard let root = workspace.rootURL else { return [] }
        let kinds: Set<String> = ["tex", "ltx", "bib", "sty", "cls"]
        return ProjectExport.dependencies(of: root).filter { kinds.contains($0.pathExtension.lowercased()) }
    }

    private var grouped: [(URL, [Match])] {
        var order: [URL] = []
        var map: [URL: [Match]] = [:]
        for m in matches {
            if map[m.url] == nil { order.append(m.url) }
            map[m.url, default: []].append(m)
        }
        return order.map { ($0, map[$0] ?? []) }
    }

    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: 8) {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                    TextField("Find in project", text: $query)
                        .textFieldStyle(.plain)
                        .focused($queryFocused)
                        .onSubmit(search)
                    Toggle("Aa", isOn: $caseSensitive).toggleStyle(.button).controlSize(.small).help("Match case")
                }
                Divider()
                HStack(spacing: 8) {
                    Image(systemName: "arrow.2.squarepath").foregroundStyle(.secondary)
                    TextField("Replace with", text: $replacement).textFieldStyle(.plain)
                    Button("Replace All") { confirmReplace = true }
                        .controlSize(.small)
                        .disabled(matches.isEmpty)
                }
            }
            .padding(14)
            Divider()

            if matches.isEmpty {
                ContentUnavailableView {
                    Label(searched ? "No Matches" : "Find in Project", systemImage: "doc.text.magnifyingglass")
                } description: {
                    Text(searched ? "Nothing in \(files.count) file\(files.count == 1 ? "" : "s") matches." : "Searches this document and every file it inputs. Press Return to search.")
                }
                .frame(height: 300)
            } else {
                List {
                    ForEach(grouped, id: \.0) { url, items in
                        Section("\(url.lastPathComponent) · \(items.count)") {
                            ForEach(items) { m in
                                Button {
                                    dismiss()
                                    workspace.open(m.url, line: m.line)
                                } label: {
                                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                                        Text("\(m.line)").font(.caption.monospacedDigit()).foregroundStyle(.secondary).frame(width: 40, alignment: .trailing)
                                        Text(m.text).font(.system(.callout, design: .monospaced)).lineLimit(1)
                                        Spacer(minLength: 0)
                                    }
                                    .contentShape(.rect)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
                .frame(height: 300)
            }
            Divider()
            HStack {
                Text(matches.isEmpty ? "" : "\(matches.count) match\(matches.count == 1 ? "" : "es") in \(grouped.count) file\(grouped.count == 1 ? "" : "s")")
                    .font(.callout).foregroundStyle(.secondary)
                Spacer()
                Button("Done") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Find", action: search).buttonStyle(.glassProminent).keyboardShortcut(.defaultAction).disabled(query.isEmpty)
            }
            .padding(14)
        }
        .frame(width: 620)
        .onAppear {
            if let tv = workspace.textView, tv.selectedRange().length > 0, tv.selectedRange().length < 80 {
                query = (tv.string as NSString).substring(with: tv.selectedRange())
            }
            queryFocused = true
        }
        .confirmationDialog("Replace \(matches.count) match\(matches.count == 1 ? "" : "es") in \(grouped.count) file\(grouped.count == 1 ? "" : "s")?",
                            isPresented: $confirmReplace) {
            Button("Replace All", role: .destructive, action: replaceAll)
        } message: {
            Text("Files open in TeXgalley can be undone with ⌘Z. Files that aren’t open are changed on disk.")
        }
    }

    private func text(of url: URL) -> (text: String, encoding: String.Encoding)? {
        if let open = AppLibrary.shared.workspace(for: url) { return (open.document.text, open.document.encoding) }
        guard let data = try? Data(contentsOf: url) else { return nil }
        let decoded = TextEncodings.decode(data)
        return (decoded.text, decoded.encoding)
    }

    private func search() {
        var found: [Match] = []
        let options: String.CompareOptions = caseSensitive ? [] : [.caseInsensitive]
        for url in files {
            guard let content = text(of: url)?.text else { continue }
            var number = 0
            content.enumerateLines { line, stop in
                number += 1
                if line.range(of: query, options: options) != nil {
                    found.append(Match(url: url, line: number, text: line.trimmingCharacters(in: .whitespaces)))
                    if found.count >= 800 { stop = true }
                }
            }
        }
        matches = found
        searched = true
    }

    private func replaceAll() {
        let options: String.CompareOptions = caseSensitive ? [] : [.caseInsensitive]
        for (url, _) in grouped {
            guard let current = text(of: url) else { continue }
            let updated = current.text.replacingOccurrences(of: query, with: replacement, options: options)
            guard updated != current.text else { continue }
            if let open = AppLibrary.shared.workspace(for: url), let tv = open.textView {
                tv.replaceText(in: NSRange(location: 0, length: (tv.string as NSString).length), with: updated, select: NSRange(location: 0, length: 0))
                tv.undoManager?.setActionName("Replace in Project")
            } else if let data = try? TextEncodings.encode(updated, as: current.encoding) {
                try? data.write(to: url, options: .atomic)
            }
        }
        search()
    }
}

// MARK: - Shortcuts

/// Typesets a file without opening a window, for Shortcuts and Spotlight.
struct TypesetFileIntent: AppIntent {
    nonisolated static let title: LocalizedStringResource = "Typeset LaTeX File"
    nonisolated static let description = IntentDescription("Typesets a .tex file with TeXgalley’s default engine and returns the PDF.")
    nonisolated static let openAppWhenRun = false

    @Parameter(title: "File", supportedContentTypes: [.plainText])
    var file: IntentFile

    func perform() async throws -> some IntentResult & ReturnsValue<IntentFile> {
        let source = try IntentSupport.localURL(for: file)
        let text = (try? Data(contentsOf: source)).map { TextEncodings.decode($0).text } ?? ""
        let magic = MagicComments.parse(text)
        let root = magic.rootURL(for: source)
        let name = magic.program ?? UserDefaults.standard.string(forKey: Prefs.defaultEngine) ?? "pdflatex"
        let engine = EngineCatalog.resolve(name, scripts: []) ?? EngineCatalog.builtins[0]
        let command = try EngineCatalog.command(for: engine, root: root, extra: magic.parameter ?? "", searchPaths: Prefs.searchPaths)
        let result = await Shell.run(command.executable, command.arguments, in: command.workingDirectory, environment: command.environment)
        let pdf = root.deletingPathExtension().appendingPathExtension("pdf")
        guard FileManager.default.fileExists(atPath: pdf.path) else {
            let errors = LogParser.parse(result.output).filter { $0.severity == .error }.prefix(3).map(\.message).joined(separator: "; ")
            throw IntentSupport.Failure.message(errors.isEmpty ? "Typesetting produced no PDF." : errors)
        }
        return .result(value: IntentFile(fileURL: pdf))
    }
}

/// Counts the words a reader sees in a LaTeX file.
struct WordCountIntent: AppIntent {
    nonisolated static let title: LocalizedStringResource = "Count Words in LaTeX File"
    nonisolated static let description = IntentDescription("Counts the words in a .tex file, leaving out commands, comments and maths.")
    nonisolated static let openAppWhenRun = false

    @Parameter(title: "File", supportedContentTypes: [.plainText])
    var file: IntentFile

    func perform() async throws -> some IntentResult & ReturnsValue<Int> {
        let source = try IntentSupport.localURL(for: file)
        let text = (try? Data(contentsOf: source)).map { TextEncodings.decode($0).text } ?? ""
        let flat = ProjectExport.flatten(text, directory: source.deletingLastPathComponent())
        return .result(value: TextStatistics.compute(flat).words)
    }
}

nonisolated enum IntentSupport {
    enum Failure: Error, CustomLocalizedStringResourceConvertible {
        case message(String)
        var localizedStringResource: LocalizedStringResource {
            switch self {
            case .message(let text): "\(text)"
            }
        }
    }

    /// The file where it lives, or a temporary copy when Shortcuts passed only its contents.
    static func localURL(for file: IntentFile) throws -> URL {
        if let url = file.fileURL { return url }
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("texgalley-intent-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appendingPathComponent(file.filename.isEmpty ? "document.tex" : file.filename)
        try file.data.write(to: url)
        return url
    }
}

nonisolated struct TeXgalleyShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: TypesetFileIntent(), phrases: ["Typeset a file with \(.applicationName)"], shortTitle: "Typeset File", systemImageName: "play.fill")
        AppShortcut(intent: WordCountIntent(), phrases: ["Count words with \(.applicationName)"], shortTitle: "Count Words", systemImageName: "textformat.123")
    }
}
