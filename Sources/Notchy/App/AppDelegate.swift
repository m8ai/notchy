import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: StatusItemController?
    private var notch: NotchController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        Settings.registerDefaults()
        installMainMenu()

        // Dienste, die unabhängig vom aufgeklappten Notch laufen müssen
        ClipboardStore.shared.start()

        // Versteckte Testoptionen: siehe DebugHooks.swift
        let startPinned = CommandLine.arguments.contains("--pin-open")
        notch = NotchController(startPinned: startPinned)
        TimerStore.shared.notch = notch?.model // Restzeit im zugeklappten Notch, Alarm öffnet ihn
        CalendarStore.shared.notch = notch?.model // kündigt Termine im zugeklappten Notch an
        CalendarStore.shared.start()
        AmbientPlayer.shared.notch = notch?.model // laufendes Hintergrundgeräusch im zugeklappten Notch
        RadioPlayer.shared.notch = notch?.model // laufender Sender im zugeklappten Notch
        ScrollReverser.shared.start() // Scrollrichtung umkehren, falls eingeschaltet
        statusItem = StatusItemController()

        DebugHooks.run()
    }

    /// Unsichtbares Hauptmenü: ohne „Bearbeiten“-Menü funktionieren ⌘C/⌘V/⌘Z/⌘A
    /// in Textfeldern einer Menüleisten-App nicht.
    private func installMainMenu() {
        let main = NSMenu()

        let appItem = NSMenuItem()
        let appMenu = NSMenu(title: "Notchy")
        appMenu.addItem(withTitle: "Notchy beenden", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = appMenu
        main.addItem(appItem)

        let editItem = NSMenuItem()
        let edit = NSMenu(title: "Bearbeiten")
        edit.addItem(withTitle: "Widerrufen", action: Selector(("undo:")), keyEquivalent: "z")
        edit.addItem(withTitle: "Wiederholen", action: Selector(("redo:")), keyEquivalent: "Z")
        edit.addItem(.separator())
        edit.addItem(withTitle: "Ausschneiden", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Kopieren", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Einsetzen", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Alles auswählen", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editItem.submenu = edit
        main.addItem(editItem)

        let windowItem = NSMenuItem()
        let windowMenu = NSMenu(title: "Fenster")
        windowMenu.addItem(withTitle: "Schließen", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        windowItem.submenu = windowMenu
        main.addItem(windowItem)

        NSApp.mainMenu = main
    }
}
