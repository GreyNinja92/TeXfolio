import SwiftUI

/// One page of the in-app Help.
struct HelpTopic: Identifiable, Hashable {
    struct Section: Hashable {
        var heading: String
        /// Paragraphs in Markdown; a line starting with "⌨" is shown as a shortcut row ("⌨ ⌘T | Typeset").
        var body: [String]
    }

    var id: String { title }
    var title: String
    var systemImage: String
    var summary: String
    var sections: [Section]

    var searchText: String { (title + " " + summary + " " + sections.flatMap { [$0.heading] + $0.body }.joined(separator: " ")).lowercased() }
}

enum HelpContent {
    static let windowID = "help"

    static let topics: [HelpTopic] = [
        HelpTopic(title: "Getting Started", systemImage: "sparkles", summary: "Open or create a document, typeset it, and find your way around.", sections: [
            .init(heading: "Your first document", body: [
                "Choose **File ▸ New from Template…** to pick a starting point, or open any `.tex` file. The source is on the left and the typeset PDF on the right.",
                "Press **⌘T** (or the blue ▶ button) to typeset. A new document is saved first, because TeX writes its output beside the source.",
                "TeXgalley needs a TeX distribution such as MacTeX. If typesetting can’t find TeX, set the folder in **Settings ▸ Typesetting**.",
            ]),
            .init(heading: "The window", body: [
                "The toolbar holds Typeset, the engine, the command palette (🔍), the Insert menu, the minimap button, and a switch between Source, Source and Preview, and Preview.",
                "The line at the bottom shows the last typeset, any problems, the current section, a word count and the cursor position. Each part is clickable.",
                "⌨ ⌘T | Typeset",
                "⌨ ⌘K | Command palette",
                "⌨ ⌥⌘1 / 2 / 3 | Source only, both, preview only",
                "⌨ ⇧⌘C | Show or hide the console",
            ]),
            .init(heading: "Keyboard shortcuts", body: [
                "Every menu command’s shortcut is listed in **Settings ▸ Shortcuts**. Click one and press new keys to change it; a warning appears if two commands share the same keys or macOS already uses them.",
                "Shortcuts for your own macros are set in the Macro Editor.",
            ]),
        ]),
        HelpTopic(title: "Typesetting and Engines", systemImage: "play.rectangle", summary: "Engines, bibliographies, directives in the file, and projects with several files.", sections: [
            .init(heading: "Choosing an engine", body: [
                "Pick pdfLaTeX, XeLaTeX, LuaLaTeX, latexmk and others from the menu beside the ▶ button. The default for new windows is in **Settings ▸ Typesetting**.",
                "Engine scripts (`.engine` files) in `~/Library/TeXShop/Engines` and in TeXgalley’s own Engines folder appear in the same menu.",
                "⌨ ⌥⌘T | Trash aux files, then typeset",
                "⌨ ⌘. | Stop typesetting",
                "⌨ ⇧⌘B | Run BibTeX (or Biber)",
                "⌨ ⇧⌘I | Run MakeIndex",
            ]),
            .init(heading: "Directives", body: [
                "A file can carry its own settings as comments in its first twenty lines, exactly as in TeXShop:",
                "`% !TEX TS-program = xelatex` chooses the engine. `% !TEX root = ../main.tex` names the main file. `% !TEX encoding = UTF-8 Unicode` sets the encoding. `% !BIB TS-program = biber` chooses the bibliography tool. `% !TEX parameter = --shell-escape` adds arguments.",
                "**Document Settings…** (in the engine menu) writes these lines for you.",
            ]),
            .init(heading: "Projects", body: [
                "When a chapter is `\\input` or `\\include`d by a main file in the same folder or the one above, TeXgalley finds that main file by itself and typesets it. A `% !TEX root` line overrides the guess.",
                "Files of one project open as tabs of one window, and a typeset from any tab updates the preview in all of them.",
                "The folder button in the status line lists the project’s files. **Go ▸ Find in Project…** searches all of them.",
            ]),
        ]),
        HelpTopic(title: "Writing", systemImage: "character.cursor.ibeam", summary: "Suggestions, snippets, brackets, environments and formatting.", sections: [
            .init(heading: "Suggestions", body: [
                "As you type a command, an environment after `\\begin{`, a key inside `\\ref{…}` or `\\cite{…}`, or a file name inside `\\input{…}`, `\\includegraphics{…}` and `\\bibliography{…}`, a list of suggestions appears.",
                "Citations show author, year and title, and can be found by any of them. Every `.bib` file beside the document is read, whether or not it is named in the source.",
                "⌨ Tab or Return | Accept the suggestion",
                "⌨ ↑ ↓ | Choose another",
                "⌨ Esc | Dismiss; press again to ask for suggestions",
                "After a snippet is inserted, **Tab** jumps between its • placeholders.",
                "⌨ ⌃⌘→ / ⌃⌘← | Next and previous • mark anywhere in the file",
            ]),
            .init(heading: "Typing helpers", body: [
                "Brackets close themselves. Pressing Return after `\\begin{…}` adds the matching `\\end{…}`. Typing certain characters inserts their TeX form (∞ becomes `\\infty`); edit the list from **Source ▸ Key Bindings**.",
                "Paste an image (a screenshot, say) and it is saved in a `figures` folder beside the document and included. Drag a graphic, `.tex` or `.bib` file into the source to insert the right command.",
                "⌨ ⌘/ | Comment or uncomment lines",
                "⌨ ⌘] / ⌘[ | Indent, unindent",
                "⌨ ⌃⌘C | Close the current environment",
                "⌨ ⌃⇧I | Format the document (re-indent by nesting)",
            ]),
            .init(heading: "Symbols, tables and macros", body: [
                "**⇧⌘-** opens a symbol picker at the cursor: type to search, click or press Return to insert.",
                "**⇧⌘=** opens the matrix and table builder. With the cursor inside an existing `tabular` or matrix, it opens on that table so you can edit it as a grid. **Paste Cells** fills it from a spreadsheet.",
                "The **Insert** menu and **Macros** menu hold reusable snippets; edit them in the Macro Editor. `#SEL#` stands for the selection and `#INS#` for where the cursor lands.",
            ]),
        ]),
        HelpTopic(title: "Finding Your Way", systemImage: "map", summary: "The minimap, the command palette, go to definition and search.", sections: [
            .init(heading: "Minimap", body: [
                "The glass panel in the corner of the editor is a map of the whole document: one bar per line, section titles you can read, red and yellow marks for problems, purple dots for to-dos. Click or drag to move. Hide it with the map button in the toolbar.",
            ]),
            .init(heading: "Command palette", body: [
                "**⌘K** opens one field for nearly everything: type a section name to jump to it, a symbol or macro name to insert it, or a command to run it.",
                "⌨ :42 | Go to line 42",
                "⌨ doc geometry | Open a package’s documentation",
                "⌨ sty article.cls | Open a file from your TeX distribution",
            ]),
            .init(heading: "Following references", body: [
                "**⌘-click** a key in `\\ref{…}` to jump to its `\\label`, in `\\cite{…}` to open its entry in the `.bib` file, or a file name in `\\input{…}` to open that file. Rest the pointer on a key to see what it points to.",
                "**Source ▸ Rename Label…** renames a label and every reference to it in the file.",
                "⌨ ⌃⌘J | Go to definition",
                "⌨ ⌘L | Go to line",
                "⌨ ⇧⌘F | Find in project",
            ]),
        ]),
        HelpTopic(title: "Problems and Checks", systemImage: "exclamationmark.triangle", summary: "Live checks, messages beside the line, and the console.", sections: [
            .init(heading: "Checks as you type", body: [
                "Without typesetting, TeXgalley flags brackets and environments that don’t pair up, maths left open, labels defined twice, and references or citations to keys that don’t exist.",
                "A moment after you stop typing it also runs TeX in draft mode on a scratch copy, which catches real errors such as an undefined command. No PDF is written and your folder isn’t touched. Turn either part off in **Settings ▸ Editor ▸ Checking**.",
            ]),
            .init(heading: "Reading a problem", body: [
                "Each message is written at the end of its line, with a dot in the gutter and a mark on the minimap. Click the dot for the full text.",
                "On Macs with Apple Intelligence, **Explain** in that popover describes the error in plain language and, when one line is to blame, offers a corrected line. This happens on your Mac.",
                "If a package is missing, the popover offers to install it with `tlmgr`.",
                "⌨ ⌃⌘E | Next error",
                "⌨ ⌃⇧⌘E | Previous error",
            ]),
            .init(heading: "Console", body: [
                "The console has two tabs. **Issues** lists problems as rows you can click; the counts above it are filters. **Log** shows TeX’s own output, with a line to reply on if TeX stops to ask a question.",
            ]),
        ]),
        HelpTopic(title: "Preview", systemImage: "doc.richtext", summary: "Reading the PDF, syncing with the source, and equation previews.", sections: [
            .init(heading: "Moving between source and PDF", body: [
                "**⌘-click** in the source (anywhere that isn’t a key) to find that line in the PDF. **⌘-click** in the PDF to jump to the source that produced it. After each typeset the preview scrolls to the line you were editing.",
                "⌨ ⇧⌘J | Show the source line in the preview",
                "⌨ ⌥⌘F | Search the PDF",
                "⌨ ⌥⌘+ / ⌥⌘- | Zoom the PDF",
            ]),
            .init(heading: "Controls", body: [
                "Move the pointer over the preview for page, zoom and search controls. Click the page count for thumbnails. The ⋯ menu has display modes, rotation and **Dark Pages in Dark Mode**.",
                "**Preview ▸ Preview in Separate Window** moves the PDF to its own window, for a second display.",
            ]),
            .init(heading: "Equation preview", body: [
                "While the cursor is inside maths, the typeset formula appears above the line. It uses your document’s own preamble, so your macros work. Turn it off in **Settings ▸ Editor**.",
            ]),
        ]),
        HelpTopic(title: "Claude", systemImage: "sparkles", summary: "Ask about a document, have it changed, and let other Claude apps work here.", sections: [
            .init(heading: "Asking Claude", body: [
                "The **sparkles** button in the toolbar (⌥⌘A) opens a conversation with Claude in the corner of the window. Ask a question about the document, or ask for a change. Claude reads what it needs, edits the document, and typesets to check its work; each step is listed as it happens.",
                "Every edit Claude makes is in the document’s undo history, so ⌘Z takes it back, and the change bars in the gutter show which lines it touched. Nothing is saved until the document is saved or typeset.",
                "A reply that contains LaTeX shows it in a block with **Insert**, which puts it at the cursor.",
                "⌨ ⌥⌘A | Show or hide Claude",
                "⌨ ⌃⌥⌘N | New conversation",
            ]),
            .init(heading: "Asking in place", body: [
                "**Assistant ▸ Ask Claude…** (⌘I) opens a small card under the cursor. With text selected, say how to change it, or pick Improve, Fix grammar, Shorten or More formal. With nothing selected, say what to write. The result is shown first; ⌘Return puts it in, Esc discards it.",
                "On a line with an error, click the red dot and choose **Fix with Claude**.",
            ]),
            .init(heading: "How Claude is reached", body: [
                "**Settings ▸ Assistant** offers two ways. **Claude Code** uses the Claude Code already installed on this Mac, signed in as you are there; its own tools for running commands and changing files are switched off, so it works only through TeXgalley. **Claude API** calls Anthropic directly with a key that is kept in your keychain.",
                "Nothing is sent until you ask. When you do, your question and the parts of your documents Claude reads go to Anthropic.",
            ]),
            .init(heading: "Other Claude apps and MCP", body: [
                "TeXgalley is an MCP server. Claude Desktop, Claude Code and other MCP clients on this Mac can list the open documents, read them with unsaved changes, see errors and warnings, search the project, edit, create files in the project folder, and typeset.",
                "Set it up in **Settings ▸ Assistant**: **Add to Claude Code** registers it for every project; **Install in Claude Desktop…** builds an extension and hands it to Claude; **Copy Configuration** gives the JSON for any other client.",
                "Clients reach only open documents and the folders of their projects, and only while TeXgalley is running. The status line says **Claude connected** while one is attached. It is off until you set a client up or switch **Let Claude apps work in TeXgalley** on, and switching that off stops it.",
                "To give Claude more tools inside TeXgalley, turn on **Also use the MCP servers set up in Claude Code**, or with the API add remote MCP servers by URL.",
            ]),
        ]),
        HelpTopic(title: "Sharing and Automation", systemImage: "square.and.arrow.up", summary: "Export, printing and Shortcuts.", sections: [
            .init(heading: "Export", body: [
                "**File ▸ Export…** (⇧⌘E) writes the PDF, a `.zip` of the project with every file it uses, a single flattened `.tex` file, plain text, or the pages as PNG images.",
            ]),
            .init(heading: "Shortcuts", body: [
                "The Shortcuts app has two TeXgalley actions: **Typeset LaTeX File**, which returns the PDF, and **Count Words in LaTeX File**. Neither opens a window.",
            ]),
        ]),
        HelpTopic(title: "Updates", systemImage: "arrow.down.circle", summary: "Finding out about new versions, and installing them.", sections: [
            .init(heading: "Checking", body: [
                "TeXgalley asks GitHub once a day whether there is a new version, and shows a small notice at the bottom of the window if there is. **TeXgalley ▸ Check for Updates…** checks at once.",
                "Nothing about you or your documents is sent. To stop the daily check, switch off **Check once a day** in the same window.",
            ]),
            .init(heading: "Installing", body: [
                "**Download** opens the new version in your browser. Unzip it, quit TeXgalley, and replace it in Applications. Your settings, macros and shortcuts are kept.",
            ]),
        ]),
        HelpTopic(title: "Coming from TeXShop", systemImage: "arrow.triangle.2.circlepath", summary: "What carries over, and where familiar things went.", sections: [
            .init(heading: "What is read from TeXShop", body: [
                "If you have a `~/Library/TeXShop` folder, TeXgalley uses its engines, templates, stationery, themes, command-completion file and key bindings. It never changes that folder. To bring over the Macros menu, use **Import TeXShop’s Macros** in the Macro Editor.",
            ]),
            .init(heading: "Where things went", body: [
                "**Tags and Labels menus**: the minimap, the section menu in the status line, the Go menu and ⌘K.",
                "**LaTeX Panel**: the symbol picker (⇧⌘-). **Matrix Panel**: the table builder (⇧⌘=).",
                "**Command completion**: suggestions appear by themselves; Esc still asks for them.",
                "**Statistics**: the word count in the status line.",
                "**Goto Error**: messages beside the line, and ⌃⌘E.",
                "AppleScript macros that tell TeXShop what to do can’t run here; text macros and other scripts work.",
            ]),
        ]),
    ]
}

struct HelpView: View {
    @State private var selection: HelpTopic.ID? = HelpContent.topics.first?.id
    @State private var query = ""

    private var topics: [HelpTopic] {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        return q.isEmpty ? HelpContent.topics : HelpContent.topics.filter { $0.searchText.contains(q) }
    }

    var body: some View {
        NavigationSplitView {
            List(topics, selection: $selection) { topic in
                Label(topic.title, systemImage: topic.systemImage).tag(topic.id)
            }
            .navigationSplitViewColumnWidth(250)
            .searchable(text: $query, placement: .sidebar, prompt: "Search Help")
        } detail: {
            if let topic = topics.first(where: { $0.id == selection }) ?? topics.first {
                ScrollView {
                    VStack(alignment: .leading, spacing: 22) {
                        VStack(alignment: .leading, spacing: 6) {
                            Label(topic.title, systemImage: topic.systemImage).font(.largeTitle.weight(.semibold))
                            Text(topic.summary).font(.title3).foregroundStyle(.secondary)
                        }
                        ForEach(topic.sections, id: \.self) { section in
                            VStack(alignment: .leading, spacing: 9) {
                                Text(section.heading).font(.title3.weight(.semibold))
                                ForEach(section.body, id: \.self) { line in
                                    if line.hasPrefix("⌨") {
                                        shortcut(line)
                                    } else {
                                        Text(LocalizedStringKey(line))
                                            .lineSpacing(3)
                                            .fixedSize(horizontal: false, vertical: true)
                                            .textSelection(.enabled)
                                    }
                                }
                            }
                        }
                    }
                    .padding(32)
                    .frame(maxWidth: 680, alignment: .leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .id(topic.id)
            } else {
                ContentUnavailableView.search(text: query)
            }
        }
        .frame(minWidth: 780, minHeight: 520)
    }

    /// "⌨ ⌘T | Typeset" as a key cap and its meaning.
    private func shortcut(_ line: String) -> some View {
        let parts = line.dropFirst().split(separator: "|", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
        return HStack(spacing: 12) {
            Text(parts.first ?? "")
                .font(.system(.callout, design: .monospaced).weight(.medium))
                .padding(.horizontal, 8)
                .frame(minWidth: 96, minHeight: 24, alignment: .leading)
                .background(.quaternary.opacity(0.6), in: .rect(cornerRadius: 6))
            Text(parts.count > 1 ? parts[1] : "")
            Spacer(minLength: 0)
        }
    }
}
