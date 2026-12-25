#if DEBUG
import AppKit
import TeXCore

/// Drives the editor's typing behaviour without a person at the keyboard.
/// Run with: TeXgalley.app/Contents/MacOS/TeXgalley --selftest
enum SelfTest {
    static func run() {
        var failures = 0
        func check(_ name: String, _ ok: Bool, _ detail: @autoclosure () -> String = "") {
            if ok { print("PASS  \(name)") } else { failures += 1; print("FAIL  \(name)  \(detail())") }
        }

        let storage = NSTextStorage()
        let lm = SourceLayoutManager()
        storage.addLayoutManager(lm)
        let tc = NSTextContainer(size: NSSize(width: 600, height: CGFloat.greatestFiniteMagnitude))
        lm.addTextContainer(tc)
        let tv = SourceTextView(frame: NSRect(x: 0, y: 0, width: 600, height: 400), textContainer: tc)
        tv.isRichText = false
        let host = NSView(frame: NSRect(x: 0, y: 0, width: 700, height: 400))
        host.addSubview(tv)
        tv.suggestions.host = host

        func reset(_ text: String, caret: Int? = nil) {
            tv.string = text
            tv.lineIndex.invalidate()
            tv.setSelectedRange(NSRange(location: caret ?? (text as NSString).length, length: 0))
        }
        func type(_ s: String) { for ch in s { tv.insertText(String(ch), replacementRange: NSRange(location: NSNotFound, length: 0)) } }
        var caret: Int { tv.selectedRange().location }

        // Brackets
        reset("")
        type("{")
        check("auto-close brace", tv.string == "{}" && caret == 1, tv.string)
        type("a}")
        check("type over closer", tv.string == "{a}" && caret == 3, "\(tv.string) @\(caret)")
        reset("")
        type("\\{")
        check("escaped brace is not paired", tv.string == "\\{", tv.string)
        reset("{}", caret: 1)
        tv.deleteBackward(nil)
        check("backspace removes the pair", tv.string.isEmpty, tv.string)
        reset("word")
        tv.setSelectedRange(NSRange(location: 0, length: 4))
        type("[")
        check("wrap selection", tv.string == "[word]", tv.string)

        // Key bindings
        reset("")
        tv.usesKeyBindings = true
        type("∞")
        check("key binding ∞", tv.string == AppLibrary.shared.keyBindings["∞"].map { Snippet.expand($0).text } ?? "∞", tv.string)

        // Environments
        reset("\\begin{itemize}")
        tv.insertNewline(nil)
        check("close environment on Return", tv.string == "\\begin{itemize}\n\t\\item \n\\end{itemize}", tv.string.debugDescription)
        check("caret after \\item", caret == ("\\begin{itemize}\n\t\\item " as NSString).length, "\(caret)")
        reset("  text")
        tv.insertNewline(nil)
        check("auto-indent", tv.string == "  text\n  ", tv.string.debugDescription)
        reset("\\begin{a}\n\\begin{b}\n\\end{b}\n")
        tv.closeEnvironment()
        check("close current environment", tv.string.hasSuffix("\\end{a}"), tv.string.debugDescription)

        // Suggestions
        reset("")
        tv.suggestsWhileTyping = true
        type("\\sec")
        let commandItems = tv.suggestions.model.items.map(\.title)
        check("suggests while typing a command", tv.suggestions.isVisible && commandItems.contains { $0.hasPrefix("\\section") }, "\(commandItems.prefix(5))")
        if let pick = tv.suggestions.model.items.first(where: { $0.title.hasPrefix("\\section{") }) {
            tv.accept(pick)
            check("accept expands the snippet", tv.string.hasPrefix("\\section{") && !tv.suggestions.isVisible, tv.string)
        } else {
            check("accept expands the snippet", false, "no \\section{ item")
        }
        reset("")
        type("plain words")
        check("no suggestions for prose", !tv.suggestions.isVisible)
        reset("")
        type("\\begin{")
        let envItems = tv.suggestions.model.items
        check("suggests environments after \\begin{", tv.suggestions.isVisible && envItems.allSatisfy { $0.kind == .environment } && !envItems.isEmpty,
              "\(envItems.prefix(4).map(\.title))")
        type("ite")
        if let pick = tv.suggestions.model.items.first(where: { $0.title == "itemize" }) {
            tv.accept(pick)
            check("environment expands without a stray brace",
                  tv.string.hasPrefix("\\begin{itemize}") && tv.string.hasSuffix("\\end{itemize}") && !tv.string.contains("}}"), tv.string.debugDescription)
        } else {
            check("environment expands without a stray brace", false, "\(tv.suggestions.model.items.map(\.title))")
        }
        reset("\\begin{proof}\nx\n")
        type("\\end{")
        check("suggests the open environment after \\end{", tv.suggestions.model.items.first?.title == "proof", "\(tv.suggestions.model.items.map(\.title))")
        if let pick = tv.suggestions.current { tv.accept(pick) }
        check("closes it", tv.string.hasSuffix("\\end{proof}"), tv.string.debugDescription)
        reset("")
        type("\\zz")
        check("hidden when nothing matches", !tv.suggestions.isVisible)

        // Citations and file names (the pool comes from a workspace; here only the context)
        reset("\\cite[p.~3]{knu")
        check("citation context", { if case .citation? = tv.referenceContext(at: caret)?.kind { return true } else { return false } }())
        reset("\\bibliography{re")
        check("bibliography file context", tv.referenceContext(at: caret)?.kind == .file(extensions: ["bib"], keepExtension: false))
        reset("\\includegraphics[width=2cm]{fig/")
        check("graphics file context", { if case .file(_, true)? = tv.referenceContext(at: caret)?.kind { return true } else { return false } }())
        reset("\\textbf{bo")
        check("no context in an ordinary argument", tv.referenceContext(at: caret) == nil)

        // Commands on lines
        reset("a\nb")
        tv.setSelectedRange(NSRange(location: 0, length: 3))
        tv.toggleComment()
        check("comment lines", tv.string == "% a\n% b", tv.string.debugDescription)
        tv.setSelectedRange(NSRange(location: 0, length: (tv.string as NSString).length))
        tv.toggleComment()
        check("uncomment lines", tv.string == "a\nb", tv.string.debugDescription)
        reset("one\ntwo\nthree")
        tv.goToLine(2)
        check("go to line", tv.selectedRange() == NSRange(location: 4, length: 3), "\(tv.selectedRange())")
        reset("x •‹hint› y •")
        tv.setSelectedRange(NSRange(location: 0, length: 0))
        tv.selectMark(backwards: false)
        check("next mark selects the hint", tv.selectedRange() == NSRange(location: 2, length: 7), "\(tv.selectedRange())")

        check("drop inserts \\includegraphics",
              SourceTextView.insertion(for: URL(fileURLWithPath: "/p/fig/a.png"), relativeTo: URL(fileURLWithPath: "/p")) == "\\includegraphics[width=\\linewidth]{fig/a.png}")

        // The line index is updated edit by edit; it must always agree with a fresh count.
        do {
            let text = NSMutableString(string: "one\ntwo\n\nthree\nfour")
            let index = LineIndex()
            _ = index.lineCount(in: text)
            var generator = SystemRandomNumberGenerator()
            var agrees = true
            let pieces = ["", "x", "\n", "ab\ncd\n", "\n\n\n", "long line without a break"]
            for _ in 0..<600 where agrees {
                let location = Int.random(in: 0...text.length, using: &generator)
                let length = Int.random(in: 0...min(6, text.length - location), using: &generator)
                let piece = pieces.randomElement(using: &generator)!
                text.replaceCharacters(in: NSRange(location: location, length: length), with: piece)
                let added = (piece as NSString).length
                index.edited(NSRange(location: location, length: added), changeInLength: added - length, in: text)
                let fresh = LineIndex()
                agrees = index.lineCount(in: text) == fresh.lineCount(in: text)
                    && (0...text.length).allSatisfy { index.lineNumber(at: $0, in: text) == fresh.lineNumber(at: $0, in: text) }
            }
            check("line index follows edits", agrees, text.debugDescription)
        }

        // The Claude Desktop extension: a zip with a manifest and a launcher that can run.
        do {
            let bundle = try ClaudeIntegration.makeExtension()
            let folder = FileManager.default.temporaryDirectory.appendingPathComponent("texgalley-selftest-\(UUID().uuidString)")
            let unzip = Process()
            unzip.executableURL = URL(fileURLWithPath: "/usr/bin/unzip")
            unzip.arguments = ["-q", bundle.path, "-d", folder.path]
            try unzip.run()
            unzip.waitUntilExit()
            let manifest = (try? Data(contentsOf: folder.appendingPathComponent("manifest.json"))).flatMap(JSONValue.parse)
            let launcher = folder.appendingPathComponent("server/texgalley-mcp").path
            check("extension has a manifest", manifest?["manifest_version"]?.stringValue == "0.3" && manifest?["server"]?["type"]?.stringValue == "binary",
                  manifest?.serialized() ?? "none")
            check("extension lists the tools", manifest?["tools"]?.arrayValue?.count == EditorTools.specs.count)
            check("extension launcher is executable", FileManager.default.isExecutableFile(atPath: launcher))
            try? FileManager.default.removeItem(at: folder)
        } catch {
            check("extension builds", false, error.localizedDescription)
        }
        let names = EditorTools.specs.map(\.name)
        check("tool names are unique", Set(names).count == names.count)
        check("reply splits into prose and code", MarkdownText.segments(of: "Use this:\n```latex\n\\alpha\n```\nDone.") == [.prose("Use this:"), .code("\\alpha"), .prose("Done.")])
        check("an unfinished code block still shows", MarkdownText.segments(of: "```latex\n\\beta") == [.code("\\beta")])
        check("code fences are dropped from an in-place result", Workspace.withoutFences("```latex\nx = 1\n```") == "x = 1")

        check("replacing whole lines keeps their line breaks", Workspace.fitted("new text", to: "old line\n\n") == "new text\n\n" && Workspace.fitted("new\n", to: "old") == "new\n")

        // Shortcuts
        let unparsed = Shortcuts.commands.filter { Shortcuts.parse($0.defaultKeys) == nil }.map(\.id)
        check("every default shortcut parses", unparsed.isEmpty, "\(unparsed)")
        let defaults = Shortcuts.commands.map(\.defaultKeys)
        let duplicates = Set(defaults.filter { key in defaults.filter { $0 == key }.count > 1 })
        check("no two commands share a default", duplicates.isEmpty, "\(duplicates)")
        let clashes = Shortcuts.commands.filter { Shortcuts.reserved[$0.defaultKeys] != nil }.map { "\($0.title) \($0.defaultKeys)" }
        check("no default collides with macOS", clashes.isEmpty, "\(clashes)")
        check("next mark moved off full screen", Shortcuts.commands.first { $0.id == "next-mark" }?.defaultKeys == "⌃⌘→")
        if let s = Shortcuts.parse("⌃⌥⌘→") {
            check("notation parses modifiers and arrows", s.key == .rightArrow && s.modifiers == [.control, .option, .command])
        } else {
            check("notation parses modifiers and arrows", false)
        }

        print(failures == 0 ? "ALL PASSED" : "\(failures) FAILED")
        exit(failures == 0 ? 0 : 1)
    }
}

/// Times the editor's per-keystroke work on a large document.
/// Run with: TeXgalley.app/Contents/MacOS/TeXgalley --benchmark
enum Benchmark {
    static func run() {
        var text = "\\documentclass{article}\n\\begin{document}\n"
        for i in 0..<600 {
            text += "\\section{Section number \(i) about \\emph{things}}\n\\label{sec:\(i)}\n"
            for j in 0..<12 {
                text += "Lorem ipsum dolor sit amet, consectetur adipiscing elit, see \\ref{sec:\(max(0, i - 1))} and \\cite{key\(j + i)} for $x_\(j)^2 + y = \\alpha$ more text here to fill the line.\n"
                text += "Sed do eiusmod tempor incididunt ut labore et dolore magna aliqua. % a comment \(j)\n"
            }
            text += "\\begin{equation}\n\tE = mc^2 \\label{eq:\(i)}\n\\end{equation}\n\n"
        }
        text += "\\end{document}\n"

        let storage = NSTextStorage(string: text)
        let lm = SourceLayoutManager()
        lm.allowsNonContiguousLayout = true
        storage.addLayoutManager(lm)
        let tc = NSTextContainer(size: NSSize(width: 700, height: CGFloat.greatestFiniteMagnitude))
        lm.addTextContainer(tc)
        let tv = SourceTextView(frame: NSRect(x: 0, y: 0, width: 700, height: 600), textContainer: tc)
        tv.isRichText = false
        let scroll = NSScrollView(frame: NSRect(x: 0, y: 0, width: 700, height: 600))
        scroll.documentView = tv
        let minimap = MinimapView(frame: NSRect(x: 0, y: 0, width: MinimapView.width, height: 600))
        minimap.textView = tv
        minimap.reload()
        let ns = storage.string as NSString
        print("document: \(ns.length) characters, \(tv.lineIndex.lineCount(in: ns)) lines")

        func time(_ name: String, _ body: () -> Void) {
            let start = DispatchTime.now().uptimeNanoseconds
            body()
            let ms = Double(DispatchTime.now().uptimeNanoseconds - start) / 1e6
            print(name.padding(toLength: 44, withPad: " ", startingAt: 0) + String(format: "%9.2f ms", ms))
        }

        time("colour the whole document") {
            let all = NSRange(location: 0, length: ns.length)
            let color = NSColor.systemBlue
            for token in SyntaxScanner.scan(ns, in: all) { lm.addTemporaryAttribute(.foregroundColor, value: color, forCharacterRange: token.range) }
        }
        let middle = ns.length / 2
        tv.setSelectedRange(NSRange(location: middle, length: 0))
        time("200 keystrokes: line index and minimap") {
            for _ in 0..<200 {
                let at = tv.selectedRange().location
                storage.replaceCharacters(in: NSRange(location: at, length: 0), with: "x")
                tv.setSelectedRange(NSRange(location: at + 1, length: 0))
                keystroke(tv, minimap, edited: NSRange(location: at, length: 1), delta: 1)
                _ = tv.lineIndex.lineNumber(at: at, in: storage.string as NSString)
            }
        }
        time("200 × typing attributes") {
            var settings = EditorSettings()
            settings.fontName = "Menlo"
            for _ in 0..<200 { _ = attributes(settings) }
        }
        var inline: [Int: (severity: LogIssue.Severity, message: String)] = [:]
        for line in stride(from: 10, to: 16_000, by: 40) { inline[line] = (.warning, "Overfull \\hbox (12.3pt too wide) in paragraph") }
        tv.inlineIssues = inline
        tv.scroll(NSPoint(x: 0, y: 0))
        time("20 redraws with \(inline.count) inline issues") {
            for _ in 0..<20 {
                tv.needsDisplay = true
                tv.displayIfNeeded()
                _ = tv.bitmapImageRepForCachingDisplay(in: tv.visibleRect).map { tv.cacheDisplay(in: tv.visibleRect, to: $0) }
            }
        }
        exit(0)
    }

    /// What the editor does to its line index and minimap after one edit.
    static func keystroke(_ tv: SourceTextView, _ minimap: MinimapView, edited: NSRange, delta: Int) {
        tv.lineIndex.edited(edited, changeInLength: delta, in: tv.string as NSString)
        minimap.edited(edited)
    }

    static func attributes(_ settings: EditorSettings) -> [NSAttributedString.Key: Any] {
        let p = NSMutableParagraphStyle()
        p.defaultTabInterval = (" " as NSString).size(withAttributes: [.font: settings.font]).width * 4
        return [.font: settings.font, .paragraphStyle: p]
    }
}
#endif
