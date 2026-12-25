import SwiftUI

// Launched by an MCP client as `TeXgalley --mcp`, this program is only a bridge to the copy of
// the app that is already running: it must not start a second app.
if CommandLine.arguments.contains("--mcp") {
    MCPBridge.run()
}

TeXgalleyApp.main()
