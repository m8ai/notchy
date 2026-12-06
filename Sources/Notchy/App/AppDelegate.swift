import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: StatusItemController?
    private var notch: NotchController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        Settings.registerDefaults()

        // Dienste, die unabhängig vom aufgeklappten Notch laufen müssen
        ClipboardStore.shared.start()

        // Versteckte Debug-Option: `open Notchy.app --args --pin-open`
        let startPinned = CommandLine.arguments.contains("--pin-open")
        notch = NotchController(startPinned: startPinned)
        statusItem = StatusItemController()
    }
}
