# Changelog

## 0.2.0

TeXfolio is now called **TeXgalley**. It works the same way.

- Your settings, templates, engines, themes and macros come over the first time
  you open it. TeXfolio's own copies stay where they are.
- If you use the Claude API, enter your key again in Settings ▸ Assistant.
- If Claude Desktop or Claude Code uses TeXfolio, add TeXgalley from
  Settings ▸ Assistant, because the name of its tools has changed.
- TeXfolio doesn't replace itself: move it to the Trash once you have
  TeXgalley.

## 0.1.0

The first version: a LaTeX editor for macOS 27 in the spirit of TeXShop.

- **Editor:** syntax colouring, bracket matching, automatic closing of brackets
  and environments, eight themes, a floating minimap with sections, issues and
  TODO notes, suggestions as you type (commands, environments, labels,
  citations, file names), and a command palette (⌘K).
- **Typesetting:** pdfLaTeX, XeLaTeX, LuaLaTeX, latexmk, pdfTeX, ConTeXt and
  MetaPost, BibTeX or Biber, MakeIndex and your own engine scripts. Checks as
  you type without typesetting, with messages beside the line.
- **Preview:** SyncTeX in both directions, search, thumbnails, an equation
  preview at the cursor, and the preview in its own window.
- **Projects:** the main file is worked out when there's no `% !TEX root`,
  files of a project open as tabs, and Find in Project searches and replaces.
- **TeXShop compatibility:** `% !TEX` and `% !BIB` directives, and engines,
  templates, stationery, themes, completion and key bindings from
  `~/Library/TeXShop`.
- **Claude:** a conversation that reads, edits and typesets the document
  (⌥⌘A), requests in place (⌘I), and Fix with Claude on errors, through Claude
  Code or the Claude API.
- **MCP server:** Claude Desktop, Claude Code and other MCP clients can work in
  open documents, with set-up from Settings ▸ Assistant.
- **Also:** export (PDF, project archive, flattened source, text, images),
  templates and a welcome window, a macro editor, a symbol picker and table
  builder, editable keyboard shortcuts, built-in Help, Shortcuts actions, and a
  daily check for new versions.
