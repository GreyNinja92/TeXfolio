import Foundation

extension String {
    /// Whether the text contains `needle`, compared as UTF-8 bytes. Far cheaper than a pattern,
    /// so it's used to skip a search that can't find anything.
    func containsBytes(_ needle: String) -> Bool {
        var haystack = self
        var needle = needle
        return haystack.withUTF8 { text in
            needle.withUTF8 { wanted in
                wanted.isEmpty || memmem(text.baseAddress, text.count, wanted.baseAddress, wanted.count) != nil
            }
        }
    }
}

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
        let units = Array(text.utf16)
        let n = units.count
        var lineNo = 0
        var start = 0
        while start < n {
            lineNo += 1
            var end = start
            while end < n, units[end] != 10 { end += 1 }
            // An entry starts with \ or % after optional indentation; skip everything else unread.
            var first = start
            while first < end, units[first] == 32 || units[first] == 9 { first += 1 }
            if end - start > 1, first < end, units[first] == 92 || units[first] == 37 {
                let line = String(decoding: units[start..<end], as: UTF16.self)
                if let item = item(in: line, line: lineNo, location: start) { items.append(item) }
            }
            start = end + 1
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
        // Nothing to find without the command name; saves a regex pass over the whole text.
        guard commands.contains(where: { text.containsBytes("\\" + $0) }) else { return [] }
        let pattern = #"\\("# + commands.joined(separator: "|") + #")(?:\[[^\]]*\])?\{([^}]*)\}"#
        guard let re = try? NSRegularExpression(pattern: pattern) else { return [] }
        let units = Array(text.utf16)
        var lineNo = 1
        var scanned = 0
        var lineStart = 0
        re.enumerateMatches(in: text, range: NSRange(location: 0, length: ns.length)) { m, _, _ in
            guard let m else { return }
            while scanned < m.range.location {
                if units[scanned] == 10 { lineNo += 1; lineStart = scanned + 1 }
                scanned += 1
            }
            // Skip commented-out matches: a % before the command that isn't \%.
            var commented = false
            var i = lineStart
            while i < m.range.location {
                if units[i] == 37, i == lineStart || units[i - 1] != 92 { commented = true; break }
                i += 1
            }
            if commented { return }
            out.append((ns.substring(with: m.range(at: 2)), lineNo, lineStart))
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
        let units = Array(source.utf16)
        guard !units.isEmpty else { return stats }
        stats.lines = units.reduce(1) { $1 == 10 ? $0 + 1 : $0 }
        stats.equations = count(equationRE, in: source)
        stats.figures = count(figureRE, in: source)
        stats.tables = count(tableRE, in: source)
        stats.citations = count(citationRE, in: source)

        var lower = 0, upper = units.count
        if let r = find("\\begin{document}", in: units, from: 0) { lower = r.upperBound }
        if let r = find("\\end{document}", in: units, from: lower) { upper = r.lowerBound }
        let plain = detex(units[lower..<upper])

        // One pass: words, paragraphs, and the two character counts.
        var ascii = true
        var inWord = false, wordCounts = false, paragraphHasText = false
        var nonSpace = 0, firstText = -1, lastText = -1
        var i = 0
        let n = plain.count
        while i < n {
            let c = plain[i]
            if c >= 0x80 { ascii = false }
            if isSpace(c) {
                if inWord { if wordCounts { stats.words += 1 }; inWord = false; wordCounts = false }
                if c == 10, i + 1 < n, plain[i + 1] == 10 {
                    if paragraphHasText { stats.paragraphs += 1 }
                    paragraphHasText = false
                    i += 2
                    continue
                }
            } else {
                inWord = true
                paragraphHasText = true
                nonSpace += 1
                if firstText < 0 { firstText = i }
                lastText = i
                if !wordCounts {
                    if c < 0x80 {
                        wordCounts = (c >= 48 && c <= 57) || (c >= 65 && c <= 90) || (c >= 97 && c <= 122)
                    } else if UTF16.isLeadSurrogate(c), i + 1 < n, UTF16.isTrailSurrogate(plain[i + 1]) {
                        wordCounts = isLetterOrNumber(UTF16.decode(UTF16.EncodedScalar([c, plain[i + 1]])))
                    } else if let scalar = Unicode.Scalar(c) {
                        wordCounts = isLetterOrNumber(scalar)
                    }
                }
            }
            i += 1
        }
        if inWord, wordCounts { stats.words += 1 }
        if paragraphHasText { stats.paragraphs += 1 }
        if ascii {
            stats.characters = firstText < 0 ? 0 : lastText - firstText + 1
            stats.charactersNoSpaces = nonSpace
        } else {
            // Accents and emoji can take several code units; count what a reader would.
            let text = String(decoding: plain, as: UTF16.self)
            stats.characters = text.trimmingCharacters(in: .whitespacesAndNewlines).count
            stats.charactersNoSpaces = text.count { !$0.isWhitespace && !$0.isNewline }
        }
        return stats
    }

    private static let equationRE = try! NSRegularExpression(pattern: #"\\begin\{(equation|align|gather|multline|eqnarray|displaymath)\*?\}|\\\[|\$\$"#)
    private static let figureRE = try! NSRegularExpression(pattern: #"\\begin\{figure\*?\}"#)
    private static let tableRE = try! NSRegularExpression(pattern: #"\\begin\{table\*?\}"#)
    private static let citationRE = try! NSRegularExpression(pattern: #"\\\w*cite\w*(\[[^\]]*\])*\{"#)

    static func count(_ re: NSRegularExpression, in s: String) -> Int {
        re.numberOfMatches(in: s, range: NSRange(location: 0, length: (s as NSString).length))
    }

    @inline(__always) static func isSpace(_ c: unichar) -> Bool {
        c == 32 || (c >= 9 && c <= 13) || (c >= 0x80 && (c == 0x85 || c == 0xA0 || c == 0x1680 || (c >= 0x2000 && c <= 0x200A)
            || c == 0x2028 || c == 0x2029 || c == 0x202F || c == 0x205F || c == 0x3000))
    }

    @inline(__always) static func isLetter(_ c: unichar) -> Bool {
        (c >= 65 && c <= 90) || (c >= 97 && c <= 122) || (c >= 0x80 && (Unicode.Scalar(c)?.properties.isAlphabetic ?? false))
    }

    static func isLetterOrNumber(_ scalar: Unicode.Scalar) -> Bool {
        scalar.properties.isAlphabetic || scalar.properties.numericType != nil
    }

    /// The first occurrence of an ASCII `needle` at or after `from`.
    static func find(_ needle: String, in units: [unichar], from: Int) -> Range<Int>? {
        let pattern = Array(needle.utf16)
        guard let head = pattern.first, units.count >= pattern.count else { return nil }
        var i = from
        let last = units.count - pattern.count
        while i <= last {
            if units[i] == head {
                var k = 1
                while k < pattern.count, units[i + k] == pattern[k] { k += 1 }
                if k == pattern.count { return i..<(i + k) }
            }
            i += 1
        }
        return nil
    }

    static let hiddenArgumentCommands: Set<String> = [
        "label", "ref", "eqref", "pageref", "cite", "citep", "citet", "input", "include", "includegraphics", "usepackage",
        "documentclass", "bibliography", "bibliographystyle", "begin", "end", "vspace", "hspace", "setlength", "newcommand",
        "renewcommand", "autoref", "cref", "Cref", "url", "href", "index", "pagestyle", "thispagestyle", "setcounter",
    ]

    /// A rough plain-text rendering of LaTeX source.
    public static func detex(_ source: String) -> String {
        let units = Array(source.utf16)
        return String(decoding: detex(units[...]), as: UTF16.self)
    }

    static func detex(_ chars: ArraySlice<unichar>) -> [unichar] {
        var out: [unichar] = []
        out.reserveCapacity(chars.count)
        var i = chars.startIndex
        let end = chars.endIndex
        var mathDepth = 0
        while i < end {
            let c = chars[i]
            if c == 37 {                                       // % comment
                while i < end, chars[i] != 10 { i += 1 }
                continue
            }
            if c == 92 {                                       // backslash
                var j = i + 1
                if j < end, isLetter(chars[j]) {
                    while j < end, isLetter(chars[j]) { j += 1 }
                    let hidden = hiddenArgumentCommands.contains(String(decoding: chars[(i + 1)..<j], as: UTF16.self))
                    if j < end, chars[j] == 42 { j += 1 }      // *
                    // Skip [options]
                    while j < end, chars[j] == 91 {
                        while j < end, chars[j] != 93, chars[j] != 10 { j += 1 }
                        if j < end { j += 1 }
                    }
                    if hidden {
                        while j < end, chars[j] == 123 {
                            var depth = 0
                            while j < end {
                                if chars[j] == 123 { depth += 1 }
                                if chars[j] == 125 { depth -= 1; if depth == 0 { j += 1; break } }
                                j += 1
                            }
                        }
                    }
                    out.append(32)
                    i = j
                } else if j < end {
                    if chars[j] == 40 || chars[j] == 91 { mathDepth += 1 }
                    if chars[j] == 41 || chars[j] == 93 { mathDepth = max(0, mathDepth - 1) }
                    if chars[j] == 92 { out.append(10) }
                    i = j + 1
                } else {
                    i = j
                }
                continue
            }
            if c == 36 {                                       // $
                if i + 1 < end, chars[i + 1] == 36 { i += 1 }
                mathDepth = mathDepth == 0 ? 1 : 0
                i += 1
                continue
            }
            if mathDepth > 0 { i += 1; continue }
            if c == 123 || c == 125 || c == 38 { i += 1; continue }
            out.append(c == 126 ? 32 : c)
            i += 1
        }
        return out
    }
}
