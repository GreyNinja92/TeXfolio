import Foundation

/// Finds the piece of maths the caret is in, for the equation preview.
public enum MathContext {
    public struct Span: Equatable, Sendable {
        public var range: NSRange
        public var source: String
        public var isDisplay: Bool
    }

    static let environments: Set<String> = [
        "equation", "align", "gather", "multline", "eqnarray", "displaymath", "math", "flalign", "alignat", "split",
    ]

    public static func span(in text: NSString, at location: Int, reach: Int = 6000) -> Span? {
        let length = text.length
        guard location >= 0, location <= length, length > 0 else { return nil }
        var start = text.lineRange(for: NSRange(location: max(0, location - reach), length: 0)).location
        // Begin after the preamble when it's in range, so `$` in macro definitions can't confuse us.
        let doc = text.range(of: "\\begin{document}", options: [], range: NSRange(location: start, length: min(location, length) - start))
        if doc.location != NSNotFound { start = NSMaxRange(doc) }
        let end = min(length, location + reach)
        var i = start

        func char(_ k: Int) -> unichar { k < end ? text.character(at: k) : 0 }

        /// Index just past `closer` searching from `from`, skipping escapes and comments.
        func find(_ closer: String, from: Int) -> Int? {
            let c = closer as NSString
            var k = from
            while k < end {
                let ch = char(k)
                if ch == 37 { while k < end, char(k) != 10 { k += 1 }; continue }           // % comment
                if k + c.length <= end, text.substring(with: NSRange(location: k, length: c.length)) == closer { return k + c.length }
                if ch == 92 { k += 2; continue }                                              // escaped char
                // Inline maths never crosses a blank line.
                if closer == "$", ch == 10, char(k + 1) == 10 { return nil }
                k += 1
            }
            return nil
        }

        while i < end {
            let ch = char(i)
            if ch == 37 { while i < end, char(i) != 10 { i += 1 }; continue }
            var open = i, close: Int?, display = false
            if ch == 36 {                                        // $ or $$
                if char(i + 1) == 36 { display = true; close = find("$$", from: i + 2) } else { close = find("$", from: i + 1) }
            } else if ch == 92 {
                let next = char(i + 1)
                if next == 40 { close = find("\\)", from: i + 2) }                       // \(
                else if next == 91 { display = true; close = find("\\]", from: i + 2) }  // \[
                else if next == 98, i + 7 < end, text.substring(with: NSRange(location: i, length: 7)) == "\\begin{" {
                    let nameEnd = text.range(of: "}", options: [], range: NSRange(location: i + 7, length: min(40, end - i - 7)))
                    if nameEnd.location != NSNotFound {
                        let name = text.substring(with: NSRange(location: i + 7, length: nameEnd.location - i - 7))
                        if environments.contains(name.replacingOccurrences(of: "*", with: "")) {
                            display = true
                            close = find("\\end{\(name)}", from: NSMaxRange(nameEnd))
                        } else { i += 7; continue }
                    } else { i += 2; continue }
                } else { i += 2; continue }
            } else { i += 1; continue }

            guard let close else {
                // Unclosed: nothing to preview, and don't treat the rest of the file as maths.
                if location > open { return nil }
                i += 1
                continue
            }
            if location > open, location <= close {
                open = max(open, 0)
                let range = NSRange(location: open, length: close - open)
                return Span(range: range, source: text.substring(with: range), isDisplay: display)
            }
            if open >= location { return nil }
            i = close
        }
        return nil
    }

    /// A small standalone document that typesets just this maths, cropped to its size, using
    /// the real document's preamble so its own macros and packages work.
    public static func standaloneDocument(for span: Span, fullText: String) -> String {
        var preamble = "\\documentclass{article}\n\\usepackage{amsmath,amssymb}\n"
        if let r = fullText.range(of: "\\begin{document}") { preamble = String(fullText[..<r.lowerBound]) }
        return preamble + "\n\\usepackage[active,tightpage]{preview}\n\\setlength{\\PreviewBorder}{3pt}\n\\pagestyle{empty}\n"
            // Displayed maths is as wide as the line; a narrow line keeps the card compact.
            + (span.isDisplay ? "\\setlength{\\textwidth}{9cm}\\setlength{\\linewidth}{9cm}\\setlength{\\hsize}{9cm}\n" : "")
            + "\\begin{document}\n\\begin{preview}\n"
            + span.source + "\n\\end{preview}\n\\end{document}\n"
    }
}

/// Which lines differ from an earlier version of the text, for the gutter's change bars.
public enum LineDiff {
    /// 1-based numbers of lines in `new` that were added or changed since `old`.
    public static func changedLines(old: String, new: String, limit: Int = 40_000) -> IndexSet {
        let a = Array(old.utf8), b = Array(new.utf8)
        guard a != b else { return [] }
        // Trim what the two share at each end, as whole lines; edits are usually local.
        var prefix = 0
        let shortest = min(a.count, b.count)
        while prefix < shortest, a[prefix] == b[prefix] { prefix += 1 }
        while prefix > 0, a[prefix - 1] != 10 { prefix -= 1 }
        var suffix = 0
        while suffix < shortest - prefix, a[a.count - 1 - suffix] == b[b.count - 1 - suffix] { suffix += 1 }
        func startsLine(_ text: [UInt8], _ suffix: Int) -> Bool {
            text.count - suffix == prefix || text[text.count - suffix - 1] == 10
        }
        while suffix > 0, !(startsLine(a, suffix) && startsLine(b, suffix)) { suffix -= 1 }

        func lines(_ text: [UInt8]) -> [ArraySlice<UInt8>] {
            let middle = text[prefix..<(text.count - suffix)]
            var out = middle.split(separator: 10, omittingEmptySubsequences: false)
            // A middle that ends with its line break has no extra, empty line after it.
            if middle.last == 10 || middle.isEmpty { out.removeLast() }
            return out
        }
        let midA = lines(a), midB = lines(b)
        var lineCount = 1
        for byte in b where byte == 10 { lineCount += 1 }
        guard lineCount <= limit else { return [] }
        var before = 0
        for byte in a[..<prefix] where byte == 10 { before += 1 }
        var out = IndexSet()
        if midA.count > 4000 || midB.count > 4000 {
            // Too different to diff cheaply: mark the whole middle.
            if !midB.isEmpty { out.insert(integersIn: (before + 1)...(before + midB.count)) }
            return out
        }
        for change in midB.difference(from: midA) {
            if case .insert(let offset, _, _) = change { out.insert(before + offset + 1) }
        }
        return out
    }
}

extension MatrixBuilder {
    /// The innermost matrix or table environment around `location`.
    public static func enclosingEnvironment(in text: NSString, at location: Int) -> (range: NSRange, source: String)? {
        let names = Style.allCases.filter { $0 != .booktabs }.map(\.rawValue) + ["tabular*", "tabularx", "longtable"]
        var best: NSRange?
        for name in names {
            let begin = "\\begin{\(name)}", end = "\\end{\(name)}"
            let before = text.range(of: begin, options: .backwards, range: NSRange(location: 0, length: min(location + begin.count, text.length)))
            guard before.location != NSNotFound, before.location <= location else { continue }
            let after = text.range(of: end, options: [], range: NSRange(location: before.location, length: text.length - before.location))
            guard after.location != NSNotFound, NSMaxRange(after) >= location else { continue }
            let range = NSRange(location: before.location, length: NSMaxRange(after) - before.location)
            if best == nil || range.length < best!.length { best = range }
        }
        return best.map { ($0, text.substring(with: $0)) }
    }

    /// Reads a matrix or tabular back into cells so it can be edited as a grid.
    public static func parse(_ source: String) -> (style: Style, cells: [[String]], alignment: Character)? {
        guard let re = try? NSRegularExpression(pattern: #"\\begin\{([a-zA-Z*]+)\}(\{[^}]*\})?(\{[^}]*\})?"#) else { return nil }
        let ns = source as NSString
        guard let m = re.firstMatch(in: source, range: NSRange(location: 0, length: ns.length)) else { return nil }
        let name = ns.substring(with: m.range(at: 1))
        guard let endRange = Optional(ns.range(of: "\\end{\(name)}", options: .backwards)), endRange.location != NSNotFound else { return nil }
        var spec = ""
        for g in [2, 3] where m.range(at: g).location != NSNotFound {
            let s = ns.substring(with: m.range(at: g))
            if s.contains(where: { "lcr".contains($0) }) { spec = s }
        }
        var body = ns.substring(with: NSRange(location: NSMaxRange(m.range), length: endRange.location - NSMaxRange(m.range)))
        let usesBooktabs = body.contains("\\toprule") || body.contains("\\midrule")
        for rule in ["\\hline", "\\toprule", "\\midrule", "\\bottomrule"] { body = body.replacingOccurrences(of: rule, with: "") }
        let rows = body.components(separatedBy: "\\\\").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        guard !rows.isEmpty else { return nil }
        var cells = rows.map { row -> [String] in
            // Split on & but not \&.
            var out: [String] = [], cur = "", escaped = false
            for ch in row {
                if escaped { cur.append(ch); escaped = false; continue }
                if ch == "\\" { escaped = true; cur.append(ch); continue }
                if ch == "&" { out.append(cur.trimmingCharacters(in: .whitespaces)); cur = "" } else { cur.append(ch) }
            }
            out.append(cur.trimmingCharacters(in: .whitespaces))
            return out
        }
        let width = cells.map(\.count).max() ?? 1
        cells = cells.map { $0 + Array(repeating: "", count: width - $0.count) }
        let style: Style = name.hasPrefix("tabular") || name == "longtable" ? (usesBooktabs ? .booktabs : .tabular) : (Style(rawValue: name) ?? .matrix)
        let alignment = spec.first { "lcr".contains($0) } ?? "c"
        return (style, cells, alignment)
    }
}

extension ProjectExport {
    public static func hasDocumentClass(_ text: String) -> Bool {
        text.range(of: #"(?m)^[^%\n]*\\documentclass"#, options: .regularExpression) != nil
    }

    /// For a chapter file with no `% !TEX root`, the main file that inputs it: a `.tex` file
    /// with `\documentclass`, in the same folder or the one above, whose inputs reach `file`.
    public static func inferRoot(for file: URL, text: String) -> URL? {
        guard !hasDocumentClass(text) else { return nil }
        let fm = FileManager.default
        let target = file.standardizedFileURL.path
        let folder = file.deletingLastPathComponent()
        for dir in [folder, folder.deletingLastPathComponent()] {
            let candidates = ((try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.fileSizeKey])) ?? [])
                .filter { ["tex", "ltx"].contains($0.pathExtension.lowercased()) && $0.standardizedFileURL.path != target }
                .sorted { $0.lastPathComponent < $1.lastPathComponent }
                .prefix(60)
            for candidate in candidates {
                guard let size = try? candidate.resourceValues(forKeys: [.fileSizeKey]).fileSize, size < 2_000_000,
                      let content = read(candidate), hasDocumentClass(content) else { continue }
                if dependencies(of: candidate).contains(where: { $0.path == target }) { return candidate.standardizedFileURL }
            }
        }
        return nil
    }
}

/// Things to come back to: `\todo{…}` and `% TODO` / `% FIXME` comments.
public struct TodoItem: Identifiable, Hashable, Sendable {
    public var id: Int { location }
    public var text: String
    public var line: Int
    public var location: Int

    public static func items(in text: String) -> [TodoItem] {
        guard let re = try? NSRegularExpression(pattern: #"\\(?:todo|missingfigure)(?:\[[^\]]*\])?\{([^}]*)\}|%\s*(?:TODO|FIXME|XXX)\b[: \t]*(.*)$"#, options: [.anchorsMatchLines]) else { return [] }
        let ns = text as NSString
        // Most documents have none; a plain search is far cheaper than the pattern.
        guard ["TODO", "FIXME", "XXX", "\\todo", "\\missingfigure"].contains(where: { text.containsBytes($0) }) else { return [] }
        var out: [TodoItem] = []
        var line = 1, scanned = 0
        re.enumerateMatches(in: text, range: NSRange(location: 0, length: ns.length)) { m, _, _ in
            guard let m else { return }
            while scanned < m.range.location {
                if ns.character(at: scanned) == 10 { line += 1 }
                scanned += 1
            }
            let group = m.range(at: 1).location != NSNotFound ? m.range(at: 1) : m.range(at: 2)
            let body = group.location == NSNotFound ? "" : ns.substring(with: group).trimmingCharacters(in: .whitespaces)
            out.append(TodoItem(text: body.isEmpty ? "To do" : body, line: line, location: ns.lineRange(for: NSRange(location: m.range.location, length: 0)).location))
        }
        return out
    }
}

/// Re-indents LaTeX source by the nesting of its environments and braces. Verbatim-like
/// environments are left exactly as they are.
public enum TeXFormatter {
    public static func format(_ text: String, indentUnit: String = "\t") -> String {
        var out: [String] = []
        var depth = 0
        var verbatim: String?
        var blanks = 0
        guard let envRE = try? NSRegularExpression(pattern: #"\\(begin|end)\{([^}]*)\}"#) else { return text }
        for raw in text.components(separatedBy: "\n") {
            if let v = verbatim {
                out.append(raw)
                if raw.contains("\\end{\(v)}") { verbatim = nil; depth = max(0, depth - 1) }
                continue
            }
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.isEmpty {
                blanks += 1
                if blanks <= 2 { out.append("") }
                continue
            }
            blanks = 0
            // Ignore what follows an unescaped %.
            var code = line
            if let r = code.range(of: #"(?<!\\)%.*$"#, options: .regularExpression) { code = String(code[..<r.lowerBound]) }
            let ns = code as NSString
            var opens = 0, closes = 0, leadingCloses = 0
            var seenOther = false
            for m in envRE.matches(in: code, range: NSRange(location: 0, length: ns.length)) {
                let name = ns.substring(with: m.range(at: 2))
                guard name != "document" else { continue }
                if ns.substring(with: m.range(at: 1)) == "begin" {
                    opens += 1
                    seenOther = true
                    if SourceLinter.verbatimEnvironments.contains(name), !ns.substring(from: NSMaxRange(m.range)).contains("\\end{\(name)}") { verbatim = name }
                } else {
                    closes += 1
                    if !seenOther, m.range.location == 0 || ns.substring(to: m.range.location).allSatisfy({ $0 == "}" || $0 == " " }) { leadingCloses += 1 }
                }
            }
            // Braces left open across lines (macro bodies, long arguments).
            var braceOpens = 0, braceCloses = 0, leadingBraces = 0, escaped = false, atStart = true
            for ch in envRE.stringByReplacingMatches(in: code, range: NSRange(location: 0, length: ns.length), withTemplate: "") {
                if escaped { escaped = false; atStart = false; continue }
                if ch == "\\" { escaped = true; continue }
                if ch == "{" { braceOpens += 1; atStart = false }
                else if ch == "}" { braceCloses += 1; if atStart { leadingBraces += 1 } }
                else if ch != " " { atStart = false }
            }
            let level = max(0, depth - leadingCloses - leadingBraces)
            out.append(String(repeating: indentUnit, count: level) + line)
            depth = max(0, depth + opens - closes + braceOpens - braceCloses)
        }
        return out.joined(separator: "\n")
    }
}
