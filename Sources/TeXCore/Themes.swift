import Foundation

public struct RGBA: Hashable, Sendable, Codable {
    public var r, g, b, a: Double

    public init(_ r: Double, _ g: Double, _ b: Double, _ a: Double = 1) {
        self.r = r; self.g = g; self.b = b; self.a = a
    }

    /// `0xRRGGBB`
    public init(hex: UInt32, alpha: Double = 1) {
        self.init(Double((hex >> 16) & 0xFF) / 255, Double((hex >> 8) & 0xFF) / 255, Double(hex & 0xFF) / 255, alpha)
    }

    public var luminance: Double { 0.2126 * r + 0.7152 * g + 0.0722 * b }

    public func mixed(with other: RGBA, amount: Double) -> RGBA {
        RGBA(r + (other.r - r) * amount, g + (other.g - g) * amount, b + (other.b - b) * amount, a + (other.a - a) * amount)
    }
}

/// Editor colours. Mirrors the keys of TeXShop's theme plists so those can be imported.
public struct EditorTheme: Identifiable, Hashable, Sendable {
    public var id: String { name }
    public var name: String
    public var background: RGBA
    public var text: RGBA
    public var insertionPoint: RGBA
    public var command: RGBA
    public var comment: RGBA
    public var marker: RGBA
    public var index: RGBA
    public var footnote: RGBA
    public var math: RGBA
    public var environment: RGBA
    public var reference: RGBA
    public var directive: RGBA
    public var braceHighlight: RGBA
    public var invisibles: RGBA
    public var selection: RGBA?
    public var currentLine: RGBA

    public var isDark: Bool { background.luminance < 0.5 }

    public func color(for kind: SyntaxKind) -> RGBA {
        switch kind {
        case .command: command
        case .comment: comment
        case .directive: directive
        case .marker: marker
        case .math: math
        case .environment: environment
        case .reference: reference
        case .index: index
        case .footnote: footnote
        case .mark: braceHighlight
        }
    }

    init(name: String, bg: UInt32, text: UInt32, caret: UInt32? = nil, command: UInt32, comment: UInt32, marker: UInt32,
         index: UInt32, footnote: UInt32, math: UInt32, environment: UInt32, reference: UInt32, directive: UInt32,
         brace: UInt32, invisibles: UInt32, selection: UInt32? = nil, currentLine: UInt32? = nil) {
        self.name = name
        background = RGBA(hex: bg)
        self.text = RGBA(hex: text)
        insertionPoint = RGBA(hex: caret ?? text)
        self.command = RGBA(hex: command)
        self.comment = RGBA(hex: comment)
        self.marker = RGBA(hex: marker)
        self.index = RGBA(hex: index)
        self.footnote = RGBA(hex: footnote)
        self.math = RGBA(hex: math)
        self.environment = RGBA(hex: environment)
        self.reference = RGBA(hex: reference)
        self.directive = RGBA(hex: directive)
        braceHighlight = RGBA(hex: brace)
        self.invisibles = RGBA(hex: invisibles)
        self.selection = selection.map { RGBA(hex: $0) }
        self.currentLine = currentLine.map { RGBA(hex: $0) } ?? RGBA(hex: text, alpha: 0.05)
    }

    // The default pair is deliberately restrained: grey structure (braces, comments), one blue
    // for commands, violet for names and keys, teal for maths.
    public static let light = EditorTheme(
        name: "Light", bg: 0xFFFFFF, text: 0x1D1D1F, command: 0x0A5BD3, comment: 0x8E8E93, marker: 0xA1A1A6,
        index: 0x7A45C9, footnote: 0x515154, math: 0x127A68, environment: 0x7A45C9, reference: 0x7A45C9,
        directive: 0xB25A12, brace: 0x0A84FF, invisibles: 0xD1D1D6, currentLine: 0xF5F5F7)

    public static let dark = EditorTheme(
        name: "Dark", bg: 0x1C1C1E, text: 0xE5E5EA, command: 0x7AB8FF, comment: 0x6E6E73, marker: 0x76767C,
        index: 0xB9A2FF, footnote: 0xC7C7CC, math: 0x6FD6BC, environment: 0xB9A2FF, reference: 0xB9A2FF,
        directive: 0xE0A569, brace: 0x0A84FF, invisibles: 0x48484A, currentLine: 0x252528)

    public static let solarizedLight = EditorTheme(
        name: "Solarized Light", bg: 0xFDF6E3, text: 0x586E75, caret: 0x073642, command: 0x268BD2, comment: 0x93A1A1,
        marker: 0xCB4B16, index: 0xD33682, footnote: 0xB58900, math: 0x2AA198, environment: 0x6C71C4,
        reference: 0xD33682, directive: 0xDC322F, brace: 0xDC322F, invisibles: 0xD3CBB7, currentLine: 0xEEE8D5)

    public static let solarizedDark = EditorTheme(
        name: "Solarized Dark", bg: 0x002B36, text: 0x93A1A1, caret: 0xEEE8D5, command: 0x268BD2, comment: 0x586E75,
        marker: 0xCB4B16, index: 0xD33682, footnote: 0xB58900, math: 0x2AA198, environment: 0x6C71C4,
        reference: 0xD33682, directive: 0xDC322F, brace: 0xDC322F, invisibles: 0x26505B, currentLine: 0x073642)

    public static let dracula = EditorTheme(
        name: "Dracula", bg: 0x282A36, text: 0xF8F8F2, command: 0x8BE9FD, comment: 0x6272A4, marker: 0xFFB86C,
        index: 0xFF79C6, footnote: 0xF1FA8C, math: 0x50FA7B, environment: 0xBD93F9, reference: 0xFF79C6,
        directive: 0xFF5555, brace: 0xFF5555, invisibles: 0x44475A, currentLine: 0x343746)

    public static let nord = EditorTheme(
        name: "Nord", bg: 0x2E3440, text: 0xD8DEE9, command: 0x88C0D0, comment: 0x616E88, marker: 0xD08770,
        index: 0xB48EAD, footnote: 0xEBCB8B, math: 0xA3BE8C, environment: 0x81A1C1, reference: 0xB48EAD,
        directive: 0xBF616A, brace: 0xBF616A, invisibles: 0x434C5E, currentLine: 0x3B4252)

    public static let paper = EditorTheme(
        name: "Paper", bg: 0xFAF7F0, text: 0x2B2A27, command: 0x1F5FA8, comment: 0x8A857A, marker: 0xA8501A,
        index: 0x8E3A8C, footnote: 0x7A5C00, math: 0x1D7361, environment: 0x6B45B5, reference: 0xA83275,
        directive: 0xB3372B, brace: 0xC2185B, invisibles: 0xD9D3C4, currentLine: 0xF1ECE0)

    public static let classic = EditorTheme(
        name: "TeXShop Classic", bg: 0xFFFFFF, text: 0x000000, command: 0x0000FF, comment: 0xFF0000, marker: 0x05B305,
        index: 0xFFFF00, footnote: 0x8B4513, math: 0x05B305, environment: 0x0000FF, reference: 0x0000FF,
        directive: 0xFF0000, brace: 0xFF00FF, invisibles: 0xFF8000)

    public static let builtins: [EditorTheme] = [.light, .dark, .paper, .solarizedLight, .solarizedDark, .dracula, .nord, .classic]

    /// Imports a TeXShop theme plist (`~/Library/TeXShop/Themes/*.plist`).
    public static func load(texShopTheme url: URL) -> EditorTheme? {
        guard let data = try? Data(contentsOf: url),
              let d = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] else { return nil }
        func c(_ key: String) -> RGBA? {
            guard let a = d[key] as? [NSNumber], a.count >= 3 else { return nil }
            return RGBA(a[0].doubleValue, a[1].doubleValue, a[2].doubleValue, 1)
        }
        guard let bg = c("EditorBackground"), let text = c("EditorText") else { return nil }
        var t = bg.luminance < 0.5 ? EditorTheme.dark : EditorTheme.light
        t.name = (d["Title"] as? String) ?? url.deletingPathExtension().lastPathComponent
        t.background = bg
        t.text = text
        t.insertionPoint = c("EditorInsertionPoint") ?? text
        t.command = c("SyntaxCommand") ?? t.command
        t.comment = c("SyntaxComment") ?? t.comment
        t.marker = c("SyntaxMarker") ?? t.marker
        t.index = c("SyntaxIndex") ?? t.index
        t.footnote = c("FootnoteColor") ?? t.footnote
        // TeXShop has no separate colours for these; derive them so they sit well with the theme.
        t.math = t.marker
        t.environment = t.command.mixed(with: t.index, amount: 0.45)
        t.reference = t.index.luminance > 0.85 && bg.luminance > 0.5 ? t.command : t.index
        t.directive = t.comment.mixed(with: t.marker, amount: 0.5)
        t.braceHighlight = c("EditorHighlightBraces") ?? t.braceHighlight
        t.invisibles = c("EditorInvisibleChar") ?? t.invisibles
        t.selection = nil
        t.currentLine = RGBA(text.r, text.g, text.b, 0.06)
        return t
    }

    public static func texShopThemes(in directory: URL) -> [EditorTheme] {
        let items = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
        return items.filter { $0.pathExtension == "plist" }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
            .compactMap(load(texShopTheme:))
    }
}

/// A starting point for a new document.
public struct Template: Identifiable, Hashable, Sendable {
    public var id: String { category + "/" + name }
    public var name: String
    public var category: String
    public var summary: String
    public var systemImage: String
    public var content: String
    /// Engine to select for documents made from this template.
    public var engine: String?

    public init(name: String, category: String = "Built-in", summary: String = "", systemImage: String = "doc.text",
                content: String, engine: String? = nil) {
        self.name = name
        self.category = category
        self.summary = summary
        self.systemImage = systemImage
        self.content = content
        self.engine = engine
    }

    /// Templates in a folder: every `.tex` file, with an optional `Name.comment` description
    /// beside it (TeXShop's Stationery convention).
    public static func load(from directory: URL, category: String) -> [Template] {
        let fm = FileManager.default
        guard let items = try? fm.contentsOfDirectory(at: directory, includingPropertiesForKeys: [.isDirectoryKey]) else { return [] }
        var out: [Template] = []
        for url in items.sorted(by: { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }) {
            let isDir = (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
            if isDir {
                out += load(from: url, category: category)
                continue
            }
            guard ["tex", "ltx", "ctx"].contains(url.pathExtension.lowercased()), let data = try? Data(contentsOf: url) else { continue }
            let text = TextEncodings.decode(data).text
            let commentURL = url.deletingPathExtension().appendingPathExtension("comment")
            let summary = (try? String(contentsOf: commentURL, encoding: .utf8))?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            out.append(Template(name: url.deletingPathExtension().lastPathComponent, category: category, summary: summary,
                                systemImage: "doc.text", content: text, engine: MagicComments.parse(text).program))
        }
        return out
    }

    public static let builtins: [Template] = [
        Template(name: "Article", summary: "A short paper with sections, maths and a bibliography.", systemImage: "doc.text", content: #"""
        \documentclass[11pt]{article}
        \usepackage[margin=1in]{geometry}
        \usepackage{amsmath,amssymb}
        \usepackage{graphicx}
        \usepackage[colorlinks=true]{hyperref}

        \title{Title}
        \author{Author}
        \date{\today}

        \begin{document}
        \maketitle

        \begin{abstract}
        A short summary of the paper.
        \end{abstract}

        \section{Introduction}


        \end{document}

        """#),
        Template(name: "Report", summary: "A longer document with chapters and a table of contents.", systemImage: "book.closed", content: #"""
        \documentclass[11pt]{report}
        \usepackage[margin=1in]{geometry}
        \usepackage{amsmath,amssymb}
        \usepackage{graphicx}
        \usepackage[colorlinks=true]{hyperref}

        \title{Title}
        \author{Author}
        \date{\today}

        \begin{document}
        \maketitle
        \tableofcontents

        \chapter{Introduction}


        \end{document}

        """#),
        Template(name: "Book", summary: "Front matter, chapters and back matter.", systemImage: "books.vertical", content: #"""
        \documentclass[11pt,openany]{book}
        \usepackage{amsmath,amssymb}
        \usepackage{graphicx}
        \usepackage[colorlinks=true]{hyperref}

        \title{Title}
        \author{Author}
        \date{\today}

        \begin{document}
        \frontmatter
        \maketitle
        \tableofcontents

        \mainmatter
        \chapter{First Chapter}


        \backmatter
        \end{document}

        """#),
        Template(name: "Beamer Slides", summary: "A presentation with a title slide and sections.", systemImage: "rectangle.on.rectangle", content: #"""
        \documentclass[aspectratio=169]{beamer}
        \usetheme{default}
        \usepackage{amsmath,amssymb}
        \usepackage{graphicx}

        \title{Title}
        \author{Author}
        \date{\today}

        \begin{document}

        \begin{frame}
        \titlepage
        \end{frame}

        \section{Introduction}

        \begin{frame}{First Slide}
        \begin{itemize}
          \item First point
          \item Second point
        \end{itemize}
        \end{frame}

        \end{document}

        """#),
        Template(name: "Letter", summary: "A formal letter.", systemImage: "envelope", content: #"""
        \documentclass[11pt]{letter}
        \usepackage[margin=1in]{geometry}

        \signature{Your Name}
        \address{Street \\ City \\ Country}

        \begin{document}
        \begin{letter}{Recipient \\ Street \\ City}

        \opening{Dear Sir or Madam,}



        \closing{Yours faithfully,}

        \end{letter}
        \end{document}

        """#),
        Template(name: "AMS Article", summary: "A mathematics paper in the AMS style, with theorem environments.", systemImage: "function", content: #"""
        \documentclass[11pt]{amsart}
        \usepackage{amssymb}
        \usepackage{graphicx}

        \newtheorem{theorem}{Theorem}[section]
        \newtheorem{lemma}[theorem]{Lemma}
        \newtheorem{proposition}[theorem]{Proposition}
        \newtheorem{corollary}[theorem]{Corollary}
        \theoremstyle{definition}
        \newtheorem{definition}[theorem]{Definition}
        \theoremstyle{remark}
        \newtheorem{remark}[theorem]{Remark}

        \title{Title}
        \author{Author}
        \address{Department, University}
        \email{author@example.edu}
        \date{\today}

        \begin{document}

        \begin{abstract}
        Abstract.
        \end{abstract}

        \maketitle

        \section{Introduction}


        \end{document}

        """#),
        Template(name: "XeLaTeX", summary: "Unicode text with fonts installed on your Mac.", systemImage: "textformat", content: #"""
        % !TEX TS-program = xelatex
        % !TEX encoding = UTF-8 Unicode
        \documentclass[11pt]{article}
        \usepackage[margin=1in]{geometry}
        \usepackage{fontspec}
        \usepackage{amsmath}
        \usepackage{unicode-math}
        \usepackage{graphicx}

        \setmainfont{Hoefler Text}
        \setsansfont{Helvetica Neue}
        \setmonofont{Menlo}[Scale=MatchLowercase]

        \title{Title}
        \author{Author}
        \date{\today}

        \begin{document}
        \maketitle

        \section{Introduction}


        \end{document}

        """#, engine: "xelatex"),
        Template(name: "Problem Set", summary: "Numbered problems with space for solutions.", systemImage: "list.number", content: #"""
        \documentclass[11pt]{article}
        \usepackage[margin=1in]{geometry}
        \usepackage{amsmath,amssymb,amsthm}
        \usepackage{enumitem}

        \newtheoremstyle{problem}{\topsep}{\topsep}{}{}{\bfseries}{.}{ }{}
        \theoremstyle{problem}
        \newtheorem{problem}{Problem}

        \title{Problem Set 1}
        \author{Name}
        \date{\today}

        \begin{document}
        \maketitle

        \begin{problem}
        Statement of the problem.
        \end{problem}

        \begin{proof}[Solution]

        \end{proof}

        \end{document}

        """#),
        Template(name: "Plain TeX", summary: "Knuth's original format.", systemImage: "text.alignleft", content: #"""
        % !TEX TS-program = pdftex
        \magnification=\magstep1

        \centerline{\bf Title}
        \bigskip


        \bye

        """#, engine: "pdftex"),
        Template(name: "Empty", summary: "A blank document.", systemImage: "doc", content: ""),
    ].map { t in
        var t = t
        t.content = Template.dedent(t.content)
        return t
    }

    /// Multi-line literals above are indented with the code; strip that.
    static func dedent(_ s: String) -> String { s }
}
