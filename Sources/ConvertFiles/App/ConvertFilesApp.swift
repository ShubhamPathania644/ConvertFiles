import SwiftUI
import ConversionEngine

@main
struct ConvertFilesApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var app = AppState()

    var body: some Scene {
        Window("ConvertFiles", id: "main") {
            RootView()
                .environment(app)
                .onAppear {
                    app.settings.applyAppearance()
                    appDelegate.attach(app)
                }
        }
        .defaultSize(width: 1180, height: 780)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("Open Files…") {
                    app.receive(FilePanels.chooseFiles(types: FileIntake.allSupportedTypes))
                }
                .keyboardShortcut("o", modifiers: .command)
            }
            CommandGroup(replacing: .appSettings) {
                Button("Settings…") { app.selection = .settings }
                    .keyboardShortcut(",", modifiers: .command)
            }
            CommandMenu("Convert") {
                ForEach(ConversionDirection.allCases) { direction in
                    Section(direction.title) {
                        ForEach(ConversionKind.kinds(direction)) { kind in
                            Button(kind.title) { app.open(kind) }
                        }
                    }
                }
            }
            CommandGroup(after: .sidebar) {
                ForEach(Array(SidebarItem.allCases.enumerated()), id: \.element) { index, item in
                    Button(item.title) { app.selection = item }
                        .keyboardShortcut(KeyEquivalent(Character("\(index + 1)")), modifiers: .command)
                }
                Divider()
            }
        }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private weak var app: AppState?
    private var queuedFiles: [URL] = []

    func attach(_ app: AppState) {
        self.app = app
        if !queuedFiles.isEmpty {
            app.receive(queuedFiles)
            queuedFiles = []
        }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Remove leftovers from a previous crash, and behave like a regular app
        // even when launched as a bare executable (`swift run`).
        TempWorkspace.removeAll()
        // Same artwork as the .icns, so the Dock shows the right icon even under `swift run`.
        NSApp.applicationIconImage = AppIconArtwork.image(side: 512)
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
    }

    /// Files dropped on the Dock icon or opened with “Open With”.
    func application(_ application: NSApplication, open urls: [URL]) {
        if let app { app.receive(urls) } else { queuedFiles += urls }
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard let app, app.isConverting else { return .terminateNow }
        let alert = NSAlert()
        alert.messageText = "A conversion is still running."
        alert.informativeText = "If you quit now, files that haven't finished won't be converted."
        alert.addButton(withTitle: "Keep Converting")
        alert.addButton(withTitle: "Quit")
        if alert.runModal() == .alertFirstButtonReturn { return .terminateCancel }
        app.session?.cancel()
        return .terminateNow
    }

    func applicationWillTerminate(_ notification: Notification) {
        TempWorkspace.removeAll()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}
