import AppKit
import PDFKit
import SwiftUI
import TeXCore
import UniformTypeIdentifiers

/// File ▸ Export: the typeset PDF, the project as an archive or a single source file, plain
/// text, or pages as images.
struct ExportSheet: View {
    enum Format: String, CaseIterable, Identifiable {
        case pdf, archive, flattened, text, images
        var id: String { rawValue }

        var title: String {
            switch self {
            case .pdf: "PDF"
            case .archive: "Project Archive"
            case .flattened: "Single Source File"
            case .text: "Plain Text"
            case .images: "Page Images"
            }
        }

        var systemImage: String {
            switch self {
            case .pdf: "doc.richtext"
            case .archive: "shippingbox"
            case .flattened: "doc.text"
            case .text: "text.alignleft"
            case .images: "photo.on.rectangle"
            }
        }

        var summary: String {
            switch self {
            case .pdf: "The typeset document."
            case .archive: "A .zip of the source and everything it uses: included files, figures, bibliography and local packages. Ready for a co-author or arXiv."
            case .flattened: "One .tex file with every \\input and \\include written out in place, as many journals ask for."
            case .text: "The words without the markup, for a word count, a grammar checker or pasting elsewhere."
            case .images: "Each page as a PNG, for slides or the web."
            }
        }
    }

    let workspace: Workspace
    @Environment(\.dismiss) private var dismiss
    @State private var format = Format.pdf
    @State private var typesetFirst = true
    @State private var allPages = true
    @State private var scale = 2.0
    @State private var dependencies: [URL] = []
    @State private var failure: String?
    @AppStorage("export.reveal") private var reveal = true

    private var root: URL? { workspace.rootURL }
    private var jobName: String { root?.deletingPathExtension().lastPathComponent ?? "Document" }
    private var needsPDF: Bool { format == .pdf || format == .images }

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .top, spacing: 0) {
                VStack(spacing: 4) {
                    ForEach(Format.allCases) { f in
                        Button { format = f } label: {
                            Label(f.title, systemImage: f.systemImage)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.horizontal, 10)
                                .frame(height: 32)
                                .background(format == f ? AnyShapeStyle(.tint.opacity(0.2)) : AnyShapeStyle(.clear), in: .rect(cornerRadius: 8))
                                .contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(format == f ? .isSelected : [])
                    }
                    Spacer(minLength: 0)
                }
                .padding(12)
                .frame(width: 200)

                Divider()

                VStack(alignment: .leading, spacing: 14) {
                    Label(format.title, systemImage: format.systemImage).font(.title3.weight(.semibold))
                    Text(format.summary).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    options
                    Spacer(minLength: 0)
                }
                .padding(20)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(height: 290)

            Divider()
            HStack {
                Toggle("Show in Finder when done", isOn: $reveal).toggleStyle(.checkbox)
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Export…") { export() }
                    .buttonStyle(.glassProminent)
                    .keyboardShortcut(.defaultAction)
                    .disabled(needsPDF && workspace.pdf == nil && !typesetFirst)
            }
            .padding(16)
        }
        .frame(width: 620)
        .task { if let root { dependencies = ProjectExport.dependencies(of: root) } }
        .alert("Couldn’t export", isPresented: Binding(get: { failure != nil }, set: { if !$0 { failure = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(failure ?? "")
        }
    }

    @ViewBuilder
    private var options: some View {
        switch format {
        case .pdf:
            Toggle("Typeset first, so the PDF matches the source", isOn: $typesetFirst)
            if let pdf = workspace.pdf {
                Text("\(pdf.pageCount) page\(pdf.pageCount == 1 ? "" : "s") in the current preview.").font(.callout).foregroundStyle(.secondary)
            } else {
                Text("There’s no PDF yet; it will be typeset now.").font(.callout).foregroundStyle(.secondary)
            }
        case .archive:
            GroupBox {
                ScrollView {
                    VStack(alignment: .leading, spacing: 3) {
                        ForEach(dependencies, id: \.self) { url in
                            Label(relative(url), systemImage: FileList.icon(url.pathExtension.lowercased()))
                                .font(.callout).lineLimit(1).truncationMode(.middle)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(4)
                }
                .frame(height: 96)
            }
            Text("\(dependencies.count) file\(dependencies.count == 1 ? "" : "s"). Packages from your TeX distribution aren’t included.")
                .font(.callout).foregroundStyle(.secondary)
        case .flattened:
            let includes = max(0, dependencies.filter { $0.pathExtension.lowercased() == "tex" }.count - 1)
            Text(includes == 0 ? "This document doesn’t input other source files, so the result is a copy of it."
                               : "\(includes) included file\(includes == 1 ? "" : "s") will be merged in.")
                .font(.callout).foregroundStyle(.secondary)
        case .text:
            Text("About \(workspace.stats.words.formatted()) words.").font(.callout).foregroundStyle(.secondary)
        case .images:
            Picker("Pages", selection: $allPages) {
                Text("All pages").tag(true)
                Text("Current page (\(workspace.pageIndex + 1))").tag(false)
            }
            .pickerStyle(.radioGroup)
            Picker("Size", selection: $scale) {
                Text("Screen (1×)").tag(1.0)
                Text("Retina (2×)").tag(2.0)
                Text("Print (4×)").tag(4.0)
            }
            .frame(width: 240)
        }
    }

    private func relative(_ url: URL) -> String {
        guard let base = root?.deletingLastPathComponent().standardizedFileURL.path else { return url.lastPathComponent }
        let path = url.standardizedFileURL.path
        return path.hasPrefix(base + "/") ? String(path.dropFirst(base.count + 1)) : url.lastPathComponent
    }

    // MARK: Exporting

    private func export() {
        guard let root else { return }
        if format == .images, allPages {
            let panel = NSOpenPanel()
            panel.canChooseDirectories = true
            panel.canChooseFiles = false
            panel.canCreateDirectories = true
            panel.prompt = "Export Here"
            panel.message = "Choose a folder for the page images."
            panel.directoryURL = root.deletingLastPathComponent()
            guard panel.runModal() == .OK, let folder = panel.url else { return }
            run { try writeImages(to: folder) }
            return
        }
        let panel = NSSavePanel()
        panel.directoryURL = root.deletingLastPathComponent()
        switch format {
        case .pdf: panel.allowedContentTypes = [.pdf]; panel.nameFieldStringValue = jobName + ".pdf"
        case .archive: panel.allowedContentTypes = [.zip]; panel.nameFieldStringValue = jobName + ".zip"
        case .flattened: panel.allowedContentTypes = [.tex]; panel.nameFieldStringValue = jobName + "-flattened.tex"
        case .text: panel.allowedContentTypes = [.plainText]; panel.nameFieldStringValue = jobName + ".txt"
        case .images: panel.allowedContentTypes = [.png]; panel.nameFieldStringValue = "\(jobName)-page\(workspace.pageIndex + 1).png"
        }
        guard panel.runModal() == .OK, let destination = panel.url else { return }
        run {
            switch format {
            case .pdf:
                guard let pdfURL = workspace.pdfURL, FileManager.default.fileExists(atPath: pdfURL.path) else { throw ExportError.noPDF }
                try replace(destination) { try FileManager.default.copyItem(at: pdfURL, to: $0) }
            case .archive:
                try writeArchive(to: destination, root: root)
            case .flattened:
                let text = ProjectExport.flatten(workspace.document.text, directory: root.deletingLastPathComponent())
                try TextEncodings.encode(text, as: workspace.document.encoding).write(to: destination, options: .atomic)
            case .text:
                let flat = ProjectExport.flatten(workspace.document.text, directory: root.deletingLastPathComponent())
                var body = flat
                if let r = body.range(of: "\\begin{document}") { body = String(body[r.upperBound...]) }
                if let r = body.range(of: "\\end{document}") { body = String(body[..<r.lowerBound]) }
                let plain = TextStatistics.detex(body).replacingOccurrences(of: "[ \\t]+", with: " ", options: .regularExpression)
                    .replacingOccurrences(of: "\\n{3,}", with: "\n\n", options: .regularExpression)
                try Data(plain.trimmingCharacters(in: .whitespacesAndNewlines).utf8).write(to: destination, options: .atomic)
            case .images:
                guard let page = workspace.pdf?.page(at: workspace.pageIndex) else { throw ExportError.noPDF }
                try png(of: page).write(to: destination, options: .atomic)
            }
            return destination
        }
    }

    /// Typesets first when asked, then runs the export and reports the outcome.
    private func run(_ work: @escaping () throws -> URL) {
        let finish = {
            do {
                let result = try work()
                dismiss()
                if reveal { NSWorkspace.shared.activateFileViewerSelecting([result]) }
            } catch {
                failure = error.localizedDescription
            }
        }
        if needsPDF, typesetFirst || workspace.pdf == nil {
            workspace.typeset(automatic: true)
            Task {
                // Wait for the run to start and finish.
                try? await Task.sleep(for: .milliseconds(300))
                while workspace.isTypesetting { try? await Task.sleep(for: .milliseconds(150)) }
                finish()
            }
        } else {
            finish()
        }
    }

    private func replace(_ destination: URL, with write: (URL) throws -> Void) throws {
        if FileManager.default.fileExists(atPath: destination.path) { try FileManager.default.removeItem(at: destination) }
        try write(destination)
    }

    private func writeArchive(to destination: URL, root: URL) throws {
        let fm = FileManager.default
        let staging = fm.temporaryDirectory.appendingPathComponent("texgalley-export-\(UUID().uuidString)")
        let folder = staging.appendingPathComponent(jobName)
        defer { try? fm.removeItem(at: staging) }
        // The open document may have unsaved edits; the archive gets what's on screen.
        for url in ProjectExport.dependencies(of: root) {
            let target = folder.appendingPathComponent(relative(url))
            try fm.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
            if url.standardizedFileURL == workspace.fileURL?.standardizedFileURL {
                try TextEncodings.encode(workspace.document.text, as: workspace.document.encoding).write(to: target)
            } else {
                try fm.copyItem(at: url, to: target)
            }
        }
        try replace(destination) { out in
            let zip = Process()
            zip.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
            zip.arguments = ["-c", "-k", "--keepParent", folder.path, out.path]
            try zip.run()
            zip.waitUntilExit()
            if zip.terminationStatus != 0 { throw ExportError.archiveFailed }
        }
    }

    private func writeImages(to folder: URL) throws -> URL {
        guard let pdf = workspace.pdf, pdf.pageCount > 0 else { throw ExportError.noPDF }
        let digits = String(pdf.pageCount).count
        var first: URL?
        for index in 0..<pdf.pageCount {
            guard let page = pdf.page(at: index) else { continue }
            let number = String(repeating: "0", count: digits - String(index + 1).count) + "\(index + 1)"
            let url = folder.appendingPathComponent("\(jobName)-\(number).png")
            try png(of: page).write(to: url, options: .atomic)
            first = first ?? url
        }
        return first ?? folder
    }

    private func png(of page: PDFPage) throws -> Data {
        let bounds = page.bounds(for: .cropBox)
        let size = NSSize(width: bounds.width * scale, height: bounds.height * scale)
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width), pixelsHigh: Int(size.height), bitsPerSample: 8,
                                         samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
              let context = NSGraphicsContext(bitmapImageRep: rep) else { throw ExportError.noPDF }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = context
        NSColor.white.setFill()
        NSRect(origin: .zero, size: size).fill()
        context.cgContext.scaleBy(x: scale, y: scale)
        page.draw(with: .cropBox, to: context.cgContext)
        NSGraphicsContext.restoreGraphicsState()
        guard let data = rep.representation(using: .png, properties: [:]) else { throw ExportError.noPDF }
        return data
    }

    enum ExportError: LocalizedError {
        case noPDF, archiveFailed
        var errorDescription: String? {
            switch self {
            case .noPDF: "There’s no typeset PDF to export. Typeset the document and check the console for errors."
            case .archiveFailed: "The archive couldn’t be written."
            }
        }
    }
}
