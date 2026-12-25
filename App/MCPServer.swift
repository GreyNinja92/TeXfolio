import AppKit
import Observation
import TeXCore

/// Where the app and the bridge meet: a Unix socket in the user's own Application Support
/// folder. Only this user can open it, there is no network port, and nothing to authenticate.
nonisolated enum MCPSocket {
    static var path: String {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("TeXgalley")
        let preferred = support.appendingPathComponent("mcp.sock").path
        // A socket path has to fit in about a hundred bytes.
        return preferred.utf8.count < 100 ? preferred : "/tmp/texgalley-\(getuid())/mcp.sock"
    }

    static func address(_ path: String) -> sockaddr_un {
        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        let bytes = Array(path.utf8.prefix(MemoryLayout.size(ofValue: address.sun_path) - 1))
        withUnsafeMutableBytes(of: &address.sun_path) { buffer in
            for (i, byte) in bytes.enumerated() { buffer[i] = byte }
        }
        return address
    }

    /// A connection to the running app, or nil when nothing is listening.
    static func connect() -> Int32? {
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { return nil }
        var address = address(path)
        let ok = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { Darwin.connect(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) == 0 }
        }
        guard ok else { close(fd); return nil }
        quiet(fd)
        return fd
    }

    /// Writing to a socket whose other end has gone must fail, not end the process.
    static func quiet(_ fd: Int32) {
        var on: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &on, socklen_t(MemoryLayout<Int32>.size))
    }

    static func write(_ data: Data, to fd: Int32) -> Bool {
        data.withUnsafeBytes { buffer -> Bool in
            var sent = 0
            while sent < buffer.count {
                let n = Darwin.write(fd, buffer.baseAddress! + sent, buffer.count - sent)
                if n < 0 {
                    if errno == EINTR { continue }
                    return false
                }
                sent += n
            }
            return true
        }
    }

    /// Calls `line` for each complete line read from `fd`, until the other end closes it.
    static func readLines(from fd: Int32, _ line: (String) -> Void) {
        var pending = Data()
        var buffer = [UInt8](repeating: 0, count: 65_536)
        while true {
            let n = read(fd, &buffer, buffer.count)
            if n < 0, errno == EINTR { continue }
            guard n > 0 else { break }
            pending.append(contentsOf: buffer[0..<n])
            while let newline = pending.firstIndex(of: 10) {
                let text = String(decoding: pending[pending.startIndex..<newline], as: UTF8.self)
                pending.removeSubrange(pending.startIndex...newline)
                if !text.trimmingCharacters(in: .whitespaces).isEmpty { line(text) }
            }
        }
    }
}

/// One client: Claude Desktop, Claude Code, or this app's own assistant.
nonisolated final class MCPConnection: @unchecked Sendable {
    let fd: Int32
    private let writer = DispatchQueue(label: "dev.texgalley.mcp.write")
    private let lock = NSLock()
    private var targetPath: String?
    private var closed = false

    init(fd: Int32) { self.fd = fd }

    /// The document this client was started for, when the assistant panel started it.
    var document: String? {
        get { lock.withLock { targetPath } }
        set { lock.withLock { targetPath = newValue } }
    }

    func send(_ line: String) {
        writer.async { [self] in
            guard !lock.withLock({ closed }) else { return }
            _ = MCPSocket.write(Data((line + "\n").utf8), to: fd)
        }
    }

    func close() {
        let already = lock.withLock { () -> Bool in
            defer { closed = true }
            return closed
        }
        if !already { Darwin.close(fd) }
    }
}

/// Serves the editor's tools over the Model Context Protocol so that Claude Desktop, Claude
/// Code and other MCP clients can read, edit and typeset what is open here.
@Observable
final class MCPServer {
    static let shared = MCPServer()

    private(set) var isRunning = false
    /// Clients connected right now.
    private(set) var clients = 0
    /// The last tool a client ran, for the status line.
    private(set) var lastTool: String?
    private(set) var lastActivity: Date?
    private(set) var failure: String?

    @ObservationIgnored private var listener: Int32 = -1
    @ObservationIgnored private var connections: [MCPConnection] = []
    /// Windows that asked for the server while the setting is off (the assistant needs it).
    @ObservationIgnored private var holds = 0

    static var isEnabledInSettings: Bool { Prefs.defaults.bool(forKey: Prefs.mcpServer) }

    /// Follows the setting: on at launch and when it's switched on, off when switched off.
    func applySetting() {
        if Self.isEnabledInSettings || holds > 0 { start() } else { stop() }
    }

    /// Keeps the server up for the length of an assistant turn even if the setting is off.
    func hold() { holds += 1; start() }
    func release() { holds = max(0, holds - 1); applySetting() }

    func start() {
        guard !isRunning else { return }
        let path = MCPSocket.path
        let folder = (path as NSString).deletingLastPathComponent
        try? FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        // A socket left by a crash is removed; one that still answers belongs to another copy of the app.
        if let other = MCPSocket.connect() {
            close(other)
            failure = "Another copy of TeXgalley is already serving Claude."
            return
        }
        unlink(path)
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { failure = "Couldn’t create the socket."; return }
        var address = MCPSocket.address(path)
        let bound = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) == 0 }
        }
        guard bound, chmod(path, 0o600) == 0, listen(fd, 8) == 0 else {
            close(fd)
            failure = "Couldn’t listen at \(path)."
            return
        }
        listener = fd
        isRunning = true
        failure = nil
        Thread.detachNewThread { Self.acceptLoop(fd) }
    }

    func stop() {
        guard isRunning else { return }
        isRunning = false
        close(listener)
        listener = -1
        unlink(MCPSocket.path)
        connections.forEach { $0.close() }
        connections = []
        clients = 0
    }

    private nonisolated static func acceptLoop(_ listener: Int32) {
        while true {
            let fd = accept(listener, nil, nil)
            if fd < 0 {
                if errno == EINTR { continue }
                break   // the listener was closed
            }
            // The socket's permissions already keep other users out; this checks it anyway.
            var uid: uid_t = 0, gid: gid_t = 0
            guard getpeereid(fd, &uid, &gid) == 0, uid == getuid() else { close(fd); continue }
            MCPSocket.quiet(fd)
            let connection = MCPConnection(fd: fd)
            Thread.detachNewThread { serve(connection) }
        }
    }

    private nonisolated static func serve(_ connection: MCPConnection) {
        let core = MCPServerCore(
            info: .init(name: "texgalley", title: "TeXgalley", version: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0",
                        instructions: EditorTools.instructions),
            prompts: EditorTools.prompts,
            tools: { EditorTools.specs },
            call: { name, arguments in await MCPServer.shared.run(name, arguments, for: connection) },
            resources: { await MCPServer.shared.documentResources() },
            read: { uri in await MCPServer.shared.readResource(uri) })
        DispatchQueue.main.async { MainActor.assumeIsolated { shared.opened(connection) } }
        MCPSocket.readLines(from: connection.fd) { line in
            // The assistant panel's own clients say which window they belong to before anything else.
            if let hello = JSONValue.parse(line), hello["texgalley"]?.stringValue == "hello" {
                connection.document = hello["document"]?.stringValue
                return
            }
            Task {
                if let reply = await core.handle(line) { connection.send(reply) }
            }
        }
        connection.close()
        DispatchQueue.main.async { MainActor.assumeIsolated { shared.closed(connection) } }
    }

    private func opened(_ connection: MCPConnection) {
        guard isRunning else { connection.close(); return }
        connections.append(connection)
        clients = connections.count
    }

    private func closed(_ connection: MCPConnection) {
        connections.removeAll { $0 === connection }
        clients = connections.count
    }

    private func run(_ name: String, _ arguments: JSONValue, for connection: MCPConnection) async -> ToolOutput {
        lastTool = name
        lastActivity = Date()
        let target = connection.document.flatMap { AppLibrary.shared.workspace(for: URL(fileURLWithPath: $0)) }
        return await EditorTools.call(name, arguments, target: target)
    }

    // Open documents are also offered as resources, for clients that attach context that way.

    private func documentResources() -> [MCPServerCore.Resource] {
        AppLibrary.shared.allWorkspaces.compactMap { workspace in
            guard let url = workspace.fileURL else { return nil }
            return .init(uri: url.absoluteString, name: workspace.displayName, description: "Open in TeXgalley, including unsaved changes.",
                         mimeType: url.pathExtension.lowercased() == "bib" ? "text/x-bibtex" : "text/x-tex")
        }
    }

    private func readResource(_ uri: String) -> String? {
        guard let url = URL(string: uri), url.isFileURL else { return nil }
        return AppLibrary.shared.workspace(for: url)?.document.text
    }
}

/// `TeXgalley --mcp`: the program MCP clients launch. It speaks the protocol on standard
/// input and output and passes every line to and from the running app, starting the app
/// first if it has to. It never shows a window or a Dock icon.
nonisolated enum MCPBridge {
    static func run() -> Never {
        signal(SIGPIPE, SIG_IGN)
        var fd = MCPSocket.connect()
        if fd == nil {
            launchApp()
            for _ in 0..<60 where fd == nil {
                usleep(250_000)
                fd = MCPSocket.connect()
            }
        }
        guard let fd else { refuseEverything() }
        if let document = ProcessInfo.processInfo.environment["TEXGALLEY_DOCUMENT"], !document.isEmpty {
            _ = MCPSocket.write(Data((JSONValue.object(["texgalley": "hello", "document": .string(document)]).serialized() + "\n").utf8), to: fd)
        }
        // App → client.
        Thread.detachNewThread {
            MCPSocket.readLines(from: fd) { line in
                _ = MCPSocket.write(Data((line + "\n").utf8), to: STDOUT_FILENO)
            }
            exit(0)   // the app went away; the client will start us again when it needs to
        }
        // Client → app.
        MCPSocket.readLines(from: STDIN_FILENO) { line in
            if !MCPSocket.write(Data((line + "\n").utf8), to: fd) { exit(0) }
        }
        // The client closed its end: let replies in flight arrive, then go.
        shutdown(fd, SHUT_WR)
        usleep(1_500_000)
        exit(0)
    }

    private static func launchApp() {
        // This program lives at TeXgalley.app/Contents/MacOS/TeXgalley.
        let bundle = URL(fileURLWithPath: CommandLine.arguments[0]).resolvingSymlinksInPath()
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let open = Process()
        open.executableURL = URL(fileURLWithPath: "/usr/bin/open")
        open.arguments = bundle.pathExtension == "app" ? ["-g", "-a", bundle.path] : ["-g", "-b", "dev.texgalley.TeXgalley"]
        open.standardOutput = FileHandle.nullDevice
        open.standardError = FileHandle.nullDevice
        try? open.run()
    }

    /// With no app to talk to, every request gets an answer that says why.
    private static func refuseEverything() -> Never {
        let message = "TeXgalley isn’t running, or “Let Claude apps work in TeXgalley” is turned off in TeXgalley ▸ Settings ▸ Assistant."
        MCPSocket.readLines(from: STDIN_FILENO) { line in
            guard let request = JSONValue.parse(line), let id = request["id"], !id.isNull, request["method"] != nil else { return }
            _ = MCPSocket.write(Data((MCPServerCore.error(id: id, code: -32603, message: message) + "\n").utf8), to: STDOUT_FILENO)
        }
        exit(1)
    }
}
