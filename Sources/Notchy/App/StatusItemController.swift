import AppKit

/// Menüleisten-Symbol mit Einstellungen, Login-Start und Beenden.
@MainActor
final class StatusItemController: NSObject, NSMenuDelegate {
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private let loginMenuItem = NSMenuItem(title: "Beim Login starten", action: nil, keyEquivalent: "")

    override init() {
        super.init()
        if let button = item.button {
            button.image = Self.menuBarImage()
        }

        let menu = NSMenu()
        menu.delegate = self

        let settings = NSMenuItem(title: "Einstellungen …", action: #selector(openSettings), keyEquivalent: ",")
        settings.target = self
        menu.addItem(settings)

        loginMenuItem.action = #selector(toggleLogin)
        loginMenuItem.target = self
        menu.addItem(loginMenuItem)

        menu.addItem(.separator())

        let quit = NSMenuItem(title: "Notchy beenden", action: #selector(quit), keyEquivalent: "q")
        quit.target = self
        menu.addItem(quit)

        item.menu = menu
    }

    /// „N“ wie im App-Icon: abgerundetes Quadrat, das N ausgespart (Vorlagenbild, passt sich hell/dunkel an)
    static func menuBarImage() -> NSImage {
        let size = NSSize(width: 18, height: 18)
        let image = NSImage(size: size, flipped: false) { rect in
            guard let ctx = NSGraphicsContext.current?.cgContext else { return false }
            let box = rect.insetBy(dx: 1.5, dy: 1.5)
            ctx.addPath(CGPath(roundedRect: box, cornerWidth: box.width * 0.24, cornerHeight: box.height * 0.24,
                               transform: nil))
            ctx.setFillColor(NSColor.black.cgColor)
            ctx.fillPath()

            let base = NSFont.systemFont(ofSize: 11.5, weight: .black)
            let font = NSFont(descriptor: base.fontDescriptor.withDesign(.rounded) ?? base.fontDescriptor,
                              size: 11.5) ?? base
            var glyph = CGGlyph(0)
            var letter: [UniChar] = Array("N".utf16)
            guard CTFontGetGlyphsForCharacters(font as CTFont, &letter, &glyph, 1),
                  let path = CTFontCreatePathForGlyph(font as CTFont, glyph, nil) else { return true }
            let bounds = path.boundingBoxOfPath
            ctx.translateBy(x: box.midX - bounds.midX, y: box.midY - bounds.midY)
            ctx.addPath(path)
            ctx.setBlendMode(.clear)
            ctx.fillPath()
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "Notchy"
        return image
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        loginMenuItem.state = LoginItem.isEnabled ? .on : .off
    }

    @objc private func openSettings() {
        SettingsWindowController.shared.show()
    }

    @objc private func toggleLogin() {
        do {
            try LoginItem.setEnabled(!LoginItem.isEnabled)
        } catch {
            let alert = NSAlert(error: error)
            alert.messageText = "„Beim Login starten“ konnte nicht geändert werden"
            NSApp.activate(ignoringOtherApps: true)
            alert.runModal()
        }
    }

    @objc private func quit() {
        NSApp.terminate(nil)
    }
}
