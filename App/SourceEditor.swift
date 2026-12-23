import AppKit
import SwiftUI
import TeXCore

/// Everything about the editor's look and behaviour that comes from Settings.
struct EditorSettings: Equatable {
    var fontName = ""
    var fontSize = 13.0
    var theme = EditorTheme.light
    var showLineNumbers = true
    var showMinimap = true
    var highlightCurrentLine = true
    var syntaxColoring = true
    var expl3 = false
    var wrapLines = true
    var showInvisibles = false
    var tabWidth = 4
    var insertSpaces = false
    var autoCloseBrackets = true
    var autoCloseEnvironments = true
    var keyBindings = true
    var suggestWhileTyping = true
    var inlineIssues = true
    /// Just the text, in a centred column.
    var focus = false
    var matchBraces = true
    var spellCheck = true
    var spellIgnoresCommands = true
    var lineSpacing = 1.25

    var font: NSFont {
        if !fontName.isEmpty, let f = NSFont(name: fontName, size: fontSize) { return f }
        return .monospacedSystemFont(ofSize: fontSize, weight: .regular)
    }
}

/// Reads the editor preferences and resolves the theme for the current appearance.
struct EditorSettingsReader: DynamicProperty {
    @AppStorage(Prefs.fontName) var fontName = ""
    @AppStorage(Prefs.fontSize) var fontSize = 13.0
    @AppStorage(Prefs.theme) var themeName = "Automatic"
    @AppStorage(Prefs.showLineNumbers) var showLineNumbers = true
    @AppStorage(Prefs.showMinimap) var showMinimap = true
    @AppStorage(Prefs.highlightCurrentLine) var highlightCurrentLine = true
    @AppStorage(Prefs.syntaxColoring) var syntaxColoring = true
    @AppStorage(Prefs.expl3Syntax) var expl3 = false
    @AppStorage(Prefs.wrapLines) var wrapLines = true
    @AppStorage(Prefs.showInvisibles) var showInvisibles = false
    @AppStorage(Prefs.tabWidth) var tabWidth = 4
    @AppStorage(Prefs.insertSpaces) var insertSpaces = false
    @AppStorage(Prefs.autoCloseBrackets) var autoCloseBrackets = true
    @AppStorage(Prefs.autoCloseEnvironments) var autoCloseEnvironments = true
    @AppStorage(Prefs.keyBindings) var keyBindings = true
    @AppStorage(Prefs.suggestWhileTyping) var suggestWhileTyping = true
    @AppStorage(Prefs.inlineIssues) var inlineIssues = true
    @AppStorage(Prefs.matchBraces) var matchBraces = true
    @AppStorage(Prefs.spellCheck) var spellCheck = true
    @AppStorage(Prefs.spellIgnoresCommands) var spellIgnoresCommands = true
    @AppStorage(Prefs.lineSpacing) var lineSpacing = 1.25
    @Environment(\.colorScheme) var colorScheme

    var theme: EditorTheme {
        if themeName == "Automatic" { return colorScheme == .dark ? .dark : .light }
        return AppLibrary.shared.themes.first { $0.name == themeName } ?? (colorScheme == .dark ? .dark : .light)
    }

    var value: EditorSettings {
        EditorSettings(fontName: fontName, fontSize: fontSize, theme: theme, showLineNumbers: showLineNumbers, showMinimap: showMinimap,
                       highlightCurrentLine: highlightCurrentLine, syntaxColoring: syntaxColoring, expl3: expl3,
                       wrapLines: wrapLines, showInvisibles: showInvisibles, tabWidth: tabWidth, insertSpaces: insertSpaces,
                       autoCloseBrackets: autoCloseBrackets, autoCloseEnvironments: autoCloseEnvironments,
                       keyBindings: keyBindings, suggestWhileTyping: suggestWhileTyping, inlineIssues: inlineIssues, matchBraces: matchBraces, spellCheck: spellCheck,
                       spellIgnoresCommands: spellIgnoresCommands, lineSpacing: lineSpacing)
    }
}

/// Line numbers beside the text, with the minimap floating on glass over the top-right corner.
final class EditorContainerView: NSView {
    let scrollView = NSScrollView()
    let gutter = LineNumberGutter()
    let minimap = MinimapView()
    let minimapGlass = NSGlassEffectView()
    private var gutterWidth: NSLayoutConstraint!
    private var minimapHeight: NSLayoutConstraint!
    private var wantedMinimapHeight: CGFloat = 120

    static let minimapMargin: CGFloat = 12

    override init(frame: NSRect) {
        super.init(frame: frame)
        minimapGlass.contentView = minimap
        minimapGlass.cornerRadius = 14
        for view in [scrollView, gutter, minimapGlass] as [NSView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        gutterWidth = gutter.widthAnchor.constraint(equalToConstant: 40)
        minimapHeight = minimapGlass.heightAnchor.constraint(equalToConstant: wantedMinimapHeight)
        NSLayoutConstraint.activate([
            gutter.leadingAnchor.constraint(equalTo: leadingAnchor),
            gutter.topAnchor.constraint(equalTo: topAnchor),
            gutter.bottomAnchor.constraint(equalTo: bottomAnchor),
            gutterWidth,
            scrollView.leadingAnchor.constraint(equalTo: gutter.trailingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: trailingAnchor),
            scrollView.topAnchor.constraint(equalTo: topAnchor),
            scrollView.bottomAnchor.constraint(equalTo: bottomAnchor),
            // Clear of the scroller at the window edge.
            minimapGlass.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -(Self.minimapMargin + 6)),
            minimapGlass.topAnchor.constraint(equalTo: topAnchor, constant: Self.minimapMargin),
            minimapGlass.widthAnchor.constraint(equalToConstant: MinimapView.width),
            minimapHeight,
        ])
        minimap.onHeightChange = { [weak self] height in
            self?.wantedMinimapHeight = height
            self?.fitMinimap()
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func layout() {
        super.layout()
        fitMinimap()
    }

    /// As tall as the document's map, up to the height of the editor.
    private func fitMinimap() {
        let height = max(40, min(wantedMinimapHeight, bounds.height - 2 * Self.minimapMargin))
        if abs(minimapHeight.constant - height) > 0.5 { minimapHeight.constant = height }
    }

    func setGutter(width: CGFloat, hidden: Bool) {
        gutter.isHidden = hidden
        gutterWidth.constant = hidden ? 12 : width
    }

    func setMinimap(hidden: Bool) {
        minimapGlass.isHidden = hidden
    }
}

struct SourceEditor: NSViewRepresentable {
    let workspace: Workspace
    var settings: EditorSettings

    func makeNSView(context: Context) -> EditorContainerView {
        let controller = workspace.editor
        controller.apply(settings, force: true)
        return controller.container
    }

    func updateNSView(_ view: EditorContainerView, context: Context) {
        workspace.editor.apply(settings, force: false)
    }
}

/// Owns the text view for one document window: applies settings, colours syntax, and reports
/// edits and selection changes to the workspace.
final class EditorController: NSObject, NSTextViewDelegate, NSTextStorageDelegate {
    private(set) weak var workspace: Workspace?
    private let storage: NSTextStorage
    let container = EditorContainerView()
    private(set) var textView: SourceTextView!
    private var layoutManager: SourceLayoutManager!
    private var settings = EditorSettings()
    private var dirty: NSRange?
    private var highlightScheduled = false
    private var observers: [NSObjectProtocol] = []

    init(workspace: Workspace) {
        self.workspace = workspace
        storage = workspace.document.storage
    }

    func build() {
        let lm = SourceLayoutManager()
        lm.allowsNonContiguousLayout = true
        storage.addLayoutManager(lm)
        let tc = NSTextContainer(size: NSSize(width: 0, height: CGFloat.greatestFiniteMagnitude))
        tc.widthTracksTextView = true
        tc.lineFragmentPadding = 6
        lm.addTextContainer(tc)
        layoutManager = lm

        let tv = SourceTextView(frame: NSRect(x: 0, y: 0, width: 600, height: 400), textContainer: tc)
        tv.workspace = workspace
        tv.delegate = self
        tv.isRichText = false
        tv.importsGraphics = false
        tv.allowsUndo = true
        tv.usesFindBar = true
        tv.isIncrementalSearchingEnabled = true
        tv.isAutomaticQuoteSubstitutionEnabled = false
        tv.isAutomaticDashSubstitutionEnabled = false
        tv.isAutomaticTextReplacementEnabled = false
        tv.isAutomaticSpellingCorrectionEnabled = false
        tv.isAutomaticLinkDetectionEnabled = false
        tv.isAutomaticDataDetectionEnabled = false
        tv.isAutomaticTextCompletionEnabled = false
        tv.smartInsertDeleteEnabled = false
        tv.isGrammarCheckingEnabled = false
        tv.usesFontPanel = false
        tv.textContainerInset = NSSize(width: 8, height: 14)
        tv.minSize = NSSize(width: 0, height: 0)
        tv.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        tv.isVerticallyResizable = true
        tv.isHorizontallyResizable = false
        tv.autoresizingMask = [.width]
        tv.setAccessibilityIdentifier("SourceEditor")
        textView = tv

        let scroll = container.scrollView
        scroll.documentView = tv
        scroll.hasVerticalScroller = true
        scroll.hasHorizontalScroller = false
        scroll.autohidesScrollers = true
        scroll.borderType = .noBorder
        scroll.drawsBackground = true
        scroll.contentView.postsBoundsChangedNotifications = true

        tv.suggestions.host = container
        container.gutter.textView = tv
        container.minimap.textView = tv
        container.minimap.reload()
        container.gutter.onWidthChange = { [weak self] w in
            guard let self else { return }
            self.container.setGutter(width: w, hidden: !self.settings.showLineNumbers)
        }

        storage.delegate = self
        let nc = NotificationCenter.default
        observers.append(nc.addObserver(forName: NSView.boundsDidChangeNotification, object: scroll.contentView, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.container.gutter.needsDisplay = true
                self?.container.minimap.needsDisplay = true
                self?.textView?.suggestions.hide()
            }
        })
        observers.append(nc.addObserver(forName: NSView.frameDidChangeNotification, object: tv, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.container.gutter.needsDisplay = true
                self?.applyFocusInset()
            }
        })
        tv.postsFrameChangedNotifications = true
    }

    func teardown() {
        observers.forEach(NotificationCenter.default.removeObserver)
        observers = []
        if storage.delegate === self { storage.delegate = nil }
        if let layoutManager { storage.removeLayoutManager(layoutManager) }
        layoutManager = nil
    }

    // MARK: Settings

    /// The font, colour and paragraph style of plain text, worked out when settings change
    /// instead of on every keystroke.
    private var baseAttributes: [NSAttributedString.Key: Any] = [:]

    private func makeBaseAttributes() -> [NSAttributedString.Key: Any] {
        let p = NSMutableParagraphStyle()
        let space = (" " as NSString).size(withAttributes: [.font: settings.font]).width
        p.tabStops = []
        p.defaultTabInterval = space * CGFloat(max(1, settings.tabWidth))
        p.lineHeightMultiple = CGFloat(max(1, settings.lineSpacing))
        return [.font: settings.font, .foregroundColor: settings.theme.text.nsColor, .paragraphStyle: p]
    }

    func apply(_ new: EditorSettings, force: Bool) {
        guard force || new != settings else { return }
        let old = settings
        settings = new
        guard let tv = textView else { return }
        let theme = new.theme
        let appearanceChanged = force || old.font != new.font || old.theme != new.theme || old.tabWidth != new.tabWidth || old.lineSpacing != new.lineSpacing

        tv.theme = theme
        tv.highlightsCurrentLine = new.highlightCurrentLine
        tv.autoClosesBrackets = new.autoCloseBrackets
        tv.autoClosesEnvironments = new.autoCloseEnvironments
        tv.usesKeyBindings = new.keyBindings
        tv.suggestsWhileTyping = new.suggestWhileTyping
        tv.showsInlineIssues = new.inlineIssues
        if !new.suggestWhileTyping { tv.suggestions.hide() }
        tv.matchesBraces = new.matchBraces
        tv.insertsSpaces = new.insertSpaces
        tv.tabWidth = new.tabWidth
        tv.isContinuousSpellCheckingEnabled = new.spellCheck

        if appearanceChanged {
            baseAttributes = makeBaseAttributes()
            tv.backgroundColor = theme.background.nsColor
            tv.insertionPointColor = theme.insertionPoint.nsColor
            tv.font = new.font
            tv.textColor = theme.text.nsColor
            tv.defaultParagraphStyle = baseAttributes[.paragraphStyle] as? NSParagraphStyle
            tv.typingAttributes = baseAttributes
            if let sel = theme.selection {
                tv.selectedTextAttributes = [.backgroundColor: sel.nsColor]
            } else {
                tv.selectedTextAttributes = [.backgroundColor: NSColor.selectedTextBackgroundColor]
            }
            container.scrollView.backgroundColor = theme.background.nsColor
            // Dark themes get dark scrollers and find bar regardless of the system appearance.
            container.scrollView.appearance = NSAppearance(named: theme.isDark ? .darkAqua : .aqua)
            container.minimapGlass.appearance = NSAppearance(named: theme.isDark ? .darkAqua : .aqua)
            storage.beginEditing()
            storage.setAttributes(baseAttributes, range: NSRange(location: 0, length: storage.length))
            storage.endEditing()
            layoutManager.invisiblesFont = new.font
            layoutManager.invisiblesColor = theme.invisibles.nsColor
            container.gutter.theme = theme
            container.minimap.theme = theme
            container.gutter.font = .monospacedDigitSystemFont(ofSize: max(9, new.fontSize - 2), weight: .regular)
        }

        if force || old.wrapLines != new.wrapLines { applyWrapping() }
        if force || old.showInvisibles != new.showInvisibles {
            layoutManager.showsInvisibles = new.showInvisibles
            tv.needsDisplay = true
        }
        container.setGutter(width: container.gutter.requiredWidth(), hidden: !new.showLineNumbers || new.focus)
        container.setMinimap(hidden: !new.showMinimap || new.focus)
        applyFocusInset()
        if appearanceChanged || old.syntaxColoring != new.syntaxColoring || old.expl3 != new.expl3 { highlightAll() }
        tv.needsDisplay = true
        container.gutter.needsDisplay = true
    }

    private func applyWrapping() {
        guard let tv = textView, let tc = tv.textContainer else { return }
        let scroll = container.scrollView
        if settings.wrapLines {
            scroll.hasHorizontalScroller = false
            tv.isHorizontallyResizable = false
            tv.autoresizingMask = [.width]
            tc.widthTracksTextView = true
            tc.size = NSSize(width: scroll.contentSize.width, height: CGFloat.greatestFiniteMagnitude)
            tv.setFrameSize(NSSize(width: scroll.contentSize.width, height: tv.frame.height))
        } else {
            scroll.hasHorizontalScroller = true
            tv.isHorizontallyResizable = true
            tv.autoresizingMask = []
            tc.widthTracksTextView = false
            tc.size = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        }
        tv.sizeToFit()
    }

    /// In focus mode the text sits in a column about 76 characters wide, centred in the window.
    func applyFocusInset() {
        guard let tv = textView else { return }
        let width = container.scrollView.contentSize.width
        let inset = settings.focus ? max(8, floor((width - 760) / 2)) : 8
        let wanted = NSSize(width: inset, height: settings.focus ? 44 : 14)
        if abs(tv.textContainerInset.width - wanted.width) > 1 || tv.textContainerInset.height != wanted.height { tv.textContainerInset = wanted }
    }

    func zoom(by delta: Double) {
        let size = max(8, min(48, settings.fontSize + delta))
        Prefs.defaults.set(size, forKey: Prefs.fontSize)
    }

    // MARK: Syntax colouring

    /// Characters coloured per slice when a long document is coloured in the background.
    private static let colouringSlice = 60_000
    /// Where background colouring resumes; nil when there's none in progress.
    private var colouringCursor: Int?
    private var colouringGeneration = 0

    /// Colours the whole document. A long one gets what's on screen straight away and the
    /// rest in slices between events, so opening it or changing theme doesn't stall the window.
    func highlightAll() {
        colouringGeneration += 1
        let length = storage.length
        guard length > Self.colouringSlice else {
            colouringCursor = nil
            highlight(NSRange(location: 0, length: length))
            return
        }
        if let tv = textView, let lm = tv.layoutManager, let tc = tv.textContainer, !tv.visibleRect.isEmpty {
            let area = tv.visibleRect.offsetBy(dx: -tv.textContainerOrigin.x, dy: -tv.textContainerOrigin.y)
            highlight(lm.characterRange(forGlyphRange: lm.glyphRange(forBoundingRect: area, in: tc), actualGlyphRange: nil))
        }
        colouringCursor = 0
        colourNextSlice(generation: colouringGeneration)
    }

    private func colourNextSlice(generation: Int) {
        guard generation == colouringGeneration, let start = colouringCursor, layoutManager != nil else { return }
        let length = storage.length
        guard start < length else { colouringCursor = nil; return }
        let lines = SyntaxScanner.lineRange(storage.string as NSString, covering: NSRange(location: start, length: min(Self.colouringSlice, length - start)))
        highlight(lines)
        colouringCursor = NSMaxRange(lines)
        DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(4)) { [weak self] in self?.colourNextSlice(generation: generation) }
    }

    private func highlight(_ range: NSRange) {
        guard layoutManager != nil else { return }
        let s = storage.string as NSString
        let lines = SyntaxScanner.lineRange(s, covering: range)
        guard lines.length > 0 else { return }
        // Every view of this source (the split editor has its own) gets the same colours.
        let managers = storage.layoutManagers.filter { $0 is SourceLayoutManager }
        for lm in managers { lm.removeTemporaryAttribute(.foregroundColor, forCharacterRange: lines) }
        guard settings.syntaxColoring else { return }
        let theme = settings.theme
        var cache: [SyntaxKind: NSColor] = [:]
        for token in SyntaxScanner.scan(s, in: lines, expl3: settings.expl3) {
            let color = cache[token.kind] ?? {
                let c = theme.color(for: token.kind).nsColor
                cache[token.kind] = c
                return c
            }()
            for lm in managers { lm.addTemporaryAttribute(.foregroundColor, value: color, forCharacterRange: token.range) }
        }
    }

    nonisolated func textStorage(_ textStorage: NSTextStorage, willProcessEditing editedMask: NSTextStorageEditActions,
                                 range editedRange: NSRange, changeInLength delta: Int) {
        MainActor.assumeIsolated {
            // Text that arrives from a reload or a paste takes on the editor's font and colour.
            guard editedMask.contains(.editedCharacters), editedRange.length > 0 else { return }
            storage.setAttributes(baseAttributes, range: editedRange)
        }
    }

    nonisolated func textStorage(_ textStorage: NSTextStorage, didProcessEditing editedMask: NSTextStorageEditActions,
                                 range editedRange: NSRange, changeInLength delta: Int) {
        MainActor.assumeIsolated {
            guard editedMask.contains(.editedCharacters) else { return }
            // The line index and the minimap follow the edit itself, not the whole text.
            textView?.lineIndex.edited(editedRange, changeInLength: delta, in: storage.string as NSString)
            container.minimap.edited(editedRange)
            if let cursor = colouringCursor, editedRange.location < cursor { colouringCursor = max(editedRange.location, cursor + delta) }
            textView?.forgetBracePair()
            dirty = dirty.map { NSUnionRange($0, editedRange) } ?? editedRange
            guard !highlightScheduled else { return }
            highlightScheduled = true
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.highlightScheduled = false
                let length = self.storage.length
                if let d = self.dirty {
                    let loc = min(d.location, length)
                    self.highlight(NSRange(location: loc, length: min(d.length, length - loc)))
                }
                self.dirty = nil
                self.container.gutter.refresh()
                self.workspace?.textDidChange()
            }
        }
    }

    // MARK: Text view delegate

    func textViewDidChangeSelection(_ notification: Notification) {
        guard let tv = textView else { return }
        tv.updateBracePair()
        container.gutter.needsDisplay = true
        container.minimap.needsDisplay = true
        workspace?.selectionDidChange()
    }

    /// Keeps the spelling checker away from commands, keys and maths.
    func textView(_ view: NSTextView, shouldSetSpellingState value: Int, range affectedCharRange: NSRange) -> Int {
        guard settings.spellIgnoresCommands, value != 0 else { return value }
        let s = view.string as NSString
        guard NSMaxRange(affectedCharRange) <= s.length else { return value }
        if affectedCharRange.location > 0, s.character(at: affectedCharRange.location - 1) == 92 { return 0 }
        let line = s.lineRange(for: affectedCharRange)
        for token in SyntaxScanner.scan(s, in: line) {
            switch token.kind {
            case .command, .reference, .environment, .math, .directive:
                if NSIntersectionRange(token.range, affectedCharRange).length > 0 { return 0 }
            default: break
            }
        }
        return value
    }

    func undoManager(for view: NSTextView) -> UndoManager? {
        view.window?.undoManager
    }
}
