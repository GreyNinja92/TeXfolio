import AppKit
import SwiftUI
import TeXCore

/// Maps character offsets to line numbers. Built once, then kept up to date edit by edit.
final class LineIndex {
    private var starts: [Int] = [0]
    private var valid = false

    func invalidate() { valid = false }

    private func ensure(_ s: NSString) {
        guard !valid else { return }
        var out = [0]
        let n = s.length
        if n > 0 {
            var buffer = [unichar](repeating: 0, count: n)
            s.getCharacters(&buffer, range: NSRange(location: 0, length: n))
            for i in 0..<n where buffer[i] == 10 { out.append(i + 1) }
        }
        starts = out
        valid = true
    }

    /// Brings the index up to date after an edit by re-reading only the edited text. `range`
    /// is the edited range in the new text and `delta` the change in length, as the text
    /// storage reports them.
    func edited(_ range: NSRange, changeInLength delta: Int, in s: NSString) {
        guard valid else { return }
        let oldEnd = NSMaxRange(range) - delta
        guard oldEnd >= range.location, NSMaxRange(range) <= s.length else { valid = false; return }
        // Line starts inside the replaced text go; the ones after it move by `delta`.
        var lo = 0, hi = starts.count
        while lo < hi {
            let mid = (lo + hi) / 2
            if starts[mid] > range.location { hi = mid } else { lo = mid + 1 }
        }
        let first = lo
        var last = first
        while last < starts.count, starts[last] <= oldEnd { last += 1 }
        var fresh: [Int] = []
        if range.length > 0 {
            var buffer = [unichar](repeating: 0, count: range.length)
            s.getCharacters(&buffer, range: range)
            for i in 0..<range.length where buffer[i] == 10 { fresh.append(range.location + i + 1) }
        }
        if delta != 0 { for i in last..<starts.count { starts[i] += delta } }
        starts.replaceSubrange(first..<last, with: fresh)
    }

    func lineCount(in s: NSString) -> Int { ensure(s); return starts.count }

    /// 1-based line number containing `location`.
    func lineNumber(at location: Int, in s: NSString) -> Int {
        ensure(s)
        var lo = 0, hi = starts.count - 1
        while lo < hi {
            let mid = (lo + hi + 1) / 2
            if starts[mid] <= location { lo = mid } else { hi = mid - 1 }
        }
        return lo + 1
    }

    /// Offset of the start of 1-based `line`, clamped to the last line.
    func location(ofLine line: Int, in s: NSString) -> Int {
        ensure(s)
        return starts[max(0, min(line - 1, starts.count - 1))]
    }
}

/// Draws ·, → and ¬ for spaces, tabs and line breaks when "Show Invisible Characters" is on.
nonisolated final class SourceLayoutManager: NSLayoutManager {
    var showsInvisibles = false
    var invisiblesColor = NSColor.tertiaryLabelColor
    var invisiblesFont = NSFont.monospacedSystemFont(ofSize: 13, weight: .regular)

    override func drawGlyphs(forGlyphRange glyphsToShow: NSRange, at origin: NSPoint) {
        super.drawGlyphs(forGlyphRange: glyphsToShow, at: origin)
        guard showsInvisibles, let storage = textStorage else { return }
        let s = storage.string as NSString
        let chars = characterRange(forGlyphRange: glyphsToShow, actualGlyphRange: nil)
        let attrs: [NSAttributedString.Key: Any] = [.font: invisiblesFont, .foregroundColor: invisiblesColor]
        for i in chars.location..<NSMaxRange(chars) {
            let symbol: String
            switch s.character(at: i) {
            case 32: symbol = "·"
            case 9: symbol = "→"
            case 10: symbol = "¬"
            default: continue
            }
            let g = glyphIndexForCharacter(at: i)
            let frag = lineFragmentRect(forGlyphAt: g, effectiveRange: nil, withoutAdditionalLayout: true)
            let p = location(forGlyphAt: g)
            let point = NSPoint(x: origin.x + frag.minX + p.x, y: origin.y + frag.minY + p.y - invisiblesFont.ascender)
            (symbol as NSString).draw(at: point, withAttributes: attrs)
        }
    }
}

/// The source editor: an `NSTextView` with TeX-aware typing, completion and navigation.
final class SourceTextView: NSTextView {
    weak var workspace: Workspace?
    /// Shared by every view of the same text, so one update serves them all.
    var lineIndex = LineIndex()
    var theme = EditorTheme.light
    var highlightsCurrentLine = true
    var autoClosesBrackets = true
    var autoClosesEnvironments = true
    var usesKeyBindings = true
    var matchesBraces = true
    var insertsSpaces = false
    var tabWidth = 4

    /// Tab jumps between • placeholders while a snippet is being filled in.
    private var snippetSessionActive = false
    /// Errors and warnings to write at the end of their lines.
    var inlineIssues: [Int: (severity: LogIssue.Severity, message: String)] = [:] { didSet { needsDisplay = true } }
    var showsInlineIssues = true { didSet { needsDisplay = true } }

    let hoverCard = HoverCard()
    private var hoverTimer: Timer?
    private var hoverArea: NSTrackingArea?

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let hoverArea { removeTrackingArea(hoverArea) }
        let area = NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self)
        addTrackingArea(area)
        hoverArea = area
    }

    override func mouseMoved(with event: NSEvent) {
        super.mouseMoved(with: event)
        hoverCard.hide()
        hoverTimer?.invalidate()
        let point = event.locationInWindow
        hoverTimer = Timer.scheduledTimer(withTimeInterval: 0.55, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.pointerRested(at: point) }
        }
    }

    override func mouseExited(with event: NSEvent) {
        super.mouseExited(with: event)
        hoverTimer?.invalidate()
        hoverCard.hide()
    }

    /// Completions offered while typing.
    let suggestions = SuggestionPopup()
    var suggestsWhileTyping = true
    var suggestionRange = NSRange(location: 0, length: 0)
    private var isTyping = false
    private var bracePair: [NSRange] = []
    private var flashRange: NSRange?

    var indentUnit: String { insertsSpaces ? String(repeating: " ", count: max(1, tabWidth)) : "\t" }
    private var ns: NSString { string as NSString }

    // MARK: Editing primitives

    /// Replaces `range` as one undoable edit and sets the selection relative to the new text.
    func replaceText(in range: NSRange, with text: String, select: NSRange? = nil) {
        guard shouldChangeText(in: range, replacementString: text) else { return }
        replaceCharacters(in: range, with: text)
        didChangeText()
        let length = (text as NSString).length
        if let select {
            setSelectedRange(NSRange(location: range.location + min(select.location, length), length: min(select.length, length - min(select.location, length))))
        } else {
            setSelectedRange(NSRange(location: range.location + length, length: 0))
        }
        scrollRangeToVisible(selectedRange())
    }

    func leadingWhitespace(at location: Int) -> String {
        let line = ns.lineRange(for: NSRange(location: min(location, ns.length), length: 0))
        var end = line.location
        while end < NSMaxRange(line), end < location, [32, 9].contains(ns.character(at: end)) { end += 1 }
        return ns.substring(with: NSRange(location: line.location, length: end - line.location))
    }

    /// Inserts a TeXShop-style snippet (`#SEL#`, `#INS#`, `#RET#`) over the selection.
    func insertSnippet(_ template: String) {
        let sel = selectedRange()
        let selected = ns.substring(with: sel)
        let exp = Snippet.expand(template, selection: selected, indent: leadingWhitespace(at: sel.location))
        replaceText(in: sel, with: exp.text, select: exp.selection)
        if exp.text.contains("•") { snippetSessionActive = true }
        window?.makeFirstResponder(self)
    }

    // MARK: Typing

    /// Runs an edit that should not dismiss the suggestion list (it will be refreshed after).
    func withTyping(_ body: () -> Void) {
        let was = isTyping
        isTyping = true
        body()
        isTyping = was
    }

    func beginSnippetSession() { snippetSessionActive = true }

    override func insertText(_ string: Any, replacementRange: NSRange) {
        withTyping { handleInsert(string, replacementRange: replacementRange) }
        if hasMarkedText() { return }
        if suggestsWhileTyping || suggestions.isVisible { refreshSuggestions() }
    }

    override func keyDown(with event: NSEvent) {
        hoverTimer?.invalidate()
        hoverCard.hide()
        if suggestions.isVisible {
            switch event.keyCode {
            case 125: suggestions.move(1); return                      // ↓
            case 126: suggestions.move(-1); return                     // ↑
            case 36, 76, 48:                                           // Return, Enter, Tab
                if let item = suggestions.current { accept(item); return }
            case 53: suggestions.hide(); return                        // Esc
            default: break
            }
        }
        super.keyDown(with: event)
    }

    /// Esc (or F5) asks for suggestions explicitly.
    override func complete(_ sender: Any?) {
        refreshSuggestions(manual: true)
    }

    override func resignFirstResponder() -> Bool {
        suggestions.hide()
        return super.resignFirstResponder()
    }

    private func handleInsert(_ string: Any, replacementRange: NSRange) {
        guard let s = string as? String, s.count == 1, !hasMarkedText() else {
            super.insertText(string, replacementRange: replacementRange)
            return
        }
        let sel = selectedRange()
        let prev: unichar = sel.location > 0 ? ns.character(at: sel.location - 1) : 0
        let next: unichar = NSMaxRange(sel) < ns.length ? ns.character(at: NSMaxRange(sel)) : 0
        let escaped = prev == 92

        if usesKeyBindings, !escaped, let template = AppLibrary.shared.keyBindings[s] {
            insertSnippet(template)
            return
        }

        if autoClosesBrackets, !escaped, let c = s.utf16.first {
            let pairs: [unichar: String] = [123: "}", 91: "]", 40: ")"]
            if let close = pairs[c] {
                if sel.length > 0 {
                    let inner = ns.substring(with: sel)
                    replaceText(in: sel, with: s + inner + close, select: NSRange(location: 1, length: sel.length))
                    return
                }
                // Only pair up when nothing is in the way.
                if next == 0 || next == 32 || next == 10 || next == 9 || next == 125 || next == 93 || next == 41 || next == 36 {
                    replaceText(in: sel, with: s + close, select: NSRange(location: 1, length: 0))
                    return
                }
            } else if c == 125 || c == 93 || c == 41, sel.length == 0, next == c, isAutoPaired(closerAt: sel.location) {
                // Type over the closer we inserted.
                setSelectedRange(NSRange(location: sel.location + 1, length: 0))
                flashMatch(forCloserAt: sel.location)
                return
            }
        }

        super.insertText(string, replacementRange: replacementRange)

        if matchesBraces, let c = s.utf16.first, BraceMatcher.isCloser(c) {
            flashMatch(forCloserAt: selectedRange().location - 1)
        }
    }

    /// A closer directly after the caret counts as "ours" when its opener is on the same line
    /// and the brackets on the line balance.
    private func isAutoPaired(closerAt location: Int) -> Bool {
        guard let open = BraceMatcher.match(in: ns, at: location) else { return false }
        let line = ns.lineRange(for: NSRange(location: location, length: 0))
        return open >= line.location
    }

    override func deleteBackward(_ sender: Any?) {
        let wasVisible = suggestions.isVisible
        withTyping { handleDeleteBackward(sender) }
        if wasVisible { refreshSuggestions() }
    }

    private func handleDeleteBackward(_ sender: Any?) {
        let sel = selectedRange()
        if autoClosesBrackets, sel.length == 0, sel.location > 0, sel.location < ns.length {
            let a = ns.character(at: sel.location - 1), b = ns.character(at: sel.location)
            let escaped = sel.location > 1 && ns.character(at: sel.location - 2) == 92
            if !escaped, (a == 123 && b == 125) || (a == 91 && b == 93) || (a == 40 && b == 41) {
                replaceText(in: NSRange(location: sel.location - 1, length: 2), with: "")
                return
            }
        }
        super.deleteBackward(sender)
    }

    override func insertNewline(_ sender: Any?) {
        let sel = selectedRange()
        let indent = leadingWhitespace(at: sel.location)
        let line = ns.lineRange(for: NSRange(location: sel.location, length: 0))
        let before = ns.substring(with: NSRange(location: line.location, length: sel.location - line.location))
        let after = ns.substring(with: NSRange(location: NSMaxRange(sel), length: max(0, NSMaxRange(line) - NSMaxRange(sel)))).trimmingCharacters(in: .whitespacesAndNewlines)

        if autoClosesEnvironments, sel.length == 0, after.isEmpty,
           let env = Self.environmentOpened(by: before), needsClosing(env) {
            let inner = env == "document" ? indent : indent + indentUnit
            let item = ["itemize", "enumerate", "description"].contains(env) ? "\\item " : ""
            let text = "\n" + inner + item + "\n" + indent + "\\end{\(env)}"
            replaceText(in: sel, with: text, select: NSRange(location: 1 + (inner as NSString).length + (item as NSString).length, length: 0))
            return
        }
        // A new \item on the next line of a list.
        replaceText(in: sel, with: "\n" + indent)
    }

    /// The environment name when `line` ends with `\begin{name}` (plus optional arguments).
    static func environmentOpened(by line: String) -> String? {
        guard let re = try? NSRegularExpression(pattern: #"\\begin\{([^}]+)\}(\[[^\]]*\]|\{[^}]*\})*\s*$"#) else { return nil }
        let nsline = line as NSString
        guard let m = re.firstMatch(in: line, range: NSRange(location: 0, length: nsline.length)) else { return nil }
        // Ignore commented-out lines.
        if let pct = line.firstIndex(of: "%"), line.distance(from: line.startIndex, to: pct) < m.range.location { return nil }
        return nsline.substring(with: m.range(at: 1))
    }

    /// True when `\begin{env}` outnumbers `\end{env}` in the document, i.e. this one is unclosed.
    private func needsClosing(_ env: String) -> Bool {
        let full = string
        let begins = full.components(separatedBy: "\\begin{\(env)}").count - 1
        let ends = full.components(separatedBy: "\\end{\(env)}").count - 1
        return begins > ends
    }

    override func insertTab(_ sender: Any?) {
        let sel = selectedRange()
        if snippetSessionActive {
            if selectMark(backwards: false, wrap: false) { return }
            snippetSessionActive = false
        }
        if sel.length > 0, ns.substring(with: sel).contains("\n") {
            shiftLines(outdent: false)
            return
        }
        if insertsSpaces {
            let line = ns.lineRange(for: NSRange(location: sel.location, length: 0))
            let column = sel.location - line.location
            let n = tabWidth - (column % max(1, tabWidth))
            replaceText(in: sel, with: String(repeating: " ", count: n))
        } else {
            super.insertTab(sender)
        }
    }

    override func insertBacktab(_ sender: Any?) {
        if snippetSessionActive, selectMark(backwards: true, wrap: false) { return }
        shiftLines(outdent: true)
    }

    override func mouseDown(with event: NSEvent) {
        snippetSessionActive = false
        hoverTimer?.invalidate()
        hoverCard.hide()
        if event.modifierFlags.contains(.command) {
            // ⌘-click on a key goes to what it names; anywhere else it finds the line in the PDF.
            if let exact = characterIndex(atWindowPoint: event.locationInWindow), workspace?.goToDefinition(at: exact) == true { return }
            let point = convert(event.locationInWindow, from: nil)
            let index = characterIndexForInsertion(at: point)
            setSelectedRange(NSRange(location: index, length: 0))
            workspace?.syncToPreview()
            return
        }
        super.mouseDown(with: event)
    }

    // MARK: Commands

    func commentSelection(uncomment: Bool) {
        let r = TeXEditing.comment(ns, lines: selectedRange(), uncomment: uncomment)
        replaceText(in: r.range, with: r.replacement, select: NSRange(location: 0, length: (r.replacement as NSString).length - (r.replacement.hasSuffix("\n") ? 1 : 0)))
    }

    func toggleComment() {
        let lines = ns.substring(with: ns.lineRange(for: selectedRange())).components(separatedBy: "\n").filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        let allCommented = !lines.isEmpty && lines.allSatisfy { $0.trimmingCharacters(in: .whitespaces).hasPrefix("%") }
        commentSelection(uncomment: allCommented)
    }

    func shiftLines(outdent: Bool) {
        let r = TeXEditing.indent(ns, lines: selectedRange(), unit: indentUnit, outdent: outdent)
        replaceText(in: r.range, with: r.replacement, select: NSRange(location: 0, length: (r.replacement as NSString).length - (r.replacement.hasSuffix("\n") ? 1 : 0)))
    }

    func closeEnvironment() {
        guard let env = TeXEditing.openEnvironment(in: ns, before: selectedRange().location) else { NSSound.beep(); return }
        replaceText(in: selectedRange(), with: "\\end{\(env)}")
    }

    func pasteAsComment() {
        guard let s = NSPasteboard.general.string(forType: .string) else { return }
        let commented = s.components(separatedBy: "\n").map { "% " + $0 }.joined(separator: "\n")
        replaceText(in: selectedRange(), with: commented)
    }

    func hardWrapSelection(width: Int) {
        var range = selectedRange()
        if range.length == 0 { range = NSRange(location: 0, length: ns.length) }
        let lines = ns.lineRange(for: range)
        let text = ns.substring(with: lines)
        let trailing = text.hasSuffix("\n")
        let wrapped = TeXEditing.hardWrap(trailing ? String(text.dropLast()) : text, width: width) + (trailing ? "\n" : "")
        if wrapped != text { replaceText(in: lines, with: wrapped, select: NSRange(location: 0, length: 0)) }
    }

    @discardableResult
    func selectMark(backwards: Bool, wrap: Bool = true, delete: Bool = false) -> Bool {
        let sel = selectedRange()
        let from = backwards ? sel.location : NSMaxRange(sel)
        var found = TeXEditing.nextMark(in: ns, from: from, backwards: backwards)
        if found == nil, wrap { found = TeXEditing.nextMark(in: ns, from: backwards ? ns.length : 0, backwards: backwards) }
        guard let r = found else { return false }
        if delete {
            replaceText(in: r, with: "")
        } else {
            setSelectedRange(r)
            scrollRangeToVisible(r)
        }
        return true
    }

    func goToLine(_ line: Int, column: Int = 0, select: Bool = true) {
        let start = lineIndex.location(ofLine: line, in: ns)
        let range = ns.lineRange(for: NSRange(location: start, length: 0))
        let contentLength = max(0, range.length - (NSMaxRange(range) <= ns.length && range.length > 0 && ns.character(at: NSMaxRange(range) - 1) == 10 ? 1 : 0))
        let target = select ? NSRange(location: range.location, length: contentLength)
            : NSRange(location: min(range.location + column, range.location + contentLength), length: 0)
        setSelectedRange(target)
        scrollRangeToVisible(target)
        centerSelectionInVisibleArea(nil)
        showFindIndicator(for: NSRange(location: range.location, length: max(contentLength, 1) > ns.length - range.location ? ns.length - range.location : max(contentLength, 0)))
        window?.makeFirstResponder(self)
    }

    func goTo(location: Int) {
        let loc = min(location, ns.length)
        let line = ns.lineRange(for: NSRange(location: loc, length: 0))
        let len = max(0, line.length - 1)
        setSelectedRange(NSRange(location: line.location, length: 0))
        scrollRangeToVisible(line)
        centerSelectionInVisibleArea(nil)
        if len > 0 { showFindIndicator(for: NSRange(location: line.location, length: len)) }
        window?.makeFirstResponder(self)
    }

    var cursorPosition: (line: Int, column: Int) {
        let loc = selectedRange().location
        let line = lineIndex.lineNumber(at: loc, in: ns)
        return (line, loc - lineIndex.location(ofLine: line, in: ns) + 1)
    }

    // MARK: Completion

    static func isWordCharacter(_ c: unichar) -> Bool {
        (c >= 65 && c <= 90) || (c >= 97 && c <= 122) || (c >= 48 && c <= 57) || c == 64 || c == 42
    }

    enum ReferenceKind: Equatable {
        case label, citation
        /// The key being defined in \label{…}: nothing to suggest, but it can be renamed.
        case labelDefinition
        /// A file name, as in \bibliography{…} or \includegraphics{…}.
        case file(extensions: [String], keepExtension: Bool)
    }

    /// When the caret is inside `\ref{…` or `\cite{…`, the key being typed.
    func referenceContext(at caret: Int) -> (kind: ReferenceKind, range: NSRange)? {
        let line = ns.lineRange(for: NSRange(location: caret, length: 0))
        var i = caret
        var keyStart = caret
        var sawComma = false
        while i > line.location {
            let c = ns.character(at: i - 1)
            if c == 125 || c == 10 { return nil }                 // } closes the argument
            if c == 44, !sawComma { keyStart = i; sawComma = true }  // ,
            if c == 123 { break }                                  // {
            i -= 1
        }
        guard i > line.location, ns.character(at: i - 1) == 123 else { return nil }
        if !sawComma { keyStart = i }
        while keyStart < caret, ns.character(at: keyStart) == 32 { keyStart += 1 }
        // Command name before the brace, skipping an optional [..].
        var j = i - 1
        if j > line.location, ns.character(at: j - 1) == 93 {
            while j > line.location, ns.character(at: j - 1) != 91 { j -= 1 }
            j -= 1
        }
        var k = j
        while k > line.location, Self.isWordCharacter(ns.character(at: k - 1)) { k -= 1 }
        guard k > line.location, ns.character(at: k - 1) == 92 else { return nil }
        let name = ns.substring(with: NSRange(location: k, length: j - k)).replacingOccurrences(of: "*", with: "")
        let range = NSRange(location: keyStart, length: caret - keyStart)
        switch name {
        case "label": return (.labelDefinition, range)
        case "bibliography": return (.file(extensions: ["bib"], keepExtension: false), range)
        case "addbibresource": return (.file(extensions: ["bib"], keepExtension: true), range)
        case "input", "include", "subfile", "includeonly": return (.file(extensions: ["tex"], keepExtension: false), range)
        case "includegraphics": return (.file(extensions: ["pdf", "png", "jpg", "jpeg", "eps"], keepExtension: true), range)
        default: break
        }
        if name.lowercased().contains("cite") { return (.citation, range) }
        if ["ref", "eqref", "pageref", "autoref", "cref", "Cref", "nameref", "vref", "labelcref"].contains(name) { return (.label, range) }
        return nil
    }

    override var rangeForUserCompletion: NSRange {
        let caret = selectedRange().location
        if let ctx = referenceContext(at: caret) { return ctx.range }
        var i = caret
        while i > 0, Self.isWordCharacter(ns.character(at: i - 1)) { i -= 1 }
        if i > 0 {
            let c = ns.character(at: i - 1)
            if c == 92 || c == 123 { i -= 1 }
        }
        return NSRange(location: i, length: caret - i)
    }

    /// The TeX word before the caret, for "Add Word" to the completion dictionary.
    var wordForCompletionDictionary: String? {
        let sel = selectedRange()
        if sel.length > 0 { return ns.substring(with: sel) }
        let r = rangeForUserCompletion
        return r.length > 1 ? ns.substring(with: r) : nil
    }

    // MARK: Brace matching and current line

    private func flashMatch(forCloserAt index: Int) {
        guard matchesBraces, index >= 0, let open = BraceMatcher.match(in: ns, at: index), let lm = layoutManager else { return }
        clearFlash()
        let r = NSRange(location: open, length: 1)
        flashRange = r
        lm.addTemporaryAttribute(.backgroundColor, value: theme.braceHighlight.nsColor.withAlphaComponent(0.45), forCharacterRange: r)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in self?.clearFlash() }
    }

    private func clearFlash() {
        guard let r = flashRange, let lm = layoutManager else { return }
        if NSMaxRange(r) <= ns.length { lm.removeTemporaryAttribute(.backgroundColor, forCharacterRange: r) }
        flashRange = nil
        applyBracePair()
    }

    /// Tints the bracket next to the caret and its partner.
    func updateBracePair() {
        guard let lm = layoutManager else { return }
        for r in bracePair where NSMaxRange(r) <= ns.length { lm.removeTemporaryAttribute(.backgroundColor, forCharacterRange: r) }
        bracePair = []
        guard matchesBraces, selectedRange().length == 0 else { return }
        let caret = selectedRange().location
        for candidate in [caret - 1, caret] where candidate >= 0 && candidate < ns.length {
            let c = ns.character(at: candidate)
            guard BraceMatcher.isOpener(c) || BraceMatcher.isCloser(c), let partner = BraceMatcher.match(in: ns, at: candidate, limit: 20_000) else { continue }
            bracePair = [NSRange(location: candidate, length: 1), NSRange(location: partner, length: 1)]
            break
        }
        applyBracePair()
    }

    private func applyBracePair() {
        guard let lm = layoutManager else { return }
        let color = theme.braceHighlight.nsColor.withAlphaComponent(0.22)
        for r in bracePair where NSMaxRange(r) <= ns.length { lm.addTemporaryAttribute(.backgroundColor, value: color, forCharacterRange: r) }
    }

    func forgetBracePair() { bracePair = []; flashRange = nil }

    override func drawBackground(in rect: NSRect) {
        super.drawBackground(in: rect)
        guard highlightsCurrentLine, selectedRange().length == 0, let lm = layoutManager, let tc = textContainer else { return }
        let caret = selectedRange().location
        let line = ns.lineRange(for: NSRange(location: caret, length: 0))
        var r: NSRect
        if line.length == 0 || (caret == ns.length && ns.length > 0 && ns.character(at: ns.length - 1) == 10) {
            r = lm.extraLineFragmentRect
            if r.height == 0 { r.size.height = lm.defaultLineHeight(for: font ?? .systemFont(ofSize: 13)) }
        } else {
            r = lm.boundingRect(forGlyphRange: lm.glyphRange(forCharacterRange: line, actualCharacterRange: nil), in: tc)
        }
        r.origin.x = 0
        r.size.width = bounds.width
        r.origin.y += textContainerOrigin.y
        theme.currentLine.nsColor.setFill()
        r.fill(using: .sourceOver)
    }

    /// Writes each problem beside the line it belongs to, so there's no need to open the console.
    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        guard showsInlineIssues, !inlineIssues.isEmpty, let lm = layoutManager, let tc = textContainer else { return }
        let text = ns
        guard text.length > 0 else { return }
        let visible = visibleRect
        // Only the lines being drawn are looked up; asking about the others would lay them out.
        let area = dirtyRect.intersection(visible).offsetBy(dx: -textContainerOrigin.x, dy: -textContainerOrigin.y)
        let chars = lm.characterRange(forGlyphRange: lm.glyphRange(forBoundingRect: area, in: tc), actualGlyphRange: nil)
        let firstLine = lineIndex.lineNumber(at: chars.location, in: text)
        let lastLine = lineIndex.lineNumber(at: NSMaxRange(chars), in: text)
        let font = NSFont.systemFont(ofSize: max(10, (self.font?.pointSize ?? 13) - 2))
        let style = NSMutableParagraphStyle()
        style.lineBreakMode = .byTruncatingTail
        let textHeight = font.ascender - font.descender

        for line in firstLine...lastLine {
            guard let issue = inlineIssues[line] else { continue }
            let start = lineIndex.location(ofLine: line, in: text)
            let range = text.lineRange(for: NSRange(location: start, length: 0))
            var fragment = lm.extraLineFragmentRect
            var usedMaxX = fragment.minX
            if range.length > 0 {
                let last = min(max(range.location, NSMaxRange(range) - 1), text.length - 1)
                let g = lm.glyphIndexForCharacter(at: last)
                fragment = lm.lineFragmentRect(forGlyphAt: g, effectiveRange: nil)
                usedMaxX = lm.lineFragmentUsedRect(forGlyphAt: g, effectiveRange: nil).maxX
            }
            let y = fragment.minY + textContainerOrigin.y
            guard fragment.height > 0, y + fragment.height >= dirtyRect.minY, y <= dirtyRect.maxY else { continue }

            let tint: NSColor = issue.severity == .error ? .systemRed : .systemOrange
            let attrs: [NSAttributedString.Key: Any] = [
                .font: font, .paragraphStyle: style,
                .foregroundColor: theme.isDark ? tint.blended(withFraction: 0.35, of: .white) ?? tint : tint.blended(withFraction: 0.25, of: .black) ?? tint,
            ]
            let message = issue.message as NSString
            let wanted = message.size(withAttributes: attrs).width + 18
            let right = visible.maxX - 12
            let textEnd = usedMaxX + textContainerOrigin.x + 14
            // Beside the text when there's room; otherwise over the end of the line, as Xcode does.
            var width = min(wanted, visible.width * 0.62)
            if right - textEnd >= 140 { width = min(wanted, right - textEnd) }
            let pill = NSRect(x: right - width, y: y + 2, width: width, height: fragment.height - 4)
            (theme.background.nsColor.blended(withFraction: theme.isDark ? 0.26 : 0.14, of: tint) ?? tint).setFill()
            NSBezierPath(roundedRect: pill, xRadius: 5, yRadius: 5).fill()
            message.draw(in: NSRect(x: pill.minX + 9, y: pill.minY + (pill.height - textHeight) / 2 - 0.5, width: pill.width - 16, height: textHeight + 2), withAttributes: attrs)
        }
    }

    override func setSelectedRanges(_ ranges: [NSValue], affinity: NSSelectionAffinity, stillSelecting: Bool) {
        super.setSelectedRanges(ranges, affinity: affinity, stillSelecting: stillSelecting)
        if !isTyping { suggestions.hide() }
        if highlightsCurrentLine { needsDisplay = true }
    }

    // Double-clicking a bracket selects what it encloses.
    override func selectionRange(forProposedRange proposed: NSRange, granularity: NSSelectionGranularity) -> NSRange {
        if granularity == .selectByWord, proposed.location < ns.length {
            let c = ns.character(at: proposed.location)
            if BraceMatcher.isOpener(c) || BraceMatcher.isCloser(c), let partner = BraceMatcher.match(in: ns, at: proposed.location) {
                let lo = min(proposed.location, partner), hi = max(proposed.location, partner)
                return NSRange(location: lo, length: hi - lo + 1)
            }
            // \command selects with its backslash.
            let r = super.selectionRange(forProposedRange: proposed, granularity: granularity)
            if r.location > 0, ns.character(at: r.location - 1) == 92 { return NSRange(location: r.location - 1, length: r.length + 1) }
            return r
        }
        return super.selectionRange(forProposedRange: proposed, granularity: granularity)
    }

    // MARK: Dropping files

    override var acceptableDragTypes: [NSPasteboard.PasteboardType] { super.acceptableDragTypes + [.fileURL] }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        let pb = sender.draggingPasteboard
        guard let urls = pb.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL], !urls.isEmpty else {
            return super.performDragOperation(sender)
        }
        let point = convert(sender.draggingLocation, from: nil)
        let index = characterIndexForInsertion(at: point)
        let base = workspace?.rootURL?.deletingLastPathComponent() ?? workspace?.fileURL?.deletingLastPathComponent()
        let text = urls.map { Self.insertion(for: $0, relativeTo: base) }.joined(separator: "\n")
        replaceText(in: NSRange(location: index, length: 0), with: text)
        window?.makeFirstResponder(self)
        return true
    }

    /// What to insert when a file is dropped on the source: a graphic becomes `\includegraphics`,
    /// a TeX file `\input`, a bibliography `\bibliography`.
    static func insertion(for url: URL, relativeTo base: URL?) -> String {
        var path = url.path
        if let base {
            let b = base.standardizedFileURL.path
            let u = url.standardizedFileURL.path
            if u.hasPrefix(b + "/") { path = String(u.dropFirst(b.count + 1)) }
        }
        let ext = url.pathExtension.lowercased()
        let noExt = (path as NSString).deletingPathExtension
        switch ext {
        case "pdf", "png", "jpg", "jpeg", "eps", "tif", "tiff", "gif": return "\\includegraphics[width=\\linewidth]{\(path)}"
        case "tex", "ltx": return "\\input{\(noExt)}"
        case "bib": return "\\bibliography{\(noExt)}"
        case "sty": return "\\usepackage{\(noExt)}"
        case "cls": return "\\documentclass{\(noExt)}"
        default: return path
        }
    }
}

/// Line numbers and issue markers beside the editor.
final class LineNumberGutter: NSView {
    weak var textView: SourceTextView?
    var theme = EditorTheme.light { didSet { needsDisplay = true } }
    var font = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .regular) { didSet { needsDisplay = true } }
    /// Worst issue on each line of this file.
    var markers: [Int: LogIssue.Severity] = [:] { didSet { needsDisplay = true } }
    /// Lines edited since the file was saved (or committed).
    var changed = IndexSet() { didSet { if changed != oldValue { needsDisplay = true } } }
    /// Every message on each marked line, shown when the mark is clicked.
    var messages: [Int: [String]] = [:]
    private var popover: NSPopover?
    var onWidthChange: ((CGFloat) -> Void)?
    private var digits = 0

    override var isFlipped: Bool { true }
    override var isOpaque: Bool { true }

    override func viewDidMoveToSuperview() {
        super.viewDidMoveToSuperview()
        clipsToBounds = true   // numbers must not spill over the status line
    }

    func requiredWidth() -> CGFloat {
        guard let tv = textView else { return 36 }
        let count = tv.lineIndex.lineCount(in: tv.string as NSString)
        let d = max(3, String(count).count)
        let w = ("8" as NSString).size(withAttributes: [.font: font]).width
        return ceil(CGFloat(d) * w) + 30
    }

    func refresh() {
        guard let tv = textView else { return }
        let d = String(tv.lineIndex.lineCount(in: tv.string as NSString)).count
        if d != digits {
            digits = d
            onWidthChange?(requiredWidth())
        }
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        theme.background.nsColor.setFill()
        bounds.fill()
        guard let tv = textView, let lm = tv.layoutManager, let tc = tv.textContainer else { return }
        let s = tv.string as NSString
        let visible = tv.visibleRect
        let glyphs = lm.glyphRange(forBoundingRect: visible, in: tc)
        let chars = lm.characterRange(forGlyphRange: glyphs, actualGlyphRange: nil)
        let caretLine = tv.lineIndex.lineNumber(at: tv.selectedRange().location, in: s)
        let dim = theme.text.nsColor.withAlphaComponent(0.28)
        let strong = theme.text.nsColor.withAlphaComponent(0.7)
        let originY = tv.textContainerOrigin.y

        func drawNumber(_ n: Int, lineRect: NSRect) {
            let y = convert(NSPoint(x: 0, y: lineRect.minY + originY), from: tv).y
            let text = "\(n)" as NSString
            let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: n == caretLine ? strong : dim]
            let size = text.size(withAttributes: attrs)
            let lineHeight = lineRect.height
            text.draw(at: NSPoint(x: bounds.width - size.width - 12, y: y + (lineHeight - size.height) / 2), withAttributes: attrs)
            if changed.contains(n) {
                NSColor.controlAccentColor.withAlphaComponent(0.75).setFill()
                NSRect(x: bounds.width - 3.5, y: y, width: 2.5, height: lineHeight).fill()
            }
            if let severity = markers[n] {
                let color: NSColor = severity == .error ? .systemRed : severity == .warning ? .systemYellow : .systemGray
                color.setFill()
                NSBezierPath(ovalIn: NSRect(x: 7, y: y + (lineHeight - 6) / 2, width: 6, height: 6)).fill()
            }
        }

        var line = tv.lineIndex.lineNumber(at: chars.location, in: s)
        var idx = tv.lineIndex.location(ofLine: line, in: s)
        while idx < s.length, idx <= NSMaxRange(chars) {
            let range = s.lineRange(for: NSRange(location: idx, length: 0))
            let g = lm.glyphIndexForCharacter(at: idx)
            let frag = lm.lineFragmentRect(forGlyphAt: g, effectiveRange: nil, withoutAdditionalLayout: true)
            drawNumber(line, lineRect: frag)
            idx = NSMaxRange(range)
            line += 1
            if range.length == 0 { break }
        }
        // The empty line after a trailing newline (or an empty document).
        let extra = lm.extraLineFragmentRect
        if extra.height > 0, extra.intersects(visible.insetBy(dx: 0, dy: -extra.height)) {
            drawNumber(tv.lineIndex.lineCount(in: s), lineRect: extra)
        } else if s.length == 0 {
            drawNumber(1, lineRect: NSRect(x: 0, y: 0, width: 0, height: lm.defaultLineHeight(for: tv.font ?? font)))
        }
    }

    override func mouseDown(with event: NSEvent) {
        guard let tv = textView, let lm = tv.layoutManager, let tc = tv.textContainer else { return }
        let p = tv.convert(event.locationInWindow, from: nil)
        let index = lm.characterIndex(for: NSPoint(x: 0, y: p.y - tv.textContainerOrigin.y), in: tc, fractionOfDistanceBetweenInsertionPoints: nil)
        let s = tv.string as NSString
        let range = s.lineRange(for: NSRange(location: min(index, s.length), length: 0))
        let line = tv.lineIndex.lineNumber(at: range.location, in: s)
        if let texts = messages[line], !texts.isEmpty {
            // A marked line explains itself.
            popover?.close()
            guard let workspace = tv.workspace else { return }
            let pop = NSPopover()
            pop.behavior = .transient
            pop.contentViewController = NSHostingController(rootView: IssuePopover(workspace: workspace, line: line, messages: texts))
            let here = convert(event.locationInWindow, from: nil)
            pop.show(relativeTo: NSRect(x: 4, y: here.y - 6, width: 12, height: 12), of: self, preferredEdge: .maxX)
            popover = pop
            tv.setSelectedRange(NSRange(location: range.location, length: 0))
            return
        }
        tv.setSelectedRange(range)
        tv.window?.makeFirstResponder(tv)
    }
}
