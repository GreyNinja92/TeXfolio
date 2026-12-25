# Contributing to TeXgalley

Thanks for helping. Bug reports with a small `.tex` file that shows the problem
are the most useful kind of report.

## Setting up

You need macOS 27 or later, Xcode 27 or later, [XcodeGen](https://github.com/yonaskolb/XcodeGen)
and a TeX distribution such as [MacTeX](https://tug.org/mactex/).

```bash
brew install xcodegen
xcodegen generate          # creates TeXgalley.xcodeproj from project.yml
open TeXgalley.xcodeproj
```

The Xcode project and the app's `Info.plist` and entitlements files are generated
from `project.yml` and aren't checked in. Change `project.yml`, then run
`xcodegen generate` again. Run it after adding a source file, too.

## Where things go

- **`Sources/TeXCore`** is a Swift package with everything that doesn't need a
  window: `% !TEX` directives, engines, the log parser, the syntax scanner, the
  outline, the linter, completion, macros, SyncTeX, themes, and the MCP protocol
  and Claude stream readers. Put logic here and test it here.
- **`App`** is the SwiftUI app. `Workspace.swift` holds the state of one
  document window; the editor is an AppKit text view (`SourceTextView.swift`,
  `SourceEditor.swift`); the assistant is in `Assistant*.swift`, its tools in
  `EditorTools.swift`, and the MCP server in `MCPServer.swift`.

## Rules the code keeps

- **TeXShop compatibility.** `% !TEX` directives, engine scripts, macro plists,
  themes and completion files written for TeXShop keep working, and
  `~/Library/TeXShop` is only ever read. If a change affects any of that, say so
  in the pull request.
- **Reimagine, don't port.** The interface is clean and minimal: floating glass
  overlays, popovers and the ⌘K palette in place of panels, sidebars and sheets
  where that works. Check changes in Light and Dark.
- **Typing stays fast.** Work done on every keystroke must not grow with the
  size of the document. `TeXgalley --benchmark` times it on a 1.7 MB file.
- **Claude's tools stay inside the project.** A tool may reach open documents
  and files in their project folder, nothing else. Edits go through the text
  view so they can be undone. The MCP server stays off until the user turns it
  on, and listens only on a socket the user's own account can open.
- **Swift 6, strict concurrency.** The project builds with no warnings; keep it that way.

## Tests

```bash
swift test                                                         # the TeXCore package
build/Build/Products/Debug/TeXgalley.app/Contents/MacOS/TeXgalley --selftest    # the editor, in a Debug build
build/Build/Products/Debug/TeXgalley.app/Contents/MacOS/TeXgalley --benchmark   # per-keystroke timings
```

Add a test with every fix. Most of TeXCore's behaviour can be tested with a
short LaTeX string; see `Tests/TeXCoreTests` for examples. Typing behaviour
(bracket pairing, environment closing, suggestions) is checked in
`App/SelfTest.swift`.

## Releasing

Pushing a version tag tests and builds the app and publishes it on GitHub
([`release.yml`](.github/workflows/release.yml)):

1. In `project.yml`, set `MARKETING_VERSION` and raise `CURRENT_PROJECT_VERSION`.
2. Add a `## 0.2.0` section to `CHANGELOG.md`. It becomes the release notes;
   preview them with `Tools/release-notes.sh 0.2.0`.
3. Commit and push to `main`, then tag that commit:

   ```bash
   git tag -a v0.2.0 -m "TeXgalley 0.2.0"
   git push origin v0.2.0
   ```

The workflow stops before building if the tag, `project.yml` and the changelog
don't agree. The release is a `.zip` of the app, signed ad hoc and not
notarized, with its SHA-256.

## Pull requests

Keep them focused on one change, describe how you tested it, and note anything
that changes TeXShop compatibility or what Claude's tools can reach.
