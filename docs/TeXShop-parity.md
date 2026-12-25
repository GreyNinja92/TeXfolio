# TeXShop parity

How TeXgalley 0.1 compares with TeXShop, menu by menu. "Reimagined" means the
feature is here in a different form.

## Summary

Day-to-day writing and typesetting is covered: editing, engines, directives,
errors, the preview, SyncTeX, macros, completion, templates. What's missing is
mostly at the edges: AppleScript macros that drive TeXShop itself, XML/PreTeXt
support, software updates, and some preview tools.

## Typesetting

| TeXShop | TeXgalley |
| --- | --- |
| Typeset (⌘T), Abort (⌘.) | ✅ |
| Trash Aux & Typeset, Trash Aux Files | ✅ (optionally every aux file in the folder) |
| pdfTeX, pdfLaTeX, TeX+DVI, LaTeX+DVI | ✅ (the DVI routes use `simpdftex` and `latexmk -pdfps`) |
| XeLaTeX, LuaLaTeX, latexmk, ConTeXt, MetaPost | ✅ built in |
| Engine scripts in `~/Library/TeXShop/Engines` | ✅ read and run as they are; your own go in TeXgalley's Engines folder |
| BibTeX, MakeIndex | ✅; Biber via Settings or `% !BIB TS-program` |
| `% !TEX TS-program`, `root`, `encoding`, `parameter` | ✅ |
| `% !TEX spellcheck` | ❌ recognised and coloured, but the language isn't switched |
| Console that TeX can ask questions in | ✅ (default is non-stop mode; choose "Stop and ask" in Settings). The console also lists problems as clickable rows, with the raw log on a second tab |
| Goto Error | ✅ next/previous error, gutter marks, minimap ticks, issue list, and the message written beside the line |
| Errors before typesetting | ✅ (new) structure and reference checks as you type, plus a background draft run |
| Typeset on save / continuous | ✅ "Typeset Automatically While Editing" |
| pTeX / upTeX presets | ❌ (run them through an engine script) |

## Source editor

| TeXShop | TeXgalley |
| --- | --- |
| Syntax colouring, expl3 colouring | ✅ |
| Line numbers, current line, invisible characters, wrap modes | ✅ (wrap to window or none; no wrap-by-character) |
| Parenthesis matching | ✅ flash on typing, pair tint at the caret, double-click selects the group |
| Comment / Uncomment, Indent / Unindent | ✅ plus a toggle on ⌘/ |
| Hard Wrap | ✅ |
| Close Current Environment | ✅; environments also close themselves when you press Return |
| Command Completion (Esc), `CommandCompletion.txt` | Reimagined: suggestions appear as you type; Esc still asks for them. The same file format is read |
| Citation completion (through BibDesk) | Reimagined: built in. Keys come from the `.bib` files the document names and any others in its folder; BibDesk isn't needed |
| Marks (•), Next/Previous Mark | ✅ on ⌃⌘→ and ⌃⌘← (TeXShop's ⌃⌘F is macOS's Enter Full Screen); Tab also hops between marks after an insertion |
| Custom menu shortcuts (`KeyEquivalents.plist`) | Reimagined: Settings ▸ Shortcuts, with a recorder and conflict warnings. The plist isn't read |
| Key Bindings (`autocompletion.plist`) | ✅ same file format |
| Tags menu, Labels menu | Reimagined: minimap, the section menu in the status line, the Go menu, and ⌘K |
| Paste as Comment, Line Number… | ✅ (Go to Line lives in the command palette: `:42`) |
| Statistics | Reimagined: a live word count in the status line, with details in a popover |
| Text encodings, per-file encoding directive | ✅ |
| Drag a graphic or `.tex` file into the source | ✅ inserts `\includegraphics`, `\input`, `\bibliography`… |
| Spelling that ignores TeX commands | ✅ |
| Split Window (two views of one source) | ✅ View ▸ Split Editor (the second view has no minimap or suggestions) |
| Close Tag, Toggle XML, PreTeXt support | ❌ |
| Block cursor, Experiment…, Character Info | ❌ |
| Font panel, kerning, ligatures, baseline | Font and size in Settings only |

## Preview

| TeXShop | TeXgalley |
| --- | --- |
| PDF beside the source, or alone | ✅ three layouts in one window |
| Separate source and preview windows | ✅ Preview ▸ Preview in Separate Window |
| SyncTeX, both directions | ✅ ⌘-click; also syncs after each typeset |
| Page navigation, Back / Forward | ✅ |
| Magnification, display formats, rotation | ✅ |
| Search | ✅ |
| Keeps position after typesetting | ✅ |
| Drawer with thumbnails / outline | Reimagined: thumbnails pop over from the page counter |
| Copy selection as PDF/PNG/TIFF, Save Selection | Partly: copy text or the page; save the page as PDF or PNG |
| Magnifying glass, selection rectangle tools | ❌ |
| Annotation panel, link popups | ❌ |
| Dark pages | ✅ (new) |
| Open for Preview (PDF, images), Convert TIFF | ❌ |
| HTML window | ❌ |

## Macros, panels, templates

| TeXShop | TeXgalley |
| --- | --- |
| Macros menu, Macro Editor | ✅ same plist format; shortcuts are recorded by pressing them |
| Text macros with `#SEL#` / `#INS#` | ✅ |
| AppleScript macros | Partly: scripts run, but ones that `tell application "TeXShop"` can't, and are shown disabled |
| Shell-script macros | ✅ output goes to the console |
| LaTeX Panel | Reimagined: a symbol picker that opens at the cursor (⇧⌘-), with search and recents; also searchable from ⌘K |
| Matrix Panel | Reimagined: a sheet with a size picker and paste from a spreadsheet (⇧⌘=) |
| Templates, Stationery | ✅ gallery reads both TeXShop folders |
| Themes | ✅ built-in themes plus TeXShop's theme plists |
| Customize Toolbar | ✅ |

## Help

| TeXShop | TeXgalley |
| --- | --- |
| Show Help for Package (texdoc) | ✅ `doc name` in ⌘K |
| Open Style File | ✅ `sty name` in ⌘K |
| Bundled manuals and demos | Reimagined: a searchable Help window (⌘?) written for TeXgalley |

## Other

| TeXShop | TeXgalley |
| --- | --- |
| Export | ✅ (new) PDF, project archive, flattened source, plain text, page images |
| AppleScript dictionary | ❌ |
| External editor mode | ❌ |
| Software update | ❌ (needs somewhere to publish releases) |
| Find across a project | ✅ (new) with replace |
| Root file without a directive | ✅ (new) worked out from the files that input it |
| Shortcuts actions | ✅ (new) typeset a file, count words |
| Claude assistant | ✅ (new) a conversation that reads, edits and typesets the document; ⌘I asks in place |
| MCP server | ✅ (new) Claude Desktop, Claude Code and other MCP clients can work in open documents |
| Hidden preferences via `defaults write` | Most have a visible setting instead |
