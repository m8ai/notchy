import AppKit
import SwiftUI

/// Öffnet einen Screenshot im Editor-Fenster.
@MainActor
final class EditorWindowController: NSObject, NSWindowDelegate {
    private static var openControllers: Set<EditorWindowController> = []

    private let window: NSWindow

    static func open(url: URL) {
        guard let document = EditorDocument(url: url) else {
            NSSound.beep()
            return
        }
        let controller = EditorWindowController(document: document)
        openControllers.insert(controller)
        controller.show()
    }

    private init(document: EditorDocument) {
        window = NSWindow(contentRect: .zero,
                          styleMask: [.titled, .closable, .miniaturizable, .resizable],
                          backing: .buffered,
                          defer: false)
        super.init()
        window.title = "Screenshot bearbeiten"
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.contentView = NSHostingView(rootView: EditorView(document: document) { [weak self] in
            self?.window.performClose(nil)
        })
        window.contentMinSize = NSSize(width: 760, height: 460)

        // Bild in Punktgröße + Werkzeugleiste, höchstens 85 % des Bildschirms
        let visible = (NSScreen.main ?? NSScreen.screens[0]).visibleFrame
        let imageSize = NSSize(width: CGFloat(document.image.width) / document.scale + 40,
                               height: CGFloat(document.image.height) / document.scale + 120)
        let size = NSSize(width: min(max(imageSize.width, 760), visible.width * 0.85),
                          height: min(max(imageSize.height, 460), visible.height * 0.85))
        window.setContentSize(size)
        window.center()
    }

    private func show() {
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ notification: Notification) {
        Self.openControllers.remove(self)
    }
}
