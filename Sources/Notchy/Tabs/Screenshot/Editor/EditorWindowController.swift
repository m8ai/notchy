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
                          styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                          backing: .buffered,
                          defer: false)
        super.init()
        window.title = "Screenshot bearbeiten"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        // Leere Toolbar macht die Titelleiste so hoch wie unsere Kopfzeile (Fensterknöpfe mittig)
        let toolbar = NSToolbar(identifier: "NotchyEditor")
        toolbar.showsBaselineSeparator = false
        window.toolbar = toolbar
        window.toolbarStyle = .unified
        window.appearance = NSAppearance(named: .darkAqua)
        window.backgroundColor = NSColor(white: 0.11, alpha: 1)
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.contentView = NSHostingView(rootView: EditorView(document: document) { [weak self] in
            self?.window.performClose(nil)
        })
        window.contentMinSize = NSSize(width: 1060, height: 640)

        // Bild in Punktgröße + Werkzeugleiste + Seitenleiste, höchstens 90 % des Bildschirms
        let visible = (NSScreen.main ?? NSScreen.screens[0]).visibleFrame
        let imageSize = NSSize(width: CGFloat(document.image.width) / document.scale + 272 + 80,
                               height: CGFloat(document.image.height) / document.scale + 160)
        let size = NSSize(width: min(max(imageSize.width, 1060), visible.width * 0.9),
                          height: min(max(imageSize.height, 640), visible.height * 0.9))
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
