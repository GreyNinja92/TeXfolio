import Foundation

/// Text to insert, with where the selection should land afterwards.
public struct SnippetExpansion: Equatable, Sendable {
    public var text: String
    /// Selection relative to the start of `text`, in UTF-16 units. Nil puts the caret at the end.
    public var selection: NSRange?

    public init(text: String, selection: NSRange?) {
        self.text = text
        self.selection = selection
    }
}

/// TeXShop's snippet syntax, shared by command completion, key bindings, macros and the LaTeX panel:
/// `#SEL#` is replaced by the current selection, `#INS#` marks the caret (a pair marks a selection),
/// and `#RET#` is a line break.
public enum Snippet {
    public static func expand(_ template: String, selection: String = "", indent: String = "") -> SnippetExpansion {
        var s = template.replacingOccurrences(of: "#RET#", with: "\n")
        s = s.replacingOccurrences(of: "#SEL#", with: selection)
        if !indent.isEmpty { s = s.replacingOccurrences(of: "\n", with: "\n" + indent) }
        let ns = s as NSString
        let first = ns.range(of: "#INS#")
        guard first.location != NSNotFound else { return SnippetExpansion(text: s, selection: nil) }
        let afterFirst = ns.replacingCharacters(in: first, with: "") as NSString
        let second = afterFirst.range(of: "#INS#", options: [], range: NSRange(location: first.location, length: afterFirst.length - first.location))
        if second.location == NSNotFound {
            return SnippetExpansion(text: (afterFirst as String).replacingOccurrences(of: "#INS#", with: ""),
                                    selection: NSRange(location: first.location, length: 0))
        }
        let final = (afterFirst.replacingCharacters(in: second, with: "") as String).replacingOccurrences(of: "#INS#", with: "")
        return SnippetExpansion(text: final, selection: NSRange(location: first.location, length: second.location - first.location))
    }

    /// True when the template uses any snippet marker.
    public static func hasMarkers(_ s: String) -> Bool {
        s.contains("#INS#") || s.contains("#SEL#") || s.contains("#RET#")
    }
}

/// One line of `CommandCompletion.txt`: either `abbreviation:=expansion` or just an expansion.
public struct CompletionEntry: Hashable, Sendable {
    public var abbreviation: String?
    public var expansion: String

    /// What the user types to reach this entry.
    public var trigger: String { abbreviation ?? Self.plainPrefix(of: expansion) }

    /// The expansion with snippet markers removed, for showing in a list.
    public var display: String {
        expansion.replacingOccurrences(of: "#INS#", with: "").replacingOccurrences(of: "#RET#", with: " ⏎ ")
            .replacingOccurrences(of: "#SEL#", with: "")
    }

    static func plainPrefix(of expansion: String) -> String {
        if let r = expansion.range(of: "#") { return String(expansion[..<r.lowerBound]) }
        return expansion
    }
}

public struct CompletionDictionary: Sendable {
    public private(set) var entries: [CompletionEntry] = []

    public init(entries: [CompletionEntry] = []) { self.entries = entries }

    /// Parses TeXShop's `CommandCompletion.txt`.
    public init(text: String) {
        var out: [CompletionEntry] = []
        text.enumerateLines { line, _ in
            guard !line.isEmpty, !line.hasPrefix("%") else { return }
            if let r = line.range(of: ":=") {
                let abbr = String(line[..<r.lowerBound])
                let exp = String(line[r.upperBound...])
                if !abbr.isEmpty, !exp.isEmpty { out.append(CompletionEntry(abbreviation: abbr, expansion: exp)) }
            } else {
                out.append(CompletionEntry(abbreviation: nil, expansion: line))
            }
        }
        entries = out
    }

    public mutating func add(_ entry: CompletionEntry) {
        if !entries.contains(entry) { entries.insert(entry, at: 0) }
    }

    /// Entries whose trigger starts with `prefix`, exact abbreviation matches first.
    public func matches(for prefix: String, limit: Int = 60) -> [CompletionEntry] {
        guard !prefix.isEmpty else { return [] }
        var exact: [CompletionEntry] = []
        var rest: [CompletionEntry] = []
        var seen = Set<String>()
        for e in entries {
            let t = e.trigger
            guard t.hasPrefix(prefix) || e.expansion.hasPrefix(prefix) else { continue }
            guard seen.insert(e.expansion).inserted else { continue }
            if e.abbreviation == prefix { exact.append(e) } else { rest.append(e) }
            if exact.count + rest.count >= limit * 4 { break }
        }
        rest.sort { $0.trigger.count < $1.trigger.count }
        return Array((exact + rest).prefix(limit))
    }

    public var serialized: String {
        entries.map { e in e.abbreviation.map { "\($0):=\(e.expansion)" } ?? e.expansion }.joined(separator: "\n") + "\n"
    }

    /// A compact built-in dictionary, used when the user has no `CommandCompletion.txt`.
    public static let builtin: CompletionDictionary = {
        var e: [CompletionEntry] = []
        func env(_ name: String, body: String = "#INS#•#INS#", args: String = "", abbr: String? = nil) {
            let exp = "\\begin{\(name)}\(args)#RET#\(body)#RET#\\end{\(name)}•"
            e.append(CompletionEntry(abbreviation: abbr.map { "b\($0)" }, expansion: exp))
            e.append(CompletionEntry(abbreviation: nil, expansion: "{\(name)}\(args)#RET#\(body)#RET#\\end{\(name)}•"))
        }
        env("itemize", body: "\\item #INS#•#INS#", abbr: "it")
        env("enumerate", body: "\\item #INS#•#INS#", abbr: "en")
        env("description", body: "\\item[#INS#•#INS#] •", abbr: "de")
        env("equation", abbr: "eq"); env("equation*", abbr: "eqs")
        env("align", abbr: "al"); env("align*", abbr: "als")
        env("gather", abbr: "ga"); env("multline", abbr: "ml"); env("split"); env("cases")
        env("figure", body: "\\centering#RET#\\includegraphics[width=#INS#•#INS#\\textwidth]{•}#RET#\\caption{•}#RET#\\label{fig:•}", args: "[htbp]", abbr: "fig")
        env("table", body: "\\centering#RET#\\caption{#INS#•#INS#}#RET#\\label{tab:•}#RET#\\begin{tabular}{•}#RET#•#RET#\\end{tabular}", args: "[htbp]", abbr: "tab")
        env("tabular", args: "{#INS#•#INS#}", abbr: "tabu")
        env("center", abbr: "ce"); env("quote"); env("quotation"); env("verbatim", abbr: "ve"); env("abstract", abbr: "abs")
        env("minipage", args: "{#INS#•#INS#\\textwidth}", abbr: "mp")
        env("theorem", abbr: "thm"); env("lemma", abbr: "lem"); env("proof", abbr: "pr"); env("definition", abbr: "def")
        env("corollary"); env("proposition"); env("remark"); env("example")
        env("frame", body: "\\frametitle{#INS#•#INS#}#RET#•", abbr: "fr")
        env("pmatrix"); env("bmatrix"); env("vmatrix"); env("matrix"); env("array", args: "{#INS#•#INS#}")
        env("tikzpicture", abbr: "tikz"); env("lstlisting"); env("thebibliography", args: "{#INS#99#INS#}")
        env("document")

        for (cmd, abbr) in [("section", "sec"), ("subsection", "ssec"), ("subsubsection", "sssec"), ("chapter", "ch"),
                            ("paragraph", "par"), ("part", nil)] as [(String, String?)] {
            e.append(CompletionEntry(abbreviation: abbr.map { "\\\($0)" }, expansion: "\\\(cmd){#INS#•#INS#}"))
            e.append(CompletionEntry(abbreviation: nil, expansion: "\\\(cmd)*{#INS#•#INS#}"))
        }
        for (cmd, abbr) in [("textbf", "tbf"), ("textit", "tit"), ("texttt", "ttt"), ("textsc", "tsc"), ("textsf", "tsf"),
                            ("textrm", "trm"), ("emph", "em"), ("underline", "ul"), ("mathbf", "mbf"), ("mathrm", "mrm"),
                            ("mathcal", "mcal"), ("mathbb", "mbb"), ("mathit", "mit"), ("mathsf", "msf"), ("mathtt", "mtt"),
                            ("mathfrak", "mfr"), ("boldsymbol", "bs"), ("text", nil), ("footnote", "fn"), ("label", nil),
                            ("ref", nil), ("eqref", nil), ("pageref", nil), ("cite", nil), ("citep", nil), ("citet", nil),
                            ("caption", nil), ("title", nil), ("author", nil), ("date", nil), ("input", nil), ("include", nil),
                            ("usepackage", "up"), ("documentclass", "dc"), ("bibliography", nil), ("bibliographystyle", nil),
                            ("sqrt", nil), ("overline", nil), ("hat", nil), ("tilde", nil), ("bar", nil), ("vec", nil),
                            ("dot", nil), ("ddot", nil), ("widehat", nil), ("widetilde", nil), ("vspace", nil), ("hspace", nil),
                            ("item", nil), ("url", nil), ("index", nil), ("pagestyle", nil), ("emph", nil), ("mbox", nil),
                            ("addbibresource", nil), ("includeonly", nil), ("newpage", nil), ("frametitle", nil)] as [(String, String?)] {
            let needsArg = !["item", "newpage"].contains(cmd)
            e.append(CompletionEntry(abbreviation: abbr.map { "\\\($0)" }, expansion: needsArg ? "\\\(cmd){#INS#•#INS#}" : "\\\(cmd) "))
        }
        e.append(CompletionEntry(abbreviation: "\\fr", expansion: "\\frac{#INS#•#INS#}{•}"))
        e.append(CompletionEntry(abbreviation: nil, expansion: "\\frac{#INS#•#INS#}{•}"))
        e.append(CompletionEntry(abbreviation: nil, expansion: "\\dfrac{#INS#•#INS#}{•}"))
        e.append(CompletionEntry(abbreviation: nil, expansion: "\\binom{#INS#•#INS#}{•}"))
        e.append(CompletionEntry(abbreviation: "\\ig", expansion: "\\includegraphics[width=#INS#•#INS#\\textwidth]{•}"))
        e.append(CompletionEntry(abbreviation: nil, expansion: "\\includegraphics[#INS#•#INS#]{•}"))
        e.append(CompletionEntry(abbreviation: nil, expansion: "\\href{#INS#•#INS#}{•}"))
        e.append(CompletionEntry(abbreviation: nil, expansion: "\\newcommand{\\#INS#•#INS#}[•]{•}"))
        e.append(CompletionEntry(abbreviation: nil, expansion: "\\renewcommand{\\#INS#•#INS#}{•}"))
        e.append(CompletionEntry(abbreviation: nil, expansion: "\\newenvironment{#INS#•#INS#}{•}{•}"))
        e.append(CompletionEntry(abbreviation: nil, expansion: "\\newtheorem{#INS#•#INS#}{•}"))
        e.append(CompletionEntry(abbreviation: nil, expansion: "\\setlength{\\#INS#•#INS#}{•}"))
        e.append(CompletionEntry(abbreviation: nil, expansion: "\\left(#INS#•#INS#\\right)"))
        e.append(CompletionEntry(abbreviation: nil, expansion: "\\left[#INS#•#INS#\\right]"))
        e.append(CompletionEntry(abbreviation: nil, expansion: "\\left\\{#INS#•#INS#\\right\\}"))
        e.append(CompletionEntry(abbreviation: nil, expansion: "\\sum_{#INS#•#INS#}^{•}"))
        e.append(CompletionEntry(abbreviation: nil, expansion: "\\int_{#INS#•#INS#}^{•}"))
        e.append(CompletionEntry(abbreviation: nil, expansion: "\\prod_{#INS#•#INS#}^{•}"))
        e.append(CompletionEntry(abbreviation: nil, expansion: "\\lim_{#INS#•#INS# \\to •}"))
        e.append(CompletionEntry(abbreviation: nil, expansion: "\\begin{#INS#•#INS#}#RET#•#RET#\\end{•}"))

        let greek = ["alpha", "beta", "gamma", "delta", "epsilon", "varepsilon", "zeta", "eta", "theta", "vartheta", "iota",
                     "kappa", "lambda", "mu", "nu", "xi", "pi", "varpi", "rho", "varrho", "sigma", "varsigma", "tau", "upsilon",
                     "phi", "varphi", "chi", "psi", "omega", "Gamma", "Delta", "Theta", "Lambda", "Xi", "Pi", "Sigma",
                     "Upsilon", "Phi", "Psi", "Omega"]
        let plain = ["infty", "partial", "nabla", "forall", "exists", "emptyset", "in", "notin", "subset", "subseteq", "supset",
                     "supseteq", "cup", "cap", "setminus", "times", "cdot", "cdots", "ldots", "ddots", "vdots", "pm", "mp",
                     "leq", "geq", "neq", "approx", "equiv", "sim", "simeq", "cong", "propto", "ll", "gg", "to", "rightarrow",
                     "leftarrow", "Rightarrow", "Leftarrow", "leftrightarrow", "Leftrightarrow", "mapsto", "implies", "iff",
                     "langle", "rangle", "lfloor", "rfloor", "lceil", "rceil", "quad", "qquad", "maketitle", "tableofcontents",
                     "listoffigures", "listoftables", "printbibliography", "appendix", "centering", "noindent", "newline",
                     "linebreak", "pagebreak", "clearpage", "cleardoublepage", "hline", "toprule", "midrule", "bottomrule",
                     "textwidth", "linewidth", "textheight", "columnwidth", "paperwidth", "bigskip", "medskip", "smallskip",
                     "hfill", "vfill", "today", "LaTeX", "TeX", "ldots", "sin", "cos", "tan", "log", "ln", "exp", "max", "min",
                     "sup", "inf", "det", "dim", "ker", "displaystyle", "textstyle", "scriptstyle", "footnotesize", "small",
                     "large", "Large", "LARGE", "huge", "Huge", "normalsize", "tiny", "scriptsize", "bfseries", "itshape",
                     "ttfamily", "sffamily", "rmfamily", "scshape", "mathbb", "oplus", "otimes", "wedge", "vee", "neg",
                     "perp", "parallel", "angle", "hbar", "ell", "Re", "Im", "aleph", "prime", "circ", "bullet", "star", "dagger"]
        for name in greek + plain { e.append(CompletionEntry(abbreviation: nil, expansion: "\\\(name)")) }
        return CompletionDictionary(entries: e)
    }()
}

/// Helpers for the editor's TeX-aware editing commands.
public enum TeXEditing {
    /// The innermost environment still open before `location`, for "Close Current Environment".
    public static func openEnvironment(in text: NSString, before location: Int) -> String? {
        guard let re = try? NSRegularExpression(pattern: #"(?<!\\)%.*$|\\(begin|end)\s*\{([^}\n]*)\}"#, options: [.anchorsMatchLines]) else { return nil }
        var stack: [String] = []
        re.enumerateMatches(in: text as String, range: NSRange(location: 0, length: min(location, text.length))) { m, _, _ in
            guard let m, m.range(at: 1).location != NSNotFound else { return }
            let kind = text.substring(with: m.range(at: 1))
            let name = text.substring(with: m.range(at: 2))
            if kind == "begin" {
                stack.append(name)
            } else if let idx = stack.lastIndex(of: name) {
                stack.removeSubrange(idx...)
            }
        }
        return stack.last
    }

    /// Location of the next • mark at or after `location`, with the length to select
    /// (a mark followed by `‹hint›` selects the hint too).
    public static func nextMark(in text: NSString, from location: Int, backwards: Bool = false) -> NSRange? {
        let options: NSString.CompareOptions = backwards ? [.backwards] : []
        let search = backwards ? NSRange(location: 0, length: min(location, text.length))
            : NSRange(location: min(location, text.length), length: text.length - min(location, text.length))
        let r = text.range(of: "•", options: options, range: search)
        guard r.location != NSNotFound else { return nil }
        var end = NSMaxRange(r)
        if end < text.length, text.character(at: end) == 0x2039 {
            let close = text.range(of: "›", options: [], range: NSRange(location: end, length: min(text.length - end, 200)))
            if close.location != NSNotFound { end = NSMaxRange(close) }
        }
        return NSRange(location: r.location, length: end - r.location)
    }

    /// Toggles `%` comments on every line touched by `range`. Returns the replacement for the
    /// covered line range.
    public static func comment(_ text: NSString, lines range: NSRange, uncomment: Bool) -> (range: NSRange, replacement: String) {
        let lineRange = text.lineRange(for: range)
        let block = text.substring(with: lineRange)
        var lines = block.components(separatedBy: "\n")
        let trailingNewline = block.hasSuffix("\n")
        if trailingNewline { lines.removeLast() }
        let out = lines.map { line -> String in
            if uncomment {
                guard let idx = line.firstIndex(where: { $0 != " " && $0 != "\t" }), line[idx] == "%" else { return line }
                var l = line
                l.remove(at: idx)
                // Remove one space after the % if we added it.
                if idx < l.endIndex, l[idx] == " ", !l[idx...].hasPrefix(" !") { l.remove(at: idx) }
                return l
            }
            return line.isEmpty ? "%" : "% " + line
        }
        return (lineRange, out.joined(separator: "\n") + (trailingNewline ? "\n" : ""))
    }

    /// Indents or unindents every line touched by `range` by one `unit`.
    public static func indent(_ text: NSString, lines range: NSRange, unit: String, outdent: Bool) -> (range: NSRange, replacement: String) {
        let lineRange = text.lineRange(for: range)
        let block = text.substring(with: lineRange)
        var lines = block.components(separatedBy: "\n")
        let trailingNewline = block.hasSuffix("\n")
        if trailingNewline { lines.removeLast() }
        let out = lines.map { line -> String in
            if !outdent { return line.isEmpty ? line : unit + line }
            if line.hasPrefix("\t") { return String(line.dropFirst()) }
            var n = 0
            for ch in line where ch == " " && n < unit.count { n += 1; if n == unit.count { break } }
            let leading = line.prefix { $0 == " " }.count
            return String(line.dropFirst(min(leading, max(unit.count, 1))))
        }
        return (lineRange, out.joined(separator: "\n") + (trailingNewline ? "\n" : ""))
    }

    /// Re-flows `text` so no line is longer than `width` (TeXShop's Hard Wrap). Blank lines,
    /// comment lines and lines that begin with a command keep their breaks.
    public static func hardWrap(_ text: String, width: Int) -> String {
        var out: [String] = []
        var paragraph: [String] = []
        func flush() {
            guard !paragraph.isEmpty else { return }
            let indent = String(paragraph[0].prefix { $0 == " " || $0 == "\t" })
            var line = indent
            for word in paragraph.joined(separator: " ").split(separator: " ", omittingEmptySubsequences: true) {
                if line.count > indent.count, line.count + 1 + word.count > width {
                    out.append(line)
                    line = indent + word
                } else {
                    line += (line.count > indent.count ? " " : "") + word
                }
            }
            out.append(line)
            paragraph.removeAll()
        }
        for raw in text.components(separatedBy: "\n") {
            let t = raw.trimmingCharacters(in: .whitespaces)
            if t.isEmpty || t.hasPrefix("%") || t.hasPrefix("\\begin") || t.hasPrefix("\\end") || t.hasPrefix("\\item") || t.hasPrefix("\\[") || t.hasPrefix("\\]") {
                flush()
                if t.hasPrefix("\\item") { paragraph.append(raw) } else { out.append(raw) }
            } else {
                paragraph.append(raw)
            }
        }
        flush()
        return out.joined(separator: "\n")
    }
}

/// TeXShop's Matrix Panel: builds matrix and table source.
public enum MatrixBuilder {
    public enum Style: String, CaseIterable, Sendable, Identifiable {
        case matrix, pmatrix, bmatrix, Bmatrix, vmatrix, Vmatrix, array, tabular, booktabs
        public var id: String { rawValue }
        public var label: String {
            switch self {
            case .matrix: "Plain matrix"
            case .pmatrix: "( ) Parentheses"
            case .bmatrix: "[ ] Brackets"
            case .Bmatrix: "{ } Braces"
            case .vmatrix: "| | Determinant"
            case .Vmatrix: "‖ ‖ Norm"
            case .array: "Array"
            case .tabular: "Table with rules"
            case .booktabs: "Table (booktabs)"
            }
        }
        public var isTable: Bool { self == .tabular || self == .booktabs }
    }

    public static func source(cells: [[String]], style: Style, alignment: Character = "c", headerRow: Bool = false) -> String {
        let rows = cells.count
        let cols = cells.first?.count ?? 0
        guard rows > 0, cols > 0 else { return "" }
        func row(_ r: [String]) -> String { r.map { $0.isEmpty ? " " : $0 }.joined(separator: " & ") }
        let spec = String(repeating: String(alignment), count: cols)
        var lines: [String] = []
        switch style {
        case .matrix, .pmatrix, .bmatrix, .Bmatrix, .vmatrix, .Vmatrix:
            lines.append("\\begin{\(style.rawValue)}")
            for (i, r) in cells.enumerated() { lines.append("  " + row(r) + (i < rows - 1 ? " \\\\" : "")) }
            lines.append("\\end{\(style.rawValue)}")
        case .array:
            lines.append("\\begin{array}{\(spec)}")
            for (i, r) in cells.enumerated() { lines.append("  " + row(r) + (i < rows - 1 ? " \\\\" : "")) }
            lines.append("\\end{array}")
        case .tabular:
            lines.append("\\begin{tabular}{|" + spec.map { "\($0)|" }.joined() + "}")
            lines.append("  \\hline")
            for r in cells { lines.append("  " + row(r) + " \\\\ \\hline") }
            lines.append("\\end{tabular}")
        case .booktabs:
            lines.append("\\begin{tabular}{\(spec)}")
            lines.append("  \\toprule")
            for (i, r) in cells.enumerated() {
                lines.append("  " + row(r) + " \\\\")
                if headerRow, i == 0 { lines.append("  \\midrule") }
            }
            lines.append("  \\bottomrule")
            lines.append("\\end{tabular}")
        }
        return lines.joined(separator: "\n")
    }
}
