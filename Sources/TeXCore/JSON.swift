import Foundation

/// A JSON value. The assistant's tools, the MCP server and the Claude API all pass these
/// around, so messages can be read by field and sent back exactly as they arrived.
public enum JSONValue: Hashable, Sendable {
    case null
    case bool(Bool)
    case number(Double)
    case string(String)
    case array([JSONValue])
    case object([String: JSONValue])

    // MARK: Reading

    public subscript(key: String) -> JSONValue? {
        if case .object(let fields) = self { return fields[key] }
        return nil
    }

    public var stringValue: String? {
        if case .string(let s) = self { return s }
        return nil
    }

    public var doubleValue: Double? {
        if case .number(let n) = self { return n }
        return nil
    }

    /// The number as an integer, when it is one.
    public var intValue: Int? {
        guard case .number(let n) = self, n.rounded() == n, abs(n) < 9_007_199_254_740_992 else { return nil }
        return Int(n)
    }

    public var boolValue: Bool? {
        if case .bool(let b) = self { return b }
        return nil
    }

    public var arrayValue: [JSONValue]? {
        if case .array(let a) = self { return a }
        return nil
    }

    public var objectValue: [String: JSONValue]? {
        if case .object(let o) = self { return o }
        return nil
    }

    public var isNull: Bool { self == .null }

    // MARK: Parsing and writing

    public static func parse(_ data: Data) -> JSONValue? {
        guard let any = try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]) else { return nil }
        return JSONValue(any: any)
    }

    public static func parse(_ text: String) -> JSONValue? { parse(Data(text.utf8)) }

    public init?(any: Any) {
        switch any {
        case is NSNull:
            self = .null
        case let number as NSNumber:
            // JSONSerialization hands booleans back as NSNumber too; only the type tells them apart.
            self = CFGetTypeID(number) == CFBooleanGetTypeID() ? .bool(number.boolValue) : .number(number.doubleValue)
        case let string as String:
            self = .string(string)
        case let array as [Any]:
            self = .array(array.compactMap(JSONValue.init(any:)))
        case let object as [String: Any]:
            self = .object(object.compactMapValues(JSONValue.init(any:)))
        default:
            return nil
        }
    }

    var any: Any {
        switch self {
        case .null: return NSNull()
        case .bool(let b): return b
        case .number(let n):
            // Whole numbers go out as integers: a JSON-RPC id of 1 must come back as 1, not 1.0.
            if n.rounded() == n, abs(n) < 9_007_199_254_740_992 { return Int(n) }
            return n
        case .string(let s): return s
        case .array(let a): return a.map(\.any)
        case .object(let o): return o.mapValues(\.any)
        }
    }

    /// The value as JSON text on one line. Keys are sorted, so the same value always gives
    /// the same bytes (prompt caching depends on that).
    public func serialized(pretty: Bool = false) -> String {
        var options: JSONSerialization.WritingOptions = [.sortedKeys, .fragmentsAllowed, .withoutEscapingSlashes]
        if pretty { options.insert(.prettyPrinted) }
        guard let data = try? JSONSerialization.data(withJSONObject: any, options: options) else { return "null" }
        return String(decoding: data, as: UTF8.self)
    }
}

extension JSONValue: ExpressibleByStringLiteral, ExpressibleByIntegerLiteral, ExpressibleByFloatLiteral,
    ExpressibleByBooleanLiteral, ExpressibleByArrayLiteral, ExpressibleByDictionaryLiteral, ExpressibleByNilLiteral {
    public init(stringLiteral value: String) { self = .string(value) }
    public init(integerLiteral value: Int) { self = .number(Double(value)) }
    public init(floatLiteral value: Double) { self = .number(value) }
    public init(booleanLiteral value: Bool) { self = .bool(value) }
    public init(arrayLiteral elements: JSONValue...) { self = .array(elements) }
    public init(dictionaryLiteral elements: (String, JSONValue)...) {
        self = .object(Dictionary(elements, uniquingKeysWith: { _, last in last }))
    }
    public init(nilLiteral: ()) { self = .null }
}

/// One thing the assistant can do in the editor, described once and offered to Claude both
/// through the app's own assistant and through the MCP server.
public struct ToolSpec: Sendable {
    public var name: String
    public var title: String
    public var description: String
    /// A JSON Schema object: `{"type": "object", "properties": {…}, "required": […]}`.
    public var inputSchema: JSONValue
    /// True when the tool only reads.
    public var readOnly: Bool

    public init(name: String, title: String, description: String, properties: [String: JSONValue] = [:], required: [String] = [], readOnly: Bool) {
        self.name = name
        self.title = title
        self.description = description
        self.readOnly = readOnly
        var schema: [String: JSONValue] = ["type": "object", "properties": .object(properties), "additionalProperties": false]
        if !required.isEmpty { schema["required"] = .array(required.map(JSONValue.string)) }
        inputSchema = .object(schema)
    }

    /// What is wrong with `arguments`, in words Claude can act on; empty when they fit the
    /// schema. Covers what the tools here use: required fields and primitive types.
    public func problems(with arguments: JSONValue) -> [String] {
        guard let given = arguments.objectValue else { return ["The arguments must be a JSON object."] }
        var problems: [String] = []
        let properties = inputSchema["properties"]?.objectValue ?? [:]
        for name in inputSchema["required"]?.arrayValue?.compactMap(\.stringValue) ?? [] where given[name] == nil || given[name] == .null {
            problems.append("Missing required argument “\(name)”.")
        }
        for (name, value) in given.sorted(by: { $0.key < $1.key }) where value != .null {
            guard let property = properties[name] else {
                problems.append("Unknown argument “\(name)”.")
                continue
            }
            let fits: Bool
            switch property["type"]?.stringValue {
            case "string": fits = value.stringValue != nil
            case "integer": fits = value.intValue != nil
            case "number": fits = value.doubleValue != nil
            case "boolean": fits = value.boolValue != nil
            case "array": fits = value.arrayValue != nil
            case "object": fits = value.objectValue != nil
            default: fits = true
            }
            if !fits {
                problems.append("Argument “\(name)” must be \(property["type"]?.stringValue ?? "of another type").")
            } else if let allowed = property["enum"]?.arrayValue, !allowed.contains(value) {
                problems.append("Argument “\(name)” must be one of: \(allowed.compactMap(\.stringValue).joined(separator: ", ")).")
            }
        }
        return problems
    }
}

/// What a tool hands back: text for Claude to read, and whether the call failed.
public struct ToolOutput: Sendable, Equatable {
    public var text: String
    public var isError: Bool

    public init(_ text: String, isError: Bool = false) {
        self.text = text
        self.isError = isError
    }

    public static func failure(_ text: String) -> ToolOutput { ToolOutput(text, isError: true) }
}

/// Finds the text an edit names. An edit must point at exactly one place unless it asks for
/// every occurrence, so Claude can't change the wrong one by accident.
public enum TextEdit {
    public enum Failure: Error, Equatable {
        case empty
        case notFound
        case ambiguous(Int)
        case unchanged

        public var explanation: String {
            switch self {
            case .empty: "old_text is empty. Give the exact text to replace."
            case .notFound: "old_text was not found. It must match the document exactly, including spaces and line breaks. Read the document again and retry."
            case .ambiguous(let count): "old_text occurs \(count) times. Include more surrounding text so it matches once, or set replace_all to true."
            case .unchanged: "new_text is the same as old_text, so there is nothing to change."
            }
        }
    }

    /// The ranges to replace, in order.
    public static func plan(old: String, new: String, in text: NSString, replaceAll: Bool) -> Result<[NSRange], Failure> {
        guard !old.isEmpty else { return .failure(.empty) }
        guard old != new else { return .failure(.unchanged) }
        var ranges: [NSRange] = []
        var search = NSRange(location: 0, length: text.length)
        while search.length > 0 {
            let found = text.range(of: old, options: [.literal], range: search)
            guard found.location != NSNotFound else { break }
            ranges.append(found)
            search = NSRange(location: NSMaxRange(found), length: text.length - NSMaxRange(found))
        }
        if ranges.isEmpty { return .failure(.notFound) }
        if ranges.count > 1, !replaceAll { return .failure(.ambiguous(ranges.count)) }
        return .success(ranges)
    }
}
