import AppKit
import PDFKit
import SwiftUI
import TeXCore

struct IssueList: View {
    let workspace: Workspace
    @AppStorage("issues.showBadBoxes") private var showBadBoxes = false

    var body: some View {
        let issues = workspace.visibleIssues.filter { showBadBoxes || $0.severity != .badBox }
            .sorted { $0.severity > $1.severity }
        VStack(spacing: 0) {
            if issues.isEmpty {
                ContentUnavailableView {
                    Label(workspace.status == .idle ? "No Issues" : "All Clear", systemImage: "checkmark.seal")
                } description: {
                    Text(workspace.status == .idle ? "Errors and warnings from typesetting appear here." : "The last typeset reported no errors or warnings.")
                }
            } else {
                List(issues) { issue in
                    Button { workspace.go(to: issue) } label: {
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Image(systemName: symbol(issue.severity))
                                .foregroundStyle(color(issue.severity))
                                .font(.callout)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(issue.message).lineLimit(4).font(.callout)
                                if let where_ = location(issue) {
                                    Text(where_).font(.caption).foregroundStyle(.secondary)
                                }
                            }
                            Spacer(minLength: 0)
                        }
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .contextMenu {
                        Button("Copy Message") {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(issue.message, forType: .string)
                        }
                    }
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
            }
            Divider()
            Toggle("Show overfull and underfull boxes", isOn: $showBadBoxes)
                .toggleStyle(.checkbox)
                .font(.caption)
                .padding(8)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    func symbol(_ s: LogIssue.Severity) -> String {
        switch s {
        case .error: "xmark.octagon.fill"
        case .warning: "exclamationmark.triangle.fill"
        case .badBox: "rectangle.dashed"
        }
    }

    func color(_ s: LogIssue.Severity) -> Color {
        switch s {
        case .error: .red
        case .warning: .orange
        case .badBox: .secondary
        }
    }

    func location(_ issue: LogIssue) -> String? {
        var parts: [String] = []
        if let f = issue.file, !f.isEmpty, !workspace.isThisFile(issue) { parts.append((f as NSString).lastPathComponent) }
        if let l = issue.line { parts.append("Line \(l)") }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
}

struct FileList: View {
    let workspace: Workspace
    @State private var nodes: [FileNode] = []

    struct FileNode: Identifiable, Hashable {
        var id: URL { url }
        var url: URL
        var isDirectory: Bool
        var children: [FileNode]?
    }

    static let sourceExtensions: Set<String> = ["tex", "ltx", "bib", "sty", "cls", "bst", "def", "tikz", "dtx", "ins", "md", "txt", "bbx", "cbx", "lua", "mp"]
    static let assetExtensions: Set<String> = ["pdf", "png", "jpg", "jpeg", "eps", "svg", "gif", "tif", "tiff"]

    var body: some View {
        Group {
            if let dir = workspace.rootURL?.deletingLastPathComponent() {
                List {
                    Section(dir.lastPathComponent) {
                        OutlineGroup(nodes, children: \.children) { node in
                            row(node)
                        }
                    }
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
                .task(id: dir) { nodes = Self.scan(dir, depth: 0) }
                .contextMenu {
                    Button("Show Folder in Finder") { NSWorkspace.shared.activateFileViewerSelecting([dir]) }
                    Button("Refresh") { nodes = Self.scan(dir, depth: 0) }
                }
            } else {
                ContentUnavailableView("Not Saved Yet", systemImage: "folder",
                                       description: Text("Save the document to see the files alongside it."))
            }
        }
    }

    @ViewBuilder
    func row(_ node: FileNode) -> some View {
        let ext = node.url.pathExtension.lowercased()
        let isCurrent = node.url.standardizedFileURL == workspace.fileURL?.standardizedFileURL
        if node.isDirectory {
            Label(node.url.lastPathComponent, systemImage: "folder")
        } else {
            Button {
                if Self.sourceExtensions.contains(ext) { workspace.open(node.url) } else { NSWorkspace.shared.open(node.url) }
            } label: {
                Label {
                    Text(node.url.lastPathComponent).lineLimit(1).fontWeight(isCurrent ? .semibold : .regular)
                } icon: {
                    Image(systemName: Self.icon(ext)).foregroundStyle(isCurrent ? Color.accentColor : .secondary)
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .contextMenu {
                if Self.assetExtensions.contains(ext) || Self.sourceExtensions.contains(ext) {
                    Button("Insert Reference in Source") {
                        workspace.insert(snippet: SourceTextView.insertion(for: node.url, relativeTo: workspace.rootURL?.deletingLastPathComponent()))
                    }
                }
                Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([node.url]) }
            }
        }
    }

    static func icon(_ ext: String) -> String {
        switch ext {
        case "tex", "ltx", "dtx", "ins": "doc.text"
        case "bib": "books.vertical"
        case "sty", "cls", "bst", "def", "bbx", "cbx": "gearshape"
        case "pdf": "doc.richtext"
        case "png", "jpg", "jpeg", "gif", "tif", "tiff", "eps", "svg": "photo"
        default: "doc"
        }
    }

    static func scan(_ dir: URL, depth: Int) -> [FileNode] {
        let fm = FileManager.default
        guard let items = try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles]) else { return [] }
        var out: [FileNode] = []
        for url in items.sorted(by: { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }).prefix(400) {
            let isDir = (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
            if isDir {
                guard depth < 3 else { continue }
                let children = scan(url, depth: depth + 1)
                if !children.isEmpty { out.append(FileNode(url: url, isDirectory: true, children: children)) }
            } else {
                let ext = url.pathExtension.lowercased()
                if sourceExtensions.contains(ext) || assetExtensions.contains(ext) {
                    out.append(FileNode(url: url, isDirectory: false, children: nil))
                }
            }
        }
        // Folders after files keeps the sources at the top.
        return out.filter { !$0.isDirectory } + out.filter(\.isDirectory)
    }
}

/// Page thumbnails of the typeset PDF.
struct PageThumbnails: View {
    let workspace: Workspace

    var body: some View {
        if let pdf = workspace.pdf, pdf.pageCount > 0 {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 14) {
                        ForEach(0..<pdf.pageCount, id: \.self) { index in
                            Button {
                                if workspace.layout == .editor { workspace.layout = .split }
                                if let page = pdf.page(at: index) { workspace.pdfView?.go(to: page) }
                            } label: {
                                VStack(spacing: 4) {
                                    PageThumbnail(document: pdf, index: index)
                                        .overlay {
                                            RoundedRectangle(cornerRadius: 4)
                                                .strokeBorder(index == workspace.pageIndex ? Color.accentColor : Color.primary.opacity(0.12),
                                                              lineWidth: index == workspace.pageIndex ? 2.5 : 1)
                                        }
                                    Text("\(index + 1)").font(.caption).monospacedDigit()
                                        .foregroundStyle(index == workspace.pageIndex ? .primary : .secondary)
                                }
                            }
                            .buttonStyle(.plain)
                            .id(index)
                        }
                    }
                    .padding(.vertical, 12)
                    .frame(maxWidth: .infinity)
                }
                .onChange(of: workspace.pageIndex) { _, new in
                    withAnimation(.snappy) { proxy.scrollTo(new, anchor: .center) }
                }
            }
        } else {
            ContentUnavailableView("No Pages", systemImage: "square.grid.2x2", description: Text("Typeset the document to see its pages."))
        }
    }
}

struct PageThumbnail: View {
    let document: PDFDocument
    let index: Int
    @State private var image: NSImage?

    var body: some View {
        Group {
            if let image {
                Image(nsImage: image).resizable().aspectRatio(contentMode: .fit)
            } else {
                Rectangle().fill(.background).aspectRatio(0.77, contentMode: .fit)
            }
        }
        .frame(width: 120)
        .clipShape(.rect(cornerRadius: 4))
        .shadow(color: .black.opacity(0.12), radius: 3, y: 1)
        .task(id: ObjectIdentifier(document)) {
            guard let page = document.page(at: index) else { return }
            let bounds = page.bounds(for: .cropBox)
            let width: CGFloat = 240
            image = page.thumbnail(of: NSSize(width: width, height: width * bounds.height / max(bounds.width, 1)), for: .cropBox)
        }
    }
}
