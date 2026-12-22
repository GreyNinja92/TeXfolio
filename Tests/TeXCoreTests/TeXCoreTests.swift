import Foundation
import Testing
@testable import TeXCore

@Suite struct MagicCommentTests {
    @Test func parsesTeXShopForms() {
        let src = """
        % !TEX TS-program = xelatex
        %!TEX root = ../main.tex
        % !TEX encoding = UTF-8 Unicode
        % !BIB TS-program = biber
        %!TEX spellcheck = en_GB
        \\documentclass{article}
        """
        let m = MagicComments.parse(src)
        #expect(m.program == "xelatex")
        #expect(m.root == "../main.tex")
        #expect(m.encoding == "UTF-8 Unicode")
        #expect(m.bibProgram == "biber")
        #expect(m.spellcheck == "en_GB")
    }

    @Test func ignoresCommentsBeyondLimitAndProse() {
        let filler = String(repeating: "text\n", count: 25)
        #expect(MagicComments.parse(filler + "% !TEX TS-program = lualatex").program == nil)
        #expect(MagicComments.parse("% this is not = magic").program == nil)
    }

    @Test func resolvesRoot() {
        var m = MagicComments()
        m.root = "../main.tex"
        let url = m.rootURL(for: URL(fileURLWithPath: "/a/b/chapters/one.tex"))
        #expect(url.path == "/a/b/main.tex")
        #expect(MagicComments().rootURL(for: URL(fileURLWithPath: "/a/x.tex")).path == "/a/x.tex")
    }
}

@Suite struct EngineTests {
    @Test func resolvesAliasesAndScripts() {
        let script = Engine(id: "pdflatexmk", name: "pdflatexmk", kind: .script(URL(fileURLWithPath: "/tmp/pdflatexmk.engine")))
        #expect(EngineCatalog.resolve("pdflatexmk", scripts: [script])?.isScript == true)
        #expect(EngineCatalog.resolve("pdflatexmk", scripts: [])?.id == "latexmk")
        #expect(EngineCatalog.resolve("XeLaTeX", scripts: [])?.id == "xelatex")
        #expect(EngineCatalog.resolve("nope", scripts: []) == nil)
    }

    @Test func splitsArguments() {
        #expect(EngineCatalog.splitArguments("--shell-escape -output-directory=\"my out\" 'a b'") == ["--shell-escape", "-output-directory=my out", "a b"])
        #expect(EngineCatalog.splitArguments("  ") == [])
    }

    @Test func buildsCommand() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let fake = dir.appendingPathComponent("pdflatex")
        try "#!/bin/sh\n".write(to: fake, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: fake.path)
        let cmd = try EngineCatalog.command(for: EngineCatalog.builtins[0], root: URL(fileURLWithPath: "/docs/My Paper.tex"),
                                            extra: "--shell-escape", searchPaths: [dir.path])
        #expect(cmd.executable.path == fake.path)
        #expect(cmd.arguments == ["-file-line-error", "-synctex=1", "-interaction=nonstopmode", "--shell-escape", "My Paper.tex"])
        #expect(cmd.workingDirectory.path == "/docs")
        #expect(cmd.environment["max_print_line"] == "1000")
        #expect(throws: EngineCatalog.CommandError.self) {
            try EngineCatalog.command(for: EngineCatalog.builtins[1], root: URL(fileURLWithPath: "/x.tex"), searchPaths: [dir.path])
        }
    }
}

@Suite struct LogParserTests {
    @Test func fileLineErrors() {
        let log = """
        (./main.tex
        ./main.tex:12: Undefined control sequence.
        l.12 \\foo
                  bar
        ./chapters/one.tex:3: LaTeX Error: Environment itemze undefined.
        """
        let issues = LogParser.parse(log)
        #expect(issues.count == 2)
        #expect(issues[0].severity == .error)
        #expect(issues[0].file == "./main.tex")
        #expect(issues[0].line == 12)
        #expect(issues[0].message.contains("\\foo"))
        #expect(issues[1].file == "./chapters/one.tex")
        #expect(issues[1].message == "Environment itemze undefined.")
    }

    @Test func classicErrorsWarningsAndBoxes() {
        let log = """
        (./paper.tex
        ! Missing $ inserted.
        <inserted text>
                        $
        l.40 a_
               b
        LaTeX Warning: Reference `fig:x' on page 1 undefined on input line 55.

        Package hyperref Warning: Token not allowed in a PDF string (Unicode):
        (hyperref)                removing `math shift' on input line 60.

        Overfull \\hbox (12.5pt too wide) in paragraph at lines 70--72
        )
        """
        let issues = LogParser.parse(log)
        let s = LogParser.summary(issues)
        #expect(s.errors == 1 && s.warnings == 2 && s.badBoxes == 1)
        #expect(issues[0].line == 40)
        #expect(issues[0].file == "./paper.tex")
        #expect(issues[1].line == 55)
        #expect(issues[2].message.hasPrefix("hyperref:"))
        #expect(issues[2].line == 60)
        #expect(issues[3].line == 70)
    }
}

@Suite struct SyntaxTests {
    func kinds(_ s: String) -> [(SyntaxKind, String)] {
        let ns = s as NSString
        return SyntaxScanner.scan(ns, in: NSRange(location: 0, length: ns.length)).map { ($0.kind, ns.substring(with: $0.range)) }
    }

    @Test func commandsCommentsAndGroups() {
        let t = kinds("\\section{Intro} % note\n\\begin{itemize}")
        #expect(t.contains { $0.0 == .command && $0.1 == "\\section" })
        #expect(t.contains { $0.0 == .comment && $0.1 == "% note" })
        #expect(t.contains { $0.0 == .environment && $0.1 == "itemize" })
    }

    @Test func escapedPercentIsNotAComment() {
        let t = kinds("50\\% of $x^2$")
        #expect(!t.contains { $0.0 == .comment })
        #expect(t.contains { $0.0 == .math && $0.1 == "$x^2$" })
    }

    @Test func directivesAndReferences() {
        let t = kinds("% !TEX root = a.tex\n%:Tag\n\\cite[p.~3]{knuth84}\n\\index{TeX}")
        #expect(t.count { $0.0 == .directive } == 2)
        #expect(t.contains { $0.0 == .reference && $0.1 == "knuth84" })
        #expect(t.contains { $0.0 == .index && $0.1 == "TeX" })
    }

    @Test func braceMatching() {
        let s = "a{b{c}\\}d}e" as NSString
        #expect(BraceMatcher.match(in: s, at: 1) == 9)
        #expect(BraceMatcher.match(in: s, at: 9) == 1)
        #expect(BraceMatcher.match(in: s, at: 5) == 3)
        #expect(BraceMatcher.match(in: s, at: 7) == nil)
    }
}

@Suite struct OutlineTests {
    @Test func sectionsTagsAndDepth() {
        let src = """
        \\section{One}
        text
        \\subsection*{Two \\emph{deep}}
        %:My tag
        \\section[short]{Three}
        \\sectionmark{no}
        """
        let items = Outline.items(in: src)
        #expect(items.map(\.title) == ["One", "Two deep", "My tag", "Three"])
        #expect(items.map(\.line) == [1, 3, 4, 5])
        #expect(items.map(\.depth) == [0, 1, 2, 0])
        #expect(items[1].location == (src as NSString).range(of: "\\subsection").location)
    }

    @Test func labelsAndBibKeys() {
        let labels = Outline.labels(in: "\\label{a}\n% \\label{hidden}\nx \\label{b}")
        #expect(labels.map(\.name) == ["a", "b"])
        #expect(labels[1].line == 3)
        #expect(Outline.bibKeys(in: "@article{knuth84,\n title={x}}\n@string{a=b}\n@book{ lamport94 ,") == ["knuth84", "lamport94"])
        #expect(Outline.bibliographyFiles(in: "\\bibliography{refs, more}\\addbibresource{x.bib}") == ["refs.bib", "more.bib", "x.bib"])
    }

    @Test func statistics() {
        let s = TextStatistics.compute("\\documentclass{article}\n\\begin{document}\nHello \\emph{brave} new world. % hidden words here\n\nSecond $x+y$ paragraph \\cite{k}.\n\\end{document}")
        #expect(s.words == 6)
        #expect(s.paragraphs == 2)
        #expect(s.citations == 1)
    }
}

@Suite struct CompletionTests {
    @Test func snippetExpansion() {
        let a = Snippet.expand("\\textbf{#SEL##INS#}", selection: "hi")
        #expect(a.text == "\\textbf{hi}")
        #expect(a.selection == NSRange(location: 10, length: 0))
        let b = Snippet.expand("\\begin{x}#RET##INS#•#INS##RET#\\end{x}")
        #expect(b.text == "\\begin{x}\n•\n\\end{x}")
        #expect(b.selection == NSRange(location: 10, length: 1))
        #expect(Snippet.expand("plain").selection == nil)
        #expect(Snippet.expand("a#RET#b", indent: "  ").text == "a\n  b")
    }

    @Test func dictionaryParsingAndMatching() {
        let d = CompletionDictionary(text: "% comment\n\\xa:=\\alpha\n\\alpha\n\\align{#INS#•#INS#}\n{itemize}#RET#\\item\n")
        #expect(d.entries.count == 4)
        #expect(d.matches(for: "\\xa").first?.expansion == "\\alpha")
        #expect(d.matches(for: "\\al").map(\.expansion) == ["\\alpha", "\\align{#INS#•#INS#}"])
        #expect(d.matches(for: "{it").count == 1)
        #expect(CompletionDictionary.builtin.matches(for: "\\sec").first?.expansion == "\\section{#INS#•#INS#}")
    }

    @Test func editingHelpers() {
        let s = "\\begin{a}\n\\begin{b}\n\\end{b}\n% \\begin{c}\nx" as NSString
        #expect(TeXEditing.openEnvironment(in: s, before: s.length) == "a")
        let marks = "x • y •‹width› z" as NSString
        #expect(TeXEditing.nextMark(in: marks, from: 0) == NSRange(location: 2, length: 1))
        #expect(TeXEditing.nextMark(in: marks, from: 3) == NSRange(location: 6, length: 8))
        #expect(TeXEditing.nextMark(in: marks, from: 6, backwards: true) == NSRange(location: 2, length: 1))
        let c = TeXEditing.comment("a\n  b\n" as NSString, lines: NSRange(location: 0, length: 5), uncomment: false)
        #expect(c.replacement == "% a\n%   b\n")
        let u = TeXEditing.comment("% a\n%   b\n" as NSString, lines: NSRange(location: 0, length: 9), uncomment: true)
        #expect(u.replacement == "a\n  b\n")
        let i = TeXEditing.indent("a\nb" as NSString, lines: NSRange(location: 0, length: 3), unit: "    ", outdent: false)
        #expect(i.replacement == "    a\n    b")
        let o = TeXEditing.indent("    a\n\tb" as NSString, lines: NSRange(location: 0, length: 8), unit: "    ", outdent: true)
        #expect(o.replacement == "a\nb")
        #expect(TeXEditing.hardWrap("aaa bbb ccc ddd", width: 8) == "aaa bbb\nccc ddd")
    }

    @Test func matrix() {
        let m = MatrixBuilder.source(cells: [["a", "b"], ["c", ""]], style: .pmatrix)
        #expect(m == "\\begin{pmatrix}\n  a & b \\\\\n  c &  \n\\end{pmatrix}")
        #expect(MatrixBuilder.source(cells: [["x"]], style: .booktabs, headerRow: true).contains("\\midrule"))
    }
}

@Suite struct MiscTests {
    @Test func macros() throws {
        let node = MacroNode(name: "Ref", content: "--AppleScript direct\ntell application \"TeXShop\"\nend tell", key: "R+ShiftKey")
        #expect(node.action == .appleScript)
        #expect(node.targetsTeXShop)
        #expect(node.shortcut?.key == "r" && node.shortcut?.shift == true)
        #expect(MacroNode(name: "Separator").isSeparator)
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".plist")
        try MacroStore.save(MacroStore.builtin, to: url)
        let loaded = try #require(MacroStore.load(url))
        #expect(loaded.map(\.name) == MacroStore.builtin.map(\.name))
        #expect(loaded[1].children?.count == MacroStore.builtin[1].children?.count)
    }

    @Test func synctex() {
        let view = "SyncTeX result begin\nOutput:/a/b.pdf\nPage:2\nx:100.5\ny:200.25\nh:90\nv:205\nW:300\nH:12\nbefore:\noffset:0\nmiddle:\nafter:\nSyncTeX result end\n"
        let r = SyncTeX.parseView(view)
        #expect(r.count == 1)
        #expect(r[0].page == 2 && r[0].x == 100.5 && r[0].width == 300)
        let edit = "SyncTeX result begin\nOutput:/a/b.pdf\nInput:/a/./ch/one.tex\nLine:42\nColumn:-1\nOffset:0\nContext:\nSyncTeX result end\n"
        let e = SyncTeX.parseEdit(edit)
        #expect(e?.line == 42 && e?.file == "/a/ch/one.tex" && e?.column == 0)
        #expect(SyncTeX.parseEdit("nothing") == nil)
    }

    @Test func encodings() throws {
        let latin = "% !TEX encoding = IsoLatin\ncafé".data(using: .isoLatin1)!
        let d = TextEncodings.decode(latin)
        #expect(d.encoding == .isoLatin1 && d.text.hasSuffix("café"))
        #expect(TextEncodings.decode(Data("naïve".utf8)).encoding == .utf8)
        #expect(TextEncodings.decode(Data([0x63, 0x61, 0x66, 0xE9]), fallback: .isoLatin1).text == "café")
        #expect(throws: TextEncodings.EncodeError.self) { try TextEncodings.encode("日本", as: .isoLatin1) }
    }

    @Test func themesAndTemplates() {
        #expect(EditorTheme.dark.isDark && !EditorTheme.light.isDark)
        #expect(Set(EditorTheme.builtins.map(\.name)).count == EditorTheme.builtins.count)
        #expect(Template.builtins.first?.content.hasPrefix("\\documentclass") == true)
        #expect(Template.builtins.first { $0.name == "XeLaTeX" }?.engine == "xelatex")
    }
}

@Suite struct LinterTests {
    @Test func cleanDocumentHasNoIssues() {
        let src = "\\documentclass{article}\n\\begin{document}\n\\section{A}\\label{s}\nSee \\ref{s}, $x^2$ and 50\\% of \\{it\\}. % } stray in a comment\n\\begin{verbatim}\n{ $ \\end{x}\n\\end{verbatim}\n\\end{document}\ntrailing } junk"
        #expect(SourceLinter.check(src).isEmpty)
    }

    @Test func findsStructuralErrors() {
        let issues = SourceLinter.check("\\begin{itemize}\n\\begin{center}\nx}\n\\end{itemize}\n\\end{foo}\n\\textbf{open")
        #expect(issues.map(\.line) == [2, 3, 5, 6])
        #expect(issues.allSatisfy { $0.severity == .error })
        #expect(issues[0].message.contains("center"))
        #expect(SourceLinter.check("\\begin{document}\nx").first?.message == "\\begin{document} is never closed")
    }

    @Test func findsMathsLabelsAndReferences() {
        let issues = SourceLinter.check("a $x + y\n\nb \\label{k} \\label{k}\n\\ref{k} \\eqref{missing} \\cite{a, b}", citationKeys: ["a"])
        #expect(issues.map(\.line) == [1, 3, 4, 4])
        #expect(issues.allSatisfy { $0.severity == .warning })
        #expect(issues[2].message.contains("missing") || issues[3].message.contains("missing"))
        #expect(SourceLinter.check("\\ref{elsewhere}", checkReferences: false).isEmpty)
        #expect(SourceLinter.check("\\cite{x}").isEmpty)
    }

    @Test func exportFlattensAndFindsDependencies() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir.appendingPathComponent("ch"), withIntermediateDirectories: true)
        let root = dir.appendingPathComponent("main.tex")
        try "A\n\\input{ch/one}\n% \\input{ch/none}\n\\includegraphics[width=1cm]{fig}\n\\bibliography{refs}\n\\usepackage{local,amsmath}\nZ".write(to: root, atomically: true, encoding: .utf8)
        try "ONE\n\\input{ch/two}\n".write(to: dir.appendingPathComponent("ch/one.tex"), atomically: true, encoding: .utf8)
        try "TWO\n".write(to: dir.appendingPathComponent("ch/two.tex"), atomically: true, encoding: .utf8)
        for name in ["fig.png", "refs.bib", "local.sty", "main.bbl", "unrelated.txt"] {
            try "x".write(to: dir.appendingPathComponent(name), atomically: true, encoding: .utf8)
        }
        let flat = ProjectExport.flatten(try String(contentsOf: root, encoding: .utf8), directory: dir)
        #expect(flat.hasPrefix("A\nONE\nTWO\n% \\input{ch/none}"))
        let names = Set(ProjectExport.dependencies(of: root).map(\.lastPathComponent))
        #expect(names == ["main.tex", "one.tex", "two.tex", "fig.png", "refs.bib", "local.sty", "main.bbl"])
    }
}

@Suite struct BibIndexTests {
    @Test func readsEntries() {
        let bib = """
        @string{tug = "TUGboat"}
        @book{knuth84,
          author = {Donald E. Knuth},
          title  = {The {\\TeX}book},
          year   = 1984,
        }
        @article{lamport:86, author = "Lamport, Leslie and Knuth, Donald",
          title = "A Document
                   Preparation System", date = {1986-03-01} }
        @misc{three, author = {A One and B Two and C Three}, year = {2001}}
        """
        let e = BibIndex.entries(in: bib)
        #expect(e.map(\.key) == ["knuth84", "lamport:86", "three"])
        #expect(e[0].summary == "Knuth 1984 · The TeXbook")
        #expect(e[1].summary == "Lamport & Knuth 1986 · A Document Preparation System")
        #expect(e[2].summary == "One et al. 2001")
        #expect(e[1].searchText.contains("preparation"))
    }
}

@Suite struct IntelligenceTests {
    @Test func findsMathsAroundTheCaret() {
        let s = "\\begin{document}\nText $a+b$ and 5\\$ then \\[ x^2 \\] end.\n\\begin{align}\n a &= b\n\\end{align}\nplain $open" as NSString
        func at(_ needle: String, offset: Int = 1) -> MathContext.Span? {
            MathContext.span(in: s, at: s.range(of: needle).location + offset)
        }
        #expect(at("a+b")?.source == "$a+b$")
        #expect(at("a+b")?.isDisplay == false)
        #expect(at("x^2")?.source == "\\[ x^2 \\]")
        #expect(at("a &=")?.source == "\\begin{align}\n a &= b\n\\end{align}")
        #expect(at("Text") == nil)
        #expect(at("then") == nil)
        #expect(at("open") == nil)
        let doc = MathContext.standaloneDocument(for: at("a+b")!, fullText: "\\documentclass{book}\n\\newcommand{\\R}{x}\n\\begin{document}\n$a+b$")
        #expect(doc.hasPrefix("\\documentclass{book}\n\\newcommand{\\R}{x}\n") && doc.contains("\\begin{preview}\n$a+b$"))
    }

    @Test func diffsLines() {
        #expect(LineDiff.changedLines(old: "a\nb\nc", new: "a\nb\nc").isEmpty)
        #expect(LineDiff.changedLines(old: "a\nb\nc", new: "a\nB\nc") == IndexSet([2]))
        #expect(LineDiff.changedLines(old: "a\nc", new: "a\nb1\nb2\nc") == IndexSet([2, 3]))
        #expect(LineDiff.changedLines(old: "a\nb\nc", new: "a\nc").isEmpty)
    }

    @Test func parsesTablesBack() throws {
        let src = "\\begin{tabular}{lr}\n  \\toprule\n  Name & Price \\\\\n  \\midrule\n  Tea \\& cake & 3 \\\\\n  \\bottomrule\n\\end{tabular}"
        let t = try #require(MatrixBuilder.parse(src))
        #expect(t.style == .booktabs && t.alignment == "l")
        #expect(t.cells == [["Name", "Price"], ["Tea \\& cake", "3"]])
        let m = try #require(MatrixBuilder.parse("\\begin{pmatrix} 1 & 2 \\\\ 3 & 4 \\end{pmatrix}"))
        #expect(m.style == .pmatrix && m.cells == [["1", "2"], ["3", "4"]])
        let text = "x \\[ \\begin{pmatrix} 1 & 2 \\end{pmatrix} \\] y" as NSString
        #expect(MatrixBuilder.enclosingEnvironment(in: text, at: 20)?.source == "\\begin{pmatrix} 1 & 2 \\end{pmatrix}")
        #expect(MatrixBuilder.enclosingEnvironment(in: text, at: 1) == nil)
    }

    @Test func infersRootAndFindsTodos() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir.appendingPathComponent("ch"), withIntermediateDirectories: true)
        try "\\documentclass{book}\n\\begin{document}\n\\include{ch/one}\n\\end{document}".write(to: dir.appendingPathComponent("main.tex"), atomically: true, encoding: .utf8)
        try "\\documentclass{article}\\begin{document}x\\end{document}".write(to: dir.appendingPathComponent("other.tex"), atomically: true, encoding: .utf8)
        let chapter = dir.appendingPathComponent("ch/one.tex")
        try "\\chapter{One}".write(to: chapter, atomically: true, encoding: .utf8)
        #expect(ProjectExport.inferRoot(for: chapter, text: "\\chapter{One}")?.lastPathComponent == "main.tex")
        #expect(ProjectExport.inferRoot(for: dir.appendingPathComponent("main.tex"), text: "\\documentclass{book}") == nil)

        let todos = TodoItem.items(in: "a\n% TODO: cite this\nb \\todo[inline]{check proof}\n% FIXME\n% not a todoist")
        #expect(todos.map(\.text) == ["cite this", "check proof", "To do"])
        #expect(todos.map(\.line) == [2, 3, 4])
    }
}

@Suite struct FormatterTests {
    @Test func indentsByNesting() {
        let src = "\\begin{document}\n  \\section{A}\n\\begin{itemize}\n\\item one\n      \\begin{enumerate}\n\\item two % } not counted\n\\end{enumerate}\n\\end{itemize}\n\n\n\n\n\\newcommand{\\x}{%\nbody\n}\n\\begin{verbatim}\n   keep   this\n\\end{verbatim}\n\\end{document}"
        let want = "\\begin{document}\n\\section{A}\n\\begin{itemize}\n\t\\item one\n\t\\begin{enumerate}\n\t\t\\item two % } not counted\n\t\\end{enumerate}\n\\end{itemize}\n\n\n\\newcommand{\\x}{%\n\tbody\n}\n\\begin{verbatim}\n   keep   this\n\\end{verbatim}\n\\end{document}"
        #expect(TeXFormatter.format(src) == want)
        #expect(TeXFormatter.format(want) == want)
    }
}
