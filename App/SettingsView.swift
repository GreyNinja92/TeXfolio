import AppKit
import SwiftUI
import TeXCore

struct SettingsView: View {
    var body: some View {
        TabView {
            Tab("Editor", systemImage: "character.cursor.ibeam") { EditorSettingsPane() }
            Tab("Appearance", systemImage: "paintpalette") { AppearanceSettingsPane() }
            Tab("Typesetting", systemImage: "play.rectangle") { TypesettingSettingsPane() }
            Tab("Preview", systemImage: "doc.richtext") { PreviewSettingsPane() }
            Tab("Assistant", systemImage: "sparkles") { AssistantSettingsPane() }
            Tab("Shortcuts", systemImage: "keyboard") { ShortcutsSettingsPane() }
            Tab("Library", systemImage: "books.vertical") { LibrarySettingsPane() }
        }
        .frame(width: 580, height: 600)
    }
}

struct EditorSettingsPane: View {
    @AppStorage(Prefs.tabWidth) private var tabWidth = 4
    @AppStorage(Prefs.insertSpaces) private var insertSpaces = false
    @AppStorage(Prefs.wrapLines) private var wrapLines = true
    @AppStorage(Prefs.showLineNumbers) private var showLineNumbers = true
    @AppStorage(Prefs.highlightCurrentLine) private var highlightCurrentLine = true
    @AppStorage(Prefs.showInvisibles) private var showInvisibles = false
    @AppStorage(Prefs.autoCloseBrackets) private var autoCloseBrackets = true
    @AppStorage(Prefs.autoCloseEnvironments) private var autoCloseEnvironments = true
    @AppStorage(Prefs.keyBindings) private var keyBindings = true
    @AppStorage(Prefs.suggestWhileTyping) private var suggestWhileTyping = true
    @AppStorage(Prefs.liveCheck) private var liveCheck = "full"
    @AppStorage(Prefs.inlineIssues) private var inlineIssues = true
    @AppStorage(Prefs.equationPreview) private var equationPreview = true
    @AppStorage(Prefs.changeBars) private var changeBars = "saved"
    @AppStorage(Prefs.matchBraces) private var matchBraces = true
    @AppStorage(Prefs.spellCheck) private var spellCheck = true
    @AppStorage(Prefs.spellIgnoresCommands) private var spellIgnoresCommands = true
    @AppStorage(Prefs.defaultEncoding) private var defaultEncoding = Int(String.Encoding.utf8.rawValue)
    @AppStorage(Prefs.newDocumentTemplate) private var newTemplate = "Article"
    @AppStorage(Prefs.hardWrapWidth) private var hardWrapWidth = 80

    var body: some View {
        Form {
            Section("New Documents") {
                Picker("Start from", selection: $newTemplate) {
                    ForEach(Template.builtins) { Text($0.name).tag($0.name) }
                }
                Picker("Encoding", selection: $defaultEncoding) {
                    ForEach(TextEncodings.choices) { Text($0.name).tag(Int($0.encoding.rawValue)) }
                }
                .help("Used for new documents, and to read files that aren’t valid UTF-8 and have no “% !TEX encoding” line.")
            }
            Section("Typing") {
                Toggle("Suggest completions while typing", isOn: $suggestWhileTyping)
                    .help("Commands, environments, labels and citation keys appear as you type. Press Tab or Return to accept, Esc to dismiss. With this off, press Esc to ask for suggestions.")
                Toggle("Close brackets automatically", isOn: $autoCloseBrackets)
                Toggle("Close environments when you press Return after \\begin{…}", isOn: $autoCloseEnvironments)
                Toggle("Replace typed characters with TeX (key bindings)", isOn: $keyBindings)
                    .help("For example, typing ∞ inserts \\infty. Edit the list from Source ▸ Key Bindings.")
                Toggle("Highlight matching brackets", isOn: $matchBraces)
            }
            Section("Checking") {
                Picker("Check as you type", selection: $liveCheck) {
                    Text("Structure, references and TeX errors").tag("full")
                    Text("Structure and references only").tag("quick")
                    Text("Off").tag("off")
                }
                .help("Structure checks read the source: brackets, environments, labels and citations. TeX errors come from a draft run in the background a moment after you stop typing; it writes no PDF and never touches your folder.")
                Toggle("Show messages beside the line", isOn: $inlineIssues)
            }
            Section("While Editing") {
                Toggle("Preview the equation at the cursor", isOn: $equationPreview)
                    .help("Typesets just the maths you’re in and shows it above the line.")
                Picker("Mark changed lines since", selection: $changeBars) {
                    Text("The last save").tag("saved")
                    Text("The last git commit").tag("git")
                    Text("Don’t mark").tag("off")
                }
            }
            Section("Indentation") {
                Picker("Tab key inserts", selection: $insertSpaces) {
                    Text("A tab").tag(false)
                    Text("Spaces").tag(true)
                }
                Stepper("Tab width: \(tabWidth) spaces", value: $tabWidth, in: 1...12)
                Stepper("Hard wrap at column \(hardWrapWidth)", value: $hardWrapWidth, in: 40...200, step: 4)
            }
            Section("Display") {
                Toggle("Wrap lines to the window", isOn: $wrapLines)
                Toggle("Show line numbers", isOn: $showLineNumbers)
                Toggle("Highlight the current line", isOn: $highlightCurrentLine)
                Toggle("Show invisible characters", isOn: $showInvisibles)
            }
            Section("Spelling") {
                Toggle("Check spelling while typing", isOn: $spellCheck)
                Toggle("Skip commands, keys and maths", isOn: $spellIgnoresCommands).disabled(!spellCheck)
            }
        }
        .formStyle(.grouped)
    }
}

struct AppearanceSettingsPane: View {
    @AppStorage(Prefs.theme) private var theme = "Automatic"
    @AppStorage(Prefs.appearance) private var appearance = "system"
    @AppStorage(Prefs.fontName) private var fontName = ""
    @AppStorage(Prefs.fontSize) private var fontSize = 13.0
    @AppStorage(Prefs.lineSpacing) private var lineSpacing = 1.25
    @AppStorage(Prefs.syntaxColoring) private var syntaxColoring = true
    @AppStorage(Prefs.expl3Syntax) private var expl3 = false
    @Environment(\.colorScheme) private var colorScheme
    private let library = AppLibrary.shared

    private static let monospaced: [String] = {
        let fm = NSFontManager.shared
        return fm.availableFontFamilies.filter { family in
            guard let font = NSFont(name: family, size: 12) ?? fm.font(withFamily: family, traits: [], weight: 5, size: 12) else { return false }
            return font.isFixedPitch || fm.traits(of: font).contains(.fixedPitchFontMask)
        }
    }()

    private var resolved: EditorTheme {
        if theme == "Automatic" { return colorScheme == .dark ? .dark : .light }
        return library.themes.first { $0.name == theme } ?? .light
    }

    var body: some View {
        Form {
            Section("Appearance") {
                Picker("Appearance", selection: $appearance) {
                    Text("System").tag("system")
                    Text("Light").tag("light")
                    Text("Dark").tag("dark")
                }
                .pickerStyle(.segmented)
                .onChange(of: appearance) { _, _ in Prefs.applyAppearance() }
            }
            Section("Editor Theme") {
                ScrollView(.horizontal) {
                    HStack(spacing: 12) {
                        ThemeSwatch(name: "Automatic", light: .light, dark: .dark, selected: theme == "Automatic") { theme = "Automatic" }
                        ForEach(library.themes) { t in
                            ThemeSwatch(name: t.name, light: t, dark: nil, selected: theme == t.name) { theme = t.name }
                        }
                    }
                    .padding(.vertical, 6)
                    .padding(.horizontal, 2)
                }
                .scrollIndicators(.never)
                ThemePreview(theme: resolved, fontName: fontName, fontSize: fontSize, lineSpacing: lineSpacing, coloured: syntaxColoring)
                    .clipShape(.rect(cornerRadius: 10))
                Toggle("Colour syntax", isOn: $syntaxColoring)
                Toggle("Treat _ and : as letters in commands (expl3)", isOn: $expl3).disabled(!syntaxColoring)
                if library.hasTeXShopFolder {
                    Text("Themes in ~/Library/TeXShop/Themes are listed too.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            Section("Font") {
                Picker("Font", selection: $fontName) {
                    Text("System Monospaced").tag("")
                    Divider()
                    ForEach(Self.monospaced, id: \.self) { Text($0).tag($0) }
                    if !fontName.isEmpty, !Self.monospaced.contains(fontName) { Text(fontName).tag(fontName) }
                }
                LabeledContent("Size") {
                    HStack {
                        Slider(value: $fontSize, in: 9...28, step: 1).frame(width: 200)
                        Text("\(Int(fontSize)) pt").monospacedDigit().frame(width: 44, alignment: .trailing)
                    }
                }
                LabeledContent("Line spacing") {
                    HStack {
                        Slider(value: $lineSpacing, in: 1...1.8, step: 0.05).frame(width: 200)
                        Text(String(format: "%.2f", lineSpacing)).monospacedDigit().frame(width: 44, alignment: .trailing)
                    }
                }
            }
        }
        .formStyle(.grouped)
    }
}

/// A theme as a small card: its background with a few coloured strokes of "code".
struct ThemeSwatch: View {
    let name: String
    let light: EditorTheme
    /// Set for the Automatic swatch, which shows both halves.
    let dark: EditorTheme?
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 6) {
                ZStack {
                    if let dark {
                        HStack(spacing: 0) { card(light); card(dark) }
                    } else {
                        card(light)
                    }
                }
                .frame(width: 84, height: 56)
                .clipShape(.rect(cornerRadius: 9))
                .overlay {
                    RoundedRectangle(cornerRadius: 9)
                        .strokeBorder(selected ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary.opacity(0.14)), lineWidth: selected ? 2.5 : 1)
                }
                Text(name)
                    .font(.caption)
                    .fontWeight(selected ? .semibold : .regular)
                    .foregroundStyle(selected ? .primary : .secondary)
                    .lineLimit(1)
                    .frame(width: 88)
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(name) theme")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func card(_ t: EditorTheme) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            stroke(t.command, 26)
            HStack(spacing: 3) { stroke(t.text, 18); stroke(t.math, 14) }
            HStack(spacing: 3) { stroke(t.environment, 22); stroke(t.comment, 16) }
            stroke(t.text, 30)
        }
        .padding(9)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(t.background.color)
    }

    private func stroke(_ c: RGBA, _ width: CGFloat) -> some View {
        Capsule().fill(c.color).frame(width: width, height: 4)
    }
}

/// A few lines of LaTeX drawn in a theme's colours.
struct ThemePreview: View {
    let theme: EditorTheme
    let fontName: String
    let fontSize: Double
    let lineSpacing: Double
    let coloured: Bool

    static let sample = """
    % !TEX TS-program = xelatex
    \\section{Euler’s identity} \\label{sec:euler}
    The identity $e^{i\\pi} + 1 = 0$ links five constants \\cite{euler1748}.
    \\begin{equation}
      \\int_0^\\infty e^{-x^2}\\,dx = \\frac{\\sqrt{\\pi}}{2} % Gaussian
    \\end{equation}
    """

    var body: some View {
        Text(attributed)
            .lineSpacing(CGFloat((lineSpacing - 1) * fontSize))
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(14)
            .background(theme.background.color)
    }

    private var attributed: AttributedString {
        let font: NSFont = (!fontName.isEmpty ? NSFont(name: fontName, size: fontSize) : nil) ?? .monospacedSystemFont(ofSize: fontSize, weight: .regular)
        let ns = Self.sample as NSString
        let out = NSMutableAttributedString(string: Self.sample, attributes: [.font: font, .foregroundColor: theme.text.nsColor])
        if coloured {
            for token in SyntaxScanner.scan(ns, in: NSRange(location: 0, length: ns.length)) {
                out.addAttribute(.foregroundColor, value: theme.color(for: token.kind).nsColor, range: token.range)
            }
        }
        return (try? AttributedString(out, including: \.appKit)) ?? AttributedString(Self.sample)
    }
}

struct TypesettingSettingsPane: View {
    @AppStorage(Prefs.defaultEngine) private var defaultEngine = "pdflatex"
    @AppStorage(Prefs.bibEngine) private var bibEngine = "bibtex"
    @AppStorage(Prefs.interaction) private var interaction = "nonstopmode"
    @AppStorage(Prefs.extraArguments) private var extraArguments = ""
    @AppStorage(Prefs.texBin) private var texBin = "/Library/TeX/texbin"
    @AppStorage(Prefs.consoleMode) private var consoleMode = "onError"
    @AppStorage(Prefs.autoTypeset) private var autoTypeset = false
    @AppStorage(Prefs.syncAfterTypeset) private var syncAfter = true
    @AppStorage(Prefs.jumpToFirstError) private var jumpToFirstError = true
    @AppStorage(Prefs.trashAuxWholeFolder) private var trashWholeFolder = false
    private let library = AppLibrary.shared

    private var texFound: Bool {
        FileManager.default.isExecutableFile(atPath: ((texBin as NSString).expandingTildeInPath as NSString).appendingPathComponent("pdflatex"))
    }

    var body: some View {
        Form {
            Section("Engine") {
                Picker("Default engine", selection: $defaultEngine) {
                    ForEach(EngineCatalog.builtins) { e in Text(e.name).tag(e.id) }
                    if !library.scriptEngines.isEmpty {
                        Divider()
                        ForEach(library.scriptEngines) { e in Text(e.name).tag(e.id) }
                    }
                }
                .help("A “% !TEX TS-program = …” line at the top of a file overrides this.")
                Picker("Bibliography", selection: $bibEngine) {
                    Text("BibTeX").tag("bibtex")
                    Text("Biber").tag("biber")
                    Text("BibTeX (8-bit)").tag("bibtex8")
                    Text("BibTeXu (Unicode)").tag("bibtexu")
                }
                TextField("Extra arguments", text: $extraArguments, prompt: Text("e.g. --shell-escape"))
                Picker("When TeX finds an error", selection: $interaction) {
                    Text("Keep going and list every error").tag("nonstopmode")
                    Text("Stop and ask in the console").tag("errorstopmode")
                    Text("Stop at the first error").tag("batchmode")
                }
            }
            Section {
                LabeledContent("TeX programs") {
                    HStack {
                        TextField("", text: $texBin).labelsHidden()
                        Button("Choose…") {
                            let panel = NSOpenPanel()
                            panel.canChooseDirectories = true
                            panel.canChooseFiles = false
                            panel.directoryURL = URL(fileURLWithPath: (texBin as NSString).expandingTildeInPath)
                            if panel.runModal() == .OK, let url = panel.url { texBin = url.path }
                        }
                    }
                }
                Label(texFound ? "pdflatex found in this folder." : "No pdflatex in this folder. Install MacTeX, or choose the folder that holds your TeX programs.",
                      systemImage: texFound ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                    .foregroundStyle(texFound ? .green : .orange)
                    .font(.callout)
            } header: {
                Text("TeX Distribution")
            }
            Section("After Typesetting") {
                Picker("Show the console", selection: $consoleMode) {
                    Text("When there are errors").tag("onError")
                    Text("Every time").tag("always")
                    Text("Never").tag("never")
                }
                Toggle("Jump to the first error", isOn: $jumpToFirstError)
                Toggle("Scroll the preview to the line being edited", isOn: $syncAfter)
            }
            Section("Automation") {
                Toggle("Typeset automatically while editing", isOn: $autoTypeset)
                    .help("Saves and typesets a moment after you stop typing.")
                Toggle("Trash Aux Files removes every auxiliary file in the folder", isOn: $trashWholeFolder)
                    .help("Otherwise only the files that belong to the document being typeset.")
            }
        }
        .formStyle(.grouped)
    }
}

struct PreviewSettingsPane: View {
    @AppStorage(Prefs.displayMode) private var displayMode = "continuous"
    @AppStorage(Prefs.previewMatchesAppearance) private var matchAppearance = false
    @AppStorage(Prefs.previewAutoScale) private var autoScale = true
    @AppStorage(Prefs.previewPinControls) private var pinControls = false
    @AppStorage(Prefs.layout) private var layout = "split"

    var body: some View {
        Form {
            Section("Pages") {
                Picker("Display", selection: $displayMode) {
                    Text("Continuous scroll").tag("continuous")
                    Text("Single page").tag("single")
                    Text("Two pages").tag("twoUp")
                    Text("Two pages, continuous").tag("twoUpContinuous")
                }
                Toggle("Fit new previews to the width of the pane", isOn: $autoScale)
                Toggle("Show dark pages in Dark Mode", isOn: $matchAppearance)
                    .help("Inverts the page for comfortable reading at night. The PDF file itself isn’t changed.")
                Toggle("Always show the page controls", isOn: $pinControls)
                    .help("Otherwise they appear when the pointer is over the preview.")
            }
            Section("Window") {
                Picker("New windows show", selection: $layout) {
                    Text("Source and preview").tag("split")
                    Text("Source only").tag("editor")
                    Text("Preview only").tag("preview")
                }
            }
            Section("Sync") {
                Text("⌘-click in the source to find that line in the preview, or ⌘-click in the preview to jump to its source.")
                    .font(.callout).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }
}

struct LibrarySettingsPane: View {
    @State private var library = AppLibrary.shared

    var body: some View {
        Form {
            Section("TeXShop Compatibility") {
                if library.hasTeXShopFolder {
                    LabeledContent("Engines", value: "\(library.scriptEngines.count) scripts")
                    LabeledContent("Themes", value: "\(library.themes.count - EditorTheme.builtins.count) imported")
                    LabeledContent("Templates", value: "\(library.templates.count - Template.builtins.count) found")
                    Text("TeXgalley reads engines, templates, stationery, themes, command completion and key bindings from ~/Library/TeXShop, and never changes that folder.")
                        .font(.callout).foregroundStyle(.secondary)
                    Button("Import TeXShop’s Macros Menu") { library.importTeXShopMacros() }
                } else {
                    Text("No ~/Library/TeXShop folder was found. If you install TeXShop later, its engines, templates and themes appear here automatically.")
                        .font(.callout).foregroundStyle(.secondary)
                }
            }
            Section("Your Files") {
                LabeledContent("Engines, templates, themes") {
                    Button("Open Folder") { NSWorkspace.shared.open(AppLibrary.supportFolder) }
                }
                LabeledContent("Command completion") {
                    Button("Edit File") { AppLibrary.shared.open(library.ensureCompletionFile(), line: nil) }
                }
                LabeledContent("Key bindings") {
                    Button("Edit File") { NSWorkspace.shared.open(library.ensureKeyBindingsFile()) }
                }
                Button("Reload Everything") { library.reload() }
            }
        }
        .formStyle(.grouped)
    }
}
