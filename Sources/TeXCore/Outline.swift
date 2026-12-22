import Foundation

/// An entry in the document outline: TeXShop's "Tags" menu.
public struct OutlineItem: Identifiable, Hashable, Sendable {
    public enum Kind: String, Sendable {
        case part, chapter, section, subsection, subsubsection, paragraph
        case frame      // beamer \begin{frame}{Title} / \frametitle
        case tag        // %:My tag
        case include    // \input / \include
        case figure, table
        case bibliography

        public var level: Int {
            switch self {
            case .part: 0
            case .chapter: 1
            case .section: 2
            case .subsection: 3
            case .subsubsection: 4
            case .paragraph: 5
            case .frame: 3
            case .tag, .include, .figure, .table, .bibliography: 6
            }
        }

        public var isSectioning: Bool { level < 6 && self != .frame }
    }

    public var id: Int { location }
    public var kind: Kind
    public var title: String
    /// 1-based line number.
    public var line: Int
    /// UTF-16 offset of the start of the line.
    public var location: Int
    /// Indent level for display, relative to the shallowest heading in the document.
    public var depth: Int = 0
}

public struct LabelItem: Identifiable, Hashable, Sendable {
    public var id: Int { location }
    public var name: String
    public var line: Int
    public var location: Int
}

public enum Outline {
    static let sectioning: [(String, OutlineItem.Kind)] = [
        ("part", .part), ("chapter", .chapter), ("section", .section), ("subsection", .subsection),
        ("subsubsection", .subsubsection), ("paragraph", .paragraph),
    ]

    public static func items(in text: String) -> [OutlineItem] {
        var items: [OutlineItem] = []
        var lineNo = 0
        var location = 0
        let ns = text as NSString
        ns.enumerateSubstrings(in: NSRange(location: 0, length: ns.length), options: [.byLines, .substringNotRequired]) { _, range, enclosing, _ in
            lineNo += 1
            location = range.location
            guard range.length > 1 else { return }
            let line = ns.substring(with: range)
            if let item = item(in: line, line: lineNo, location: location) { items.append(item) }
            _ = enclosing
        }
        // Indent relative to the shallowest sectioning level in use.
        let minLevel = items.filter { $0.kind.isSectioning }.map(\.kind.level).min() ?? 2
        var current = 0
        for i in items.indices {
            if items[i].kind.isSectioning {
                current = items[i].kind.level - minLevel
                items[i].depth = current
            } else {
                items[i].depth = current + 1
            }
        }
        return items
    }

    static func item(in line: String, line lineNo: Int, location: Int) -> OutlineItem? {
        let trimmed = line.drop(while: { $0 == " " || $0 == "\t" })
        guard let first = trimmed.first else { return nil }
        if first == "%" {
            // %:Tag name   (TeXShop)   or   % MARK: name
            let body = trimmed.dropFirst()
            if body.hasPrefix(":") {
                let title = body.dropFirst().trimmingCharacters(in: .whitespaces)
                return title.isEmpty ? nil : OutlineItem(kind: .tag, title: title, line: lineNo, location: location)
            }
            let b = body.trimmingCharacters(in: .whitespaces)
            if b.hasPrefix("MARK:") {
                let title = b.dropFirst(5).trimmingCharacters(in: CharacterSet(charactersIn: " -"))
                return title.isEmpty ? nil : OutlineItem(kind: .tag, title: title, line: lineNo, location: location)
            }
            return nil
        }
        guard first == "\\" else { return nil }
        let body = trimmed.dropFirst()
        for (name, kind) in sectioning where body.hasPrefix(name) {
            var rest = body.dropFirst(name.count)
            if rest.hasPrefix("*") { rest = rest.dropFirst() }
            // Must be followed by [ or { (so \sectionmark doesn't match).
            guard let c = rest.drop(while: { $0 == " " }).first, c == "{" || c == "[" else { continue }
            let title = braceArgument(rest) ?? ""
            return OutlineItem(kind: kind, title: clean(title), line: lineNo, location: location)
        }
        if body.hasPrefix("frametitle"), let t = braceArgument(body.dropFirst("frametitle".count)) {
            return OutlineItem(kind: .frame, title: clean(t), line: lineNo, location: location)
        }
        if body.hasPrefix("begin{frame}") {
            let rest = body.dropFirst("begin{frame}".count)
            if let t = braceArgument(rest), !t.isEmpty {
                return OutlineItem(kind: .frame, title: clean(t), line: lineNo, location: location)
            }
            return nil
        }
        for (name, kind) in [("include", OutlineItem.Kind.include), ("input", .include), ("subfile", .include)] where body.hasPrefix(name + "{") {
            if let t = braceArgument(body.dropFirst(name.count)) {
                return OutlineItem(kind: kind, title: t, line: lineNo, location: location)
            }
        }
        if body.hasPrefix("begin{figure") { return OutlineItem(kind: .figure, title: "Figure", line: lineNo, location: location) }
        if body.hasPrefix("begin{table") { return OutlineItem(kind: .table, title: "Table", line: lineNo, location: location) }
        if body.hasPrefix("bibliography{") || body.hasPrefix("printbibliography") || body.hasPrefix("begin{thebibliography}") {
            return OutlineItem(kind: .bibliography, title: "Bibliography", line: lineNo, location: location)
        }
        return nil
    }

    /// The contents of the first `{…}` group, skipping a leading `[…]`.
    static func braceArgument(_ s: Substring) -> String? {
        var rest = s.drop(while: { $0 == " " })
        if rest.first == "[" {
            guard let close = rest.firstIndex(of: "]") else { return nil }
            rest = rest[rest.index(after: close)...]
        }
        guard rest.first == "{" else { return nil }
        var depth = 0
        var out = ""
        for ch in rest {
            if ch == "{" { depth += 1; if depth == 1 { continue } }
            if ch == "}" { depth -= 1; if depth == 0 { return out } }
            out.append(ch)
        }
        return out.isEmpty ? nil : out   // unclosed on this line: show what we have
    }

    /// Strips simple formatting commands so titles read cleanly in the sidebar.
    static func clean(_ title: String) -> String {
        var s = title
        for cmd in ["\\texorpdfstring", "\\textbf", "\\textit", "\\emph", "\\texttt", "\\textsc", "\\mbox"] {
            s = s.replacingOccurrences(of: cmd, with: "")
        }
        s = s.replacingOccurrences(of: "{", with: "").replacingOccurrences(of: "}", with: "")
        s = s.replacingOccurrences(of: "~", with: " ").replacingOccurrences(of: "\\\\", with: " ")
        return s.trimmingCharacters(in: .whitespaces)
    }

    /// Every `\label{…}` in the text.
    public static func labels(in text: String) -> [LabelItem] {
        keys(in: text, commands: ["label"]).map { LabelItem(name: $0.key, line: $0.line, location: $0.location) }
    }

    /// Keys of BibTeX entries in a `.bib` file's text: `@article{key,`.
    public static func bibKeys(in bib: String) -> [String] {
        var keys: [String] = []
        let ns = bib as NSString
        guard let re = try? NSRegularExpression(pattern: #"@(\w+)\s*\{\s*([^,\s{}]+)\s*,"#) else { return [] }
        re.enumerateMatches(in: bib, range: NSRange(location: 0, length: ns.length)) { m, _, _ in
            guard let m else { return }
            let type = ns.substring(with: m.range(at: 1)).lowercased()
            if type != "comment", type != "string", type != "preamble" { keys.append(ns.substring(with: m.range(at: 2))) }
        }
        return keys
    }

    /// Files named in `\bibliography{a,b}` and `\addbibresource{c.bib}`.
    public static func bibliographyFiles(in text: String) -> [String] {
        var out: [String] = []
        for (key, _, _) in keys(in: text, commands: ["bibliography", "addbibresource"]) {
            for part in key.split(separator: ",") {
                let name = part.trimmingCharacters(in: .whitespaces)
                if !name.isEmpty { out.append(name.hasSuffix(".bib") ? name : name + ".bib") }
            }
        }
        return out
    }

    static func keys(in text: String, commands: [String]) -> [(key: String, line: Int, location: Int)] {
        var out: [(String, Int, Int)] = []
        let ns = text as NSString
        let pattern = #"\\("# + commands.joined(separator: "|") + #")(?:\[[^\]]*\])?\{([^}]*)\}"#
        guard let re = try? NSRegularExpression(pattern: pattern) else { return [] }
        var lineNo = 1
        var scanned = 0
        re.enumerateMatches(in: text, range: NSRange(location: 0, length: ns.length)) { m, _, _ in
            guard let m else { return }
            // Skip commented-out matches.
            let lineRange = ns.lineRange(for: NSRange(location: m.range.location, length: 0))
            let before = ns.substring(with: NSRange(location: lineRange.location, length: m.range.location - lineRange.location))
            if before.contains("%"), !before.contains("\\%") { return }
            while scanned < m.range.location {
                if ns.character(at: scanned) == 10 { lineNo += 1 }
                scanned += 1
            }
            out.append((ns.substring(with: m.range(at: 2)), lineNo, lineRange.location))
        }
        return out
    }
}

/// Word and character counts for the Statistics panel.
public struct TextStatistics: Equatable, Sendable {
    public var words = 0
    public var characters = 0
    public var charactersNoSpaces = 0
    public var lines = 0
    public var paragraphs = 0
    public var equations = 0
    public var figures = 0
    public var tables = 0
    public var citations = 0

    public init() {}

    /// Counts the text a reader sees: comments, commands and their option lists are left out,
    /// the arguments of text commands (`\section{…}`, `\emph{…}`) are kept.
    public static func compute(_ source: String) -> TextStatistics {
        var stats = TextStatistics()
        stats.lines = source.isEmpty ? 0 : source.components(separatedBy: "\n").count
        stats.equations = count(#"\\begin\{(equation|align|gather|multline|eqnarray|displaymath)\*?\}|\\\[|\$\$"#, in: source)
        stats.figures = count(#"\\begin\{figure\*?\}"#, in: source)
        stats.tables = count(#"\\begin\{table\*?\}"#, in: source)
        stats.citations = count(#"\\\w*cite\w*(\[[^\]]*\])*\{"#, in: source)

        var body = source
        if let r = body.range(of: "\\begin{document}") { body = String(body[r.upperBound...]) }
        if let r = body.range(of: "\\end{document}") { body = String(body[..<r.lowerBound]) }
        let plain = detex(body)
        stats.paragraphs = plain.components(separatedBy: "\n\n").count { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        let words = plain.split { $0.isWhitespace || $0.isNewline }.filter { w in w.contains { $0.isLetter || $0.isNumber } }
        stats.words = words.count
        stats.characters = plain.trimmingCharacters(in: .whitespacesAndNewlines).count
        stats.charactersNoSpaces = plain.count { !$0.isWhitespace && !$0.isNewline }
        return stats
    }

    static func count(_ pattern: String, in s: String) -> Int {
        (try? NSRegularExpression(pattern: pattern))?.numberOfMatches(in: s, range: NSRange(location: 0, length: (s as NSString).length)) ?? 0
    }

    static let hiddenArgumentCommands: Set<String> = [
        "label", "ref", "eqref", "pageref", "cite", "citep", "citet", "input", "include", "includegraphics", "usepackage",
        "documentclass", "bibliography", "bibliographystyle", "begin", "end", "vspace", "hspace", "setlength", "newcommand",
        "renewcommand", "autoref", "cref", "Cref", "url", "href", "index", "pagestyle", "thispagestyle", "setcounter",
    ]

    /// A rough plain-text rendering of LaTeX source.
    public static func detex(_ source: String) -> String {
        var out = ""
        out.reserveCapacity(source.count)
        let chars = Array(source)
        var i = 0
        var mathDepth = 0
        while i < chars.count {
            let c = chars[i]
            if c == "%" {
                while i < chars.count, chars[i] != "\n" { i += 1 }
                continue
            }
            if c == "\\" {
                var j = i + 1
                if j < chars.count, chars[j].isLetter {
                    while j < chars.count, chars[j].isLetter { j += 1 }
                    let name = String(chars[(i + 1)..<j])
                    if j < chars.count, chars[j] == "*" { j += 1 }
                    // Skip [options]
                    while j < chars.count, chars[j] == "[" {
                        while j < chars.count, chars[j] != "]", chars[j] != "\n" { j += 1 }
                        if j < chars.count { j += 1 }
                    }
                    if hiddenArgumentCommands.contains(name) {
                        while j < chars.count, chars[j] == "{" {
                            var depth = 0
                            while j < chars.count {
                                if chars[j] == "{" { depth += 1 }
                                if chars[j] == "}" { depth -= 1; if depth == 0 { j += 1; break } }
                                j += 1
                            }
                        }
                    }
                    out.append(" ")
                    i = j
                } else if j < chars.count {
                    if chars[j] == "(" || chars[j] == "[" { mathDepth += 1 }
                    if chars[j] == ")" || chars[j] == "]" { mathDepth = max(0, mathDepth - 1) }
                    if chars[j] == "\\" { out.append("\n") }
                    i = j + 1
                } else {
                    i = j
                }
                continue
            }
            if c == "$" {
                if i + 1 < chars.count, chars[i + 1] == "$" { i += 1 }
                mathDepth = mathDepth == 0 ? 1 : 0
                i += 1
                continue
            }
            if mathDepth > 0 { i += 1; continue }
            if c == "{" || c == "}" || c == "~" || c == "&" { out.append(c == "~" ? " " : ""); i += 1; continue }
            out.append(c)
            i += 1
        }
        return out
    }
}
