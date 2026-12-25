import AppKit
import Observation
import SwiftUI

/// Every menu command that has a keyboard shortcut, with its default and the user's change to
/// it. Shortcuts are written the way menus show them: "⌥⌘T", "⌃⌘→", "⌥⎋".
@Observable
final class Shortcuts {
    struct Command: Identifiable, Hashable {
        var id: String
        var title: String
        var group: String
        var defaultKeys: String
    }

    static let shared = Shortcuts()
    nonisolated static let versionKey = "shortcuts.version"
    private static let overridesKey = "shortcuts.overrides"

    /// Changes from the defaults, by command id. An empty string means "no shortcut".
    private(set) var overrides: [String: String]

    static let commands: [Command] = [
        Command(id: "new-from-template", title: "New from Template…", group: "File", defaultKeys: "⇧⌘N"),
        Command(id: "print", title: "Print…", group: "File", defaultKeys: "⌘P"),
        Command(id: "print-source", title: "Print Source…", group: "File", defaultKeys: "⌥⌘P"),
        Command(id: "export", title: "Export…", group: "File", defaultKeys: "⇧⌘E"),
        Command(id: "paste-as-comment", title: "Paste as Comment", group: "Edit", defaultKeys: "⌃⌘V"),
        Command(id: "statistics", title: "Statistics…", group: "Edit", defaultKeys: "⌥⇧⌘I"),
        Command(id: "source-only", title: "Source Only", group: "View", defaultKeys: "⌥⌘1"),
        Command(id: "source-and-preview", title: "Source and Preview", group: "View", defaultKeys: "⌥⌘2"),
        Command(id: "preview-only", title: "Preview Only", group: "View", defaultKeys: "⌥⌘3"),
        Command(id: "show-console", title: "Show Console", group: "View", defaultKeys: "⇧⌘C"),
        Command(id: "focus-mode", title: "Focus Mode", group: "View", defaultKeys: "⌃⇧⌘F"),
        Command(id: "split-editor", title: "Split Editor", group: "View", defaultKeys: "⌃⌘2"),
        Command(id: "show-minimap", title: "Show Minimap", group: "View", defaultKeys: "⌃⇧⌘M"),
        Command(id: "show-line-numbers", title: "Show Line Numbers", group: "View", defaultKeys: "⌥⌘L"),
        Command(id: "show-invisible-characters", title: "Show Invisible Characters", group: "View", defaultKeys: "⌥⌘I"),
        Command(id: "bigger-text", title: "Bigger Text", group: "View", defaultKeys: "⌘+"),
        Command(id: "smaller-text", title: "Smaller Text", group: "View", defaultKeys: "⌘-"),
        Command(id: "default-text-size", title: "Default Text Size", group: "View", defaultKeys: "⌘0"),
        Command(id: "command-palette", title: "Command Palette…", group: "Go", defaultKeys: "⌘K"),
        Command(id: "go-to-line", title: "Go to Line…", group: "Go", defaultKeys: "⌘L"),
        Command(id: "go-to-definition", title: "Go to Definition", group: "Go", defaultKeys: "⌃⌘J"),
        Command(id: "find-in-project", title: "Find in Project…", group: "Go", defaultKeys: "⇧⌘F"),
        Command(id: "next-error", title: "Next Error", group: "Go", defaultKeys: "⌃⌘E"),
        Command(id: "previous-error", title: "Previous Error", group: "Go", defaultKeys: "⌃⇧⌘E"),
        Command(id: "comment-or-uncomment", title: "Comment or Uncomment", group: "Source", defaultKeys: "⌘/"),
        Command(id: "comment", title: "Comment", group: "Source", defaultKeys: "⌘{"),
        Command(id: "uncomment", title: "Uncomment", group: "Source", defaultKeys: "⌘}"),
        Command(id: "indent", title: "Indent", group: "Source", defaultKeys: "⌘]"),
        Command(id: "unindent", title: "Unindent", group: "Source", defaultKeys: "⌘["),
        Command(id: "close-current-environment", title: "Close Current Environment", group: "Source", defaultKeys: "⌃⌘C"),
        Command(id: "format-document", title: "Format Document", group: "Source", defaultKeys: "⌃⇧I"),
        Command(id: "show-suggestions", title: "Show Suggestions", group: "Source", defaultKeys: "⌥⎋"),
        Command(id: "add-word-to-dictionary", title: "Add Word to Dictionary", group: "Source", defaultKeys: "⌃⇧⌘W"),
        Command(id: "next-mark", title: "Next Mark", group: "Source", defaultKeys: "⌃⌘→"),
        Command(id: "next-mark-delete", title: "Next Mark (Delete)", group: "Source", defaultKeys: "⌃⌥⌘→"),
        Command(id: "previous-mark", title: "Previous Mark", group: "Source", defaultKeys: "⌃⌘←"),
        Command(id: "previous-mark-delete", title: "Previous Mark (Delete)", group: "Source", defaultKeys: "⌃⌥⌘←"),
        Command(id: "insert-mark", title: "Insert Mark", group: "Source", defaultKeys: "⌃⌘8"),
        Command(id: "show-assistant", title: "Show Claude", group: "Assistant", defaultKeys: "⌥⌘A"),
        Command(id: "ask-claude", title: "Ask Claude…", group: "Assistant", defaultKeys: "⌘I"),
        Command(id: "new-conversation", title: "New Conversation", group: "Assistant", defaultKeys: "⌃⌥⌘N"),
        Command(id: "typeset", title: "Typeset", group: "Typeset", defaultKeys: "⌘T"),
        Command(id: "trash-aux-files-and-typeset", title: "Trash Aux Files and Typeset", group: "Typeset", defaultKeys: "⌥⌘T"),
        Command(id: "stop-typesetting", title: "Stop Typesetting", group: "Typeset", defaultKeys: "⌘."),
        Command(id: "bibtex", title: "BibTeX", group: "Typeset", defaultKeys: "⇧⌘B"),
        Command(id: "makeindex", title: "MakeIndex", group: "Typeset", defaultKeys: "⇧⌘I"),
        Command(id: "trash-aux-files", title: "Trash Aux Files", group: "Typeset", defaultKeys: "⌃⌘A"),
        Command(id: "show-source-line-in-preview", title: "Show Source Line in Preview", group: "Preview", defaultKeys: "⇧⌘J"),
        Command(id: "find-in-pdf", title: "Find in PDF…", group: "Preview", defaultKeys: "⌥⌘F"),
        Command(id: "previous-page", title: "Previous Page", group: "Preview", defaultKeys: "⌥⌘↑"),
        Command(id: "next-page", title: "Next Page", group: "Preview", defaultKeys: "⌥⌘↓"),
        Command(id: "back", title: "Back", group: "Preview", defaultKeys: "⌥⌘["),
        Command(id: "forward", title: "Forward", group: "Preview", defaultKeys: "⌥⌘]"),
        Command(id: "zoom-in", title: "Zoom In", group: "Preview", defaultKeys: "⌥⌘+"),
        Command(id: "zoom-out", title: "Zoom Out", group: "Preview", defaultKeys: "⌥⌘-"),
        Command(id: "actual-size", title: "Actual Size", group: "Preview", defaultKeys: "⌥⌘0"),
        Command(id: "fit-to-width", title: "Fit to Width", group: "Preview", defaultKeys: "⌥⌘9"),
        Command(id: "copy-selection-or-page", title: "Copy Selection or Page", group: "Preview", defaultKeys: "⌥⌘C"),
        Command(id: "symbols", title: "Symbols…", group: "Window", defaultKeys: "⇧⌘-"),
        Command(id: "matrix-or-table", title: "Matrix or Table…", group: "Window", defaultKeys: "⇧⌘="),
        Command(id: "texgalley-help", title: "TeXgalley Help", group: "Help", defaultKeys: "⌘?"),
        Command(id: "show-help-for-package", title: "Show Help for Package…", group: "Help", defaultKeys: "⌃⌘I"),
    ]

    static let groups: [String] = {
        var seen = Set<String>()
        return commands.map(\.group).filter { seen.insert($0).inserted }
    }()

    /// Combinations macOS or the standard menus already use.
    static let reserved: [String: String] = [
        "⌘Q": "Quit", "⌘W": "Close", "⌘S": "Save", "⌘N": "New", "⌘O": "Open", "⌘Z": "Undo", "⇧⌘Z": "Redo", "⌘X": "Cut",
        "⌘C": "Copy", "⌘V": "Paste", "⌘A": "Select All", "⌘F": "Find", "⌘G": "Find Next", "⇧⌘G": "Find Previous",
        "⌘H": "Hide", "⌘M": "Minimize", "⌘,": "Settings", "⌃⌘F": "Enter Full Screen", "⌘`": "Next Window",
        "⌘␣": "Spotlight", "⌃⌘␣": "Emoji & Symbols", "⌃⌘Q": "Lock Screen", "⇧⌘S": "Duplicate",
    ]

    private init() {
        overrides = UserDefaults.standard.dictionary(forKey: Self.overridesKey) as? [String: String] ?? [:]
    }

    /// What a command is bound to now ("" for none).
    func keys(for id: String) -> String {
        overrides[id] ?? Self.commands.first { $0.id == id }?.defaultKeys ?? ""
    }

    subscript(id: String) -> KeyboardShortcut? { Self.parse(keys(for: id)) }

    func isChanged(_ id: String) -> Bool { overrides[id] != nil }

    func set(_ keys: String, for id: String) {
        let standard = Self.commands.first { $0.id == id }?.defaultKeys ?? ""
        if keys == standard { overrides[id] = nil } else { overrides[id] = keys }
        save()
    }

    func reset(_ id: String) {
        overrides[id] = nil
        save()
    }

    func resetAll() {
        overrides = [:]
        save()
    }

    private func save() {
        let defaults = UserDefaults.standard
        defaults.set(overrides, forKey: Self.overridesKey)
        // The menu bar re-reads its shortcuts when this changes.
        defaults.set(defaults.integer(forKey: Self.versionKey) + 1, forKey: Self.versionKey)
    }

    /// Who else has this combination: another command here, or macOS itself.
    func conflict(for id: String) -> String? {
        let mine = keys(for: id)
        guard !mine.isEmpty else { return nil }
        if let other = Self.commands.first(where: { $0.id != id && keys(for: $0.id) == mine }) { return other.title }
        return Self.reserved[mine]
    }

    // MARK: Reading and writing the notation

    static let modifierSymbols: [(Character, EventModifiers)] = [("⌃", .control), ("⌥", .option), ("⇧", .shift), ("⌘", .command)]
    static let specialKeys: [String: KeyEquivalent] = [
        "⎋": .escape, "↑": .upArrow, "↓": .downArrow, "←": .leftArrow, "→": .rightArrow,
        "⏎": .return, "⇥": .tab, "␣": .space, "⌫": .delete,
    ]

    static func parse(_ keys: String) -> KeyboardShortcut? {
        var modifiers: EventModifiers = []
        var rest = Substring(keys)
        while let first = rest.first, let match = modifierSymbols.first(where: { $0.0 == first }) {
            modifiers.insert(match.1)
            rest = rest.dropFirst()
        }
        guard !rest.isEmpty else { return nil }
        if let special = specialKeys[String(rest)] { return KeyboardShortcut(special, modifiers: modifiers) }
        guard rest.count == 1, let ch = rest.lowercased().first else { return nil }
        return KeyboardShortcut(KeyEquivalent(ch), modifiers: modifiers)
    }

    /// The notation for a key press, or nil when it can't be a shortcut (no modifier).
    static func notation(for event: NSEvent) -> String? {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        var out = ""
        if flags.contains(.control) { out += "⌃" }
        if flags.contains(.option) { out += "⌥" }
        if flags.contains(.shift) { out += "⇧" }
        if flags.contains(.command) { out += "⌘" }
        let special: [UInt16: String] = [53: "⎋", 126: "↑", 125: "↓", 123: "←", 124: "→", 36: "⏎", 48: "⇥", 49: "␣", 51: "⌫"]
        var key = special[event.keyCode]
        if key == nil, let chars = event.charactersIgnoringModifiers?.uppercased(), let ch = chars.first, !ch.isWhitespace, !ch.isNewline { key = String(ch) }
        guard let key else { return nil }
        // A shortcut needs ⌘ or ⌃, or it would swallow ordinary typing.
        guard flags.contains(.command) || flags.contains(.control) || (flags.contains(.option) && special[event.keyCode] != nil) else { return nil }
        // Shifted punctuation already carries its shift ("?" rather than "⇧/").
        if key.count == 1, let ch = key.first, !ch.isLetter, !ch.isNumber, special[event.keyCode] == nil { out = out.replacingOccurrences(of: "⇧", with: "") }
        return out + key
    }
}

/// Settings ▸ Shortcuts: every menu command with the keys that run it.
struct ShortcutsSettingsPane: View {
    @State private var shortcuts = Shortcuts.shared
    @State private var query = ""
    @State private var confirmReset = false

    private func commands(in group: String) -> [Shortcuts.Command] {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        return Shortcuts.commands.filter { $0.group == group && (q.isEmpty || $0.title.lowercased().contains(q) || shortcuts.keys(for: $0.id).lowercased().contains(q)) }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Search commands or keys", text: $query).textFieldStyle(.plain)
                Spacer()
                Button("Restore Defaults…") { confirmReset = true }
                    .disabled(shortcuts.overrides.isEmpty)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 10)
            Divider()
            Form {
                ForEach(Shortcuts.groups, id: \.self) { group in
                    let items = commands(in: group)
                    if !items.isEmpty {
                        Section(group) {
                            ForEach(items) { command in
                                ShortcutRow(command: command, shortcuts: shortcuts)
                            }
                        }
                    }
                }
                Section {
                    Text("Click a shortcut, then press the new keys. Press Delete to remove it, or Esc to leave it as it is. Macro shortcuts are set in the Macro Editor.")
                        .font(.callout).foregroundStyle(.secondary)
                }
            }
            .formStyle(.grouped)
        }
        .confirmationDialog("Restore every shortcut to its default?", isPresented: $confirmReset) {
            Button("Restore Defaults", role: .destructive) { shortcuts.resetAll() }
        }
    }
}

struct ShortcutRow: View {
    let command: Shortcuts.Command
    let shortcuts: Shortcuts
    @State private var recording = false
    @State private var monitor: Any?

    var body: some View {
        let keys = shortcuts.keys(for: command.id)
        let conflict = shortcuts.conflict(for: command.id)
        LabeledContent {
            HStack(spacing: 8) {
                if let conflict {
                    Label("Also \(conflict)", systemImage: "exclamationmark.triangle.fill")
                        .font(.caption).foregroundStyle(.orange).lineLimit(1)
                        .help("“\(conflict)” uses the same keys, so only one of them will respond.")
                }
                if shortcuts.isChanged(command.id), !recording {
                    Button { shortcuts.reset(command.id) } label: { Image(systemName: "arrow.uturn.backward") }
                        .buttonStyle(.plain).foregroundStyle(.secondary)
                        .help("Back to \(command.defaultKeys.isEmpty ? "no shortcut" : command.defaultKeys)")
                }
                Button {
                    recording ? stop() : start()
                } label: {
                    Text(recording ? "Press keys…" : (keys.isEmpty ? "None" : keys))
                        .font(.system(.body, design: .rounded).weight(.medium))
                        .foregroundStyle(recording ? AnyShapeStyle(.tint) : keys.isEmpty ? AnyShapeStyle(.tertiary) : AnyShapeStyle(.primary))
                        .frame(minWidth: 84)
                        .padding(.vertical, 2)
                        .padding(.horizontal, 6)
                        .background(recording ? AnyShapeStyle(.tint.opacity(0.15)) : AnyShapeStyle(.quaternary.opacity(0.6)), in: .rect(cornerRadius: 6))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Shortcut for \(command.title): \(keys.isEmpty ? "none" : keys)")
            }
        } label: {
            Text(command.title)
        }
        .onDisappear(perform: stop)
    }

    private func start() {
        recording = true
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            let flags = event.modifierFlags.intersection([.command, .control, .option, .shift])
            if event.keyCode == 53, flags.isEmpty { stop(); return nil }                        // Esc: cancel
            if event.keyCode == 51, flags.isEmpty { shortcuts.set("", for: command.id); stop(); return nil }   // Delete: none
            if let notation = Shortcuts.notation(for: event) {
                shortcuts.set(notation, for: command.id)
                stop()
            } else {
                NSSound.beep()
            }
            return nil
        }
    }

    private func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        recording = false
    }
}
