import Foundation

/// A Model Context Protocol server, independent of how its messages travel: hand it one
/// JSON-RPC message and it returns the reply. It speaks both eras of the protocol, the
/// stateless one (2026-07-28, where every request carries its version and the client may
/// call `server/discover`) and the earlier ones that open with an `initialize` handshake.
public struct MCPServerCore: Sendable {
    public struct Info: Sendable {
        public var name: String
        public var title: String
        public var version: String
        public var instructions: String

        public init(name: String, title: String, version: String, instructions: String) {
            self.name = name
            self.title = title
            self.version = version
            self.instructions = instructions
        }
    }

    /// A ready-made request the user can pick in a client that lists prompts.
    public struct Prompt: Sendable {
        public var name: String
        public var title: String
        public var description: String
        public var text: String

        public init(name: String, title: String, description: String, text: String) {
            self.name = name
            self.title = title
            self.description = description
            self.text = text
        }
    }

    public struct Resource: Sendable {
        public var uri: String
        public var name: String
        public var description: String
        public var mimeType: String

        public init(uri: String, name: String, description: String, mimeType: String = "text/x-tex") {
            self.uri = uri
            self.name = name
            self.description = description
            self.mimeType = mimeType
        }
    }

    public static let modernVersions = ["2026-07-28"]
    public static let legacyVersions = ["2025-11-25", "2025-06-18", "2025-03-26", "2024-11-05"]

    static let versionKey = "io.modelcontextprotocol/protocolVersion"
    static let capabilitiesKey = "io.modelcontextprotocol/clientCapabilities"
    static let serverInfoKey = "io.modelcontextprotocol/serverInfo"

    public var info: Info
    public var tools: @Sendable () async -> [ToolSpec]
    public var call: @Sendable (_ name: String, _ arguments: JSONValue) async -> ToolOutput
    public var prompts: [Prompt]
    public var resources: @Sendable () async -> [Resource]
    public var read: @Sendable (_ uri: String) async -> String?

    public init(info: Info, prompts: [Prompt] = [],
                tools: @escaping @Sendable () async -> [ToolSpec],
                call: @escaping @Sendable (String, JSONValue) async -> ToolOutput,
                resources: @escaping @Sendable () async -> [Resource] = { [] },
                read: @escaping @Sendable (String) async -> String? = { _ in nil }) {
        self.info = info
        self.prompts = prompts
        self.tools = tools
        self.call = call
        self.resources = resources
        self.read = read
    }

    private struct Failure: Error {
        var code: Int
        var message: String
        var data: JSONValue?
    }

    /// Handles one message. Returns the reply as a single line of JSON, or nil when the
    /// message needs none (a notification, or a reply the client sent us).
    public func handle(_ line: String) async -> String? {
        guard let message = JSONValue.parse(line), message.objectValue != nil else {
            return Self.error(id: .null, code: -32700, message: "Parse error")
        }
        guard let method = message["method"]?.stringValue else { return nil }
        guard let id = message["id"], !id.isNull else { return nil }
        let params = message["params"] ?? [:]
        let meta = params["_meta"]
        let requested = meta?[Self.versionKey]?.stringValue
        let modern = requested != nil || method == "server/discover"

        do {
            if let requested {
                guard Self.modernVersions.contains(requested) else {
                    throw Failure(code: -32022, message: "Unsupported protocol version",
                                  data: ["supported": .array((Self.modernVersions + Self.legacyVersions).map(JSONValue.string)), "requested": .string(requested)])
                }
                guard meta?[Self.capabilitiesKey] != nil else {
                    throw Failure(code: -32602, message: "Missing \(Self.capabilitiesKey) in _meta")
                }
            }
            var result = try await self.result(for: method, params: params, modern: modern)
            if modern {
                // Stateless replies say what they are and who sent them.
                result["resultType"] = "complete"
                var replyMeta = result["_meta"]?.objectValue ?? [:]
                replyMeta[Self.serverInfoKey] = ["name": .string(info.name), "title": .string(info.title), "version": .string(info.version)]
                result["_meta"] = .object(replyMeta)
            }
            return JSONValue.object(["jsonrpc": "2.0", "id": id, "result": .object(result)]).serialized()
        } catch let failure as Failure {
            return Self.error(id: id, code: failure.code, message: failure.message, data: failure.data)
        } catch {
            return Self.error(id: id, code: -32603, message: "Internal error")
        }
    }

    public static func error(id: JSONValue, code: Int, message: String, data: JSONValue? = nil) -> String {
        var body: [String: JSONValue] = ["code": .number(Double(code)), "message": .string(message)]
        if let data { body["data"] = data }
        return JSONValue.object(["jsonrpc": "2.0", "id": id, "error": .object(body)]).serialized()
    }

    private func result(for method: String, params: JSONValue, modern: Bool) async throws -> [String: JSONValue] {
        switch method {
        case "initialize":
            let wanted = params["protocolVersion"]?.stringValue ?? ""
            let version = Self.legacyVersions.contains(wanted) ? wanted : Self.legacyVersions[0]
            return [
                "protocolVersion": .string(version),
                "capabilities": ["tools": ["listChanged": false], "prompts": ["listChanged": false], "resources": ["listChanged": false, "subscribe": false]],
                "serverInfo": ["name": .string(info.name), "title": .string(info.title), "version": .string(info.version)],
                "instructions": .string(info.instructions),
            ]

        case "server/discover":
            return [
                "supportedVersions": .array(Self.modernVersions.map(JSONValue.string)),
                "capabilities": ["tools": [:], "prompts": [:], "resources": [:]],
                "instructions": .string(info.instructions),
            ]

        case "ping", "logging/setLevel":
            return [:]

        case "tools/list":
            let list = await tools().map { tool -> JSONValue in
                [
                    "name": .string(tool.name), "title": .string(tool.title), "description": .string(tool.description),
                    "inputSchema": tool.inputSchema,
                    "annotations": ["title": .string(tool.title), "readOnlyHint": .bool(tool.readOnly), "destructiveHint": false, "openWorldHint": false],
                ]
            }
            return ["tools": .array(list)]

        case "tools/call":
            guard let name = params["name"]?.stringValue else { throw Failure(code: -32602, message: "Missing tool name") }
            guard let tool = await tools().first(where: { $0.name == name }) else { throw Failure(code: -32602, message: "Unknown tool: \(name)") }
            let arguments = params["arguments"] ?? [:]
            // Arguments that don't fit the schema are the model's to fix, so they come back
            // as a failed call with the reason, not as a protocol error.
            let problems = tool.problems(with: arguments)
            let output = problems.isEmpty ? await call(name, arguments) : ToolOutput.failure(problems.joined(separator: " "))
            return ["content": [["type": "text", "text": .string(output.text)]], "isError": .bool(output.isError)]

        case "prompts/list":
            return ["prompts": .array(prompts.map { ["name": .string($0.name), "title": .string($0.title), "description": .string($0.description)] })]

        case "prompts/get":
            guard let name = params["name"]?.stringValue, let prompt = prompts.first(where: { $0.name == name }) else {
                throw Failure(code: -32602, message: "Unknown prompt: \(params["name"]?.stringValue ?? "")")
            }
            return ["description": .string(prompt.description),
                    "messages": [["role": "user", "content": ["type": "text", "text": .string(prompt.text)]]]]

        case "resources/list":
            let list = await resources().map { resource -> JSONValue in
                ["uri": .string(resource.uri), "name": .string(resource.name), "description": .string(resource.description), "mimeType": .string(resource.mimeType)]
            }
            return ["resources": .array(list)]

        case "resources/templates/list":
            return ["resourceTemplates": []]

        case "resources/read":
            guard let uri = params["uri"]?.stringValue, let text = await read(uri) else {
                // The earlier revisions had a code of their own for this; the current one uses invalid params.
                throw Failure(code: modern ? -32602 : -32002, message: "Resource not found: \(params["uri"]?.stringValue ?? "")")
            }
            let mime = await resources().first { $0.uri == uri }?.mimeType ?? "text/plain"
            return ["contents": [["uri": .string(uri), "mimeType": .string(mime), "text": .string(text)]]]

        default:
            throw Failure(code: -32601, message: "Method not found: \(method)")
        }
    }
}
