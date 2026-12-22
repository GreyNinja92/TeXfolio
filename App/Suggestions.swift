import AppKit
import Observation
import SwiftUI
import TeXCore

/// One completion offered while typing.
struct Suggestion: Identifiable, Equatable {
    enum Kind: String { case command, environment, label, citation, file, word }

    var id: String { kind.rawValue + title }
    var title: String
    var kind: Kind
    /// A hint shown at the trailing edge, such as the abbreviation that expands to this.
    var detail: String = ""
    /// Snippet to insert (with `#INS#` markers); nil inserts `title` as plain text.
    var template: String?
}

@Observable
final class SuggestionModel {
    var items: [Suggestion] = []
    var selected = 0
    @ObservationIgnored var onPick: ((Suggestion) -> Void)?
}

/// The list of suggestions, floating on Liquid Glass just under the text being typed.
struct SuggestionList: View {
    let model: SuggestionModel
    static let rowHeight: CGFloat = 26
    static let width: CGFloat = 420

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(spacing: 0) {
                    ForEach(Array(model.items.enumerated()), id: \.element.id) { index, item in
                        HStack(spacing: 8) {
                            Image(systemName: symbol(item.kind))
                                .font(.caption)
                                .foregroundStyle(index == model.selected ? AnyShapeStyle(.white.opacity(0.9)) : AnyShapeStyle(.tertiary))
                                .frame(width: 14)
                            Text(item.title)
                                .font(.system(size: 12.5, design: .monospaced))
                                .lineLimit(1)
                                .truncationMode(.tail)
                                .layoutPriority(1)
                            Spacer(minLength: 6)
                            if !item.detail.isEmpty {
                                Text(item.detail)
                                    .font(.caption)
                                    .foregroundStyle(index == model.selected ? AnyShapeStyle(.white.opacity(0.75)) : AnyShapeStyle(.secondary))
                                    .lineLimit(1)
                            }
                        }
                        .foregroundStyle(index == model.selected ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
                        .padding(.horizontal, 8)
                        .frame(height: Self.rowHeight)
                        .background {
                            if index == model.selected { RoundedRectangle(cornerRadius: 7).fill(.tint) }
                        }
                        .contentShape(.rect)
                        .onTapGesture { model.onPick?(item) }
                        .id(index)
                    }
                }
                .padding(5)
            }
            .scrollIndicators(.never)
            .onChange(of: model.selected) { _, new in proxy.scrollTo(new) }
        }
        .frame(width: Self.width)
    }

    func symbol(_ kind: Suggestion.Kind) -> String {
        switch kind {
        case .command: "chevron.left.forwardslash.chevron.right"
        case .environment: "square.split.1x2"
        case .label: "tag"
        case .citation: "quote.opening"
        case .file: "doc"
        case .word: "text.cursor"
        }
    }
}

/// Shows and positions the suggestion list inside the editor.
final class SuggestionPopup {
    let model = SuggestionModel()
    private let glass = NSGlassEffectView()
    private var hosting: NSHostingView<SuggestionList>?
    weak var host: NSView?

    var isVisible: Bool { glass.superview != nil && !glass.isHidden }
    var current: Suggestion? { model.items.indices.contains(model.selected) ? model.items[model.selected] : nil }

    static let maxRows = 8

    func show(_ items: [Suggestion], anchor: NSRect, appearance: NSAppearance?) {
        guard let host, !items.isEmpty else { hide(); return }
        if hosting == nil {
            let view = NSHostingView(rootView: SuggestionList(model: model))
            hosting = view
            glass.contentView = view
            glass.cornerRadius = 12
            glass.setAccessibilityIdentifier("Suggestions")
        }
        if model.items != items {
            model.items = items
            model.selected = 0
        }
        glass.appearance = appearance
        let rows = CGFloat(min(items.count, Self.maxRows))
        let size = NSSize(width: SuggestionList.width, height: rows * SuggestionList.rowHeight + 10)
        // `anchor` is the text being completed, in the host's coordinates (flipped or not).
        var x = anchor.minX - 30
        x = max(8, min(x, host.bounds.width - size.width - 8))
        let below = host.isFlipped ? anchor.maxY + 4 : anchor.minY - 4 - size.height
        let above = host.isFlipped ? anchor.minY - 4 - size.height : anchor.maxY + 4
        let fitsBelow = host.isFlipped ? below + size.height <= host.bounds.height - 8 : below >= 8
        glass.frame = NSRect(x: x, y: fitsBelow ? below : above, width: size.width, height: size.height)
        if glass.superview !== host { host.addSubview(glass, positioned: .above, relativeTo: nil) }
        glass.isHidden = false
    }

    func hide() {
        guard glass.superview != nil else { return }
        glass.removeFromSuperview()
        model.items = []
        model.selected = 0
    }

    func move(_ delta: Int) {
        guard !model.items.isEmpty else { return }
        model.selected = (model.selected + delta + model.items.count) % model.items.count
    }
}

extension SourceTextView {
    /// What to offer at the caret. While typing, only TeX contexts trigger: a command being
    /// typed, an environment name after `\begin{`, or a key inside `\ref{…}` / `\cite{…}`.
    /// Asked for explicitly (Esc), abbreviations and plain words are matched too.
    func suggestionItems(manual: Bool) -> (range: NSRange, items: [Suggestion])? {
        let text = string as NSString
        let selection = selectedRange()
        guard selection.length == 0 else { return nil }
        let caret = selection.location

        if let context = referenceContext(at: caret) {
            let typed = text.substring(with: context.range)
            let prefix = typed.lowercased()
            switch context.kind {
            case .citation:
                // Match the key, or (after two letters) an author, a word of the title or the year.
                let entries = (workspace?.citations ?? []).filter { entry in
                    guard entry.key != typed else { return false }
                    return prefix.isEmpty || entry.key.lowercased().hasPrefix(prefix) || (prefix.count >= 2 && entry.searchText.contains(prefix))
                }
                let ranked = entries.filter { $0.key.lowercased().hasPrefix(prefix) } + entries.filter { !$0.key.lowercased().hasPrefix(prefix) }
                return ranked.isEmpty ? nil : (context.range, ranked.prefix(60).map { Suggestion(title: $0.key, kind: .citation, detail: $0.summary) })
            case .labelDefinition:
                return nil
            case .label:
                let pool = Array(Set(workspace?.labels.map(\.name) ?? []))
                let matches = pool.filter { (prefix.isEmpty || $0.lowercased().hasPrefix(prefix)) && $0 != typed }.sorted()
                return matches.isEmpty ? nil : (context.range, matches.prefix(60).map { Suggestion(title: $0, kind: .label) })
            case .file(let extensions, let keepExtension):
                let pool = workspace?.projectFiles(extensions: extensions, keepExtension: keepExtension) ?? []
                let matches = pool.filter { path in
                    guard path != typed else { return false }
                    return prefix.isEmpty || path.lowercased().hasPrefix(prefix) || (path as NSString).lastPathComponent.lowercased().hasPrefix(prefix)
                }
                return matches.isEmpty ? nil : (context.range, matches.prefix(60).map { Suggestion(title: $0, kind: .file) })
            }
        }

        var range = rangeForUserCompletion
        var prefix = text.substring(with: range)
        var inEnvironmentName = false
        if prefix.hasPrefix("{") {
            let before = text.substring(with: NSRange(location: max(0, range.location - 6), length: min(6, range.location)))
            if before.hasSuffix("\\begin") {
                inEnvironmentName = true
            } else if before.hasSuffix("\\end") {
                guard let open = TeXEditing.openEnvironment(in: text, before: range.location - 4), ("{" + open).hasPrefix(prefix), "{" + open != prefix || true else { return nil }
                return (range, [Suggestion(title: open, kind: .environment, detail: "close", template: "{\(open)}")])
            } else {
                range = NSRange(location: range.location + 1, length: range.length - 1)
                prefix = String(prefix.dropFirst())
            }
        }
        guard !prefix.isEmpty else { return nil }
        if !manual {
            let isCommand = prefix.hasPrefix("\\") && prefix.count >= 2
            guard isCommand || inEnvironmentName else { return nil }
        }

        var items: [Suggestion] = []
        var seen = Set<String>()
        for entry in AppLibrary.shared.completion.matches(for: prefix, limit: 40) {
            var title = entry.expansion
            if let r = title.range(of: "#RET#") { title = String(title[..<r.lowerBound]) }
            title = title.replacingOccurrences(of: "#INS#", with: "").replacingOccurrences(of: "#SEL#", with: "")
                .replacingOccurrences(of: "•", with: "")
            var kind = Suggestion.Kind.command
            if inEnvironmentName {
                kind = .environment
                title = title.trimmingCharacters(in: CharacterSet(charactersIn: "{}"))
                if let brace = title.firstIndex(of: "}") { title = String(title[..<brace]) }
            } else if title.hasPrefix("\\begin{") {
                kind = .environment
            } else if !title.hasPrefix("\\") {
                kind = .word
            }
            guard seen.insert(title).inserted else { continue }
            let detail = entry.abbreviation.map { $0 == prefix ? "" : $0 } ?? ""
            items.append(Suggestion(title: title, kind: kind, detail: detail, template: entry.expansion))
        }
        // Commands this document defines or already uses.
        if prefix.hasPrefix("\\"), prefix.count > 1,
           let re = try? NSRegularExpression(pattern: NSRegularExpression.escapedPattern(for: prefix) + "[A-Za-z@]+") {
            re.enumerateMatches(in: string, range: NSRange(location: 0, length: text.length)) { m, _, stop in
                guard let m, NSMaxRange(m.range) != caret else { return }
                let word = text.substring(with: m.range)
                if seen.insert(word).inserted { items.append(Suggestion(title: word, kind: .command, detail: "in document")) }
                if items.count > 60 { stop.pointee = true }
            }
        }
        // What continues the typed text comes first, shortest first; abbreviations follow.
        let ranked = items.enumerated().sorted { a, b in
            let pa = a.element.title.hasPrefix(prefix) || inEnvironmentName, pb = b.element.title.hasPrefix(prefix) || inEnvironmentName
            if pa != pb { return pa }
            if a.element.title.count != b.element.title.count { return a.element.title.count < b.element.title.count }
            return a.offset < b.offset
        }
        items = ranked.map(\.element)
        // Nothing to add when the only match is what has already been typed.
        if items.count == 1, items[0].title == prefix, !(items[0].template.map(Snippet.hasMarkers) ?? false) { return nil }
        return items.isEmpty ? nil : (range, items)
    }

    func refreshSuggestions(manual: Bool = false) {
        guard let found = suggestionItems(manual: manual), let host = suggestions.host else {
            suggestions.hide()
            if manual { NSSound.beep() }
            return
        }
        suggestionRange = found.range
        guard let lm = layoutManager, let tc = textContainer else { return }
        let glyphs = lm.glyphRange(forCharacterRange: NSRange(location: found.range.location, length: max(found.range.length, 0)), actualCharacterRange: nil)
        var rect = lm.boundingRect(forGlyphRange: glyphs, in: tc)
        if found.range.length == 0 {
            let g = lm.glyphIndexForCharacter(at: min(found.range.location, max(0, (string as NSString).length - 1)))
            let line = lm.lineFragmentRect(forGlyphAt: g, effectiveRange: nil)
            let p = (string as NSString).length == 0 ? .zero : lm.location(forGlyphAt: g)
            rect = NSRect(x: line.minX + p.x, y: line.minY, width: 1, height: line.height)
        }
        rect.origin.x += textContainerOrigin.x
        rect.origin.y += textContainerOrigin.y
        suggestions.model.onPick = { [weak self] item in self?.accept(item) }
        suggestions.show(found.items, anchor: host.convert(rect, from: self), appearance: enclosingScrollView?.appearance)
    }

    func accept(_ suggestion: Suggestion) {
        let text = string as NSString
        let caret = selectedRange().location
        var range = NSRange(location: suggestionRange.location, length: max(0, caret - suggestionRange.location))
        guard NSMaxRange(range) <= text.length else { suggestions.hide(); return }
        let typed = text.substring(with: range)
        var template = suggestion.template
        // Environment names are completed inside the braces of \begin{…}.
        if suggestion.kind == .environment, typed.hasPrefix("{"), let t = template, !t.hasPrefix("{") {
            template = t.hasPrefix("\\begin") ? String(t.dropFirst("\\begin".count)) : "{" + t
        }
        // TeXShop's completion files end most entries with a • to jump to afterwards. Left in
        // place it gets typeset, so the final one is dropped; marks inside the snippet stay.
        if let t = template, t.hasSuffix("•"), !t.hasSuffix("#INS#•") { template = String(t.dropLast()) }
        let expansion = template.map { Snippet.expand($0, indent: leadingWhitespace(at: range.location)) }
            ?? SnippetExpansion(text: suggestion.title, selection: nil)
        // Swallow the closing brace that auto-pairing added when the expansion brings its own.
        if expansion.text.hasPrefix("{"), NSMaxRange(range) < text.length, text.character(at: NSMaxRange(range)) == 125 {
            range.length += 1
        }
        suggestions.hide()
        withTyping {
            replaceText(in: range, with: expansion.text, select: expansion.selection)
        }
        if expansion.text.contains("•") { beginSnippetSession() }
    }
}
