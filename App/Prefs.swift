import AppKit
import SwiftUI
import TeXCore

/// UserDefaults keys and their defaults.
nonisolated enum Prefs {
    // Editor
    static let fontName = "editor.fontName"            // "" = system monospaced
    static let fontSize = "editor.fontSize"
    static let theme = "editor.theme"                  // "Automatic" or a theme name
    static let appearance = "app.appearance"           // system | light | dark
    static let showLineNumbers = "editor.showLineNumbers"
    static let showMinimap = "editor.showMinimap"
    static let highlightCurrentLine = "editor.highlightCurrentLine"
    static let syntaxColoring = "editor.syntaxColoring"
    static let expl3Syntax = "editor.expl3Syntax"
    static let wrapLines = "editor.wrapLines"
    static let showInvisibles = "editor.showInvisibles"
    static let tabWidth = "editor.tabWidth"
    static let insertSpaces = "editor.insertSpaces"
    static let autoCloseBrackets = "editor.autoCloseBrackets"
    static let autoCloseEnvironments = "editor.autoCloseEnvironments"
    static let keyBindings = "editor.keyBindings"
    static let suggestWhileTyping = "editor.suggestWhileTyping"
    static let liveCheck = "editor.liveCheck"          // off | quick | full
    static let inlineIssues = "editor.inlineIssues"
    static let equationPreview = "editor.equationPreview"
    static let changeBars = "editor.changeBars"        // off | saved | git
    static let matchBraces = "editor.matchBraces"
    static let spellCheck = "editor.spellCheck"
    static let spellIgnoresCommands = "editor.spellIgnoresCommands"
    static let lineSpacing = "editor.lineSpacing"
    static let defaultEncoding = "editor.defaultEncoding"
    static let newDocumentTemplate = "editor.newDocumentTemplate"
    static let hardWrapWidth = "editor.hardWrapWidth"

    // Typesetting
    static let defaultEngine = "typeset.defaultEngine"
    static let bibEngine = "typeset.bibEngine"
    static let interaction = "typeset.interaction"     // nonstopmode | errorstopmode | batchmode | scrollmode
    static let extraArguments = "typeset.extraArguments"
    static let texBin = "typeset.texBin"
    static let consoleMode = "typeset.consoleMode"     // onError | always | never
    static let autoTypeset = "typeset.auto"
    static let syncAfterTypeset = "typeset.syncAfter"
    static let trashAuxWholeFolder = "typeset.trashWholeFolder"
    static let jumpToFirstError = "typeset.jumpToFirstError"

    // Preview
    static let displayMode = "preview.displayMode"     // continuous | single | twoUp | twoUpContinuous
    static let previewMatchesAppearance = "preview.matchAppearance"
    static let previewAutoScale = "preview.autoScale"
    static let previewPinControls = "preview.pinControls"

    // Assistant
    static let assistantBackend = "assistant.backend"          // claudeCode | api
    static let assistantModel = "assistant.model"              // "" = the backend's default
    static let assistantEffort = "assistant.effort"            // low | medium | high | xhigh
    static let assistantWebSearch = "assistant.webSearch"
    static let assistantUserServers = "assistant.userMCPServers"
    static let assistantRemoteServers = "assistant.remoteMCPServers"   // [[name, url]]
    static let claudeCodePath = "assistant.claudeCodePath"
    static let mcpServer = "assistant.mcpServer"

    // Window
    static let layout = "window.layout"

    // Updates
    static let checkForUpdates = "updates.checkDaily"
    static let lastUpdateCheck = "updates.lastCheck"
    static let skippedUpdate = "updates.skippedVersion"

    static var defaults: UserDefaults { .standard }

    static func registerDefaults() {
        defaults.register(defaults: [
            fontName: "", fontSize: 13.0, theme: "Automatic",
            showLineNumbers: true, showMinimap: true, highlightCurrentLine: true, syntaxColoring: true, expl3Syntax: false,
            wrapLines: true, showInvisibles: false, tabWidth: 4, insertSpaces: false,
            autoCloseBrackets: true, autoCloseEnvironments: true, keyBindings: true, suggestWhileTyping: true, liveCheck: "full", inlineIssues: true, equationPreview: true, changeBars: "saved", matchBraces: true,
            spellCheck: true, spellIgnoresCommands: true, lineSpacing: 1.25,
            defaultEncoding: Int(String.Encoding.utf8.rawValue), newDocumentTemplate: "Article", hardWrapWidth: 80,
            defaultEngine: "pdflatex", bibEngine: "bibtex", interaction: "nonstopmode", extraArguments: "",
            texBin: "/Library/TeX/texbin", consoleMode: "onError", autoTypeset: false, syncAfterTypeset: true,
            trashAuxWholeFolder: false, jumpToFirstError: true,
            displayMode: "continuous", previewMatchesAppearance: false, previewAutoScale: true,
            layout: "split",
            assistantBackend: "claudeCode", assistantModel: "", assistantEffort: "medium", assistantWebSearch: false,
            assistantUserServers: false, claudeCodePath: "", mcpServer: false,
            checkForUpdates: true,
        ])
    }

    static var searchPaths: [String] {
        let bin = defaults.string(forKey: texBin) ?? ""
        let extra = bin.isEmpty ? [] : [(bin as NSString).expandingTildeInPath]
        return extra + EngineCatalog.defaultSearchPaths.filter { !extra.contains($0) }
    }

    static var fallbackEncoding: String.Encoding {
        let raw = defaults.integer(forKey: defaultEncoding)
        let enc = String.Encoding(rawValue: UInt(raw))
        return enc == .utf8 || raw == 0 ? .isoLatin1 : enc
    }

    static var newDocumentEncoding: String.Encoding {
        let raw = defaults.integer(forKey: defaultEncoding)
        return raw == 0 ? .utf8 : String.Encoding(rawValue: UInt(raw))
    }

    /// Applies the Light / Dark / System choice to the whole app.
    @MainActor static func applyAppearance() {
        switch defaults.string(forKey: appearance) {
        case "light": NSApp.appearance = NSAppearance(named: .aqua)
        case "dark": NSApp.appearance = NSAppearance(named: .darkAqua)
        default: NSApp.appearance = nil
        }
    }
}

extension RGBA {
    var nsColor: NSColor { NSColor(srgbRed: r, green: g, blue: b, alpha: a) }
    var color: Color { Color(nsColor) }
}
