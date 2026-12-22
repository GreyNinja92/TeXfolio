import Foundation

/// TeXShop's "magic comments": `% !TEX key = value` lines near the top of a
/// source file that override the engine, root file, encoding and so on.
public struct MagicComments: Equatable, Sendable {
    /// `% !TEX TS-program = xelatex` (also `program =`).
    public var program: String?
    /// `% !TEX root = ../main.tex`
    public var root: String?
    /// `% !TEX encoding = UTF-8 Unicode`
    public var encoding: String?
    /// `% !BIB TS-program = biber` (also `% !BIB program =`).
    public var bibProgram: String?
    /// `% !TEX spellcheck = en_GB`
    public var spellcheck: String?
    /// `% !TEX parameter = --shell-escape`
    public var parameter: String?

    public init() {}

    /// TeXShop reads the first twenty lines; so do we.
    public static let scanLimit = 20

    public static func parse(_ text: String, lineLimit: Int = scanLimit) -> MagicComments {
        var m = MagicComments()
        var count = 0
        text.enumerateLines { line, stop in
            count += 1
            if count > lineLimit { stop = true; return }
            guard let (family, key, value) = split(line) else { return }
            switch (family, key) {
            case ("tex", "ts-program"), ("tex", "program"): m.program = m.program ?? value
            case ("tex", "root"): m.root = m.root ?? value
            case ("tex", "encoding"): m.encoding = m.encoding ?? value
            case ("tex", "spellcheck"): m.spellcheck = m.spellcheck ?? value
            case ("tex", "parameter"), ("tex", "ts-parameter"): m.parameter = m.parameter ?? value
            case ("bib", "ts-program"), ("bib", "program"): m.bibProgram = m.bibProgram ?? value
            default: break
            }
        }
        return m
    }

    /// Splits `% !TEX key = value` into ("tex", "key", "value"), lowercasing family and key.
    static func split(_ line: String) -> (String, String, String)? {
        var s = Substring(line).drop(while: { $0 == " " || $0 == "\t" })
        guard s.first == "%" else { return nil }
        s = s.drop(while: { $0 == "%" || $0 == " " || $0 == "\t" })
        guard s.first == "!" else { return nil }
        s = s.dropFirst().drop(while: { $0 == " " })
        let family: String
        if s.lowercased().hasPrefix("tex") { family = "tex" }
        else if s.lowercased().hasPrefix("bib") { family = "bib" }
        else { return nil }
        s = s.dropFirst(3)
        guard let eq = s.firstIndex(of: "=") else { return nil }
        let key = s[..<eq].trimmingCharacters(in: .whitespaces).lowercased()
        let value = s[s.index(after: eq)...].trimmingCharacters(in: .whitespaces)
        guard !key.isEmpty, !value.isEmpty else { return nil }
        return (family, key, value)
    }

    /// Resolves the root file for a source at `file`, following `% !TEX root`.
    public func rootURL(for file: URL) -> URL {
        guard let root, !root.isEmpty else { return file }
        let expanded = (root as NSString).expandingTildeInPath
        if expanded.hasPrefix("/") { return URL(fileURLWithPath: expanded).standardizedFileURL }
        return file.deletingLastPathComponent().appendingPathComponent(expanded).standardizedFileURL
    }
}
