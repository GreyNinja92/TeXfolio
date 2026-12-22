import Foundation

/// A problem reported by a TeX run.
public struct LogIssue: Identifiable, Hashable, Sendable {
    public enum Severity: Int, Sendable, Comparable {
        case badBox, warning, error
        public static func < (a: Severity, b: Severity) -> Bool { a.rawValue < b.rawValue }
    }

    public var id = UUID()
    public var severity: Severity
    public var message: String
    /// Path as TeX printed it (often relative to the root file's folder).
    public var file: String?
    public var line: Int?

    public init(severity: Severity, message: String, file: String? = nil, line: Int? = nil) {
        self.severity = severity
        self.message = message
        self.file = file
        self.line = line
    }
}

/// Reads TeX console output or a `.log` file and pulls out errors, warnings and bad boxes.
public enum LogParser {
    public static func parse(_ log: String) -> [LogIssue] {
        var issues: [LogIssue] = []
        var fileStack: [String] = []
        let lines = log.components(separatedBy: .newlines)
        var i = 0

        func currentFile() -> String? { fileStack.last }

        while i < lines.count {
            let line = lines[i]
            defer { i += 1 }

            // file:line: message  (from -file-line-error)
            if let m = fileLineError(line) {
                var message = m.message
                // "Undefined control sequence." is followed by the offending source on "l.N …".
                if let ctx = contextLine(lines, after: i), !ctx.isEmpty, message.hasSuffix("Undefined control sequence.") {
                    message += " " + ctx
                }
                issues.append(LogIssue(severity: .error, message: message, file: m.file, line: m.line))
                continue
            }

            // ! LaTeX Error: …   /   ! Undefined control sequence.
            if line.hasPrefix("! ") {
                var message = String(line.dropFirst(2))
                var lineNo: Int?
                // Look ahead for "l.123 …"
                var j = i + 1
                while j < lines.count, j < i + 12 {
                    if let n = lNumber(lines[j]) {
                        lineNo = n.line
                        if message.hasSuffix("Undefined control sequence."), !n.context.isEmpty { message += " " + n.context }
                        break
                    }
                    if lines[j].hasPrefix("! ") { break }
                    j += 1
                }
                if message.hasPrefix("LaTeX Error: ") { message.removeFirst("LaTeX Error: ".count) }
                // Skip if the same error was already recorded in file:line form.
                if let last = issues.last, last.severity == .error, last.line == lineNo, last.message.hasPrefix(message.prefix(20)) {
                    continue
                }
                issues.append(LogIssue(severity: .error, message: message, file: currentFile(), line: lineNo))
                continue
            }

            // LaTeX Warning: … on input line 12.   /   Package foo Warning: …
            if let range = line.range(of: #"^(LaTeX|Package|Class|pdfTeX|LaTeX Font|LaTeX3)( [\w\-@.]+)? [Ww]arning: ?"#, options: .regularExpression) {
                var message = String(line[range.upperBound...])
                let origin = line[..<range.upperBound]
                // Warnings continue on following lines until a blank line.
                var j = i + 1
                while j < lines.count, j < i + 6, !lines[j].isEmpty, !message.hasSuffix(".") {
                    var cont = lines[j]
                    if let r = cont.range(of: #"^\([\w\-@.]+\)\s+"#, options: .regularExpression) { cont.removeSubrange(r) }
                    message += " " + cont.trimmingCharacters(in: .whitespaces)
                    j += 1
                }
                let lineNo = firstInt(in: message, after: "on input line ") ?? firstInt(in: message, after: "on line ")
                if let pkg = origin.split(separator: " ").dropFirst().first, origin.hasPrefix("Package") || origin.hasPrefix("Class") {
                    message = "\(pkg): \(message)"
                }
                issues.append(LogIssue(severity: .warning, message: message, file: currentFile(), line: lineNo))
                i = j - 1
                continue
            }

            // Overfull \hbox (12.3pt too wide) in paragraph at lines 10--12
            if line.hasPrefix("Overfull \\") || line.hasPrefix("Underfull \\") {
                let lineNo = firstInt(in: line, after: "at lines ") ?? firstInt(in: line, after: "at line ")
                issues.append(LogIssue(severity: .badBox, message: line, file: currentFile(), line: lineNo))
                continue
            }

            // latexmk / biber / bibtex failures worth surfacing.
            if line.hasPrefix("Latexmk: Errors, so I did not complete") || line.hasPrefix("I couldn't open file name") {
                continue
            }

            trackFiles(line, stack: &fileStack)
        }
        return issues
    }

    public static func summary(_ issues: [LogIssue]) -> (errors: Int, warnings: Int, badBoxes: Int) {
        (issues.count { $0.severity == .error }, issues.count { $0.severity == .warning }, issues.count { $0.severity == .badBox })
    }

    // MARK: Pieces

    public static func fileLineError(_ line: String) -> (file: String, line: Int, message: String)? {
        // ./chapters/intro.tex:12: Undefined control sequence.
        guard let r = line.range(of: #"^(.+?\.\w+):(\d+): (.*)$"#, options: .regularExpression), r.lowerBound == line.startIndex else { return nil }
        let parts = line.split(separator: ":", maxSplits: 2, omittingEmptySubsequences: false)
        guard parts.count == 3, let n = Int(parts[1]) else { return nil }
        let file = String(parts[0])
        // Avoid matching prose such as "Note: 12: …"
        guard !file.contains(" ") || file.hasPrefix("./") || file.hasPrefix("/") else { return nil }
        var message = parts[2].trimmingCharacters(in: .whitespaces)
        if message.hasPrefix("LaTeX Error: ") { message.removeFirst("LaTeX Error: ".count) }
        return (file, n, message)
    }

    static func lNumber(_ line: String) -> (line: Int, context: String)? {
        guard line.hasPrefix("l.") else { return nil }
        let rest = line.dropFirst(2)
        let digits = rest.prefix { $0.isNumber }
        guard let n = Int(digits) else { return nil }
        let context = rest.dropFirst(digits.count).trimmingCharacters(in: .whitespaces)
        // The offending token is the last word TeX read.
        let token = context.split(separator: " ").last.map(String.init) ?? ""
        return (n, token)
    }

    static func contextLine(_ lines: [String], after i: Int) -> String? {
        var j = i + 1
        while j < lines.count, j < i + 6 {
            if let n = lNumber(lines[j]) { return n.context }
            j += 1
        }
        return nil
    }

    static func firstInt(in s: String, after marker: String) -> Int? {
        guard let r = s.range(of: marker) else { return nil }
        return Int(s[r.upperBound...].prefix { $0.isNumber })
    }

    /// Follows TeX's "(file … )" nesting so warnings can be attributed to a file.
    static func trackFiles(_ line: String, stack: inout [String]) {
        var idx = line.startIndex
        while idx < line.endIndex {
            let ch = line[idx]
            if ch == "(" {
                let rest = line[line.index(after: idx)...]
                let name = rest.prefix { $0 != " " && $0 != ")" && $0 != "(" && $0 != "[" && $0 != "{" }
                if name.hasPrefix("/") || name.hasPrefix("./") || name.hasPrefix("../") || looksLikeFile(name) {
                    stack.append(String(name))
                    idx = line.index(idx, offsetBy: name.count + 1)
                    continue
                } else {
                    stack.append("")
                }
            } else if ch == ")" {
                if !stack.isEmpty { stack.removeLast() }
            }
            idx = line.index(after: idx)
        }
        // Report the nearest real file, ignoring placeholder frames.
        while let last = stack.last, last.isEmpty, stack.count > 64 { stack.removeLast() }
    }

    static func looksLikeFile(_ s: Substring) -> Bool {
        guard let dot = s.lastIndex(of: ".") else { return false }
        let ext = s[s.index(after: dot)...]
        return (2...5).contains(ext.count) && ext.allSatisfy { $0.isLetter || $0.isNumber }
    }
}

extension LogIssue {
    /// The file to open for this issue, resolved against the root file's folder. Files inside
    /// the TeX distribution are ignored; they're never what the user wants to edit.
    public func resolvedFile(rootDirectory: URL) -> URL? {
        guard let file, !file.isEmpty else { return nil }
        let url = file.hasPrefix("/") ? URL(fileURLWithPath: file) : rootDirectory.appendingPathComponent(file)
        let std = url.standardizedFileURL
        if std.path.contains("/texmf") || std.path.hasPrefix("/usr/local/texlive") { return nil }
        return std
    }
}
