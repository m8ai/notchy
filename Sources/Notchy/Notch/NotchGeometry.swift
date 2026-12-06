import AppKit

/// Maße des Notch-Bereichs auf einem Bildschirm.
/// Mit Notch: exakt die Hardware-Notch. Ohne Notch: eine schwarze Pille oben mittig.
struct NotchGeometry: Equatable {
    var screenFrame: CGRect
    var hasNotch: Bool
    /// Größe im zugeklappten Zustand
    var collapsedSize: CGSize
    /// Abstand zum oberen Bildschirmrand im zugeklappten Zustand
    var collapsedTopInset: CGFloat
    /// Höhe der Kopfzeile (Tabs) im aufgeklappten Zustand
    var headerHeight: CGFloat
    /// Breite, die in der Kopfzeile für die Kamera-Notch freigehalten wird
    var notchWidth: CGFloat

    /// Bevorzugt den eingebauten Bildschirm mit Notch, sonst den Hauptbildschirm (mit Menüleiste).
    static func preferredScreen() -> NSScreen {
        NSScreen.screens.first { $0.safeAreaInsets.top > 0 }
            ?? NSScreen.screens.first
            ?? NSScreen.main!
    }

    init(screen: NSScreen) {
        screenFrame = screen.frame
        let top = screen.safeAreaInsets.top
        if top > 0, let left = screen.auxiliaryTopLeftArea, let right = screen.auxiliaryTopRightArea {
            let width = screen.frame.width - left.width - right.width
            hasNotch = true
            collapsedSize = CGSize(width: width, height: top)
            collapsedTopInset = 0
            headerHeight = top
            notchWidth = width
        } else {
            var menuBar = screen.frame.maxY - screen.visibleFrame.maxY
            if menuBar < 20 { menuBar = 24 } // Menüleiste ausgeblendet
            let height = min(22, menuBar - 2)
            hasNotch = false
            collapsedSize = CGSize(width: 180, height: height)
            collapsedTopInset = ((menuBar - height) / 2).rounded()
            headerHeight = 34
            notchWidth = 0
        }
    }
}
