import AppKit
import TeXCore

/// Runs one typesetting command, streaming its output and accepting console input.
final class TypesetJob {
    private let process = Process()
    private let input = Pipe()
    private let output = Pipe()
    private(set) var isRunning = false
    private var cancelled = false

    var wasCancelled: Bool { cancelled }

    /// Starts `command`. `onOutput` and `onExit` are called on the main thread, in order.
    func start(_ command: TypesetCommand, onOutput: @escaping @MainActor (String) -> Void, onExit: @escaping @MainActor (Int32) -> Void) throws {
        process.executableURL = command.executable
        process.arguments = command.arguments
        process.currentDirectoryURL = command.workingDirectory
        process.environment = command.environment
        process.standardInput = input
        process.standardOutput = output
        process.standardError = output

        let handle = output.fileHandleForReading
        // Bytes can split a multi-byte character across reads; carry the tail over.
        let decoder = StreamDecoder()
        handle.readabilityHandler = { h in
            let data = h.availableData
            guard !data.isEmpty else { return }
            let text = decoder.decode(data)
            guard !text.isEmpty else { return }
            DispatchQueue.main.async { MainActor.assumeIsolated { onOutput(text) } }
        }
        process.terminationHandler = { p in
            let status = p.terminationStatus
            handle.readabilityHandler = nil
            let rest = (try? handle.readToEnd()) ?? Data()
            let tail = decoder.decode(rest ?? Data(), final: true)
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    if !tail.isEmpty { onOutput(tail) }
                    self.isRunning = false
                    onExit(status)
                }
            }
        }
        try process.run()
        isRunning = true
    }

    /// Sends a line to TeX's terminal, e.g. `x` to quit or a corrected file name.
    func send(_ line: String) {
        guard isRunning, let data = (line + "\n").data(using: .utf8) else { return }
        try? input.fileHandleForWriting.write(contentsOf: data)
    }

    func cancel() {
        guard isRunning else { return }
        cancelled = true
        // latexmk and engine scripts start children; signal the whole group where possible.
        process.terminate()
        let pid = process.processIdentifier
        DispatchQueue.global().asyncAfter(deadline: .now() + 1.5) {
            kill(pid, SIGKILL)
        }
    }
}

/// Decodes a byte stream as UTF-8, falling back to Latin-1 for bytes that aren't valid
/// (TeX logs can contain 8-bit text in the document's own encoding).
nonisolated final class StreamDecoder: @unchecked Sendable {
    private var pending = Data()
    private let lock = NSLock()

    func decode(_ data: Data, final: Bool = false) -> String {
        lock.lock()
        defer { lock.unlock() }
        pending.append(data)
        guard !pending.isEmpty else { return "" }
        if let s = String(data: pending, encoding: .utf8) {
            pending.removeAll()
            return s
        }
        if !final {
            // Try holding back up to three trailing bytes of an incomplete sequence.
            for cut in 1...min(3, pending.count) {
                let head = pending.prefix(pending.count - cut)
                if let s = String(data: head, encoding: .utf8) {
                    pending = Data(pending.suffix(cut))
                    return s
                }
            }
        }
        let s = String(data: pending, encoding: .isoLatin1) ?? String(decoding: pending, as: UTF8.self)
        pending.removeAll()
        return s
    }
}

/// The console's text, kept in a text storage so a long log stays cheap to append to.
final class ConsoleBuffer {
    let storage = NSTextStorage()
    var onAppend: (() -> Void)?

    static let font = NSFont.monospacedSystemFont(ofSize: 11.5, weight: .regular)

    enum Style { case output, command, success, failure, note }

    func clear() {
        storage.setAttributedString(NSAttributedString())
        onAppend?()
    }

    func append(_ text: String, style: Style = .output) {
        let color: NSColor
        var font = Self.font
        switch style {
        case .output: color = .labelColor
        case .command: color = .secondaryLabelColor; font = .monospacedSystemFont(ofSize: 11.5, weight: .semibold)
        case .success: color = .systemGreen
        case .failure: color = .systemRed
        case .note: color = .secondaryLabelColor
        }
        if style == .output {
            storage.append(Self.colorized(text, font: font))
        } else {
            storage.append(NSAttributedString(string: text, attributes: [.font: font, .foregroundColor: color]))
        }
        onAppend?()
    }

    /// Picks out error and warning lines as the log streams by.
    static func colorized(_ text: String, font: NSFont) -> NSAttributedString {
        let out = NSMutableAttributedString(string: text, attributes: [.font: font, .foregroundColor: NSColor.labelColor])
        let ns = text as NSString
        ns.enumerateSubstrings(in: NSRange(location: 0, length: ns.length), options: [.byLines, .substringNotRequired]) { _, range, _, _ in
            guard range.length > 1 else { return }
            let first = ns.character(at: range.location)
            let line = ns.substring(with: NSRange(location: range.location, length: min(range.length, 160)))
            if first == 33 /* ! */ || line.contains(": error:") || LogParser.fileLineError(line) != nil || line.hasPrefix("Latexmk: Errors") {
                out.addAttribute(.foregroundColor, value: NSColor.systemRed, range: range)
            } else if line.contains("Warning:") {
                out.addAttribute(.foregroundColor, value: NSColor.systemOrange, range: range)
            } else if line.hasPrefix("Overfull") || line.hasPrefix("Underfull") {
                out.addAttribute(.foregroundColor, value: NSColor.secondaryLabelColor, range: range)
            } else if line.hasPrefix("Output written on") {
                out.addAttribute(.foregroundColor, value: NSColor.systemGreen, range: range)
            }
        }
        return out
    }
}
