import AppKit
import PDFKit
import SwiftUI
import TeXCore

/// The typeset PDF. ⌘-click jumps to the source line that produced the clicked spot.
final class PreviewPDFView: PDFView {
    weak var workspace: Workspace?
    var displayModeName = ""
    var isInverted = false
    private var syncAnnotation: PDFAnnotation?
    private var syncGeneration = 0

    override func mouseDown(with event: NSEvent) {
        if event.modifierFlags.contains(.command) {
            let point = convert(event.locationInWindow, from: nil)
            guard let page = page(for: point, nearest: true), let document, let ws = workspace else { return }
            let p = convert(point, to: page)
            let box = page.bounds(for: displayBox)
            // SyncTeX measures from the top-left corner of the page.
            ws.syncToSource(page: document.index(for: page) + 1, x: Double(p.x - box.minX), y: Double(box.maxY - p.y))
            return
        }
        super.mouseDown(with: event)
    }

    /// Scrolls to a SyncTeX location and marks it briefly.
    func showSync(_ location: SyncTeX.PDFLocation) {
        guard let document, let page = document.page(at: location.page - 1) else { return }
        clearSync()
        let box = page.bounds(for: displayBox)
        let height = max(location.height, 10)
        let width = location.width > 1 ? location.width : box.width - 2 * location.h
        let rect = NSRect(x: box.minX + location.h, y: box.maxY - location.v - 2, width: max(width, 40), height: height + 4)
        // Bring the line to the upper third of the view rather than the very top edge.
        let visibleHeight = bounds.height / max(scaleFactor, 0.1)
        go(to: NSRect(x: rect.minX, y: rect.minY - visibleHeight * 0.55, width: rect.width, height: rect.height + visibleHeight * 0.85), on: page)

        let mark = PDFAnnotation(bounds: rect.insetBy(dx: -3, dy: -1), forType: .highlight, withProperties: nil)
        mark.color = NSColor.systemYellow.withAlphaComponent(0.45)
        mark.shouldPrint = false
        page.addAnnotation(mark)
        syncAnnotation = mark
        syncGeneration += 1
        let generation = syncGeneration
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) { [weak self] in
            guard let self, self.syncGeneration == generation else { return }
            self.clearSync()
        }
    }

    func clearSync() {
        if let mark = syncAnnotation { mark.page?.removeAnnotation(mark) }
        syncAnnotation = nil
    }

    /// Swaps in a freshly typeset document, keeping the reader where they were.
    func replaceDocument(with new: PDFDocument?) {
        guard let new else { document = nil; return }
        clearSync()
        let old = document
        let pageIndex = currentPage.flatMap { old?.index(for: $0) }
        let destination = currentDestination
        let scale = scaleFactor
        let auto = autoScales
        document = new
        guard let pageIndex, pageIndex < new.pageCount, let page = new.page(at: pageIndex) else {
            if old == nil { autoScales = Prefs.defaults.bool(forKey: Prefs.previewAutoScale) }
            return
        }
        if auto { autoScales = true } else { scaleFactor = scale }
        if let point = destination?.point {
            go(to: PDFDestination(page: page, at: point))
        } else {
            go(to: page)
        }
    }

    func setDisplay(_ mode: String) {
        switch mode {
        case "single": displayMode = .singlePage; displaysAsBook = false
        case "twoUp": displayMode = .twoUp
        case "twoUpContinuous": displayMode = .twoUpContinuous
        default: displayMode = .singlePageContinuous
        }
    }

    func rotate(by degrees: Int) {
        guard let page = currentPage else { return }
        page.rotation = (page.rotation + degrees + 360) % 360
        layoutDocumentView()
    }

    /// The selection, or the visible part of the current page, as PDF data.
    func copySelectionOrPage() {
        let pb = NSPasteboard.general
        if let selection = currentSelection, let text = selection.string, !text.isEmpty {
            pb.clearContents()
            pb.setString(text, forType: .string)
            return
        }
        guard let page = currentPage, let data = page.dataRepresentation else { return }
        pb.clearContents()
        pb.setData(data, forType: .pdf)
        if let image = NSImage(data: data), let tiff = image.tiffRepresentation { pb.setData(tiff, forType: .tiff) }
    }
}

struct PDFPreview: NSViewRepresentable {
    let workspace: Workspace
    var document: PDFDocument?
    var displayMode: String
    var matchAppearance: Bool
    var dark: Bool

    func makeNSView(context: Context) -> PreviewPDFView {
        let view = workspace.pdfView ?? PreviewPDFView()
        configure(view)
        return view
    }

    func updateNSView(_ view: PreviewPDFView, context: Context) {
        configure(view)
    }

    private func configure(_ view: PreviewPDFView) {
        if view.document !== document {
            view.replaceDocument(with: document)
            workspace.reportPreviewState()
        }
        if view.displayModeName != displayMode {
            view.displayModeName = displayMode
            view.setDisplay(displayMode)
        }
        // Night reading: invert the page so it sits with a dark editor.
        let invert = matchAppearance && dark
        if view.isInverted != invert {
            view.isInverted = invert
            view.wantsLayer = true
            if invert, let filter = CIFilter(name: "CIColorInvert"), let hue = CIFilter(name: "CIHueAdjust", parameters: ["inputAngle": Double.pi]) {
                view.contentFilters = [filter, hue]
            } else {
                view.contentFilters = []
            }
        }
        view.backgroundColor = dark ? NSColor(white: 0.11, alpha: 1) : NSColor(white: 0.955, alpha: 1)
    }
}

/// The preview pane: the PDF, with one Liquid Glass control that appears when the pointer
/// is over the pane and stays out of the way otherwise.
struct PreviewPane: View {
    let workspace: Workspace
    @AppStorage(Prefs.displayMode) private var displayMode = "continuous"
    @AppStorage(Prefs.previewMatchesAppearance) private var matchAppearance = false
    @AppStorage(Prefs.previewPinControls) private var pinControls = false
    @Environment(\.colorScheme) private var colorScheme
    @State private var searching = false
    @State private var hovering = false
    @State private var showPages = false
    @FocusState private var searchFocused: Bool

    var body: some View {
        ZStack {
            if workspace.pdf != nil {
                PDFPreview(workspace: workspace, document: workspace.pdf, displayMode: displayMode,
                           matchAppearance: matchAppearance, dark: colorScheme == .dark)
                    .ignoresSafeArea(.container, edges: .top)
            } else {
                emptyState
            }
        }
        .overlay(alignment: .bottom) {
            if workspace.pdf != nil {
                Group {
                    if searching { searchBar } else { controls }
                }
                .padding(.bottom, 16)
                .opacity(hovering || searching || showPages || pinControls ? 1 : 0)
                .animation(.easeOut(duration: 0.18), value: hovering)
                .animation(.snappy(duration: 0.22), value: searching)
            }
        }
        .onHover { hovering = $0 }
        .onChange(of: workspace.previewSearchRequested) { _, _ in
            searching = true
            searchFocused = true
        }
    }

    private var emptyState: some View {
        ContentUnavailableView {
            Label("No Preview", systemImage: "doc.text.image")
        } description: {
            Text("Typeset to see your document here.")
        } actions: {
            Button("Typeset") { workspace.typeset() }
                .buttonStyle(.glass)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var controls: some View {
        HStack(spacing: 4) {
            Button { workspace.pdfView?.goToPreviousPage(nil) } label: { Image(systemName: "chevron.up") }
                .help("Previous page")
                .disabled(workspace.pageIndex <= 0)
            Button { showPages.toggle() } label: {
                Text("\(min(workspace.pageIndex + 1, max(workspace.pageCount, 1))) / \(workspace.pageCount)")
                    .monospacedDigit()
                    .frame(minWidth: 44)
                    .contentTransition(.numericText())
            }
            .help("Show all pages")
            .popover(isPresented: $showPages, arrowEdge: .top) {
                PageThumbnails(workspace: workspace).frame(width: 190, height: 420)
            }
            Button { workspace.pdfView?.goToNextPage(nil) } label: { Image(systemName: "chevron.down") }
                .help("Next page")
                .disabled(workspace.pageIndex >= workspace.pageCount - 1)

            separator

            Button { workspace.pdfView?.zoomOut(nil) } label: { Image(systemName: "minus") }
                .help("Zoom out")
            Menu {
                Button("Fit to Width") { workspace.pdfView?.autoScales = true }
                Button("Actual Size") { workspace.pdfView?.scaleFactor = 1 }
                Divider()
                ForEach([50, 75, 100, 125, 150, 200, 300], id: \.self) { p in
                    Button("\(p)%") { workspace.pdfView?.scaleFactor = CGFloat(p) / 100 }
                }
            } label: {
                Text("\(workspace.scalePercent)%").monospacedDigit().frame(minWidth: 40)
            }
            .menuStyle(.button)
            .menuIndicator(.hidden)
            .help("Magnification")
            Button { workspace.pdfView?.zoomIn(nil) } label: { Image(systemName: "plus") }
                .help("Zoom in")

            separator

            Button {
                searching = true
                searchFocused = true
            } label: { Image(systemName: "magnifyingglass") }
                .help("Search the PDF (⇧⌘F)")
            Menu {
                Button("Show Source Line in Preview") { workspace.syncToPreview() }
                Divider()
                Picker("Display", selection: $displayMode) {
                    Text("Continuous Scroll").tag("continuous")
                    Text("Single Page").tag("single")
                    Text("Two Pages").tag("twoUp")
                    Text("Two Pages Continuous").tag("twoUpContinuous")
                }
                .pickerStyle(.inline)
                Toggle("Dark Pages in Dark Mode", isOn: $matchAppearance)
                Divider()
                Button("Rotate Left") { workspace.pdfView?.rotate(by: -90) }
                Button("Rotate Right") { workspace.pdfView?.rotate(by: 90) }
                Divider()
                Button("Open in Preview") { if let url = workspace.pdfURL { NSWorkspace.shared.open(url) } }
            } label: {
                Image(systemName: "ellipsis")
            }
            .menuStyle(.button)
            .menuIndicator(.hidden)
            .help("More")
        }
        .buttonStyle(.borderless)
        .font(.callout)
        .padding(.horizontal, 12)
        .frame(height: 36)
        .glassEffect(.regular.interactive(), in: .capsule)
    }

    private var separator: some View {
        Rectangle().fill(.separator).frame(width: 1, height: 16).padding(.horizontal, 4)
    }

    private var searchBar: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            TextField("Search PDF", text: Bindable(workspace).previewSearch)
                .textFieldStyle(.plain)
                .focused($searchFocused)
                .onSubmit { workspace.previewFind(forward: true) }
                .frame(width: 180)
            if workspace.previewMatches > 0 {
                Text("\(workspace.previewMatchIndex + 1) of \(workspace.previewMatches)").monospacedDigit().foregroundStyle(.secondary)
            } else if workspace.previewSearch.count > 1 {
                Text("No matches").foregroundStyle(.secondary)
            }
            Button { workspace.previewFind(forward: false) } label: { Image(systemName: "chevron.up") }.disabled(workspace.previewMatches == 0)
            Button { workspace.previewFind(forward: true) } label: { Image(systemName: "chevron.down") }.disabled(workspace.previewMatches == 0)
            Button {
                searching = false
                workspace.clearPreviewSearch()
            } label: { Image(systemName: "xmark") }
                .keyboardShortcut(.cancelAction)
        }
        .buttonStyle(.borderless)
        .font(.callout)
        .padding(.horizontal, 14)
        .frame(height: 36)
        .glassEffect(.regular, in: .capsule)
        .onChange(of: workspace.previewSearch) { _, _ in workspace.previewSearchChanged() }
    }
}

extension Workspace {
    func previewSearchChanged() {
        guard let view = pdfView, let doc = view.document else { return }
        let query = previewSearch.trimmingCharacters(in: .whitespaces)
        guard query.count > 1 else {
            view.highlightedSelections = nil
            previewSelections = []
            previewMatches = 0
            return
        }
        let found = doc.findString(query, withOptions: [.caseInsensitive])
        for s in found { s.color = NSColor.systemYellow.withAlphaComponent(0.6) }
        previewSelections = found
        previewMatches = found.count
        previewMatchIndex = -1
        view.highlightedSelections = found
        if !found.isEmpty { previewFind(forward: true) }
    }

    func previewFind(forward: Bool) {
        guard let view = pdfView, !previewSelections.isEmpty else { return }
        previewMatchIndex = (previewMatchIndex + (forward ? 1 : -1) + previewSelections.count) % previewSelections.count
        let selection = previewSelections[previewMatchIndex]
        view.setCurrentSelection(selection, animate: true)
        view.go(to: selection)
    }

    func clearPreviewSearch() {
        previewSearch = ""
        previewSelections = []
        previewMatches = 0
        pdfView?.highlightedSelections = nil
        pdfView?.clearSelection()
    }

    func beginPreviewSearch() {
        if layout == .editor { layout = .split }
        previewSearchRequested += 1
    }

    func savePreviewSelection() {
        guard let view = pdfView, let page = view.currentPage else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.pdf, .png]
        panel.nameFieldStringValue = (displayName as NSString).deletingPathExtension + "-page\(pageIndex + 1).pdf"
        panel.begin { response in
            guard response == .OK, let url = panel.url else { return }
            if url.pathExtension.lowercased() == "png" {
                let size = page.bounds(for: .mediaBox).size
                let image = page.thumbnail(of: NSSize(width: size.width * 3, height: size.height * 3), for: .mediaBox)
                if let tiff = image.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff) {
                    try? rep.representation(using: .png, properties: [:])?.write(to: url)
                }
            } else {
                try? page.dataRepresentation?.write(to: url)
            }
        }
    }
}
