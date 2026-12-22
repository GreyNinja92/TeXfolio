import Foundation

/// A typesetting engine: either a TeX program with arguments, or a TeXShop
/// `.engine` shell script from `~/Library/TeXShop/Engines`.
public struct Engine: Identifiable, Hashable, Sendable {
    public enum Kind: Hashable, Sendable {
        case program(String, [String])
        case script(URL)
    }

    /// Lowercased name used in `% !TEX TS-program = …`.
    public var id: String
    public var name: String
    public var kind: Kind
    public var summary: String

    public init(id: String, name: String, kind: Kind, summary: String = "") {
        self.id = id
        self.name = name
        self.kind = kind
        self.summary = summary
    }

    public var isScript: Bool { if case .script = kind { true } else { false } }
}

public struct TypesetCommand: Equatable, Sendable {
    public var executable: URL
    public var arguments: [String]
    public var workingDirectory: URL
    public var environment: [String: String]

    public var displayString: String {
        ([executable.lastPathComponent] + arguments).map { $0.contains(" ") ? "\"\($0)\"" : $0 }.joined(separator: " ")
    }
}

public enum EngineCatalog {
    /// Arguments TeXShop passes by default, plus non-stop mode so a build never waits on the console.
    public static let texFlags = ["-file-line-error", "-synctex=1"]

    public static let builtins: [Engine] = [
        Engine(id: "pdflatex", name: "pdfLaTeX", kind: .program("pdflatex", texFlags), summary: "LaTeX to PDF"),
        Engine(id: "xelatex", name: "XeLaTeX", kind: .program("xelatex", texFlags), summary: "Unicode and system fonts"),
        Engine(id: "lualatex", name: "LuaLaTeX", kind: .program("lualatex", texFlags), summary: "Unicode, fonts and Lua scripting"),
        Engine(id: "latexmk", name: "latexmk", kind: .program("latexmk", ["-pdf", "-file-line-error", "-synctex=1"]), summary: "Runs LaTeX, BibTeX and MakeIndex as often as needed"),
        Engine(id: "xelatexmk", name: "latexmk (XeLaTeX)", kind: .program("latexmk", ["-xelatex", "-file-line-error", "-synctex=1"]), summary: "latexmk driving XeLaTeX"),
        Engine(id: "lualatexmk", name: "latexmk (LuaLaTeX)", kind: .program("latexmk", ["-lualatex", "-file-line-error", "-synctex=1"]), summary: "latexmk driving LuaLaTeX"),
        Engine(id: "pdftex", name: "pdfTeX", kind: .program("pdftex", texFlags), summary: "Plain TeX to PDF"),
        Engine(id: "latex", name: "LaTeX + DVI", kind: .program("latexmk", ["-pdfps", "-file-line-error", "-synctex=1"]), summary: "LaTeX, dvips and Ghostscript"),
        Engine(id: "tex", name: "TeX + DVI", kind: .program("simpdftex", ["tex", "--maxpfb"]), summary: "Plain TeX, dvips and Ghostscript"),
        Engine(id: "context", name: "ConTeXt", kind: .program("context", ["--synctex"]), summary: "ConTeXt MkIV / LMTX"),
        Engine(id: "metapost", name: "MetaPost", kind: .program("mpost", []), summary: "MetaPost figures"),
    ]

    /// Names TeXShop accepts in magic comments that map onto a built-in.
    static let aliases: [String: String] = [
        "pdflatexmk": "latexmk", "sepdflatexmk": "latexmk", "personallatex": "pdflatex",
        "personaltex": "pdftex", "luatex": "lualatex", "xetex": "xelatex", "mpost": "metapost",
        "pdflatex --shell-escape": "pdflatex",
    ]

    /// `.engine` scripts in a folder (not its Inactive subfolder), sorted by name.
    public static func scriptEngines(in directory: URL) -> [Engine] {
        let fm = FileManager.default
        guard let items = try? fm.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil) else { return [] }
        return items
            .filter { $0.pathExtension.lowercased() == "engine" }
            .sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
            .map { url in
                let name = url.deletingPathExtension().lastPathComponent
                return Engine(id: name.lowercased(), name: name, kind: .script(url), summary: "Engine script")
            }
    }

    /// Finds an engine by the name in a magic comment or a preference. Scripts win over
    /// built-ins of the same name, as they do in TeXShop.
    public static func resolve(_ name: String, scripts: [Engine]) -> Engine? {
        let key = name.trimmingCharacters(in: .whitespaces).lowercased()
        guard !key.isEmpty else { return nil }
        if let s = scripts.first(where: { $0.id == key }) { return s }
        if let b = builtins.first(where: { $0.id == key }) { return b }
        if let alias = aliases[key], let b = builtins.first(where: { $0.id == alias }) { return b }
        return nil
    }

    /// Folders searched for TeX programs, most specific first.
    public static let defaultSearchPaths = [
        "/Library/TeX/texbin", "/usr/texbin", "/opt/homebrew/bin", "/usr/local/bin", "/usr/bin", "/bin",
    ]

    public static func locate(_ program: String, searchPaths: [String] = defaultSearchPaths) -> URL? {
        if program.hasPrefix("/") {
            return FileManager.default.isExecutableFile(atPath: program) ? URL(fileURLWithPath: program) : nil
        }
        for dir in searchPaths {
            let candidate = (dir as NSString).appendingPathComponent(program)
            if FileManager.default.isExecutableFile(atPath: candidate) { return URL(fileURLWithPath: candidate) }
        }
        return nil
    }

    public static func environment(searchPaths: [String] = defaultSearchPaths,
                                   base: [String: String] = ProcessInfo.processInfo.environment) -> [String: String] {
        var env = base
        let existing = (env["PATH"] ?? "").split(separator: ":").map(String.init)
        var seen = Set<String>()
        env["PATH"] = (searchPaths + existing).filter { seen.insert($0).inserted }.joined(separator: ":")
        // Keep log lines whole so file:line:error messages are never wrapped mid-path.
        env["max_print_line"] = "1000"
        env["error_line"] = "254"
        env["half_error_line"] = "238"
        return env
    }

    public enum CommandError: Error, LocalizedError, Equatable {
        case programNotFound(String)

        public var errorDescription: String? {
            switch self {
            case .programNotFound(let p):
                "Couldn’t find “\(p)”. Install MacTeX or set the TeX binaries folder in Settings ▸ Typesetting."
            }
        }
    }

    /// The command that typesets `root` with `engine`.
    /// - Parameters:
    ///   - interaction: TeX's `-interaction` mode, or nil to let TeX stop and ask on errors.
    ///   - extra: extra arguments (from `% !TEX parameter` or Settings), split shell-style.
    public static func command(for engine: Engine, root: URL, interaction: String? = "nonstopmode",
                               extra: String = "", searchPaths: [String] = defaultSearchPaths) throws -> TypesetCommand {
        let dir = root.deletingLastPathComponent()
        let env = environment(searchPaths: searchPaths)
        let extraArgs = splitArguments(extra)
        switch engine.kind {
        case .script(let url):
            // TeXShop runs the script with the file name as $1 and extra parameters as $2.
            var args = [url.path, root.lastPathComponent]
            if !extra.isEmpty { args.append(extra) }
            let direct = FileManager.default.isExecutableFile(atPath: url.path)
            return TypesetCommand(executable: direct ? url : URL(fileURLWithPath: "/bin/zsh"),
                                  arguments: direct ? Array(args.dropFirst()) : args,
                                  workingDirectory: dir, environment: env)
        case .program(let program, let baseArgs):
            guard let exe = locate(program, searchPaths: searchPaths) else { throw CommandError.programNotFound(program) }
            var args = baseArgs
            let takesInteraction = ["pdflatex", "xelatex", "lualatex", "pdftex", "latexmk", "mpost"].contains(program)
            if let interaction, takesInteraction { args.append("-interaction=\(interaction)") }
            args += extraArgs
            let target = program == "mpost" || program == "context" ? root.lastPathComponent
                : root.lastPathComponent
            args.append(target)
            return TypesetCommand(executable: exe, arguments: args, workingDirectory: dir, environment: env)
        }
    }

    /// BibTeX, biber, MakeIndex and friends work on the job name, without the extension.
    public static func toolCommand(_ tool: String, root: URL, searchPaths: [String] = defaultSearchPaths) throws -> TypesetCommand {
        let parts = splitArguments(tool)
        guard let program = parts.first, let exe = locate(program, searchPaths: searchPaths) else {
            throw CommandError.programNotFound(parts.first ?? tool)
        }
        let job = root.deletingPathExtension().lastPathComponent
        return TypesetCommand(executable: exe, arguments: Array(parts.dropFirst()) + [job],
                              workingDirectory: root.deletingLastPathComponent(),
                              environment: environment(searchPaths: searchPaths))
    }

    /// Splits a command line on spaces, honouring single and double quotes.
    public static func splitArguments(_ s: String) -> [String] {
        var out: [String] = []
        var cur = ""
        var quote: Character?
        var has = false
        for ch in s {
            if let q = quote {
                if ch == q { quote = nil } else { cur.append(ch) }
            } else if ch == "\"" || ch == "'" {
                quote = ch; has = true
            } else if ch == " " || ch == "\t" {
                if has || !cur.isEmpty { out.append(cur); cur = ""; has = false }
            } else {
                cur.append(ch)
            }
        }
        if has || !cur.isEmpty { out.append(cur) }
        return out
    }
}

/// Files a TeX run leaves behind, removed by "Trash Aux Files".
public enum AuxFiles {
    public static let extensions: [String] = [
        "aux", "bbl", "bcf", "blg", "brf", "fdb_latexmk", "fls", "glo", "gls", "glg", "idx", "ilg", "ind",
        "lof", "log", "lol", "lot", "mlf", "mlt", "mtc", "nav", "nlo", "nls", "out", "pdfsync", "ptc",
        "run.xml", "snm", "spl", "synctex", "synctex.gz", "synctex(busy)", "tdo", "thm", "toc", "ttt", "fff",
        "vrb", "xdv", "ent", "wrt", "maf", "loa", "listing", "upa", "upb",
    ]

    /// Aux files for `root`. With `wholeFolder`, every file in the folder with an aux extension
    /// (TeXShop's "aggressive" mode, useful for projects with `\include`d chapters).
    public static func files(for root: URL, wholeFolder: Bool = false) -> [URL] {
        let dir = root.deletingLastPathComponent()
        let job = root.deletingPathExtension().lastPathComponent
        let fm = FileManager.default
        if wholeFolder {
            guard let items = try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) else { return [] }
            return items.filter { url in
                let name = url.lastPathComponent
                return extensions.contains { name.hasSuffix("." + $0) }
            }.sorted { $0.lastPathComponent < $1.lastPathComponent }
        }
        return extensions.map { dir.appendingPathComponent("\(job).\($0)") }.filter { fm.fileExists(atPath: $0.path) }
    }
}
