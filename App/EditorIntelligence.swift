import AppKit
import PDFKit
import TeXCore

/// A small glass card shown beside the pointer: what a `\cite` or `\ref` points at.
final class HoverCard {
    private let glass = NSGlassEffectView()
    private let label = NSTextField(wrappingLabelWithString: "")
    weak var host: NSView?

    var isVisible: Bool { glass.superview != nil }

    func show(_ text: NSAttributedString, at point: NSPoint, appearance: NSAppearance?) {
        guard let host else { return }
        if glass.contentView == nil {
            label.isSelectable = false
            label.translatesAutoresizingMaskIntoConstraints = false
            let content = NSView()
            content.addSubview(label)
            NSLayoutConstraint.activate([
                label.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 12),
                label.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -12),
                label.topAnchor.constraint(equalTo: content.topAnchor, constant: 9),
                label.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -9),
            ])
            glass.contentView = content
            glass.cornerRadius = 11
        }
        glass.appearance = appearance
        label.attributedStringValue = text
        label.preferredMaxLayoutWidth = 320
        let size = label.sizeThatFits(NSSize(width: 320, height: 400))
        let frameSize = NSSize(width: min(344, size.width + 24), height: size.height + 18)
        // `point` is the pointer in the host's coordinates; sit just below it.
        var origin = NSPoint(x: point.x + 10, y: host.isFlipped ? point.y + 16 : point.y - 16 - frameSize.height)
        origin.x = max(8, min(origin.x, host.bounds.width - frameSize.width - 8))
        if !host.isFlipped, origin.y < 8 { origin.y = point.y + 16 }
        glass.frame = NSRect(origin: origin, size: frameSize)
        if glass.superview !== host { host.addSubview(glass, positioned: .above, relativeTo: nil) }
    }

    func hide() {
        if glass.superview != nil { glass.removeFromSuperview() }
    }
}

extension SourceTextView {
    /// The key under a character index inside `\ref{…}`, `\cite{…}`, `\input{…}` and friends.
    func key(at index: Int) -> (kind: ReferenceKind, key: String, range: NSRange)? {
        let text = string as NSString
        guard index >= 0, index <= text.length else { return nil }
        // Walk to the end of the key so the whole of it is found wherever it's clicked.
        var end = index
        while end < text.length {
            let c = text.character(at: end)
            if c == 125 || c == 44 || c == 10 { break }
            end += 1
        }
        guard end < text.length, text.character(at: end) != 10, let context = referenceContext(at: end) else { return nil }
        let key = text.substring(with: context.range).trimmingCharacters(in: .whitespaces)
        return key.isEmpty ? nil : (context.kind, key, context.range)
    }

    func characterIndex(atWindowPoint windowPoint: NSPoint) -> Int? {
        guard let lm = layoutManager, let tc = textContainer else { return nil }
        var p = convert(windowPoint, from: nil)
        p.x -= textContainerOrigin.x
        p.y -= textContainerOrigin.y
        var fraction: CGFloat = 0
        let glyph = lm.glyphIndex(for: p, in: tc, fractionOfDistanceThroughGlyph: &fraction)
        // Past the end of a line there's no glyph under the pointer.
        guard lm.boundingRect(forGlyphRange: NSRange(location: glyph, length: 1), in: tc).insetBy(dx: -2, dy: -2).contains(p) else { return nil }
        return lm.characterIndexForGlyph(at: glyph)
    }

    /// After the pointer rests on a key, say what it refers to.
    func pointerRested(at windowPoint: NSPoint) {
        guard let workspace, let host = suggestions.host, !suggestions.isVisible,
              let index = characterIndex(atWindowPoint: windowPoint), let found = key(at: index),
              let text = workspace.hoverText(for: found.kind, key: found.key) else {
            hoverCard.hide()
            return
        }
        hoverCard.host = host
        hoverCard.show(text, at: host.convert(windowPoint, from: nil), appearance: enclosingScrollView?.appearance)
    }

    /// Images on the clipboard (a screenshot, a copied figure) are saved beside the document
    /// and included; anything else pastes as usual.
    override func paste(_ sender: Any?) {
        let pb = NSPasteboard.general
        let hasText = pb.string(forType: .string) != nil
        let hasFiles = (pb.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL])?.isEmpty == false
        if !hasText, !hasFiles, let workspace, let data = pb.data(forType: .png) ?? pb.data(forType: .tiff).flatMap({ NSBitmapImageRep(data: $0)?.representation(using: .png, properties: [:]) }) {
            workspace.pasteImage(data)
            return
        }
        pasteAsPlainText(sender)
    }
}

extension Workspace {
    // MARK: Go to definition and hover

    /// Jumps to what the key at `index` names. Returns false when there's nothing there.
    func goToDefinition(at index: Int) -> Bool {
        guard let tv = textView, let found = tv.key(at: index) else { return false }
        switch found.kind {
        case .label, .labelDefinition:
            guard let label = labels.first(where: { $0.name == found.key }) else {
                alert = "There’s no \\label{\(found.key)} in this file."
                return true
            }
            tv.goTo(location: label.location)
        case .citation:
            for bib in bibFiles {
                guard let data = try? Data(contentsOf: bib) else { continue }
                let text = TextEncodings.decode(data).text as NSString
                let r = text.range(of: "{\(found.key),")
                if r.location != NSNotFound {
                    let line = text.substring(to: r.location).components(separatedBy: "\n").count
                    open(bib, line: line)
                    return true
                }
            }
            alert = "“\(found.key)” wasn’t found in the bibliography files beside this document."
        case .file(let extensions, _):
            guard let folder = rootURL?.deletingLastPathComponent() else { return true }
            let base = folder.appendingPathComponent(found.key)
            let candidates = [base] + extensions.map { base.appendingPathExtension($0) }
            guard let url = candidates.first(where: { FileManager.default.fileExists(atPath: $0.path) && !$0.hasDirectoryPath }) else {
                alert = "“\(found.key)” wasn’t found in the project folder."
                return true
            }
            if FileList.sourceExtensions.contains(url.pathExtension.lowercased()) { open(url) } else { NSWorkspace.shared.open(url) }
        }
        return true
    }

    func hoverText(for kind: SourceTextView.ReferenceKind, key: String) -> NSAttributedString? {
        let title: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 12, weight: .semibold), .foregroundColor: NSColor.labelColor]
        let body: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 11.5), .foregroundColor: NSColor.secondaryLabelColor]
        let hint: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 10.5), .foregroundColor: NSColor.tertiaryLabelColor]
        let out = NSMutableAttributedString()
        switch kind {
        case .citation:
            guard let entry = citations.first(where: { $0.key == key }) else {
                out.append(NSAttributedString(string: "“\(key)” isn’t in the bibliography", attributes: title))
                return out
            }
            out.append(NSAttributedString(string: entry.title.isEmpty ? key : entry.title, attributes: title))
            let who = [entry.author, entry.year].filter { !$0.isEmpty }.joined(separator: ", ")
            if !who.isEmpty { out.append(NSAttributedString(string: "\n" + who, attributes: body)) }
        case .label, .labelDefinition:
            guard let label = labels.first(where: { $0.name == key }) else {
                out.append(NSAttributedString(string: "No \\label{\(key)} in this file", attributes: title))
                return out
            }
            let section = outline.last { $0.location <= label.location && $0.kind.isSectioning }
            out.append(NSAttributedString(string: section?.title ?? "Line \(label.line)", attributes: title))
            // The line the label sits on, without the label itself.
            let ns = document.text as NSString
            var context = ns.substring(with: ns.lineRange(for: NSRange(location: min(label.location, ns.length), length: 0)))
            context = context.replacingOccurrences(of: "\\label{\(key)}", with: "").trimmingCharacters(in: .whitespacesAndNewlines)
            if !context.isEmpty, context != section?.title { out.append(NSAttributedString(string: "\n" + String(context.prefix(140)), attributes: body)) }
            out.append(NSAttributedString(string: "\nLine \(label.line)", attributes: hint))
            if kind == .labelDefinition { return out }
        case .file:
            return nil
        }
        out.append(NSAttributedString(string: "\n⌘-click to go there", attributes: hint))
        return out
    }

    // MARK: Rename label

    func renameLabel() {
        guard let tv = textView, let found = tv.key(at: tv.selectedRange().location),
              found.kind == .label || found.kind == .labelDefinition, let window = tv.window else {
            alert = "Put the cursor inside a \\label{…} or \\ref{…} to rename it."
            return
        }
        let old = found.key
        let field = NSTextField(string: old)
        field.frame = NSRect(x: 0, y: 0, width: 260, height: 24)
        let box = NSAlert()
        box.messageText = "Rename Label"
        box.informativeText = "Every \\label and reference to “\(old)” in this file is updated. Other files in the project aren’t changed."
        box.accessoryView = field
        box.addButton(withTitle: "Rename")
        box.addButton(withTitle: "Cancel")
        box.window.initialFirstResponder = field
        box.beginSheetModal(for: window) { [weak self] response in
            let new = field.stringValue.trimmingCharacters(in: .whitespaces)
            guard response == .alertFirstButtonReturn, !new.isEmpty, new != old else { return }
            self?.rename(label: old, to: new)
        }
    }

    private func rename(label old: String, to new: String) {
        guard let tv = textView,
              let re = try? NSRegularExpression(pattern: #"\\(?:label|ref|eqref|pageref|autoref|cref|Cref|nameref|vref|labelcref)\*?(?:\[[^\]]*\])?\{([^}]*)\}"#) else { return }
        let text = tv.string as NSString
        var edits: [(NSRange, String)] = []
        re.enumerateMatches(in: tv.string, range: NSRange(location: 0, length: text.length)) { m, _, _ in
            guard let m else { return }
            let keys = text.substring(with: m.range(at: 1)).components(separatedBy: ",")
            guard keys.contains(where: { $0.trimmingCharacters(in: .whitespaces) == old }) else { return }
            let replaced = keys.map { $0.trimmingCharacters(in: .whitespaces) == old ? $0.replacingOccurrences(of: old, with: new) : $0 }.joined(separator: ",")
            edits.append((m.range(at: 1), replaced))
        }
        guard !edits.isEmpty else { return }
        tv.undoManager?.beginUndoGrouping()
        for (range, replacement) in edits.reversed() { tv.replaceText(in: range, with: replacement) }
        tv.undoManager?.endUndoGrouping()
        tv.undoManager?.setActionName("Rename Label")
    }

    // MARK: Paste image, format

    func pasteImage(_ png: Data) {
        guard let folder = rootURL?.deletingLastPathComponent() else {
            alert = "Save the document first, so the image has a folder to go in."
            return
        }
        let figures = folder.appendingPathComponent("figures")
        let stamp = Date().formatted(.iso8601.year().month().day().time(includingFractionalSeconds: false).timeSeparator(.omitted).dateSeparator(.omitted))
            .replacingOccurrences(of: "T", with: "-").replacingOccurrences(of: "Z", with: "")
        let url = figures.appendingPathComponent("pasted-\(stamp).png")
        do {
            try FileManager.default.createDirectory(at: figures, withIntermediateDirectories: true)
            try png.write(to: url, options: .withoutOverwriting)
            insert(snippet: "\\includegraphics[width=0.8\\linewidth]{figures/\(url.lastPathComponent)}")
        } catch {
            alert = "The image couldn’t be saved: \(error.localizedDescription)"
        }
    }

    /// Re-indents the document by its environments and braces, as one undoable edit.
    func formatDocument() {
        guard let tv = textView else { return }
        let unit = Prefs.defaults.bool(forKey: Prefs.insertSpaces) ? String(repeating: " ", count: max(1, Prefs.defaults.integer(forKey: Prefs.tabWidth))) : "\t"
        let formatted = TeXFormatter.format(tv.string, indentUnit: unit)
        guard formatted != tv.string else { return }
        let line = tv.cursorPosition.line
        tv.replaceText(in: NSRange(location: 0, length: (tv.string as NSString).length), with: formatted, select: NSRange(location: 0, length: 0))
        tv.undoManager?.setActionName("Format Document")
        tv.goToLine(line, select: false)
    }

    // MARK: Equation preview

    /// Typesets the maths around the caret on its own and shows it above the line.
    func updateEquationPreview() {
        equationTask?.cancel()
        guard Prefs.defaults.bool(forKey: Prefs.equationPreview), let tv = textView, tv.selectedRange().length == 0, isTeXSource,
              let span = MathContext.span(in: tv.string as NSString, at: tv.selectedRange().location),
              span.source.count > 3, span.source.count < 4000 else {
            if equationPreview != nil { equationPreview = nil }
            return
        }
        let anchor = equationAnchor(for: span.range, in: tv)
        if let cached = equationCache[span.source] {
            equationPreview = EquationPreview(image: cached, anchor: anchor.top, below: anchor.bottom)
            return
        }
        let full = document.text
        let engine = ["xelatex", "xelatexmk"].contains(effectiveEngine.id) ? "xelatex" : ["lualatex", "lualatexmk"].contains(effectiveEngine.id) ? "lualatex" : "pdflatex"
        let directory = fileURL?.deletingLastPathComponent()
        let folder = equationFolder
        equationTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(450))
            guard !Task.isCancelled, let exe = EngineCatalog.locate(engine, searchPaths: Prefs.searchPaths) else { return }
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let source = folder.appendingPathComponent("equation.tex")
            guard (try? Data(MathContext.standaloneDocument(for: span, fullText: full).utf8).write(to: source)) != nil else { return }
            var environment = EngineCatalog.environment(searchPaths: Prefs.searchPaths)
            if let directory { environment["TEXINPUTS"] = directory.path + "//:" + (environment["TEXINPUTS"] ?? "") }
            let result = await Shell.run(exe, ["-interaction=batchmode", "-halt-on-error", "equation.tex"], in: folder, environment: environment)
            guard !Task.isCancelled, let self else { return }
            guard result.status == 0, let page = PDFDocument(url: folder.appendingPathComponent("equation.pdf"))?.page(at: 0) else {
                // Half-typed maths won't compile; keep quiet until it does.
                self.equationPreview = nil
                return
            }
            let bounds = page.bounds(for: .cropBox)
            let image = page.thumbnail(of: NSSize(width: bounds.width * 3, height: bounds.height * 3), for: .cropBox)
            image.size = NSSize(width: bounds.width * 1.35, height: bounds.height * 1.35)
            if self.equationCache.count > 60 { self.equationCache.removeAll() }
            self.equationCache[span.source] = image
            self.equationPreview = EquationPreview(image: image, anchor: anchor.top, below: anchor.bottom)
        }
    }

    /// Where the maths starts (top of its first line) and ends (bottom of its last line), as
    /// top-left-origin points in the editor's space.
    private func equationAnchor(for range: NSRange, in tv: SourceTextView) -> (top: CGPoint, bottom: CGFloat) {
        guard let host = tv.suggestions.host, let lm = tv.layoutManager, let tc = tv.textContainer, range.length > 0 else { return (.zero, 0) }
        func rect(at location: Int) -> NSRect {
            let glyphs = lm.glyphRange(forCharacterRange: NSRange(location: location, length: 1), actualCharacterRange: nil)
            var r = lm.boundingRect(forGlyphRange: glyphs, in: tc)
            r.origin.x += tv.textContainerOrigin.x
            r.origin.y += tv.textContainerOrigin.y
            return host.convert(r, from: tv)
        }
        let first = rect(at: range.location), last = rect(at: NSMaxRange(range) - 1)
        let top = host.isFlipped ? first.minY : host.bounds.height - first.maxY
        let bottom = host.isFlipped ? last.maxY : host.bounds.height - last.minY
        return (CGPoint(x: first.minX, y: top), bottom)
    }

    // MARK: Projects

    /// Windows of one project gather as tabs of a single window.
    func joinProjectTabs() {
        guard let window = textView?.window, let root = rootURL else { return }
        window.tabbingIdentifier = "project:" + root.path
        window.tabbingMode = .preferred
        guard let sibling = AppLibrary.shared.siblings(of: self).compactMap({ $0.textView?.window }).first(where: { $0 !== window }),
              !(sibling.tabbedWindows ?? []).contains(window) else { return }
        sibling.addTabbedWindow(window, ordered: .above)
        window.makeKeyAndOrderFront(nil)
    }

    /// This tab came to the front. In a project every tab shows the same PDF, so bring the
    /// preview to the part that belongs to this file.
    func windowBecameActive() {
        AppLibrary.shared.activeWorkspace = self
        guard !AppLibrary.shared.siblings(of: self).isEmpty, !isTypesetting else { return }
        if let url = pdfURL, let modified = (try? FileManager.default.attributesOfItem(atPath: url.path))?[.modificationDate] as? Date,
           modified > (previewLoadedAt ?? .distantPast) {
            refreshPreview()
        }
        syncToPreview(quiet: true)
    }

    /// Another tab of this project was typeset: show its result here too.
    func adoptProjectResult(from other: Workspace) {
        refreshPreview()
        issues = other.issues
        status = other.status
        updateGutterMarkers()
    }

    /// The text git has for this file at HEAD, for change bars measured against the last commit.
    func refreshGitBaseline() {
        guard let file = fileURL else { return }
        Task {
            let result = await Shell.run(URL(fileURLWithPath: "/usr/bin/git"), ["show", "HEAD:./" + file.lastPathComponent], in: file.deletingLastPathComponent())
            gitBaseline = result.status == 0 ? result.output : nil
            analyze(immediately: true)
        }
    }
}

struct EquationPreview: Equatable {
    var image: NSImage
    /// Top of the maths' first line.
    var anchor: CGPoint
    /// Bottom of its last line, used when there's no room above.
    var below: CGFloat
}

extension AppLibrary {
    /// Other open documents that belong to the same project (share a root file).
    func siblings(of workspace: Workspace) -> [Workspace] {
        guard let root = workspace.rootURL?.standardizedFileURL else { return [] }
        return allWorkspaces.filter { $0 !== workspace && $0.rootURL?.standardizedFileURL == root }
    }
}
