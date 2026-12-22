<p align="center">
  <img src="App/Assets.xcassets/AppIcon.appiconset/icon_256x256.png" width="128" height="128" alt="TeXfolio icon">
</p>

<h1 align="center">TeXfolio</h1>

<p align="center">
  A native macOS LaTeX editor, built as a modern successor to
  <a href="https://github.com/TeXShop/TeXShop">TeXShop</a>.
</p>

TeXfolio keeps TeXShop's way of working (one window, source beside PDF, ⌘T to
typeset, `% !TEX` directives, engines as shell scripts) and rebuilds the
interface for macOS 27: Liquid Glass controls that float over your work, a
minimap instead of a sidebar, suggestions as you type, and a command palette in
place of a dozen panels and dialogs.

It's written in Swift and SwiftUI on macOS 27's observable `Document` API, with
AppKit's text system for the editor and PDFKit for the preview.

> **Status:** early (0.1). It typesets real documents, but it is new: keep
> backups, and see [docs/TeXShop-parity.md](docs/TeXShop-parity.md) for what is
> and isn't here yet.

## What's in it

- **A clean editor.** Restrained syntax colours, line numbers, current-line and
  bracket highlighting, auto-closing brackets and environments, comment and
  indent commands, hard wrap, spelling that skips commands and maths.
- **Suggestions as you type.** Commands, environments after `\begin{`, your own
  `\label`s inside `\ref{…}`, and BibTeX keys inside `\cite{…}` (shown with
  author, year and title, and searchable by any of them; every `.bib` file
  beside the document is read, declared or not). File names complete inside
  `\bibliography{…}`, `\input{…}` and `\includegraphics{…}`. Tab or Return
  accepts, Esc dismisses; Tab then hops between the • placeholders.
- **A floating minimap.** The shape of the whole document on glass in the
  corner, with section titles you can read and red and yellow ticks for errors
  and warnings. Click or drag to move.
- **Command palette (⌘K).** Jump to a section, label or line (`:42`), insert a
  symbol or macro, switch engine, run any command, open a project file, or open
  package documentation (`doc geometry`).
- **Checks as you type.** Unbalanced brackets and environments, maths left
  open, duplicate labels, and references or citations to keys that don't exist
  are flagged without typesetting. A draft TeX run in the background adds real
  errors such as an undefined command. Each message is written beside its line.
- **Projects.** A chapter finds the main file that inputs it without a
  directive; a project's files open as tabs of one window and share one result.
  Find and replace across the whole project.
- **Smart navigation.** ⌘-click a `\ref`, `\cite` or `\input` to go to what it
  names; rest the pointer on one to see it; rename a label and its references.
- **Equation preview.** The maths at the cursor, typeset above the line.
- **Explain errors.** On Macs with Apple Intelligence, a plain-language reading
  of a TeX error and, where one line is at fault, a corrected line. On device.
- **Editing extras.** Paste an image to save and include it, re-indent the
  document, change bars against the last save or git commit, `\todo` and TODO
  markers on the minimap, edit an existing table as a grid, focus mode, split
  editor, preview in its own window.
- **Typesetting.** pdfLaTeX, XeLaTeX, LuaLaTeX, latexmk, pdfTeX, ConTeXt,
  MetaPost, plus BibTeX/Biber and MakeIndex. Errors and warnings are parsed from
  the log, marked in the gutter and on the minimap, and one click away.
- **Preview with SyncTeX.** ⌘-click in the source to find that line in the PDF,
  or in the PDF to jump to its source. The preview keeps its place across
  typesets, searches, and can show dark pages at night.
- **TeXShop compatibility.** `% !TEX TS-program`, `root`, `encoding`,
  `parameter` and `% !BIB TS-program` directives. Engines, templates,
  stationery, themes, command completion and key bindings are read from
  `~/Library/TeXShop` if you have one (it is never modified), and the Macros
  menu uses TeXShop's plist format.
- **Export.** The PDF, a .zip of the project with everything it uses, a single
  flattened source file, plain text, or pages as PNG.
- **Templates.** A welcome window with recent documents and a gallery of
  templates: your own, TeXShop's, and ten built in.

TeXfolio also has a Help window (⌘?), editable keyboard shortcuts (Settings ▸
Shortcuts), per-document settings that write the
`% !TEX` lines for you, and two Shortcuts actions (Typeset LaTeX File, Count
Words in LaTeX File).

## Requirements

- macOS 27 or later
- A TeX distribution such as [MacTeX](https://tug.org/mactex/) (TeXfolio looks
  in `/Library/TeX/texbin` by default; change it in Settings ▸ Typesetting)

## Building

The Xcode project is generated from `project.yml` with
[XcodeGen](https://github.com/yonaskolb/XcodeGen).

```bash
xcodegen generate
```

```bash
xcodebuild -project TeXfolio.xcodeproj -scheme TeXfolio -configuration Debug -derivedDataPath build build
```

```bash
open build/Build/Products/Debug/TeXfolio.app
```

## Tests

The parsers and text logic live in the `TeXCore` package and have unit tests:

```bash
swift test
```

The editor's typing behaviour (bracket pairing, environment closing,
suggestions) is exercised by a self-test built into debug builds:

```bash
build/Build/Products/Debug/TeXfolio.app/Contents/MacOS/TeXfolio --selftest
```

## Layout

| Path | What's there |
| --- | --- |
| `Sources/TeXCore` | Directives, engines, log parser, syntax scanner, outline, completion, macros, SyncTeX, themes, templates |
| `App` | The SwiftUI app: document, editor, minimap, suggestions, preview, palette, settings |
| `Tests/TeXCoreTests` | Unit tests for the core |
| `Tools/make-icon.swift` | Draws the app icon |
| `Examples` | A sample document |

## Credits

TeXfolio is an independent project inspired by TeXShop, by Richard Koch and
contributors. It shares no code with TeXShop; it reads TeXShop's file formats so
an existing setup carries over.
