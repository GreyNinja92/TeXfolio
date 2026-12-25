import SwiftUI
import TeXCore

struct TeXgalleyApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    init() {
        FormerName.bringOver()
        Prefs.registerDefaults()
    }

    var body: some Scene {
        DocumentGroup { document in
            ContentView(document: document)
                .frame(minWidth: 760, minHeight: 440)
        } makeDocument: { configuration, _ in
            // An untitled document starts from the chosen template; an opened file is
            // filled in by `apply(snapshot:)` straight after.
            let library = AppLibrary.shared
            var template: Template?
            if configuration.fileURL == nil {
                template = library.pendingTemplate ?? Template.builtins.first {
                    $0.name == Prefs.defaults.string(forKey: Prefs.newDocumentTemplate)
                }
                library.pendingTemplate = nil
            }
            return TeXDocument(configuration: configuration, template: template)
        }
        .defaultSize(width: 1280, height: 820)
        .commands { AppCommands() }

        Settings {
            SettingsView()
        }

        Window("Welcome to TeXgalley", id: WindowID.templates) {
            TemplateChooser()
                .toolbar(removing: .title)
                .toolbarBackgroundVisibility(.hidden, for: .windowToolbar)
                .containerBackground(.background, for: .window)
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 900, height: 580)
        .windowResizability(.contentMinSize)
        .defaultPosition(.center)
        .restorationBehavior(.disabled)

        Window("TeXgalley Help", id: HelpContent.windowID) {
            HelpView()
        }
        .defaultSize(width: 920, height: 640)
        .restorationBehavior(.disabled)

        Window("Software Update", id: Updater.windowID) {
            UpdateView()
                .toolbar(removing: .title)
                .toolbarBackgroundVisibility(.hidden, for: .windowToolbar)
                .containerBackground(.background, for: .window)
        }
        .windowStyle(.hiddenTitleBar)
        .windowResizability(.contentSize)
        .defaultPosition(.center)
        .restorationBehavior(.disabled)

        Window("Macro Editor", id: WindowID.macroEditor) {
            MacroEditor()
        }
        .defaultSize(width: 820, height: 520)
        .restorationBehavior(.disabled)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSWindow.allowsAutomaticWindowTabbing = true
        Prefs.applyAppearance()
        MCPServer.shared.applySetting()
        #if DEBUG
        if CommandLine.arguments.contains("--selftest") { SelfTest.run() }
        if CommandLine.arguments.contains("--benchmark") { Benchmark.run() }
        #endif
        // With nothing to reopen, greet with recent documents and templates instead of an
        // Open panel or a blank page.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { self.showWelcomeIfIdle() }
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        Updater.shared.checkIfDue()
    }

    func applicationShouldOpenUntitledFile(_ sender: NSApplication) -> Bool { false }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag { showWelcomeIfIdle() }
        return false
    }

    func applicationWillTerminate(_ notification: Notification) {
        MCPServer.shared.stop()
    }

    func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool { true }

    private func showWelcomeIfIdle() {
        guard NSDocumentController.shared.documents.isEmpty,
              !NSApp.windows.contains(where: { $0.isVisible && $0.canBecomeMain }) else { return }
        AppLibrary.shared.openWindow?(id: WindowID.templates)
    }
}
