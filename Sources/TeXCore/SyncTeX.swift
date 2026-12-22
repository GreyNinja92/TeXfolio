import Foundation

/// Source ⇄ PDF synchronisation through the `synctex` command-line tool that ships with TeX Live.
public enum SyncTeX {
    /// A place in the PDF that corresponds to a source line. Coordinates are in PDF points
    /// measured from the top-left corner of the page.
    public struct PDFLocation: Equatable, Sendable {
        public var page: Int      // 1-based
        public var x: Double
        public var y: Double
        public var h: Double
        public var v: Double
        public var width: Double
        public var height: Double
    }

    /// A place in the source that corresponds to a point in the PDF.
    public struct SourceLocation: Equatable, Sendable {
        public var file: String
        public var line: Int      // 1-based
        public var column: Int
    }

    /// Arguments for `synctex view`: source line → PDF.
    public static func viewArguments(line: Int, column: Int, source: URL, pdf: URL) -> [String] {
        ["view", "-i", "\(line):\(max(column, 0)):\(source.path)", "-o", pdf.path]
    }

    /// Arguments for `synctex edit`: PDF point → source line. `x`/`y` from the page's top-left.
    public static func editArguments(page: Int, x: Double, y: Double, pdf: URL) -> [String] {
        ["edit", "-o", "\(page):\(String(format: "%.2f", x)):\(String(format: "%.2f", y)):\(pdf.path)"]
    }

    public static func parseView(_ output: String) -> [PDFLocation] {
        var results: [PDFLocation] = []
        var cur: [String: Double] = [:]
        func flush() {
            if let page = cur["Page"], let x = cur["x"], let y = cur["y"] {
                results.append(PDFLocation(page: Int(page), x: x, y: y, h: cur["h"] ?? x, v: cur["v"] ?? y,
                                           width: cur["W"] ?? 0, height: cur["H"] ?? 0))
            }
            cur = [:]
        }
        for line in output.split(separator: "\n") {
            guard let colon = line.firstIndex(of: ":") else { continue }
            let key = String(line[..<colon])
            let value = line[line.index(after: colon)...]
            if key == "Output" { flush(); continue }
            if key == "Page", cur["Page"] != nil { flush() }
            if let d = Double(value) { cur[key] = d }
        }
        flush()
        return results
    }

    public static func parseEdit(_ output: String) -> SourceLocation? {
        var file: String?
        var line: Int?
        var column = 0
        for l in output.split(separator: "\n") {
            if l.hasPrefix("Input:") { file = String(l.dropFirst(6)) }
            else if l.hasPrefix("Line:") { line = Int(l.dropFirst(5)) }
            else if l.hasPrefix("Column:") { column = max(0, Int(l.dropFirst(7)) ?? 0) }
            if file != nil, line != nil, l.hasPrefix("Column:") { break }
        }
        guard let file, let line else { return nil }
        return SourceLocation(file: (file as NSString).standardizingPath, line: line, column: column)
    }
}

/// Runs a short command and collects its output.
public enum Shell {
    public struct Result: Sendable {
        public var status: Int32
        public var output: String
    }

    public static func run(_ executable: URL, _ arguments: [String], in directory: URL? = nil,
                           environment: [String: String]? = nil) async -> Result {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let p = Process()
                p.executableURL = executable
                p.arguments = arguments
                if let directory { p.currentDirectoryURL = directory }
                if let environment { p.environment = environment }
                let pipe = Pipe()
                p.standardOutput = pipe
                p.standardError = pipe
                p.standardInput = FileHandle.nullDevice
                do {
                    try p.run()
                    let data = pipe.fileHandleForReading.readDataToEndOfFile()
                    p.waitUntilExit()
                    continuation.resume(returning: Result(status: p.terminationStatus, output: String(decoding: data, as: UTF8.self)))
                } catch {
                    continuation.resume(returning: Result(status: -1, output: error.localizedDescription))
                }
            }
        }
    }
}

/// Text encodings, with the names TeXShop uses in `% !TEX encoding = …`.
public enum TextEncodings {
    public struct Choice: Identifiable, Hashable, Sendable {
        public var id: UInt { encoding.rawValue }
        public var name: String        // display name
        public var magicName: String   // TeXShop's name
        public var encoding: String.Encoding
    }

    static func cf(_ e: CFStringEncodings) -> String.Encoding {
        String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(e.rawValue)))
    }

    public static let choices: [Choice] = [
        Choice(name: "Unicode (UTF-8)", magicName: "UTF-8 Unicode", encoding: .utf8),
        Choice(name: "Western (ISO Latin 1)", magicName: "IsoLatin", encoding: .isoLatin1),
        Choice(name: "Central European (ISO Latin 2)", magicName: "IsoLatin2", encoding: .isoLatin2),
        Choice(name: "Western (ISO Latin 9)", magicName: "IsoLatin9", encoding: cf(.isoLatin9)),
        Choice(name: "Western (Mac OS Roman)", magicName: "MacOSRoman", encoding: .macOSRoman),
        Choice(name: "Western (Windows Latin 1)", magicName: "Windows Latin 1", encoding: .windowsCP1252),
        Choice(name: "Central European (Windows Latin 2)", magicName: "Windows Latin 2", encoding: .windowsCP1250),
        Choice(name: "Cyrillic (Windows)", magicName: "Windows Cyrillic", encoding: .windowsCP1251),
        Choice(name: "Cyrillic (KOI8-R)", magicName: "KOI8_R", encoding: cf(.KOI8_R)),
        Choice(name: "Cyrillic (Mac OS)", magicName: "Mac Cyrillic", encoding: cf(.macCyrillic)),
        Choice(name: "Greek (ISO 8859-7)", magicName: "ISO Greek", encoding: cf(.isoLatinGreek)),
        Choice(name: "Japanese (Shift JIS)", magicName: "SJIS_X0213", encoding: .shiftJIS),
        Choice(name: "Japanese (EUC)", magicName: "EUC_JP", encoding: .japaneseEUC),
        Choice(name: "Japanese (ISO 2022-JP)", magicName: "JISX0208", encoding: .iso2022JP),
        Choice(name: "Korean (EUC)", magicName: "KS_C_5601", encoding: cf(.EUC_KR)),
        Choice(name: "Chinese (GB 18030)", magicName: "GB 18030", encoding: cf(.GB_18030_2000)),
        Choice(name: "Chinese (Big 5)", magicName: "Big5", encoding: cf(.big5)),
        Choice(name: "Unicode (UTF-16)", magicName: "UTF-16 Unicode", encoding: .utf16),
    ]

    public static func choice(for encoding: String.Encoding) -> Choice {
        choices.first { $0.encoding == encoding } ?? choices[0]
    }

    public static func encoding(magicName: String) -> String.Encoding? {
        let key = magicName.lowercased().replacingOccurrences(of: " ", with: "").replacingOccurrences(of: "_", with: "").replacingOccurrences(of: "-", with: "")
        func norm(_ s: String) -> String { s.lowercased().replacingOccurrences(of: " ", with: "").replacingOccurrences(of: "_", with: "").replacingOccurrences(of: "-", with: "") }
        if let c = choices.first(where: { norm($0.magicName) == key }) { return c.encoding }
        if key.hasPrefix("utf8") { return .utf8 }
        if key == "latin1" || key == "isolatin1" || key == "iso88591" { return .isoLatin1 }
        if key == "latin9" || key == "iso885915" { return cf(.isoLatin9) }
        return nil
    }

    public struct Decoded: Sendable {
        public var text: String
        public var encoding: String.Encoding
    }

    /// Decodes a file: a `% !TEX encoding` comment wins, then UTF-8 (with or without BOM),
    /// UTF-16 with a BOM, and finally `fallback`.
    public static func decode(_ data: Data, fallback: String.Encoding = .isoLatin1) -> Decoded {
        // The magic comment is ASCII, so it can be read before the encoding is known.
        let head = String(decoding: data.prefix(2048), as: Unicode.ASCII.self)
        if let name = MagicComments.parse(head).encoding, let enc = encoding(magicName: name),
           let s = String(data: data, encoding: enc) {
            return Decoded(text: strip(s), encoding: enc)
        }
        if data.starts(with: [0xFF, 0xFE]) || data.starts(with: [0xFE, 0xFF]), let s = String(data: data, encoding: .utf16) {
            return Decoded(text: s, encoding: .utf16)
        }
        if let s = String(data: data, encoding: .utf8) { return Decoded(text: strip(s), encoding: .utf8) }
        if let s = String(data: data, encoding: fallback) { return Decoded(text: s, encoding: fallback) }
        return Decoded(text: String(decoding: data, as: UTF8.self), encoding: .utf8)
    }

    static func strip(_ s: String) -> String { s.hasPrefix("\u{FEFF}") ? String(s.dropFirst()) : s }

    public enum EncodeError: Error, LocalizedError {
        case unrepresentable(String)
        public var errorDescription: String? {
            switch self {
            case .unrepresentable(let name):
                "This document contains characters that can’t be saved as \(name). Choose a different encoding from Source ▸ Text Encoding, such as Unicode (UTF-8)."
            }
        }
    }

    public static func encode(_ text: String, as encoding: String.Encoding) throws -> Data {
        guard let data = text.data(using: encoding, allowLossyConversion: false) else {
            throw EncodeError.unrepresentable(choice(for: encoding).name)
        }
        return data
    }
}
