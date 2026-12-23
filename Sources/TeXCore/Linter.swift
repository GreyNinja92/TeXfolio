import Foundation

/// A problem found by reading the source, without running TeX.
public struct LintIssue: Hashable, Sendable {
    public var line: Int
    public var severity: LogIssue.Severity
    public var message: String

    public init(line: Int, severity: LogIssue.Severity, message: String) {
        self.line = line
        self.severity = severity
        self.message = message
    }
}

/// Checks that need no typesetting: brackets and environments that don't pair up, maths left
/// open, labels defined twice, and references or citations to keys that don't exist.
public enum SourceLinter {
    static let verbatimEnvironments: Set<String> = ["verbatim", "verbatim*", "lstlisting", "minted", "Verbatim", "comment", "filecontents", "filecontents*"]

    /// Environments, labels, references and citations in one pattern, so a line is searched once.
    /// Groups: 1–2 `\\begin`/`\\end` and its name, 3 a label, 4 referenced keys, 5 cited keys.
    private static let commandRE = try! NSRegularExpression(pattern:
        #"\\(begin|end)\s*\{([^}]*)\}|\\label\{([^}]+)\}|\\(?:eq|page|auto|name|v|c|C)?ref\*?\{([^}]+)\}|\\[a-zA-Z]*cite[a-zA-Z]*\*?(?:\[[^\]]*\])*\{([^}]+)\}"#)

    /// - Parameters:
    ///   - citationKeys: keys known from the bibliography; nil skips the citation check.
    ///   - checkReferences: pass false when labels may live in other files of the project.
    public static func check(_ text: String, citationKeys: Set<String>? = nil, checkReferences: Bool = true) -> [LintIssue] {
        var issues: [LintIssue] = []
        var braces: [Int] = []                       // lines of unclosed {
        var environments: [(name: String, line: Int)] = []
        var labels: [String: Int] = [:]
        var references: [(key: String, line: Int)] = []
        var citations: [(key: String, line: Int)] = []
        var verbatim: String?
        var dollars = 0
        var lastDollarLine = 0
        var afterEnd = false

        func closeParagraph() {
            if dollars % 2 == 1 { issues.append(LintIssue(line: lastDollarLine, severity: .warning, message: "A $ here opens maths that is never closed")) }
            dollars = 0
        }

        var lineNo = 0
        text.enumerateLines { raw, _ in
            lineNo += 1
            if afterEnd { return }
            // Inside verbatim-like environments nothing is TeX until the matching \end.
            if let v = verbatim {
                if raw.contains("\\end{\(v)}") { verbatim = nil; if !environments.isEmpty { environments.removeLast() } }
                return
            }
            // One pass over the bytes: braces and dollars, stopping at the comment.
            var escaped = false, hasText = false, hasBackslash = false
            var codeEnd: Int?
            var index = 0
            for byte in raw.utf8 {
                defer { index += 1 }
                if escaped { escaped = false; hasText = true; continue }
                switch byte {
                case 92: escaped = true; hasBackslash = true; hasText = true        // \
                case 37: codeEnd = index                                            // %
                case 123: braces.append(lineNo); hasText = true                     // {
                case 125:                                                           // }
                    hasText = true
                    if braces.isEmpty {
                        issues.append(LintIssue(line: lineNo, severity: .error, message: "This } has no matching {"))
                    } else {
                        braces.removeLast()
                    }
                case 36: dollars += 1; lastDollarLine = lineNo; hasText = true      // $
                case 32, 9: break
                default: hasText = true
                }
                if codeEnd != nil { break }
            }
            if !hasText {
                // A blank line ends the paragraph; a line that is only a comment doesn't.
                if codeEnd == nil { closeParagraph() }
                return
            }
            // Every construct checked below starts with a backslash.
            guard hasBackslash else { return }
            let line = codeEnd.map { String(decoding: raw.utf8.prefix($0), as: UTF8.self) } ?? raw
            let ns = line as NSString
            var stopped = false
            commandRE.enumerateMatches(in: line, range: NSRange(location: 0, length: ns.length)) { m, _, stop in
                guard let m, !stopped else { return }
                if m.range(at: 1).location != NSNotFound {
                    let kind = ns.substring(with: m.range(at: 1))
                    let name = ns.substring(with: m.range(at: 2))
                    if kind == "begin" {
                        environments.append((name, lineNo))
                        if verbatimEnvironments.contains(name) {
                            // …unless it closes on the same line.
                            if !ns.substring(from: NSMaxRange(m.range)).contains("\\end{\(name)}") { verbatim = name } else { environments.removeLast() }
                            stopped = true
                            stop.pointee = true
                        }
                    } else if environments.last?.name == name {
                        environments.removeLast()
                        if name == "document" { afterEnd = true }
                    } else if let index = environments.lastIndex(where: { $0.name == name }) {
                        for open in environments[(index + 1)...] {
                            issues.append(LintIssue(line: open.line, severity: .error, message: "\\begin{\(open.name)} is never closed (\\end{\(name)} on line \(lineNo) comes first)"))
                        }
                        environments.removeSubrange(index...)
                    } else {
                        issues.append(LintIssue(line: lineNo, severity: .error, message: "\\end{\(name)} has no matching \\begin{\(name)}"))
                    }
                } else if m.range(at: 3).location != NSNotFound {
                    let key = ns.substring(with: m.range(at: 3))
                    if let first = labels[key] {
                        issues.append(LintIssue(line: lineNo, severity: .warning, message: "Label “\(key)” is already defined on line \(first)"))
                    } else {
                        labels[key] = lineNo
                    }
                } else if m.range(at: 4).location != NSNotFound {
                    for key in ns.substring(with: m.range(at: 4)).split(separator: ",") {
                        references.append((key.trimmingCharacters(in: .whitespaces), lineNo))
                    }
                } else if m.range(at: 5).location != NSNotFound {
                    for key in ns.substring(with: m.range(at: 5)).split(separator: ",") {
                        citations.append((key.trimmingCharacters(in: .whitespaces), lineNo))
                    }
                }
            }
        }
        closeParagraph()

        for open in environments {
            issues.append(LintIssue(line: open.line, severity: .error, message: "\\begin{\(open.name)} is never closed"))
        }
        for line in braces.suffix(3) {
            issues.append(LintIssue(line: line, severity: .error, message: "A { on this line is never closed"))
        }
        if checkReferences {
            for ref in references where labels[ref.key] == nil && !ref.key.isEmpty && !ref.key.contains("#") {
                issues.append(LintIssue(line: ref.line, severity: .warning, message: "No \\label{\(ref.key)} in this document"))
            }
        }
        if let citationKeys, !citationKeys.isEmpty {
            for cite in citations where !citationKeys.contains(cite.key) && cite.key != "*" && !cite.key.isEmpty {
                issues.append(LintIssue(line: cite.line, severity: .warning, message: "“\(cite.key)” isn’t in the bibliography"))
            }
        }
        var seen = Set<LintIssue>()
        return issues.filter { seen.insert($0).inserted }.sorted { $0.line < $1.line }
    }
}

/// Gathers a project for sharing: one flattened source file, or every file the root needs.
public enum ProjectExport {
    static func read(_ url: URL) -> String? {
        (try? Data(contentsOf: url)).map { TextEncodings.decode($0).text }
    }

    static func resolve(_ name: String, in directory: URL, extensions: [String]) -> URL? {
        let fm = FileManager.default
        let base = directory.appendingPathComponent(name).standardizedFileURL
        if fm.fileExists(atPath: base.path), !base.hasDirectoryPath { return base }
        for ext in extensions {
            let candidate = base.appendingPathExtension(ext)
            if fm.fileExists(atPath: candidate.path) { return candidate }
        }
        return nil
    }

    /// The source with every `\input` and `\include` replaced by the file it names.
    public static func flatten(_ text: String, directory: URL, depth: Int = 0) -> String {
        guard depth < 12, let re = try? NSRegularExpression(pattern: #"\\(input|include|subfile)\{([^}]+)\}"#) else { return text }
        var out: [String] = []
        for line in text.components(separatedBy: "\n") {
            let ns = line as NSString
            guard let m = re.firstMatch(in: line, range: NSRange(location: 0, length: ns.length)) else { out.append(line); continue }
            let before = ns.substring(to: m.range.location)
            if before.contains("%"), !before.contains("\\%") { out.append(line); continue }
            let name = ns.substring(with: m.range(at: 2)).trimmingCharacters(in: .whitespaces)
            guard let url = resolve(name, in: directory, extensions: ["tex"]), let content = read(url) else { out.append(line); continue }
            let isInclude = ns.substring(with: m.range(at: 1)) == "include"
            var body = flatten(content, directory: directory, depth: depth + 1)
            if body.hasSuffix("\n") { body.removeLast() }
            out.append(before + (isInclude ? "\\clearpage\n" : "") + body + (isInclude ? "\n\\clearpage" : "") + ns.substring(from: NSMaxRange(m.range)))
        }
        return out.joined(separator: "\n")
    }

    /// The root and every local file it pulls in: sources, graphics, bibliographies, local
    /// classes and packages, and the `.bbl` if there is one.
    public static func dependencies(of root: URL) -> [URL] {
        let directory = root.deletingLastPathComponent()
        var found: [URL] = []
        var seen = Set<String>()
        var queue = [root.standardizedFileURL]
        func add(_ url: URL?, parse: Bool = false) {
            guard let url, seen.insert(url.path).inserted else { return }
            found.append(url)
            if parse { queue.append(url) }
        }
        seen.insert(root.standardizedFileURL.path)
        found.append(root.standardizedFileURL)
        let patterns: [(String, [String], Bool)] = [
            (#"\\(?:input|include|subfile)\{([^}]+)\}"#, ["tex"], true),
            (#"\\includegraphics(?:\[[^\]]*\])?\{([^}]+)\}"#, ["pdf", "png", "jpg", "jpeg", "eps"], false),
            (#"\\(?:bibliography|addbibresource)(?:\[[^\]]*\])?\{([^}]+)\}"#, ["bib"], false),
            (#"\\(?:usepackage|RequirePackage)(?:\[[^\]]*\])?\{([^}]+)\}"#, ["sty"], false),
            (#"\\documentclass(?:\[[^\]]*\])?\{([^}]+)\}"#, ["cls"], false),
            (#"\\(?:lstinputlisting|verbatiminput)(?:\[[^\]]*\])?\{([^}]+)\}"#, [], false),
        ]
        while let file = queue.popLast() {
            guard let text = read(file) else { continue }
            let ns = text as NSString
            for (pattern, extensions, parse) in patterns {
                guard let re = try? NSRegularExpression(pattern: pattern) else { continue }
                re.enumerateMatches(in: text, range: NSRange(location: 0, length: ns.length)) { m, _, _ in
                    guard let m else { return }
                    let lineStart = ns.lineRange(for: NSRange(location: m.range.location, length: 0)).location
                    let before = ns.substring(with: NSRange(location: lineStart, length: m.range.location - lineStart))
                    if before.contains("%"), !before.contains("\\%") { return }
                    for name in ns.substring(with: m.range(at: 1)).split(separator: ",") {
                        // Packages and classes count only when they sit beside the document.
                        let exact = extensions == ["sty"] || extensions == ["cls"]
                        let trimmed = name.trimmingCharacters(in: .whitespaces)
                        let url = exact
                            ? [directory.appendingPathComponent(trimmed + "." + extensions[0])].first { FileManager.default.fileExists(atPath: $0.path) }
                            : resolve(trimmed, in: directory, extensions: extensions)
                        add(url?.standardizedFileURL, parse: parse)
                    }
                }
            }
        }
        add([root.deletingPathExtension().appendingPathExtension("bbl")].first { FileManager.default.fileExists(atPath: $0.path) })
        return found
    }
}

/// One entry of a BibTeX file, with enough detail to recognise it in a list.
public struct BibEntry: Hashable, Sendable {
    public var key: String
    public var type: String
    public var author: String
    public var year: String
    public var title: String

    public init(key: String, type: String = "", author: String = "", year: String = "", title: String = "") {
        self.key = key
        self.type = type
        self.author = author
        self.year = year
        self.title = title
    }

    /// "Knuth 1984 · The TeXbook"
    public var summary: String {
        let who = [BibIndex.shortAuthors(author), year].filter { !$0.isEmpty }.joined(separator: " ")
        return [who, title].filter { !$0.isEmpty }.joined(separator: " · ")
    }

    /// Text a search should match besides the key.
    public var searchText: String { (author + " " + title + " " + year).lowercased() }
}

public enum BibIndex {
    /// Reads keys, authors, years and titles from the text of a `.bib` file.
    public static func entries(in bib: String) -> [BibEntry] {
        let ns = bib as NSString
        guard let head = try? NSRegularExpression(pattern: #"@(\w+)\s*[{(]\s*([^,\s{}()=]+)\s*,"#) else { return [] }
        let matches = head.matches(in: bib, range: NSRange(location: 0, length: ns.length))
        var out: [BibEntry] = []
        for (i, m) in matches.enumerated() {
            let type = ns.substring(with: m.range(at: 1)).lowercased()
            guard type != "comment", type != "string", type != "preamble" else { continue }
            let end = i + 1 < matches.count ? matches[i + 1].range.location : ns.length
            let body = ns.substring(with: NSRange(location: NSMaxRange(m.range), length: end - NSMaxRange(m.range)))
            var entry = BibEntry(key: ns.substring(with: m.range(at: 2)), type: type)
            entry.author = field("author", in: body) ?? field("editor", in: body) ?? ""
            entry.title = field("title", in: body) ?? ""
            let year = field("year", in: body) ?? field("date", in: body) ?? ""
            entry.year = String(year.prefix { $0.isNumber }.prefix(4))
            out.append(entry)
        }
        return out
    }

    private static let fieldREs: [String: NSRegularExpression] = {
        var out: [String: NSRegularExpression] = [:]
        for name in ["author", "editor", "title", "year", "date"] {
            out[name] = try! NSRegularExpression(pattern: "(?i)(?<![A-Za-z])" + name + "\\s*=\\s*")
        }
        return out
    }()
    private static let logoRE = try! NSRegularExpression(pattern: #"\\(LaTeXe|LaTeX|BibTeX|TeX)\b\s*"#)
    private static let commandRE = try! NSRegularExpression(pattern: #"\\[a-zA-Z]+\s*|\\."#)

    /// The value of `name = {…}`, `name = "…"` or `name = 1984`, cleaned of braces and TeX commands.
    static func field(_ name: String, in body: String) -> String? {
        guard let re = fieldREs[name] ?? (try? NSRegularExpression(pattern: "(?i)(?<![A-Za-z])" + name + "\\s*=\\s*")) else { return nil }
        let ns = body as NSString
        guard let m = re.firstMatch(in: body, range: NSRange(location: 0, length: ns.length)) else { return nil }
        var i = NSMaxRange(m.range)
        guard i < ns.length else { return nil }
        let open = ns.character(at: i)
        let start: Int
        if open == 123 {                // {
            start = i + 1
            var depth = 0
            while i < ns.length {
                let c = ns.character(at: i)
                if c == 123 { depth += 1 } else if c == 125 { depth -= 1; if depth == 0 { break } }
                i += 1
            }
        } else if open == 34 {          // "
            i += 1
            start = i
            while i < ns.length, ns.character(at: i) != 34 { i += 1 }
        } else {
            start = i
            while i < ns.length, ns.character(at: i) != 44, ns.character(at: i) != 10 { i += 1 }
        }
        var s = ns.substring(with: NSRange(location: start, length: max(0, i - start)))
        if s.utf8.contains(92) {
            // Keep the logos readable before other commands are dropped.
            s = logoRE.stringByReplacingMatches(in: s, range: NSRange(location: 0, length: (s as NSString).length), withTemplate: "$1")
            s = commandRE.stringByReplacingMatches(in: s, range: NSRange(location: 0, length: (s as NSString).length), withTemplate: "")
        }
        // Braces go, ~ becomes a space, and runs of white space collapse to one.
        var out = String.UnicodeScalarView()
        var pendingSpace = false
        for scalar in s.unicodeScalars {
            if scalar == "{" || scalar == "}" { continue }
            if scalar == "~" || scalar.properties.isWhitespace {
                pendingSpace = true
                continue
            }
            if pendingSpace, !out.isEmpty { out.append(" ") }
            pendingSpace = false
            out.append(scalar)
        }
        return out.isEmpty ? nil : String(out)
    }

    /// "Knuth", "Knuth & Lamport", "Knuth et al."
    public static func shortAuthors(_ authors: String) -> String {
        let names = authors.components(separatedBy: " and ").map { name -> String in
            let n = name.trimmingCharacters(in: .whitespaces)
            if let comma = n.firstIndex(of: ",") { return String(n[..<comma]) }
            return n.split(separator: " ").last.map(String.init) ?? n
        }.filter { !$0.isEmpty }
        switch names.count {
        case 0: return ""
        case 1: return names[0]
        case 2: return names[0] + " & " + names[1]
        default: return names[0] + " et al."
        }
    }
}
