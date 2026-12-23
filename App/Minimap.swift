import AppKit
import TeXCore

/// A bird's-eye view of the source beside the editor: the shape of every line, section titles
/// you can read, error and warning ticks, and the part of the document on screen. Click or
/// drag to move through the document.
final class MinimapView: NSView {
    weak var textView: SourceTextView?
    var theme = EditorTheme.light { didSet { needsDisplay = true } }
    var sections: [OutlineItem] = [] { didSet { needsDisplay = true } }
    var issues: [(line: Int, severity: LogIssue.Severity, message: String)] = [] { didSet { needsDisplay = true } }

    /// Lines with a \todo or a TODO comment.
    var todos: [(line: Int, text: String)] = [] { didSet { needsDisplay = true } }

    static let width: CGFloat = 116
    /// Reports the height the whole map would like, so the floating panel can hug it.
    var onHeightChange: ((CGFloat) -> Void)?

    private struct Line {
        var indent: UInt8
        var length: UInt16
        var kind: Kind
    }

    private enum Kind: UInt8 { case blank, text, comment, command, heading, environment }

    private var lines: [Line] = []
    private let inset: CGFloat = 10
    private var trackingArea: NSTrackingArea?

    override var isFlipped: Bool { true }
    override var isOpaque: Bool { false }

    override func viewDidMoveToSuperview() {
        super.viewDidMoveToSuperview()
        clipsToBounds = true
        setAccessibilityIdentifier("Minimap")
        setAccessibilityLabel("Minimap")
    }

    // MARK: Model

    /// Re-reads the shape of every line: on opening, and when the text is replaced wholesale.
    func reload() {
        guard let tv = textView else { return }
        let s = tv.string as NSString
        let count = tv.lineIndex.lineCount(in: s)
        lines = shapes(in: s, range: NSRange(location: 0, length: s.length), count: count)
        onHeightChange?(CGFloat(lines.count) * 3 + 2 * inset)
        needsDisplay = true
    }

    /// Re-reads only the lines an edit touched. `range` is the edited range in the new text;
    /// the text view's line index must already reflect the edit.
    func edited(_ range: NSRange) {
        guard let tv = textView else { return }
        let s = tv.string as NSString
        let index = tv.lineIndex
        let newCount = index.lineCount(in: s)
        let first = index.lineNumber(at: range.location, in: s)
        let last = index.lineNumber(at: NSMaxRange(range), in: s)
        let removed = (last - first + 1) - (newCount - lines.count)
        guard !lines.isEmpty, removed >= 0, first - 1 + removed <= lines.count else { reload(); return }
        let from = index.location(ofLine: first, in: s)
        let to = last < newCount ? index.location(ofLine: last + 1, in: s) : s.length
        let fresh = shapes(in: s, range: NSRange(location: from, length: to - from), count: last - first + 1)
        lines.replaceSubrange((first - 1)..<(first - 1 + removed), with: fresh)
        if removed != fresh.count { onHeightChange?(CGFloat(lines.count) * 3 + 2 * inset) }
        needsDisplay = true
    }

    /// The shapes of `count` consecutive lines starting at the beginning of `range`.
    private func shapes(in s: NSString, range: NSRange, count: Int) -> [Line] {
        var out: [Line] = []
        out.reserveCapacity(count)
        let n = range.length
        var buffer = [unichar](repeating: 0, count: n)
        if n > 0 { s.getCharacters(&buffer, range: range) }

        func word(_ name: String, at start: Int, before end: Int) -> Bool {
            var k = start
            for unit in name.utf16 {
                guard k < end, buffer[k] == unit else { return false }
                k += 1
            }
            return true
        }

        var i = 0
        while out.count < count {
            var indent = 0
            var j = i
            while j < n, buffer[j] == 32 || buffer[j] == 9 { indent += buffer[j] == 9 ? 4 : 1; j += 1 }
            let start = j
            while j < n, buffer[j] != 10 { j += 1 }
            let length = j - start
            var kind = Kind.text
            if length == 0 {
                kind = .blank
            } else if buffer[start] == 37 {
                kind = .comment
            } else if buffer[start] == 92 {
                kind = .command
                let name = start + 1
                if word("section", at: name, before: j) || word("subsection", at: name, before: j) || word("subsubsection", at: name, before: j)
                    || word("chapter", at: name, before: j) || word("part{", at: name, before: j) || word("part*", at: name, before: j) {
                    kind = .heading
                } else if word("begin{", at: name, before: j) || word("end{", at: name, before: j) {
                    kind = .environment
                }
            }
            out.append(Line(indent: UInt8(min(indent, 40)), length: UInt16(min(length, 400)), kind: kind))
            i = j + 1
        }
        return out
    }

    // MARK: Geometry

    /// Vertical distance between lines: 3 pt when the document fits, never less than 2 pt.
    private var pitch: CGFloat {
        let fit = (bounds.height - 2 * inset) / CGFloat(max(lines.count, 1))
        return min(3, max(2, fit))
    }

    private var contentHeight: CGFloat { CGFloat(lines.count) * pitch + 2 * inset }

    /// How far the minimap itself is scrolled, following the editor proportionally.
    private var offset: CGFloat {
        let overflow = contentHeight - bounds.height
        guard overflow > 0, let tv = textView else { return 0 }
        let visible = tv.visibleRect
        let range = max(1, tv.bounds.height - visible.height)
        return overflow * min(1, max(0, visible.minY / range))
    }

    private func y(forLine line: Int) -> CGFloat {
        inset + CGFloat(line - 1) * pitch - offset
    }

    private func line(atY y: CGFloat) -> Int {
        min(max(1, Int((y + offset - inset) / pitch) + 1), max(lines.count, 1))
    }

    private func visibleLines() -> ClosedRange<Int>? {
        guard let tv = textView, let lm = tv.layoutManager, let tc = tv.textContainer else { return nil }
        let s = tv.string as NSString
        guard s.length > 0 else { return 1...1 }
        let glyphs = lm.glyphRange(forBoundingRect: tv.visibleRect, in: tc)
        let chars = lm.characterRange(forGlyphRange: glyphs, actualGlyphRange: nil)
        let first = tv.lineIndex.lineNumber(at: chars.location, in: s)
        let last = tv.lineIndex.lineNumber(at: max(chars.location, NSMaxRange(chars) - 1), in: s)
        return first...max(first, last)
    }

    // MARK: Drawing

    override func draw(_ dirtyRect: NSRect) {
        guard !lines.isEmpty else { return }
        let pitch = pitch
        let barHeight = max(1, pitch - 1)
        let maxX = bounds.width - 12
        let first = max(1, line(atY: dirtyRect.minY) - 1)
        let last = min(lines.count, line(atY: dirtyRect.maxY) + 1)
        guard first <= last else { return }

        // One bar per line, grouped by colour so each group is a single fill.
        var groups: [Kind: [NSRect]] = [:]
        for n in first...last {
            let l = lines[n - 1]
            guard l.kind != .blank else { continue }
            let x = inset + CGFloat(l.indent) * 1.1
            let w = min(CGFloat(l.length) * 0.82, maxX - x)
            guard w > 0 else { continue }
            groups[l.kind, default: []].append(NSRect(x: x, y: y(forLine: n), width: max(w, 2), height: barHeight))
        }
        let text = theme.text.nsColor
        let colors: [Kind: NSColor] = [
            .text: text.withAlphaComponent(0.26),
            .comment: text.withAlphaComponent(0.12),
            .command: theme.command.nsColor.withAlphaComponent(0.5),
            .heading: theme.command.nsColor.withAlphaComponent(0.95),
            .environment: theme.environment.nsColor.withAlphaComponent(0.55),
        ]
        for (kind, rects) in groups {
            colors[kind]?.setFill()
            rects.fill(using: .sourceOver)
        }

        // Errors and warnings along the right edge.
        for issue in issues where issue.line >= first - 2 && issue.line <= last + 2 {
            let color: NSColor = issue.severity == .error ? .systemRed : .systemYellow
            color.setFill()
            NSBezierPath(roundedRect: NSRect(x: bounds.width - 9, y: y(forLine: issue.line) - 1.5, width: 5, height: max(pitch + 2, 5)),
                         xRadius: 2, yRadius: 2).fill()
        }

        // Things to come back to.
        NSColor.systemPurple.setFill()
        for todo in todos where todo.line >= first - 2 && todo.line <= last + 2 {
            NSBezierPath(ovalIn: NSRect(x: bounds.width - 16, y: y(forLine: todo.line) - 1, width: 4.5, height: 4.5)).fill()
        }

        drawSectionLabels()

        // The part of the document on screen, laid over everything like a lens.
        if let visible = visibleLines() {
            let top = y(forLine: visible.lowerBound) - 2
            let bottom = y(forLine: visible.upperBound) + pitch + 2
            let rect = NSRect(x: 4, y: top, width: bounds.width - 8, height: max(bottom - top, 8))
            text.withAlphaComponent(theme.isDark ? 0.10 : 0.07).setFill()
            NSBezierPath(roundedRect: rect, xRadius: 6, yRadius: 6).fill()
        }

        // The line with the caret.
        if let tv = textView {
            let caret = tv.lineIndex.lineNumber(at: tv.selectedRange().location, in: tv.string as NSString)
            theme.braceHighlight.nsColor.setFill()
            NSBezierPath(roundedRect: NSRect(x: 4, y: y(forLine: caret) - 0.5, width: 3, height: max(barHeight, 3)), xRadius: 1.5, yRadius: 1.5).fill()
        }
    }

    /// Section titles, written over the bars so the map reads as an outline. A title that
    /// would sit on top of the one above slides down a little; if there's still no room,
    /// deeper headings give way first.
    private func drawSectionLabels() {
        var placed: [NSRect] = []
        let headings = sections.filter { $0.kind.isSectioning || $0.kind == .frame }
        let plate = theme.background.nsColor.withAlphaComponent(theme.isDark ? 0.62 : 0.78)
        for depthPass in 0...1 {
            for item in headings where (item.depth == 0) == (depthPass == 0) {
                let top = item.depth == 0
                let font = NSFont.systemFont(ofSize: top ? 9.5 : 9, weight: top ? .semibold : .regular)
                let color = theme.text.nsColor.withAlphaComponent(top ? 0.95 : 0.7)
                let x = inset - 3 + CGFloat(min(item.depth, 3)) * 6
                // Titles far outside the map aren't measured or placed.
                let lineY = y(forLine: item.line)
                guard lineY > -30, lineY < bounds.height + 30 else { continue }
                let title = item.title.isEmpty ? "Untitled" : item.title
                let style = NSMutableParagraphStyle()
                style.lineBreakMode = .byTruncatingTail
                let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color, .paragraphStyle: style]
                let width = min((title as NSString).size(withAttributes: attrs).width + 6, bounds.width - x - 12)
                var rect = NSRect(x: x, y: lineY - 5, width: width, height: 12)
                if let clash = placed.first(where: { $0.intersects(rect) }) {
                    let moved = rect.offsetBy(dx: 0, dy: clash.maxY - rect.minY + 1)
                    if moved.minY - rect.minY > 10 || placed.contains(where: { $0.intersects(moved) }) { continue }
                    rect = moved
                }
                guard rect.maxY > 0, rect.minY < bounds.height else { continue }
                placed.append(rect)
                plate.setFill()
                NSBezierPath(roundedRect: rect, xRadius: 3, yRadius: 3).fill()
                (title as NSString).draw(in: rect.insetBy(dx: 3, dy: -0.5), withAttributes: attrs)
            }
        }
    }

    // MARK: Interaction

    override func mouseDown(with event: NSEvent) {
        jump(to: event, moveCaret: true)
    }

    override func mouseDragged(with event: NSEvent) {
        jump(to: event, moveCaret: false)
    }

    private func jump(to event: NSEvent, moveCaret: Bool) {
        guard let tv = textView, let lm = tv.layoutManager, let tc = tv.textContainer else { return }
        let p = convert(event.locationInWindow, from: nil)
        var target = line(atY: p.y)
        // Snap to a nearby section or issue so small targets are easy to hit.
        if moveCaret {
            let candidates = sections.map(\.line) + issues.map(\.line) + todos.map(\.line)
            if let near = candidates.min(by: { abs($0 - target) < abs($1 - target) }), CGFloat(abs(near - target)) * pitch <= 5 { target = near }
        }
        let s = tv.string as NSString
        let location = tv.lineIndex.location(ofLine: target, in: s)
        if moveCaret {
            tv.setSelectedRange(NSRange(location: location, length: 0))
            tv.window?.makeFirstResponder(tv)
        }
        let range = s.lineRange(for: NSRange(location: location, length: 0))
        let glyphs = lm.glyphRange(forCharacterRange: range, actualCharacterRange: nil)
        let rect = lm.boundingRect(forGlyphRange: glyphs, in: tc)
        let visible = tv.visibleRect
        let y = max(0, min(rect.midY + tv.textContainerOrigin.y - visible.height / 2, tv.bounds.height - visible.height))
        tv.scroll(NSPoint(x: visible.minX, y: y))
        needsDisplay = true
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let trackingArea { removeTrackingArea(trackingArea) }
        let area = NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self)
        addTrackingArea(area)
        trackingArea = area
    }

    /// The tooltip names what is under the pointer: an issue first, otherwise the section.
    override func mouseMoved(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        let hovered = line(atY: p.y)
        let reach = max(1, Int(4 / pitch))
        if let issue = issues.first(where: { abs($0.line - hovered) <= reach }) {
            toolTip = "Line \(issue.line): \(issue.message)"
        } else if let todo = todos.first(where: { abs($0.line - hovered) <= reach }) {
            toolTip = "To do, line \(todo.line): \(todo.text)"
        } else if let section = sections.last(where: { $0.line <= hovered && $0.kind.isSectioning }) {
            toolTip = "\(section.title) · line \(hovered)"
        } else {
            toolTip = "Line \(hovered)"
        }
    }

    override func mouseExited(with event: NSEvent) {
        toolTip = nil
    }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .pointingHand)
    }
}
