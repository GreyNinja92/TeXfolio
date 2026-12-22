import Foundation

/// A node in the Macros menu. The on-disk format is TeXShop's `Macros_Latex.plist`:
/// a tree of dictionaries with `name`, `content`, `key` and `submenu`.
public struct MacroNode: Identifiable, Hashable, Sendable {
    public var id = UUID()
    public var name: String
    public var content: String
    /// TeXShop's shortcut encoding, e.g. `R+ShiftKey` or `t+ControlKey+OptionKey`.
    public var key: String
    public var children: [MacroNode]?

    public init(name: String, content: String = "", key: String = "", children: [MacroNode]? = nil) {
        self.name = name
        self.content = content
        self.key = key
        self.children = children
    }

    public var isSeparator: Bool { children == nil && content.isEmpty && (name == "Separator" || name == "-") }
    public var isGroup: Bool { children != nil }

    public enum Action: Equatable, Sendable {
        case insert          // text with #SEL# / #INS#
        case appleScript     // --AppleScript …
        case shellScript     // #!/bin/…
    }

    public var action: Action {
        let head = content.prefix(40).lowercased().replacingOccurrences(of: " ", with: "")
        if head.hasPrefix("--applescript") { return .appleScript }
        if head.hasPrefix("#!") { return .shellScript }
        return .insert
    }

    /// AppleScript macros that drive TeXShop itself can't run here.
    public var targetsTeXShop: Bool {
        action == .appleScript && content.range(of: #"tell\s+application\s+"TeXShop""#, options: .regularExpression) != nil
    }

    /// The shortcut as a key character and modifier names.
    public var shortcut: (key: Character, shift: Bool, option: Bool, control: Bool)? {
        let parts = key.split(separator: "+").map(String.init)
        guard let first = parts.first, let ch = first.first, first.count == 1 else { return nil }
        return (Character(ch.lowercased()), parts.contains("ShiftKey") || ch.isUppercase, parts.contains("OptionKey"), parts.contains("ControlKey"))
    }
}

public enum MacroStore {
    public static func load(_ url: URL) -> [MacroNode]? {
        guard let data = try? Data(contentsOf: url),
              let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] else { return nil }
        return decode(plist).children
    }

    static func decode(_ dict: [String: Any]) -> MacroNode {
        let sub = (dict["submenu"] as? [[String: Any]])?.map(decode)
        return MacroNode(name: dict["name"] as? String ?? "", content: dict["content"] as? String ?? "",
                         key: dict["key"] as? String ?? "", children: sub)
    }

    static func encode(_ node: MacroNode) -> [String: Any] {
        var d: [String: Any] = ["name": node.name, "content": node.content, "key": node.key]
        if let c = node.children { d["submenu"] = c.map(encode) }
        return d
    }

    public static func save(_ nodes: [MacroNode], to url: URL) throws {
        let root = encode(MacroNode(name: "ROOT", children: nodes))
        let data = try PropertyListSerialization.data(fromPropertyList: root, format: .xml, options: 0)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: url, options: .atomic)
    }

    /// The default Macros menu.
    public static let builtin: [MacroNode] = {
        func m(_ name: String, _ content: String, key: String = "") -> MacroNode { MacroNode(name: name, content: content, key: key) }
        func g(_ name: String, _ children: [MacroNode]) -> MacroNode { MacroNode(name: name, children: children) }
        let sep = MacroNode(name: "Separator")
        func env(_ n: String, _ body: String = "#SEL##INS#") -> MacroNode { m(n, "\\begin{\(n)}\n\(body)\n\\end{\(n)}\n") }
        return [
            g("Directives", [
                m("Typesetting Program", "% !TEX TS-program = #INS#pdflatex#INS#\n"),
                m("Root File", "% !TEX root = #INS#../main.tex#INS#\n"),
                m("Encoding", "% !TEX encoding = UTF-8 Unicode\n"),
                m("Spell Check Language", "% !TEX spellcheck = #INS#en_GB#INS#\n"),
                m("Bibliography Program", "% !BIB TS-program = #INS#biber#INS#\n"),
                m("Engine Parameter", "% !TEX parameter = #INS#--shell-escape#INS#\n"),
                m("Outline Tag", "%:#INS#Tag#INS#\n"),
            ]),
            g("Headings", [
                m("Part", "\\part{#SEL##INS#}\n"), m("Chapter", "\\chapter{#SEL##INS#}\n"),
                m("Section", "\\section{#SEL##INS#}\n", key: "1+ControlKey"),
                m("Subsection", "\\subsection{#SEL##INS#}\n", key: "2+ControlKey"),
                m("Subsubsection", "\\subsubsection{#SEL##INS#}\n", key: "3+ControlKey"),
                m("Paragraph", "\\paragraph{#SEL##INS#}\n"),
                sep,
                m("Title Block", "\\title{#INS#Title#INS#}\n\\author{}\n\\date{\\today}\n\\maketitle\n"),
                m("Table of Contents", "\\tableofcontents\n"),
                m("Appendix", "\\appendix\n"),
            ]),
            g("Text Styles", [
                m("Bold", "\\textbf{#SEL##INS#}", key: "b+ControlKey"),
                m("Italic", "\\textit{#SEL##INS#}", key: "i+ControlKey"),
                m("Emphasis", "\\emph{#SEL##INS#}", key: "e+ControlKey"),
                m("Typewriter", "\\texttt{#SEL##INS#}", key: "t+ControlKey+OptionKey"),
                m("Small Caps", "\\textsc{#SEL##INS#}"),
                m("Sans Serif", "\\textsf{#SEL##INS#}"),
                m("Underline", "\\underline{#SEL##INS#}"),
                sep,
                m("Footnote", "\\footnote{#SEL##INS#}"),
                m("Margin Note", "\\marginpar{#SEL##INS#}"),
                m("Verbatim", "\\verb|#SEL##INS#|"),
                sep,
                g("Size", ["tiny", "scriptsize", "footnotesize", "small", "normalsize", "large", "Large", "LARGE", "huge", "Huge"].map { m($0, "{\\\($0) #SEL##INS#}") }),
            ]),
            g("Lists", [
                m("Itemize", "\\begin{itemize}\n\t\\item #SEL##INS#\n\\end{itemize}\n"),
                m("Enumerate", "\\begin{enumerate}\n\t\\item #SEL##INS#\n\\end{enumerate}\n"),
                m("Description", "\\begin{description}\n\t\\item[#INS#] \n\\end{description}\n"),
                m("Item", "\\item #INS#"),
            ]),
            g("Environments", [
                env("center"), env("quote"), env("quotation"), env("verbatim"), env("abstract"), env("flushleft"), env("flushright"),
                sep,
                env("theorem"), env("lemma"), env("proposition"), env("corollary"), env("definition"), env("proof"), env("remark"), env("example"),
                sep,
                m("Minipage", "\\begin{minipage}{#INS#0.5#INS#\\textwidth}\n#SEL#\n\\end{minipage}\n"),
                m("Beamer Frame", "\\begin{frame}{#INS#Title#INS#}\n#SEL#\n\\end{frame}\n"),
                m("Columns", "\\begin{columns}\n\t\\begin{column}{0.5\\textwidth}\n\t\t#SEL##INS#\n\t\\end{column}\n\t\\begin{column}{0.5\\textwidth}\n\t\t\n\t\\end{column}\n\\end{columns}\n"),
            ]),
            g("Math", [
                m("Inline Math", "\\(#SEL##INS#\\)", key: "m+ControlKey"),
                m("Display Math", "\\[\n\t#SEL##INS#\n\\]\n", key: "M+ControlKey"),
                env("equation"), env("equation*"), env("align"), env("align*"), env("gather"), env("multline"),
                m("Cases", "\\begin{cases}\n\t#INS# & \\text{if } \\\\\n\t & \\text{otherwise}\n\\end{cases}"),
                sep,
                m("Fraction", "\\frac{#SEL##INS#}{}"), m("Square Root", "\\sqrt{#SEL##INS#}"),
                m("Sum", "\\sum_{#INS#i=1#INS#}^{n}"), m("Integral", "\\int_{#INS#a#INS#}^{b}"),
                m("Limit", "\\lim_{#INS#n \\to \\infty#INS#}"), m("Product", "\\prod_{#INS#i=1#INS#}^{n}"),
                m("Left/Right ( )", "\\left( #SEL##INS# \\right)"), m("Left/Right [ ]", "\\left[ #SEL##INS# \\right]"),
                m("Left/Right { }", "\\left\\{ #SEL##INS# \\right\\}"),
                sep,
                g("Math Fonts", ["mathbf", "mathrm", "mathit", "mathcal", "mathbb", "mathfrak", "mathsf", "mathtt", "boldsymbol"].map { m($0, "\\\($0){#SEL##INS#}") }),
                g("Accents", ["hat", "bar", "tilde", "vec", "dot", "ddot", "widehat", "widetilde", "overline", "underline", "overbrace", "underbrace"].map { m($0, "\\\($0){#SEL##INS#}") }),
            ]),
            g("Figures & Tables", [
                m("Figure", "\\begin{figure}[htbp]\n\t\\centering\n\t\\includegraphics[width=0.8\\textwidth]{#INS#file#INS#}\n\t\\caption{}\n\t\\label{fig:}\n\\end{figure}\n"),
                m("Two Figures Side by Side", "\\begin{figure}[htbp]\n\t\\centering\n\t\\begin{minipage}{0.48\\textwidth}\n\t\t\\centering\n\t\t\\includegraphics[width=\\textwidth]{#INS#left#INS#}\n\t\t\\caption{}\n\t\\end{minipage}\\hfill\n\t\\begin{minipage}{0.48\\textwidth}\n\t\t\\centering\n\t\t\\includegraphics[width=\\textwidth]{right}\n\t\t\\caption{}\n\t\\end{minipage}\n\\end{figure}\n"),
                m("Include Graphics", "\\includegraphics[width=#INS#0.8#INS#\\textwidth]{#SEL#}"),
                sep,
                m("Table", "\\begin{table}[htbp]\n\t\\centering\n\t\\caption{#INS#Caption#INS#}\n\t\\label{tab:}\n\t\\begin{tabular}{lcr}\n\t\t\\hline\n\t\t & & \\\\\n\t\t\\hline\n\t\\end{tabular}\n\\end{table}\n"),
                m("Tabular", "\\begin{tabular}{#INS#lcr#INS#}\n\t & & \\\\\n\\end{tabular}\n"),
            ]),
            g("References", [
                m("Label", "\\label{#SEL##INS#}", key: "l+ControlKey"),
                m("Reference", "\\ref{#SEL##INS#}", key: "r+ControlKey"),
                m("Equation Reference", "\\eqref{#SEL##INS#}"),
                m("Page Reference", "\\pageref{#SEL##INS#}"),
                m("Citation", "\\cite{#SEL##INS#}", key: "c+ControlKey"),
                m("Hyperlink", "\\href{#INS#https://#INS#}{#SEL#}"),
                m("URL", "\\url{#SEL##INS#}"),
                sep,
                m("Bibliography (BibTeX)", "\\bibliographystyle{#INS#plain#INS#}\n\\bibliography{references}\n"),
                m("Bibliography (biblatex)", "\\printbibliography\n"),
                m("Index Entry", "\\index{#SEL##INS#}"),
            ]),
            g("Packages", [
                m("usepackage", "\\usepackage{#SEL##INS#}\n"),
                m("AMS Math", "\\usepackage{amsmath,amssymb,amsthm}\n"),
                m("Graphics", "\\usepackage{graphicx}\n"),
                m("Hyperref", "\\usepackage[colorlinks=true]{hyperref}\n"),
                m("Geometry", "\\usepackage[margin=#INS#1in#INS#]{geometry}\n"),
                m("Booktabs", "\\usepackage{booktabs}\n"),
                m("TikZ", "\\usepackage{tikz}\n"),
                m("biblatex", "\\usepackage[backend=biber,style=#INS#authoryear#INS#]{biblatex}\n\\addbibresource{references.bib}\n"),
                m("Listings", "\\usepackage{listings}\n"),
                m("fontspec (XeLaTeX/LuaLaTeX)", "\\usepackage{fontspec}\n\\setmainfont{#INS#Latin Modern Roman#INS#}\n"),
            ]),
            sep,
            m("Today’s Date", "\\today"),
            m("New Command", "\\newcommand{\\#INS#name#INS#}[1]{}\n"),
            m("Insert File…", "\\input{#SEL##INS#}\n"),
        ]
    }()
}

/// One page of the LaTeX Panel: symbols shown as glyphs, inserted as commands.
public struct SymbolGroup: Identifiable, Sendable {
    public struct Symbol: Identifiable, Hashable, Sendable {
        public var id: String { latex }
        public var glyph: String
        public var latex: String
    }

    public var id: String { name }
    public var name: String
    public var systemImage: String
    public var symbols: [Symbol]

    static func make(_ name: String, _ image: String, _ pairs: [(String, String)]) -> SymbolGroup {
        SymbolGroup(name: name, systemImage: image, symbols: pairs.map { Symbol(glyph: $0.0, latex: $0.1) })
    }

    public static let all: [SymbolGroup] = [
        make("Greek", "character", [
            ("α", "\\alpha"), ("β", "\\beta"), ("γ", "\\gamma"), ("δ", "\\delta"), ("ϵ", "\\epsilon"), ("ε", "\\varepsilon"),
            ("ζ", "\\zeta"), ("η", "\\eta"), ("θ", "\\theta"), ("ϑ", "\\vartheta"), ("ι", "\\iota"), ("κ", "\\kappa"),
            ("λ", "\\lambda"), ("μ", "\\mu"), ("ν", "\\nu"), ("ξ", "\\xi"), ("π", "\\pi"), ("ϖ", "\\varpi"), ("ρ", "\\rho"),
            ("ϱ", "\\varrho"), ("σ", "\\sigma"), ("ς", "\\varsigma"), ("τ", "\\tau"), ("υ", "\\upsilon"), ("ϕ", "\\phi"),
            ("φ", "\\varphi"), ("χ", "\\chi"), ("ψ", "\\psi"), ("ω", "\\omega"), ("Γ", "\\Gamma"), ("Δ", "\\Delta"),
            ("Θ", "\\Theta"), ("Λ", "\\Lambda"), ("Ξ", "\\Xi"), ("Π", "\\Pi"), ("Σ", "\\Sigma"), ("Υ", "\\Upsilon"),
            ("Φ", "\\Phi"), ("Ψ", "\\Psi"), ("Ω", "\\Omega"),
        ]),
        make("Operators", "plus.forwardslash.minus", [
            ("±", "\\pm"), ("∓", "\\mp"), ("×", "\\times"), ("÷", "\\div"), ("·", "\\cdot"), ("∗", "\\ast"), ("⋆", "\\star"),
            ("∘", "\\circ"), ("∙", "\\bullet"), ("⊕", "\\oplus"), ("⊖", "\\ominus"), ("⊗", "\\otimes"), ("⊘", "\\oslash"),
            ("⊙", "\\odot"), ("∩", "\\cap"), ("∪", "\\cup"), ("⊎", "\\uplus"), ("⊓", "\\sqcap"), ("⊔", "\\sqcup"),
            ("∧", "\\wedge"), ("∨", "\\vee"), ("∖", "\\setminus"), ("≀", "\\wr"), ("†", "\\dagger"), ("‡", "\\ddagger"),
            ("∑", "\\sum"), ("∏", "\\prod"), ("∐", "\\coprod"), ("∫", "\\int"), ("∬", "\\iint"), ("∭", "\\iiint"),
            ("∮", "\\oint"), ("⋂", "\\bigcap"), ("⋃", "\\bigcup"), ("⨁", "\\bigoplus"), ("⨂", "\\bigotimes"),
            ("⋀", "\\bigwedge"), ("⋁", "\\bigvee"), ("√", "\\sqrt{#SEL##INS#}"), ("∂", "\\partial"), ("∇", "\\nabla"),
        ]),
        make("Relations", "equal", [
            ("≤", "\\leq"), ("≥", "\\geq"), ("≠", "\\neq"), ("≡", "\\equiv"), ("≈", "\\approx"), ("∼", "\\sim"),
            ("≃", "\\simeq"), ("≅", "\\cong"), ("∝", "\\propto"), ("≪", "\\ll"), ("≫", "\\gg"), ("≺", "\\prec"),
            ("≻", "\\succ"), ("⪯", "\\preceq"), ("⪰", "\\succeq"), ("⊂", "\\subset"), ("⊃", "\\supset"), ("⊆", "\\subseteq"),
            ("⊇", "\\supseteq"), ("⊄", "\\not\\subset"), ("∈", "\\in"), ("∉", "\\notin"), ("∋", "\\ni"), ("⊢", "\\vdash"),
            ("⊣", "\\dashv"), ("⊨", "\\models"), ("⊥", "\\perp"), ("∥", "\\parallel"), ("∣", "\\mid"), ("∤", "\\nmid"),
            ("≐", "\\doteq"), ("≍", "\\asymp"), ("⋈", "\\bowtie"), ("≜", "\\triangleq"),
        ]),
        make("Arrows", "arrow.right", [
            ("←", "\\leftarrow"), ("→", "\\rightarrow"), ("↔", "\\leftrightarrow"), ("⇐", "\\Leftarrow"), ("⇒", "\\Rightarrow"),
            ("⇔", "\\Leftrightarrow"), ("⟵", "\\longleftarrow"), ("⟶", "\\longrightarrow"), ("⟷", "\\longleftrightarrow"),
            ("⟸", "\\Longleftarrow"), ("⟹", "\\Longrightarrow"), ("⟺", "\\Longleftrightarrow"), ("↦", "\\mapsto"),
            ("⟼", "\\longmapsto"), ("↑", "\\uparrow"), ("↓", "\\downarrow"), ("↕", "\\updownarrow"), ("⇑", "\\Uparrow"),
            ("⇓", "\\Downarrow"), ("⇕", "\\Updownarrow"), ("↗", "\\nearrow"), ("↘", "\\searrow"), ("↙", "\\swarrow"),
            ("↖", "\\nwarrow"), ("↩", "\\hookleftarrow"), ("↪", "\\hookrightarrow"), ("↼", "\\leftharpoonup"),
            ("⇀", "\\rightharpoonup"), ("⇌", "\\rightleftharpoons"), ("↝", "\\leadsto"),
        ]),
        make("Symbols", "infinity", [
            ("∞", "\\infty"), ("∀", "\\forall"), ("∃", "\\exists"), ("∄", "\\nexists"), ("∅", "\\emptyset"), ("¬", "\\neg"),
            ("ℵ", "\\aleph"), ("ℏ", "\\hbar"), ("ℓ", "\\ell"), ("℘", "\\wp"), ("ℜ", "\\Re"), ("ℑ", "\\Im"), ("′", "\\prime"),
            ("∠", "\\angle"), ("△", "\\triangle"), ("□", "\\square"), ("◇", "\\diamond"), ("♠", "\\spadesuit"),
            ("♡", "\\heartsuit"), ("♢", "\\diamondsuit"), ("♣", "\\clubsuit"), ("♭", "\\flat"), ("♮", "\\natural"),
            ("♯", "\\sharp"), ("…", "\\ldots"), ("⋯", "\\cdots"), ("⋮", "\\vdots"), ("⋱", "\\ddots"), ("∴", "\\therefore"),
            ("∵", "\\because"), ("ℕ", "\\mathbb{N}"), ("ℤ", "\\mathbb{Z}"), ("ℚ", "\\mathbb{Q}"), ("ℝ", "\\mathbb{R}"),
            ("ℂ", "\\mathbb{C}"), ("§", "\\S"), ("¶", "\\P"), ("©", "\\copyright"), ("£", "\\pounds"), ("€", "\\euro"),
        ]),
        make("Delimiters", "parentheses", [
            ("( )", "\\left( #SEL##INS# \\right)"), ("[ ]", "\\left[ #SEL##INS# \\right]"), ("{ }", "\\left\\{ #SEL##INS# \\right\\}"),
            ("⟨ ⟩", "\\langle #SEL##INS# \\rangle"), ("| |", "\\left| #SEL##INS# \\right|"), ("‖ ‖", "\\left\\| #SEL##INS# \\right\\|"),
            ("⌊ ⌋", "\\lfloor #SEL##INS# \\rfloor"), ("⌈ ⌉", "\\lceil #SEL##INS# \\rceil"), ("⟨", "\\langle"), ("⟩", "\\rangle"),
            ("⌊", "\\lfloor"), ("⌋", "\\rfloor"), ("⌈", "\\lceil"), ("⌉", "\\rceil"), ("‖", "\\|"), ("\\", "\\backslash"),
        ]),
        make("Functions", "function", [
            ("sin", "\\sin"), ("cos", "\\cos"), ("tan", "\\tan"), ("cot", "\\cot"), ("sec", "\\sec"), ("csc", "\\csc"),
            ("arcsin", "\\arcsin"), ("arccos", "\\arccos"), ("arctan", "\\arctan"), ("sinh", "\\sinh"), ("cosh", "\\cosh"),
            ("tanh", "\\tanh"), ("log", "\\log"), ("ln", "\\ln"), ("exp", "\\exp"), ("lim", "\\lim_{#INS#}"), ("sup", "\\sup"),
            ("inf", "\\inf"), ("max", "\\max"), ("min", "\\min"), ("det", "\\det"), ("dim", "\\dim"), ("ker", "\\ker"),
            ("gcd", "\\gcd"), ("deg", "\\deg"), ("arg", "\\arg"), ("Pr", "\\Pr"), ("mod", "\\bmod"),
            ("a/b", "\\frac{#SEL##INS#}{}"), ("xⁿ", "^{#SEL##INS#}"), ("xₙ", "_{#SEL##INS#}"), ("ⁿ√x", "\\sqrt[#INS#]{#SEL#}"),
        ]),
        make("Typeface", "textformat", [
            ("Bold", "\\textbf{#SEL##INS#}"), ("Italic", "\\textit{#SEL##INS#}"), ("Emph", "\\emph{#SEL##INS#}"),
            ("Mono", "\\texttt{#SEL##INS#}"), ("Sᴄ", "\\textsc{#SEL##INS#}"), ("Sans", "\\textsf{#SEL##INS#}"),
            ("𝐀", "\\mathbf{#SEL##INS#}"), ("𝒜", "\\mathcal{#SEL##INS#}"), ("𝔸", "\\mathbb{#SEL##INS#}"),
            ("𝔄", "\\mathfrak{#SEL##INS#}"), ("A", "\\mathrm{#SEL##INS#}"), ("x̂", "\\hat{#SEL##INS#}"),
            ("x̄", "\\bar{#SEL##INS#}"), ("x̃", "\\tilde{#SEL##INS#}"), ("x⃗", "\\vec{#SEL##INS#}"), ("ẋ", "\\dot{#SEL##INS#}"),
            ("ẍ", "\\ddot{#SEL##INS#}"),
        ]),
    ]
}
