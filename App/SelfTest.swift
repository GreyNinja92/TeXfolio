#if DEBUG
import AppKit
import TeXCore

/// Drives the editor's typing behaviour without a person at the keyboard.
/// Run with: TeXfolio.app/Contents/MacOS/TeXfolio --selftest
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
#endif
