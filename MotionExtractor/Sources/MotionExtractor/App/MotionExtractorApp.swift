import SwiftUI

@main
struct MotionExtractorApp: App {
    @NSApplicationDelegateAdaptor private var delegate: AppDelegate

    var body: some Scene {
        Window("Motion Extractor", id: "main") {
            MainView(model: delegate.model)
                .frame(minWidth: 900, minHeight: 580)
        }
        .defaultSize(width: 1240, height: 780)
        .commands { AppCommands(model: delegate.model) }

        Settings {
            SettingsView(model: delegate.model)
        }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let model: AppModel

    override init() {
        Scratch.prepare()
        model = AppModel()
        super.init()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        Task { await model.updates.checkAtLaunch() }
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        model.receive(urls)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard model.isExporting || model.batch.isRunning else { return .terminateNow }
        let alert = NSAlert()
        alert.messageText = L("Stop the running export and quit?")
        alert.informativeText = L("The unfinished file will be discarded.")
        alert.addButton(withTitle: L("Keep Exporting"))
        alert.addButton(withTitle: L("Quit"))
        return alert.runModal() == .alertSecondButtonReturn ? .terminateNow : .terminateCancel
    }

    func applicationWillTerminate(_ notification: Notification) {
        model.quit()
    }
}
