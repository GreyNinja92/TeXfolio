import AppKit
import SwiftUI
import UniformTypeIdentifiers
import TeXCore

extension UTType {
    nonisolated static let tex = UTType(importedAs: "org.tug.tex", conformingTo: .plainText)
    nonisolated static let texSupport = UTType(importedAs: "dev.texgalley.tex-support", conformingTo: .plainText)
    nonisolated static let bibtex = UTType(importedAs: "org.tug.tex.bibtex", conformingTo: .plainText)
}

/// What is read from and written to disk: the text and the encoding it's stored in.
struct TeXSnapshot: Sendable {
    var text: String
    var encoding: String.Encoding
}

/// A TeX source file, built on macOS 27's observable `Document` protocol. The text lives in
/// an `NSTextStorage` that the editor's text view displays directly, so there is one copy of
/// the source and every edit is undoable through the window's undo manager.
@Observable
final class TeXDocument: Document {
    nonisolated static let readableContentTypes: [UTType] = [.tex, .texSupport, .bibtex, .plainText]
    nonisolated static let writableContentTypes: [UTType] = [.tex, .texSupport, .bibtex, .plainText]

    @ObservationIgnored let storage = NSTextStorage()
    @ObservationIgnored let configuration: URLDocumentConfiguration
    /// The encoding the file is saved in.
    var encoding: String.Encoding = Prefs.newDocumentEncoding
    /// Bumped on every edit so observers (outline, auto-typeset) can react.
    private(set) var revision = 0
    /// Bumped when the text is replaced wholesale (open, revert, external change).
    private(set) var loadCount = 0
    /// Bumped each time the document is written.
    private(set) var saveCount = 0
    /// Engine suggested by the template this document was made from.
    @ObservationIgnored var templateEngine: String?
    /// The text as last read from or written to disk, for the gutter's change bars.
    @ObservationIgnored var savedText = ""

    var fileURL: URL? { configuration.fileURL }

    init(configuration: URLDocumentConfiguration, template: Template? = nil) {
        self.configuration = configuration
        if let template {
            storage.replaceCharacters(in: NSRange(location: 0, length: 0), with: template.content)
            templateEngine = template.engine
        }
    }

    var text: String { storage.string }

    func noteEdit() { revision &+= 1 }

    // MARK: Reading

    nonisolated func reader(configuration: sending ReadConfiguration) -> sending FileWrapperDocumentReader<TeXSnapshot> {
        let fallback = Prefs.fallbackEncoding
        return FileWrapperDocumentReader(configuration) { wrapper in
            guard let data = wrapper.regularFileContents else { throw CocoaError(.fileReadCorruptFile) }
            let decoded = TextEncodings.decode(data, fallback: fallback)
            // Normalise line endings; TeX doesn't care and the editor expects \n.
            let text = decoded.text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
            return TeXSnapshot(text: text, encoding: decoded.encoding)
        }
    }

    func apply(snapshot: sending TeXSnapshot, previous: sending TeXSnapshot?) async throws {
        encoding = snapshot.encoding
        savedText = snapshot.text
        guard storage.string != snapshot.text else { return }
        storage.beginEditing()
        storage.replaceCharacters(in: NSRange(location: 0, length: storage.length), with: snapshot.text)
        storage.endEditing()
        loadCount &+= 1
        revision &+= 1
    }

    // MARK: Writing

    nonisolated func writer(configuration: sending WriteConfiguration) -> sending FileWrapperDocumentWriter<TeXSnapshot> {
        FileWrapperDocumentWriter(configuration) { snapshot, _ in
            FileWrapper(regularFileWithContents: try TextEncodings.encode(snapshot.text, as: snapshot.encoding))
        }
    }

    func snapshot(contentType: UTType) async throws -> sending TeXSnapshot {
        savedText = storage.string
        saveCount &+= 1   // lets observers clear change bars after a save
        return TeXSnapshot(text: storage.string, encoding: encoding)
    }
}
