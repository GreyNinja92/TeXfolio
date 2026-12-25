<p align="center">
  <img src="App/Assets.xcassets/AppIcon.appiconset/icon_256x256.png" width="128" height="128" alt="TeXgalley icon">
</p>

<h1 align="center">TeXgalley</h1>

<p align="center">
  A native macOS LaTeX editor with Claude built in, made as a modern successor to
  <a href="https://github.com/TeXShop/TeXShop">TeXShop</a>.
</p>

<p align="center">
  Part of <a href="https://texsuite.amplify.app">TeXquoin</a>, which sets up LaTeX on your Mac together with TeXibid and TeXsurd.
</p>

TeXgalley keeps TeXShop's way of working: one window, source beside PDF, ⌘T to
typeset, `% !TEX` directives, engines as shell scripts. It rebuilds the
interface for macOS 27, with Liquid Glass controls that float over your work, a
minimap in place of a sidebar, suggestions as you type, and a command palette
where there used to be a dozen panels.

<p align="center">
  <img src="docs/screenshot.png" width="900" alt="TeXgalley with a LaTeX source on the left, a floating minimap showing its sections, and the typeset PDF on the right">
</p>

It also works with Claude in both directions. Ask Claude about your document
from inside the editor and it reads, edits and typesets for you; or let Claude
Desktop and Claude Code reach into TeXgalley through its MCP server.

<p align="center">
  <img src="docs/screenshot-claude.png" width="900" alt="The Claude panel in TeXgalley after a request to add an equation: the steps Claude took, the new equation in the source, and the typeset result">
</p>

> **Status:** early (0.2). It typesets real documents, but it is new: keep
> backups, and see [docs/TeXShop-parity.md](docs/TeXShop-parity.md) for what is
> and isn't here yet.

## Highlights

**Writing**

- **A clean editor.** Syntax colouring, bracket matching, automatic closing of
  brackets and environments, comment, indent and hard-wrap commands, spelling
  that skips commands and maths, and eight themes plus any TeXShop theme you
  have.
- **Templates.** A welcome window with your recent documents and a gallery of
  templates: ten built in (article, report, book, Beamer slides, letter, AMS
  article, XeLaTeX, problem set, plain TeX, empty), your own, and TeXShop's.
- **A floating minimap.** Section titles, errors, warnings and `\todo` notes on
  a map of the whole document. Click or drag to move.
- **Suggestions as you type.** Commands, environments, labels inside `\ref{…}`,
  citation keys inside `\cite{…}` with author, year and title, and file names
  inside `\input{…}` and `\includegraphics{…}`. Any `.bib` file beside the
  document is offered, declared or not. Tab then hops between the placeholders
  a completion leaves.
- **A command palette (⌘K).** Jump to a section, a label or a line (`:42`),
  insert a symbol or a macro, switch engine, open a project file, run any
  command by name, or open a package's documentation (`doc geometry`).
- **Macros and symbols.** A Macros menu in TeXShop's format with its own editor
  and shortcuts, a symbol picker that opens at the cursor (⇧⌘-), and a builder
  for matrices and tables (⇧⌘=).
- **Navigation.** ⌘-click a `\ref`, `\cite` or `\input` to go to what it names,
  rest the pointer on one to see it, and rename a label along with every
  reference to it.
- **Extras.** An equation preview at the cursor, a table builder that can edit
  an existing table as a grid, paste an image to save and include it,
  re-indent the document, change bars against the last save or Git commit,
  focus mode and a split editor.

**Typesetting**

- **Engines.** pdfLaTeX, XeLaTeX, LuaLaTeX, latexmk, pdfTeX, ConTeXt and
  MetaPost, with BibTeX or Biber and MakeIndex, and your own engine scripts.
- **Problems where they are.** As you type, and without typesetting, TeXgalley
  flags brackets and environments that don't pair up, maths left open,
  duplicate labels, and references or citations to keys that don't exist; a
  draft TeX run in the background adds real errors such as an undefined
  command. Each message is written beside its line. The console lists them,
  filtered by errors, warnings and bad boxes, with the raw log one tab away.
- **Preview with SyncTeX.** ⌘-click in the source to find that line in the PDF,
  or in the PDF to jump to its source. The preview keeps its place between
  typesets, searches, can show dark pages at night, and can move to a window
  of its own.
- **Projects.** A chapter file finds its main file by itself, files of one
  project open as tabs of one window, and Find in Project searches and replaces
  across all of them.
- **Export.** The PDF, a `.zip` of the project with every file it uses, one
  flattened source file, plain text, or the pages as images.

**Claude**

- **Ask about the document (⌥⌘A).** A conversation in the corner of the window.
  Claude reads what it needs, makes edits you can undo with ⌘Z, and typesets to
  check its own work. Each step is listed as it happens.
- **Ask in place (⌘I).** Select text and say how to change it, or say what to
  write at the cursor. The result is shown before anything changes.
- **Fix with Claude.** On the popover of any error in the gutter.
- **An MCP server.** Claude Desktop, Claude Code and other MCP clients can work
  in the documents you have open. See [Claude and MCP](#claude-and-mcp).

**Part of macOS**

- Explanations of TeX errors from Apple Intelligence, on your Mac (where it is
  available).
- Shortcuts actions to typeset a file and to count its words.
- Keyboard shortcuts you can change (Settings ▸ Shortcuts), a searchable Help
  window (⌘?), and Light and Dark appearances.

## Requirements

- macOS 27 or later, on a Mac with Apple silicon
- A TeX distribution such as [MacTeX](https://tug.org/mactex/). TeXgalley looks
  in `/Library/TeX/texbin`; change that in Settings ▸ Typesetting.
- To build: Xcode 27 or later and [XcodeGen](https://github.com/yonaskolb/XcodeGen)
- Optional, for Claude: [Claude Code](https://claude.com/claude-code) signed in
  on this Mac, or an API key from the [Claude Console](https://platform.claude.com)

## Installing

1. Download `TeXgalley-<version>.zip` from the
   [latest release](https://github.com/GreyNinja92/TeXgalley/releases/latest),
   open it, and move TeXgalley to your Applications folder.
2. Open TeXgalley. macOS blocks it the first time, because it isn't notarized by
   Apple.
3. Go to System Settings ▸ Privacy & Security, scroll down, and click
   **Open Anyway**.

You only need to do this once per download. If you'd rather not, build it
yourself. Put TeXgalley in Applications before
you connect it to Claude Desktop or Claude Code: they start it from wherever it
was when you connected them.

### Updating

TeXgalley asks GitHub once a day whether there is a new version, and shows a small
notice in the window if there is. Nothing about you or your documents is sent.
**TeXgalley ▸ Check for Updates…** checks at once, and has the switch that turns
the daily check off. Updates aren't installed for you: download the new version
and replace the old one. Your settings, macros and shortcuts are kept.

## Building

```bash
git clone https://github.com/GreyNinja92/TeXgalley.git
cd TeXgalley
brew install xcodegen
xcodegen generate              # creates TeXgalley.xcodeproj from project.yml
open TeXgalley.xcodeproj        # then Product ▸ Run
```

Or build and open the sample document from the command line:

```bash
xcodebuild -project TeXgalley.xcodeproj -scheme TeXgalley -configuration Debug -derivedDataPath build build
open -a "$PWD/build/Build/Products/Debug/TeXgalley.app" Examples/paper.tex
```

Builds are signed ad hoc, with no Apple developer account, so a build copied to
another Mac may need allowing once, like the downloaded release.

## Using TeXgalley

Open any `.tex` file, or pick a template from the welcome window. Help ▸
TeXgalley Help (⌘?) covers everything. A few places worth knowing:

| To… | Use |
|---|---|
| Start from a template | ⇧⌘N, or the welcome window |
| Typeset | ⌘T, or the play button |
| Jump anywhere, insert a symbol or macro, run a command | ⌘K |
| Go to the next error | ⌃⌘E, or click a mark on the minimap |
| Find a source line in the PDF, or the reverse | ⌘-click |
| Ask Claude about the document | ⌥⌘A |
| Have Claude rewrite the selection or write at the cursor | ⌘I |
| Choose an engine or main file for one document | Source ▸ Document Settings… (it writes the `% !TEX` lines) |
| Insert a symbol, or build a matrix or table | ⇧⌘- and ⇧⌘= |
| Search and replace across a project | ⇧⌘F |
| Change a keyboard shortcut | Settings ▸ Shortcuts |

### Coming from TeXShop

Open your existing files; there is nothing to convert. `% !TEX TS-program`,
`root`, `encoding` and `parameter` and `% !BIB TS-program` are honoured. If you
have a `~/Library/TeXShop` folder, TeXgalley uses its engines, templates,
stationery, themes, command-completion file and key bindings, and never changes
that folder. The Macros menu uses TeXShop's plist format, and the Macro Editor
can import your TeXShop macros.

Some things moved:

- **Tags and Labels menus** became the minimap, the section menu in the status
  line and ⌘K.
- **The LaTeX and Matrix panels** became the symbol picker (⇧⌘-) and the table
  builder (⇧⌘=), which open at the cursor.
- **Goto Error** became messages beside the line, and ⌃⌘E.
- **Not available:** AppleScript macros that drive TeXShop itself, external
  editor mode, XML and PreTeXt support, and some preview tools.
  [docs/TeXShop-parity.md](docs/TeXShop-parity.md) goes through TeXShop menu by
  menu.

## Claude and MCP

Claude gets the same seventeen tools whether it is asked from inside TeXgalley
or from another app: read a document (with unsaved changes), get the selection,
outline, issues, log, bibliography and word count, list and read project files,
search, edit, replace the selection, open or create a file, go to a line, and
typeset.

The tools reach the documents you have open and the folder of the project they
belong to. A path outside that folder is refused. Edits go through the editor,
so each one is in the document's undo history, and nothing is saved until the
document is saved or typeset.

### Inside TeXgalley

Settings ▸ Assistant chooses how Claude is reached:

- **Claude Code** runs the `claude` program already on your Mac, signed in as
  you are there, so there is no key to enter. Its own tools for running
  commands and changing files are switched off: it works only through
  TeXgalley's tools.
- **Claude API** calls the Messages API directly with a key that is kept in
  your login keychain. Remote MCP servers can be added by URL.

The panel needs no set-up beyond that choice. With Claude Code, each message
starts its own `claude` process and hands it a connection to TeXgalley for that
one run; nothing is added to your Claude Code configuration.

Nothing is sent to Anthropic until you ask Claude something. When you do, your
question and the parts of your documents Claude reads to answer it are sent.

### From Claude Desktop, Claude Code and other MCP clients

To use TeXgalley from a Claude session you start yourself, in a terminal or in
Claude Desktop, it has to be registered there. TeXgalley is an MCP server, off
until you switch on **Let Claude apps work in TeXgalley** in Settings ▸
Assistant or use one of the set-up buttons there:

- **Add to Claude Code** registers TeXgalley for all your projects. It runs
  `claude mcp add --scope user texgalley -- /Applications/TeXgalley.app/Contents/MacOS/TeXgalley --mcp`
  for you.
- **Install in Claude Desktop…** builds a Claude Desktop extension
  (`TeXgalley.mcpb`) and opens it.
- **Copy Configuration** gives the JSON for any other client, with the path of
  the app where it is on your Mac:

```json
{
  "mcpServers": {
    "texgalley": {
      "command": "/Applications/TeXgalley.app/Contents/MacOS/TeXgalley",
      "args": ["--mcp"]
    }
  }
}
```

Clients start `TeXgalley --mcp`, a mode of the app's own executable that shows
no window and only passes messages to the copy of TeXgalley that is running
(starting it first if need be). The two talk over a Unix socket in
`~/Library/Application Support/TeXgalley` that only your user account can open;
there is no network port. The status line says **Claude connected** while a
client is attached.

The server answers both the `initialize` handshake of MCP revisions up to
2025-11-25 and the stateless requests of 2026-07-28. Besides the tools it offers
three prompts (fix errors, proofread, review structure) and the open documents
as resources.

## Development

```bash
swift test                     # 40 tests of the TeXCore package
```

Debug builds of the app carry two more checks:

```bash
APP=build/Build/Products/Debug/TeXgalley.app/Contents/MacOS/TeXgalley
$APP --selftest                # typing behaviour, shortcuts, the Claude extension bundle
$APP --benchmark               # per-keystroke timings on a 1.7 MB document
```

| Path | What's there |
| --- | --- |
| `Sources/TeXCore` | Everything that needs no window: directives, engines, the log parser, syntax scanner, outline, linter, completion, macros, SyncTeX, themes and templates, plus the MCP protocol and the readers for Claude's streams |
| `App` | The SwiftUI app: document, editor, minimap, suggestions, preview, palette, settings, the assistant (`Assistant*.swift`, `EditorTools.swift`) and the MCP server (`MCPServer.swift`) |
| `Tests/TeXCoreTests` | Unit tests for the core |
| `Tools/make-icon.swift` | Draws the app icon |
| `Tools/release-notes.sh` | Writes a version's release notes from `CHANGELOG.md` |
| `.github/workflows` | CI on every push and pull request, and the release built when a version tag is pushed |
| `Examples` | A sample document and bibliography |
| `docs` | The TeXShop parity list and the screenshots |

The app is Swift and SwiftUI on macOS 27's observable `Document` API, with
AppKit's text system for the editor and PDFKit for the preview. The Xcode
project, `Info.plist` and entitlements are generated from `project.yml` and are
not checked in. See [CONTRIBUTING.md](CONTRIBUTING.md) for how to contribute.

The app icon is drawn in code; after changing `Tools/make-icon.swift`, run:

```bash
swift Tools/make-icon.swift App/Assets.xcassets/AppIcon.appiconset
```

## Known limitations

- **The Claude API path has not been run against the live API.** Its stream
  reader is covered by unit tests with sample events only. The Claude Code path
  is the one that has been used end to end.
- **No ghost-text completions and no image-to-LaTeX** yet.
- **Live checks run TeX in draft mode** only for pdfLaTeX, XeLaTeX and LuaLaTeX
  documents that are their own main file. Other documents get the checks that
  read the source.
- **No software update, and releases aren't notarized.** TeXgalley doesn't tell
  you about new versions; watch the repository's releases. macOS asks you to
  allow each download once.

## License

TeXgalley is released under the [BSD 3-Clause License](LICENSE).

It is an independent project, not affiliated with TeXShop or with Anthropic. It
contains no TeXShop code: it reads TeXShop's file formats and follows its
conventions so that an existing setup carries over. Thanks to Richard Koch and
everyone who has worked on TeXShop over more than two decades.
