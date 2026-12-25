import AppKit
import SwiftUI
import TeXCore

/// Asks GitHub for the latest release, from TeXgalley ▸ Check for Updates… or about once a day.
/// Nothing is installed, and nothing about the user or their documents is sent.
@Observable
final class Updater {
    static let shared = Updater()
    static let windowID = "software-update"
    static let repository = "GreyNinja92/TeXgalley"
    static let currentVersion = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"

    enum State: Equatable {
        case checking
        case upToDate
        case available(ReleaseInfo)
        case failed(String)
    }

    private(set) var state = State.checking
    private var running: Task<Void, Never>?
    private var skipped = Prefs.defaults.string(forKey: Prefs.skippedUpdate)
    /// Set by the daily check, which must not open a window over someone's work.
    private var showsNotice = false
    var isWindowOpen = false { didSet { if isWindowOpen { showsNotice = false } } }

    /// The release to mention in document windows.
    var notice: ReleaseInfo? {
        guard showsNotice, case .available(let release) = state, release.version != skipped else { return nil }
        return release
    }

    func check() async {
        if let running { return await running.value }
        state = .checking
        let task = Task { state = await answer() }
        running = task
        await task.value
        running = nil
    }

    func checkIfDue() {
        guard Prefs.defaults.bool(forKey: Prefs.checkForUpdates), running == nil,
              ReleaseInfo.isCheckDue(last: Prefs.defaults.object(forKey: Prefs.lastUpdateCheck) as? Date) else { return }
        Task {
            await check()
            showsNotice = !isWindowOpen
        }
    }

    func dismissNotice() { showsNotice = false }

    func skip(_ release: ReleaseInfo) {
        skipped = release.version
        Prefs.defaults.set(release.version, forKey: Prefs.skippedUpdate)
        showsNotice = false
    }

    private let address = URL(string: "https://api.github.com/repos/\(repository)/releases/latest")!

    private func answer() async -> State {
        var request = URLRequest(url: address, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        do {
            let session = URLSession(configuration: .ephemeral)
            defer { session.finishTasksAndInvalidate() }
            let (data, response) = try await session.data(for: request)
            // Any answer counts as today's check; being offline doesn't.
            Prefs.defaults.set(Date(), forKey: Prefs.lastUpdateCheck)
            switch (response as? HTTPURLResponse)?.statusCode ?? 0 {
            case 200: break
            case 404: return .failed("No version has been published on GitHub yet.")
            case 403, 429: return .failed("GitHub is limiting requests from your network. Try again later.")
            default: return .failed("GitHub didn’t return the latest version. Try again later.")
            }
            guard let release = ReleaseInfo(json: data, repository: Self.repository) else {
                return .failed("GitHub didn’t return the latest version. Try again later.")
            }
            return release.isNewer(than: Self.currentVersion) ? .available(release) : .upToDate
        } catch {
            return .failed(error.localizedDescription)
        }
    }
}

/// The small window behind TeXgalley ▸ Check for Updates….
struct UpdateView: View {
    @Environment(\.dismiss) private var dismiss
    @AppStorage(Prefs.checkForUpdates) private var checksDaily = true
    private var updater = Updater.shared

    var body: some View {
        VStack(spacing: 16) {
            Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 72, height: 72).accessibilityHidden(true)
            switch updater.state {
            case .checking:
                heading("Checking for Updates…", "You have TeXgalley \(Updater.currentVersion).")
                ProgressView().controlSize(.small).frame(height: 28)
            case .upToDate:
                heading("TeXgalley Is Up to Date", "Version \(Updater.currentVersion) is the latest.")
                Button("Done") { dismiss() }.buttonStyle(.glassProminent).keyboardShortcut(.defaultAction)
            case .failed(let why):
                heading("Couldn’t Check for Updates", why)
                HStack {
                    Button("Try Again") { Task { await updater.check() } }.buttonStyle(.glass)
                    Button("Done") { dismiss() }.buttonStyle(.glassProminent).keyboardShortcut(.defaultAction)
                }
            case .available(let release):
                available(release)
            }
            Toggle("Check once a day", isOn: $checksDaily)
                .toggleStyle(.checkbox).font(.callout).foregroundStyle(.secondary)
                .help("Asks GitHub for TeXgalley’s latest version. Nothing about you or your documents is sent.")
        }
        .controlSize(.large)
        .padding(.horizontal, 28)
        .padding(.top, 8)
        .padding(.bottom, 20)
        .frame(width: 440)
        .fixedSize(horizontal: false, vertical: true)
        .onAppear { updater.isWindowOpen = true }
        .onDisappear { updater.isWindowOpen = false }
    }

    private func heading(_ title: String, _ detail: String) -> some View {
        VStack(spacing: 4) {
            Text(title).font(.title2.weight(.semibold))
            Text(detail).foregroundStyle(.secondary).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private func available(_ release: ReleaseInfo) -> some View {
        heading("TeXgalley \(release.version) Is Available",
                "You have \(Updater.currentVersion)." + (release.published.map { " Released \($0.formatted(date: .long, time: .omitted))." } ?? ""))
        if !release.notes.isEmpty {
            ScrollView {
                ReleaseNotes(markdown: release.notes).frame(maxWidth: .infinity, alignment: .leading).padding(14)
            }
            .frame(height: 220)
            .background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 14))
        }
        Text("The download opens in your browser. Unzip it and replace TeXgalley in Applications. Your settings, macros and shortcuts are kept.")
            .font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
        HStack {
            Button("Skip This Version") { updater.skip(release); dismiss() }.buttonStyle(.glass)
            Button("Later") { dismiss() }.buttonStyle(.glass).keyboardShortcut(.cancelAction)
            Button("Download") {
                NSWorkspace.shared.open(release.download ?? release.page)
                dismiss()
            }
            .buttonStyle(.glassProminent).keyboardShortcut(.defaultAction)
        }
    }
}

/// Headings, lists and paragraphs of a release's notes.
private struct ReleaseNotes: View {
    var markdown: String

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            ForEach(Array(markdown.components(separatedBy: "\n").enumerated()), id: \.offset) { _, raw in
                let line = raw.trimmingCharacters(in: .whitespaces)
                if line.hasPrefix("#") {
                    Text(inline(line.drop { $0 == "#" }.trimmingCharacters(in: .whitespaces))).font(.headline).padding(.top, 4)
                } else if line.hasPrefix("- ") || line.hasPrefix("* ") {
                    HStack(alignment: .firstTextBaseline, spacing: 7) {
                        Text("•").foregroundStyle(.secondary)
                        Text(inline(String(line.dropFirst(2))))
                    }
                } else if !line.isEmpty {
                    Text(inline(line))
                }
            }
        }
        .textSelection(.enabled)
    }

    private func inline(_ s: String) -> AttributedString {
        (try? AttributedString(markdown: s, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(s)
    }
}

/// What the daily check shows in a document window when there is a new version.
struct UpdateNotice: View {
    @Environment(\.openWindow) private var openWindow
    var release: ReleaseInfo

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "arrow.down.circle.fill").foregroundStyle(.tint).accessibilityHidden(true)
            Text("TeXgalley \(release.version) is available")
            Button("What’s New") { openWindow(id: Updater.windowID) }.buttonStyle(.link)
            Button { Updater.shared.dismissNotice() } label: { Image(systemName: "xmark") }
                .buttonStyle(.plain).foregroundStyle(.secondary).help("Not now").accessibilityLabel("Not now")
        }
        .font(.callout)
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .glassEffect(.regular, in: .capsule)
    }
}
