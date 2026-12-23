import Foundation

/// What the assistant panel shows as a turn unfolds, whichever way Claude is reached.
public enum AgentEvent: Equatable, Sendable {
    /// More of the reply.
    case text(String)
    /// More of Claude's summarised reasoning.
    case thinking(String)
    /// Claude began a tool call.
    case toolStarted(id: String, name: String)
    /// The call's arguments, once they are complete.
    case toolInput(id: String, input: JSONValue)
    case toolFinished(id: String, isError: Bool, summary: String)
    /// The conversation's id, for continuing it later.
    case session(String)
    /// Something the user should know that isn't part of the reply.
    case notice(String)
    case finished
    case failed(String)
}

// MARK: - Claude API (Messages, streamed)

/// Reads server-sent events line by line. The API sends each event's JSON on one `data:`
/// line, so an event is complete as soon as that line arrives; blank lines aren't needed
/// (which matters, because `URLSession`'s line reader drops them).
public struct SSEParser: Sendable {
    private var event = ""

    public init() {}

    /// The event completed by this line, if any.
    public mutating func feed(_ line: String) -> (event: String, data: String)? {
        if line.hasPrefix("event:") {
            event = line.dropFirst(6).trimmingCharacters(in: .whitespaces)
        } else if line.hasPrefix("data:") {
            let data = line.dropFirst(5).trimmingCharacters(in: .whitespaces)
            defer { event = "" }
            return (event, data)
        }
        return nil
    }
}

/// Builds one assistant message out of the Messages API's stream events. The finished
/// content blocks are kept as they arrived, because the next request must send them back
/// unchanged: thinking blocks are tied to the conversation that produced them.
public struct MessageAccumulator: Sendable {
    public private(set) var content: [JSONValue] = []
    public private(set) var stopReason: String?
    public private(set) var model: String?
    public private(set) var inputTokens = 0
    public private(set) var outputTokens = 0
    public private(set) var cacheReadTokens = 0
    /// Set when the stream carried an error event.
    public private(set) var errorMessage: String?
    public private(set) var isComplete = false

    /// Tool-call arguments arrive as fragments of JSON text, keyed by block index.
    private var partialInputs: [Int: String] = [:]
    /// Calls whose arguments didn't parse; they must not be run.
    public private(set) var invalidInputs: [String: String] = [:]

    public init() {}

    /// Applies one event and returns what the panel should show for it.
    public mutating func apply(_ data: String) -> [AgentEvent] {
        guard let event = JSONValue.parse(data), let type = event["type"]?.stringValue else { return [] }
        switch type {
        case "message_start":
            model = event["message"]?["model"]?.stringValue
            read(usage: event["message"]?["usage"])

        case "content_block_start":
            guard let index = event["index"]?.intValue, let block = event["content_block"] else { return [] }
            while content.count <= index { content.append(.null) }
            content[index] = block
            let kind = block["type"]?.stringValue ?? ""
            // Calls we run ourselves, and the ones the API runs on a connected server.
            if ["tool_use", "mcp_tool_use", "server_tool_use"].contains(kind), let id = block["id"]?.stringValue, let name = block["name"]?.stringValue {
                return [.toolStarted(id: id, name: name)]
            }
            if kind.hasSuffix("_tool_result"), let id = block["tool_use_id"]?.stringValue {
                return [.toolFinished(id: id, isError: block["is_error"]?.boolValue ?? false, summary: ClaudeCodeStream.summary(of: block["content"]))]
            }

        case "content_block_delta":
            guard let index = event["index"]?.intValue, content.indices.contains(index), let delta = event["delta"],
                  var block = content[index].objectValue else { return [] }
            var shown: [AgentEvent] = []
            switch delta["type"]?.stringValue {
            case "text_delta":
                let text = delta["text"]?.stringValue ?? ""
                block["text"] = .string((block["text"]?.stringValue ?? "") + text)
                shown = [.text(text)]
            case "thinking_delta":
                let text = delta["thinking"]?.stringValue ?? ""
                block["thinking"] = .string((block["thinking"]?.stringValue ?? "") + text)
                shown = [.thinking(text)]
            case "signature_delta":
                block["signature"] = delta["signature"] ?? .null
            case "input_json_delta":
                partialInputs[index, default: ""] += delta["partial_json"]?.stringValue ?? ""
            case "citations_delta":
                block["citations"] = .array((block["citations"]?.arrayValue ?? []) + [delta["citation"] ?? .null])
            default:
                break
            }
            content[index] = .object(block)
            return shown

        case "content_block_stop":
            guard let index = event["index"]?.intValue, content.indices.contains(index), var block = content[index].objectValue else { return [] }
            guard let partial = partialInputs.removeValue(forKey: index) else { return [] }
            let id = block["id"]?.stringValue ?? ""
            // Parsed strictly: a call whose arguments are cut off or malformed is reported, never run.
            if let input = JSONValue.parse(partial.isEmpty ? "{}" : partial), input.objectValue != nil {
                block["input"] = input
                content[index] = .object(block)
                if block["type"]?.stringValue == "tool_use" { return [.toolInput(id: id, input: input)] }
            } else {
                invalidInputs[id] = partial
            }

        case "message_delta":
            if let reason = event["delta"]?["stop_reason"]?.stringValue { stopReason = reason }
            read(usage: event["usage"])

        case "message_stop":
            isComplete = true

        case "error":
            errorMessage = event["error"]?["message"]?.stringValue ?? "The request failed."

        default:
            break
        }
        return []
    }

    private mutating func read(usage: JSONValue?) {
        guard let usage else { return }
        if let n = usage["input_tokens"]?.intValue { inputTokens = n }
        if let n = usage["output_tokens"]?.intValue { outputTokens = n }
        if let n = usage["cache_read_input_tokens"]?.intValue { cacheReadTokens = n }
    }

    /// The content to send back as the assistant's turn. Only empty text blocks are left
    /// out, since the API refuses them; everything else goes back as it came.
    public var replayContent: [JSONValue] {
        content.filter { block in
            if block.isNull { return false }
            if block["type"]?.stringValue == "text", block["text"]?.stringValue?.isEmpty ?? true { return false }
            return true
        }
    }

    /// The tool calls in this message, in order.
    public var toolCalls: [(id: String, name: String, input: JSONValue)] {
        content.compactMap { block in
            guard block["type"]?.stringValue == "tool_use", let id = block["id"]?.stringValue, let name = block["name"]?.stringValue else { return nil }
            return (id, name, block["input"] ?? [:])
        }
    }

    public var text: String {
        content.compactMap { $0["type"]?.stringValue == "text" ? $0["text"]?.stringValue : nil }.joined()
    }
}

// MARK: - Claude Code (headless, `--output-format stream-json`)

/// Reads the lines Claude Code prints when it runs without a terminal.
public struct ClaudeCodeStream: Sendable {
    /// Whether the reply is arriving piece by piece; if not, whole messages are used instead.
    private var sawDeltas = false
    /// Calls already announced, so a call isn't listed again when its whole message arrives.
    private var announced = Set<String>()
    public private(set) var sessionID: String?
    public private(set) var costUSD: Double?

    public init() {}

    public mutating func events(from line: String) -> [AgentEvent] {
        guard let message = JSONValue.parse(line), let type = message["type"]?.stringValue else { return [] }
        switch type {
        case "system":
            if message["subtype"]?.stringValue == "init", let id = message["session_id"]?.stringValue {
                sessionID = id
                return [.session(id)]
            }

        case "stream_event":
            guard let event = message["event"], message["parent_tool_use_id"]?.stringValue == nil else { return [] }
            sawDeltas = true
            switch event["type"]?.stringValue {
            case "content_block_start":
                let block = event["content_block"]
                if block?["type"]?.stringValue == "tool_use", let id = block?["id"]?.stringValue, let name = block?["name"]?.stringValue,
                   announced.insert(id).inserted {
                    return [.toolStarted(id: id, name: name)]
                }
            case "content_block_delta":
                let delta = event["delta"]
                if delta?["type"]?.stringValue == "text_delta", let text = delta?["text"]?.stringValue { return [.text(text)] }
                if delta?["type"]?.stringValue == "thinking_delta", let text = delta?["thinking"]?.stringValue { return [.thinking(text)] }
            default:
                break
            }

        case "assistant":
            guard message["parent_tool_use_id"]?.stringValue == nil else { return [] }
            var out: [AgentEvent] = []
            for block in message["message"]?["content"]?.arrayValue ?? [] {
                switch block["type"]?.stringValue {
                case "tool_use":
                    guard let id = block["id"]?.stringValue else { continue }
                    if let name = block["name"]?.stringValue, announced.insert(id).inserted { out.append(.toolStarted(id: id, name: name)) }
                    out.append(.toolInput(id: id, input: block["input"] ?? [:]))
                case "text":
                    if !sawDeltas, let text = block["text"]?.stringValue { out.append(.text(text)) }
                default:
                    break
                }
            }
            return out

        case "user":
            guard message["parent_tool_use_id"]?.stringValue == nil else { return [] }
            return (message["message"]?["content"]?.arrayValue ?? []).compactMap { block in
                guard block["type"]?.stringValue == "tool_result", let id = block["tool_use_id"]?.stringValue else { return nil }
                return .toolFinished(id: id, isError: block["is_error"]?.boolValue ?? false, summary: Self.summary(of: block["content"]))
            }

        case "result":
            costUSD = message["total_cost_usd"]?.doubleValue
            if message["is_error"]?.boolValue == true {
                return [.failed(message["result"]?.stringValue ?? message["subtype"]?.stringValue ?? "Claude Code reported an error.")]
            }
            return [.finished]

        default:
            break
        }
        return []
    }

    /// The first line or so of a tool result, for the activity row.
    static func summary(of content: JSONValue?) -> String {
        var text = content?.stringValue ?? ""
        if text.isEmpty {
            text = (content?.arrayValue ?? []).compactMap { $0["text"]?.stringValue }.joined(separator: " ")
        }
        let first = text.split(separator: "\n", omittingEmptySubsequences: true).first.map(String.init) ?? ""
        return first.count > 160 ? String(first.prefix(160)) + "…" : first
    }
}
