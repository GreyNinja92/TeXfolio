import AppKit
import SwiftUI
import TeXCore

/// The TeX console: a read-only log that follows new output.
struct ConsoleTextView: NSViewRepresentable {
    let buffer: ConsoleBuffer

    func makeNSView(context: Context) -> NSScrollView {
        let lm = NSLayoutManager()
        buffer.storage.addLayoutManager(lm)
        let tc = NSTextContainer(size: NSSize(width: 0, height: CGFloat.greatestFiniteMagnitude))
        tc.widthTracksTextView = true
        lm.addTextContainer(tc)
        let tv = NSTextView(frame: .zero, textContainer: tc)
        tv.isEditable = false
        tv.isSelectable = true
        tv.isRichText = false
        tv.drawsBackground = false
        tv.textContainerInset = NSSize(width: 10, height: 4)
        tv.isVerticallyResizable = true
        tv.autoresizingMask = [.width]
        tv.minSize = .zero
        tv.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        tv.usesFindBar = true
        tv.setAccessibilityIdentifier("Console")
        let scroll = NSScrollView()
        scroll.documentView = tv
        scroll.hasVerticalScroller = true
        scroll.drawsBackground = false
        scroll.borderType = .noBorder
        context.coordinator.layoutManager = lm
        buffer.onAppend = { [weak tv] in
            guard let tv else { return }
            // Follow the output unless the reader has scrolled back.
            let visible = tv.visibleRect
            let atBottom = visible.maxY >= tv.bounds.maxY - 40
            if atBottom { tv.scrollToEndOfDocument(nil) }
        }
        return scroll
    }

    func updateNSView(_ view: NSScrollView, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator() }

    static func dismantleNSView(_ view: NSScrollView, coordinator: Coordinator) {
        if let lm = coordinator.layoutManager { lm.textStorage?.removeLayoutManager(lm) }
    }

    final class Coordinator {
        var layoutManager: NSLayoutManager?
    }
}

/// The console: problems as a list you can click through, with TeX's own log one tab away.
struct ConsolePane: View {
    let workspace: Workspace
    @State private var input = ""
    @AppStorage("console.showErrors") private var showErrors = true
    @AppStorage("console.showWarnings") private var showWarnings = true
    @AppStorage("issues.showBadBoxes") private var showBadBoxes = false
    @FocusState private var replyFocused: Bool

    private var summary: (errors: Int, warnings: Int, badBoxes: Int) { LogParser.summary(workspace.visibleIssues) }

    private var rows: [LogIssue] {
        workspace.visibleIssues.filter { issue in
            switch issue.severity {
            case .error: showErrors
            case .warning: showWarnings
            case .badBox: showBadBoxes
            }
        }
        .sorted { a, b in
            if a.severity != b.severity { return a.severity > b.severity }
            return (a.line ?? 0) < (b.line ?? 0)
        }
    }

    var body: some View {
        @Bindable var workspace = workspace
        VStack(spacing: 0) {
            header
            if workspace.isTypesetting {
                ProgressView().progressViewStyle(.linear).controlSize(.small).tint(.accentColor)
                    .frame(height: 2).clipped()
            }
            switch workspace.consoleTab {
            case .issues: issueList
            case .log: log
            }
        }
    }

    private var header: some View {
        HStack(spacing: 10) {
            Picker("View", selection: Bindable(workspace).consoleTab) {
                Text("Issues").tag(Workspace.ConsoleTab.issues)
                Text("Log").tag(Workspace.ConsoleTab.log)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .controlSize(.small)
            .fixedSize()

            if workspace.consoleTab == .issues {
                let s = summary
                FilterChip(count: s.errors, label: "Errors", systemImage: "xmark.octagon.fill", tint: .red, isOn: $showErrors)
                FilterChip(count: s.warnings, label: "Warnings", systemImage: "exclamationmark.triangle.fill", tint: .orange, isOn: $showWarnings)
                FilterChip(count: s.badBoxes, label: "Bad boxes", systemImage: "rectangle.dashed", tint: .secondary, isOn: $showBadBoxes)
            }

            Spacer(minLength: 8)

            if workspace.isTypesetting {
                Button("Stop", systemImage: "stop.fill") { workspace.abort() }
                    .labelStyle(.titleAndIcon)
                    .foregroundStyle(.red)
            } else if !workspace.lastRunSummary.isEmpty {
                Text(workspace.lastRunSummary).foregroundStyle(.tertiary).lineLimit(1)
            }
            Menu {
                Button("Open Log File") { workspace.showLog() }.disabled(workspace.logURL == nil)
                Button("Copy Log") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(workspace.console.storage.string, forType: .string)
                }
                Divider()
                Button("Trash Aux Files") { workspace.trashAuxFiles() }
                Button("Clear Console") { workspace.console.clear() }
            } label: {
                Image(systemName: "ellipsis")
            }
            .menuStyle(.button)
            .menuIndicator(.hidden)
            .fixedSize()
            Button { workspace.showConsole = false } label: { Image(systemName: "xmark") }
                .help("Hide the console (⇧⌘C)")
        }
        .buttonStyle(.plain)
        .font(.caption)
        .foregroundStyle(.secondary)
        .padding(.horizontal, 12)
        .frame(height: 32)
    }

    @ViewBuilder
    private var issueList: some View {
        let rows = rows
        if rows.isEmpty {
            VStack(spacing: 6) {
                Image(systemName: workspace.visibleIssues.isEmpty ? "checkmark.circle" : "line.3.horizontal.decrease.circle")
                    .font(.title2).foregroundStyle(.tertiary)
                Text(workspace.visibleIssues.isEmpty ? "No problems found" : "Everything is filtered out")
                    .font(.callout).foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(rows) { issue in
                        ConsoleIssueRow(issue: issue, place: place(issue)) { workspace.go(to: issue) }
                    }
                }
                .padding(.horizontal, 6)
                .padding(.bottom, 6)
            }
        }
    }

    private var log: some View {
        VStack(spacing: 0) {
            ConsoleTextView(buffer: workspace.console)
            if workspace.isTypesetting {
                // TeX can stop and ask; answer here as you would in a terminal.
                HStack(spacing: 6) {
                    Image(systemName: "chevron.right").font(.caption2.weight(.bold)).foregroundStyle(.tertiary)
                    TextField("Reply to TeX, then press Return", text: $input)
                        .textFieldStyle(.plain)
                        .font(.system(size: 11.5, design: .monospaced))
                        .focused($replyFocused)
                        .onSubmit {
                            workspace.sendToConsole(input)
                            input = ""
                        }
                }
                .padding(.horizontal, 12)
                .frame(height: 26)
            }
        }
    }

    private func place(_ issue: LogIssue) -> String {
        var parts: [String] = []
        if let f = issue.file, !f.isEmpty, !workspace.isThisFile(issue) { parts.append((f as NSString).lastPathComponent) }
        if let l = issue.line { parts.append(parts.isEmpty ? "Line \(l)" : "\(l)") }
        return parts.joined(separator: ":")
    }
}

/// A count that doubles as a filter: click to show or hide that kind of problem.
struct FilterChip: View {
    let count: Int
    let label: String
    let systemImage: String
    let tint: Color
    @Binding var isOn: Bool

    var body: some View {
        Button { isOn.toggle() } label: {
            HStack(spacing: 4) {
                Image(systemName: systemImage).foregroundStyle(isOn && count > 0 ? AnyShapeStyle(tint) : AnyShapeStyle(.tertiary))
                Text("\(count)").monospacedDigit().foregroundStyle(isOn ? .primary : .tertiary)
            }
            .padding(.horizontal, 7)
            .frame(height: 20)
            .background(isOn ? AnyShapeStyle(.quaternary.opacity(0.7)) : AnyShapeStyle(.clear), in: .capsule)
            .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .help(isOn ? "Hide \(label.lowercased())" : "Show \(label.lowercased())")
        .accessibilityLabel("\(count) \(label)")
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

struct ConsoleIssueRow: View {
    let issue: LogIssue
    let place: String
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Image(systemName: issue.severity == .error ? "xmark.octagon.fill" : issue.severity == .warning ? "exclamationmark.triangle.fill" : "rectangle.dashed")
                    .foregroundStyle(issue.severity == .error ? AnyShapeStyle(.red) : issue.severity == .warning ? AnyShapeStyle(.orange) : AnyShapeStyle(.tertiary))
                    .font(.caption)
                    .frame(width: 14)
                Text(issue.message)
                    .font(.callout)
                    .lineLimit(2)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if !place.isEmpty {
                    Text(place).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(hovering ? AnyShapeStyle(.quaternary.opacity(0.6)) : AnyShapeStyle(.clear), in: .rect(cornerRadius: 7))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .contextMenu {
            Button("Copy Message") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(issue.message, forType: .string)
            }
        }
    }
}

/// A one-line summary of the last typeset.
struct StatusBadge: View {
    let status: Workspace.Status

    var body: some View {
        HStack(spacing: 6) {
            switch status {
            case .idle:
                Text("Ready")
            case .running(let name):
                ProgressView().controlSize(.mini)
                Text("Typesetting with \(name)…")
            case .succeeded(let seconds, _):
                Circle().fill(.green).frame(width: 6, height: 6)
                Text(String(format: "Typeset in %.1f s", seconds))
            case .failed:
                Circle().fill(.red).frame(width: 6, height: 6)
                Text("Typesetting failed")
            case .cancelled:
                Text("Stopped")
            }
        }
        .lineLimit(1)
    }
}

struct IssueCounts: View {
    let issues: [LogIssue]

    var body: some View {
        let s = LogParser.summary(issues)
        HStack(spacing: 10) {
            if s.errors > 0 { Text("\(s.errors) error\(s.errors == 1 ? "" : "s")").foregroundStyle(.red) }
            if s.warnings > 0 { Text("\(s.warnings) warning\(s.warnings == 1 ? "" : "s")").foregroundStyle(.orange) }
        }
        .monospacedDigit()
    }
}
