import Foundation

public enum SyntaxKind: UInt8, Sendable, CaseIterable {
    /// `\section`, `\alpha`, `\\`
    case command
    /// `% …` to end of line
    case comment
    /// `% !TEX …` magic comments and `%:` tags
    case directive
    /// `{ } [ ]` and `&`, `~`, `^`, `_`
    case marker
    /// `$`, `$$`, `\(`, `\[` and what they enclose on one line
    case math
    /// The name in `\begin{…}` / `\end{…}`
    case environment
    /// Keys in `\label{…}`, `\ref{…}`, `\cite{…}`
    case reference
    /// `\index{…}` entries
    case index
    /// `\footnote{…}` text
    case footnote
    /// The • placeholder left by command completion
    case mark
}

public struct SyntaxToken: Equatable, Sendable {
    public var kind: SyntaxKind
    public var range: NSRange
    public init(_ kind: SyntaxKind, _ range: NSRange) {
        self.kind = kind
        self.range = range
    }
}

/// A fast single-pass LaTeX tokenizer for syntax colouring. It works line by line, so
/// an edit only needs the lines it touched to be rescanned.
public enum SyntaxScanner {
    static let backslash = unichar(UInt8(ascii: "\\"))
    static let percent = unichar(UInt8(ascii: "%"))
    static let lbrace = unichar(UInt8(ascii: "{"))
    static let rbrace = unichar(UInt8(ascii: "}"))
    static let lbracket = unichar(UInt8(ascii: "["))
    static let rbracket = unichar(UInt8(ascii: "]"))
    static let dollar = unichar(UInt8(ascii: "$"))
    static let newline = unichar(UInt8(ascii: "\n"))
    static let cr = unichar(UInt8(ascii: "\r"))
    static let at = unichar(UInt8(ascii: "@"))
    static let star = unichar(UInt8(ascii: "*"))
    static let bullet: unichar = 0x2022

    static let referenceCommands: Set<String> = [
        "label", "ref", "eqref", "pageref", "autoref", "cref", "Cref", "nameref", "vref", "cite", "citep", "citet",
        "citeauthor", "citeyear", "nocite", "textcite", "parencite", "autocite", "footcite", "input", "include",
        "includegraphics", "bibliography", "addbibresource", "usepackage", "documentclass", "RequirePackage",
    ]

    @inline(__always) static func isLetter(_ c: unichar, expl3: Bool) -> Bool {
        (c >= 65 && c <= 90) || (c >= 97 && c <= 122) || c == at || (expl3 && (c == 95 || c == 58))
    }

    /// Tokens within `range` of `text`. `range` should cover whole lines.
    public static func scan(_ text: NSString, in range: NSRange, expl3: Bool = false) -> [SyntaxToken] {
        var tokens: [SyntaxToken] = []
        let end = NSMaxRange(range)
        guard end <= text.length, range.length > 0 else { return tokens }
        var buffer = [unichar](repeating: 0, count: range.length)
        text.getCharacters(&buffer, range: range)
        let base = range.location
        let n = buffer.count
        var i = 0
        var mathStart: Int? = nil   // offset of an open `$` on the current line

        func add(_ kind: SyntaxKind, _ start: Int, _ length: Int) {
            if length > 0 { tokens.append(SyntaxToken(kind, NSRange(location: base + start, length: length))) }
        }

        /// Colours `{…}` after a command when it closes on the same line.
        func group(at start: Int, as kind: SyntaxKind) -> Int? {
            var j = start
            // optional [..] arguments first
            while j < n, buffer[j] == lbracket {
                var k = j + 1
                while k < n, buffer[k] != rbracket, buffer[k] != newline { k += 1 }
                guard k < n, buffer[k] == rbracket else { return nil }
                j = k + 1
            }
            guard j < n, buffer[j] == lbrace else { return nil }
            var depth = 0
            var k = j
            while k < n, buffer[k] != newline {
                if buffer[k] == backslash { k += 2; continue }
                if buffer[k] == lbrace { depth += 1 }
                if buffer[k] == rbrace { depth -= 1; if depth == 0 { break } }
                k += 1
            }
            guard k < n, buffer[k] == rbrace, depth == 0 else { return nil }
            add(.marker, j, 1)
            add(kind, j + 1, k - j - 1)
            add(.marker, k, 1)
            return k + 1
        }

        while i < n {
            let c = buffer[i]
            switch c {
            case newline, cr:
                mathStart = nil
                i += 1
            case percent:
                var j = i
                while j < n, buffer[j] != newline, buffer[j] != cr { j += 1 }
                // % !TEX … and %: tags stand out from ordinary comments.
                var k = i + 1
                while k < j, buffer[k] == 32 { k += 1 }
                let isDirective = k < j && (buffer[k] == 33 /* ! */ || (k == i + 1 && buffer[k] == 58 /* : */))
                add(isDirective ? .directive : .comment, i, j - i)
                i = j
            case backslash:
                var j = i + 1
                if j < n, isLetter(buffer[j], expl3: expl3) {
                    while j < n, isLetter(buffer[j], expl3: expl3) { j += 1 }
                    let name = String(utf16CodeUnits: Array(buffer[(i + 1)..<j]), count: j - i - 1)
                    var after = j
                    if after < n, buffer[after] == star { after += 1 }
                    add(.command, i, after - i)
                    var next: Int?
                    switch name {
                    case "begin", "end": next = group(at: after, as: .environment)
                    case "index": next = group(at: after, as: .index)
                    case "footnote": next = group(at: after, as: .footnote)
                    default:
                        if referenceCommands.contains(name) { next = group(at: after, as: .reference) }
                    }
                    i = next ?? after
                } else if j < n, buffer[j] != newline, buffer[j] != cr {
                    // Control symbol: \\ \% \{ \( \[ …
                    let s = buffer[j]
                    let isMath = s == 40 || s == 41 || s == lbracket || s == rbracket
                    add(isMath ? .math : .command, i, 2)
                    i = j + 1
                } else {
                    add(.command, i, 1)
                    i = j
                }
            case dollar:
                var len = 1
                if i + 1 < n, buffer[i + 1] == dollar { len = 2 }
                if let start = mathStart {
                    add(.math, start, i + len - start)
                    mathStart = nil
                    // Remove tokens swallowed by the math span so it reads as one colour? No:
                    // commands inside keep their own colour because later tokens win.
                } else {
                    mathStart = i
                    add(.math, i, len)
                }
                i += len
            case lbrace, rbrace, lbracket, rbracket, 38 /* & */, 126 /* ~ */, 94 /* ^ */, 95 /* _ */:
                add(.marker, i, 1)
                i += 1
            case bullet:
                // •‹hint› placeholders from command completion
                var j = i + 1
                if j < n, buffer[j] == 0x2039 {
                    while j < n, buffer[j] != 0x203A, buffer[j] != newline { j += 1 }
                    if j < n, buffer[j] == 0x203A { j += 1 }
                }
                add(.mark, i, j - i)
                i = j
            default:
                i += 1
            }
        }
        return tokens
    }

    /// The range of whole lines covering `range`.
    public static func lineRange(_ text: NSString, covering range: NSRange) -> NSRange {
        let clamped = NSRange(location: min(range.location, text.length), length: min(range.length, max(0, text.length - min(range.location, text.length))))
        return text.lineRange(for: clamped)
    }
}

/// Brace matching used for flashing the partner of a typed bracket and for double-click selection.
public enum BraceMatcher {
    static let pairs: [unichar: unichar] = [123: 125, 91: 93, 40: 41]
    static let closers: [unichar: unichar] = [125: 123, 93: 91, 41: 40]

    public static func isOpener(_ c: unichar) -> Bool { pairs[c] != nil }
    public static func isCloser(_ c: unichar) -> Bool { closers[c] != nil }

    /// The index of the bracket matching the one at `index`, skipping escaped brackets and comments.
    public static func match(in text: NSString, at index: Int, limit: Int = 200_000) -> Int? {
        guard index >= 0, index < text.length else { return nil }
        let c = text.character(at: index)
        if isEscaped(text, index) { return nil }
        if let close = pairs[c] {
            var depth = 0
            var i = index
            let stop = min(text.length, index + limit)
            while i < stop {
                let ch = text.character(at: i)
                if ch == 92 { i += 2; continue }
                if ch == 37 { // skip comment
                    while i < stop, text.character(at: i) != 10 { i += 1 }
                    continue
                }
                if ch == c { depth += 1 } else if ch == close { depth -= 1; if depth == 0 { return i } }
                i += 1
            }
        } else if let open = closers[c] {
            var depth = 0
            var i = index
            let stop = max(0, index - limit)
            while i >= stop {
                let ch = text.character(at: i)
                if !isEscaped(text, i) {
                    if ch == c { depth += 1 } else if ch == open { depth -= 1; if depth == 0 { return i } }
                }
                i -= 1
            }
        }
        return nil
    }

    static func isEscaped(_ text: NSString, _ index: Int) -> Bool {
        var count = 0
        var i = index - 1
        while i >= 0, text.character(at: i) == 92 { count += 1; i -= 1 }
        return count % 2 == 1
    }
}
