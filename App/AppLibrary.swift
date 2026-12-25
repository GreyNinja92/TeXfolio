import AppKit
import Observation
import SwiftUI
import TeXCore

/// Things shared by every window: engines, macros, the completion dictionary, key bindings,
/// themes and templates. Reads TeXShop's `~/Library/TeXShop` so an existing setup carries over.
@Observable
final class AppLibrary {
    static let shared = AppLibrary()

    private(set) var scriptEngines: [Engine] = []
    var macros: [MacroNode] = []
    private(set) var completion = CompletionDictionary.builtin
    private(set) var keyBindings: [String: String] = [:]
    private(set) var themes: [EditorTheme] = EditorTheme.builtins
    private(set) var templates: [Template] = Template.builtins
    /// Content for the next untitled document (set by New from Template).
    var pendingTemplate: Template?
    /// The workspace of the most recently focused document window, for floating panels.
    weak var activeWorkspace: Workspace?
    /// SwiftUI's window opener, captured from the menu bar so the app delegate can use it.
    @ObservationIgnored var openWindow: OpenWindowAction?

    static let texShopFolder = URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/TeXShop")
    static let supportFolder: URL = {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("TeXgalley")
    }()

    static var macrosURL: URL { supportFolder.appendingPathComponent("Macros.plist") }
    static var completionURL: URL { supportFolder.appendingPathComponent("CommandCompletion.txt") }
    static var keyBindingsURL: URL { supportFolder.appendingPathComponent("KeyBindings.plist") }
    static var enginesFolder: URL { supportFolder.appendingPathComponent("Engines") }
    static var templatesFolder: URL { supportFolder.appendingPathComponent("Templates") }
    static var themesFolder: URL { supportFolder.appendingPathComponent("Themes") }

    var hasTeXShopFolder: Bool { FileManager.default.fileExists(atPath: Self.texShopFolder.path) }

    var engines: [Engine] { EngineCatalog.builtins + scriptEngines }

    init() { reload() }

    func reload() {
        let fm = FileManager.default
        for dir in [Self.supportFolder, Self.enginesFolder, Self.templatesFolder, Self.themesFolder] {
            try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        let ts = Self.texShopFolder

        // Engines: ours first, then TeXShop's active engines.
        var seen = Set<String>()
        scriptEngines = (EngineCatalog.scriptEngines(in: Self.enginesFolder) + EngineCatalog.scriptEngines(in: ts.appendingPathComponent("Engines")))
            .filter { seen.insert($0.id).inserted }

        // Macros: our file, or the built-in set.
        macros = MacroStore.load(Self.macrosURL) ?? MacroStore.builtin

        // Command completion: our file, else TeXShop's, always backed by the built-in list.
        var dict = CompletionDictionary.builtin
        let ccCandidates = [Self.completionURL, ts.appendingPathComponent("CommandCompletion/CommandCompletion.txt")]
        if let url = ccCandidates.first(where: { fm.fileExists(atPath: $0.path) }), let data = try? Data(contentsOf: url) {
            let user = CompletionDictionary(text: TextEncodings.decode(data).text)
            dict = CompletionDictionary(entries: user.entries + dict.entries)
        }
        completion = dict

        // Key bindings.
        let kbCandidates = [Self.keyBindingsURL, ts.appendingPathComponent("Keyboard/autocompletion.plist")]
        if let url = kbCandidates.first(where: { fm.fileExists(atPath: $0.path) }),
           let data = try? Data(contentsOf: url),
           let d = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: String] {
            keyBindings = d
        } else {
            keyBindings = Self.builtinKeyBindings
        }

        themes = EditorTheme.builtins + EditorTheme.texShopThemes(in: Self.themesFolder)
            + EditorTheme.texShopThemes(in: ts.appendingPathComponent("Themes")).filter { t in !EditorTheme.builtins.contains { $0.name == t.name } }
        var names = Set<String>()
        themes = themes.filter { names.insert($0.name).inserted }

        templates = Template.builtins
            + Template.load(from: Self.templatesFolder, category: "My Templates")
            + Template.load(from: ts.appendingPathComponent("Templates"), category: "TeXShop Templates")
            + Template.load(from: ts.appendingPathComponent("Stationery"), category: "TeXShop Stationery")
    }

    static let builtinKeyBindings: [String: String] = [
        "\"": "``#SEL##INS#''", "∞": "\\infty", "≤": "\\leq", "≥": "\\geq", "≠": "\\neq", "±": "\\pm", "÷": "\\div",
        "∂": "\\partial", "∑": "\\sum", "∏": "\\prod", "∫": "\\int", "√": "\\sqrt{#SEL##INS#}", "≈": "\\approx",
        "∆": "\\Delta", "π": "\\pi", "µ": "\\mu", "Ω": "\\Omega", "…": "\\ldots", "–": "--", "—": "---",
        "“": "``", "”": "''", "‘": "`", "’": "'", "•": "\\bullet", "†": "\\dag", "‡": "\\ddag", "§": "\\S", "¶": "\\P",
        "©": "\\copyright", "£": "\\pounds", "ß": "\\ss{}", "¿": "?`", "¡": "!`",
    ]

    func saveMacros() {
        try? MacroStore.save(macros, to: Self.macrosURL)
    }

    func resetMacros() {
        try? FileManager.default.removeItem(at: Self.macrosURL)
        macros = MacroStore.builtin
    }

    /// Replaces the Macros menu with TeXShop's `Macros_Latex.plist`.
    @discardableResult
    func importTeXShopMacros() -> Bool {
        guard let nodes = MacroStore.load(Self.texShopFolder.appendingPathComponent("Macros/Macros_Latex.plist")) else { return false }
        macros = nodes
        saveMacros()
        return true
    }

    func addCompletion(_ word: String) {
        var entries = (try? String(contentsOf: Self.completionURL, encoding: .utf8)) ?? ""
        if !entries.isEmpty, !entries.hasSuffix("\n") { entries += "\n" }
        entries += word + "\n"
        try? entries.write(to: Self.completionURL, atomically: true, encoding: .utf8)
        reload()
    }

    /// Makes sure our editable completion file exists (seeded from TeXShop's or the built-in list).
    func ensureCompletionFile() -> URL {
        let fm = FileManager.default
        if !fm.fileExists(atPath: Self.completionURL.path) {
            let ts = Self.texShopFolder.appendingPathComponent("CommandCompletion/CommandCompletion.txt")
            if fm.fileExists(atPath: ts.path) {
                try? fm.copyItem(at: ts, to: Self.completionURL)
            } else {
                try? CompletionDictionary.builtin.serialized.write(to: Self.completionURL, atomically: true, encoding: .utf8)
            }
        }
        return Self.completionURL
    }

    func ensureKeyBindingsFile() -> URL {
        if !FileManager.default.fileExists(atPath: Self.keyBindingsURL.path),
           let data = try? PropertyListSerialization.data(fromPropertyList: keyBindings, format: .xml, options: 0) {
            try? data.write(to: Self.keyBindingsURL)
        }
        return Self.keyBindingsURL
    }

    func engine(named name: String) -> Engine? {
        EngineCatalog.resolve(name, scripts: scriptEngines)
    }

    var defaultEngine: Engine {
        engine(named: Prefs.defaults.string(forKey: Prefs.defaultEngine) ?? "pdflatex") ?? EngineCatalog.builtins[0]
    }
}
