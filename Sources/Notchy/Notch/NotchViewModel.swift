import AppKit
import Combine

@MainActor
final class NotchViewModel: ObservableObject {
    @Published var isExpanded = false
    /// Angeheftet: klappt nicht automatisch zu, wenn die Maus den Bereich verlässt.
    @Published var isPinned = false
    @Published var geometry: NotchGeometry
    /// Während z. B. einer Screenshot-Auswahl soll Hover den Notch nicht öffnen.
    @Published var isHoverSuppressed = false

    /// Vom NotchController gesetzt
    var collapseHandler: (() -> Void)?

    /// Notch sofort zuklappen (löst auch das Anheften).
    func requestCollapse() {
        isPinned = false
        collapseHandler?()
    }

    let expandedSize = CGSize(width: 600, height: 300)
    /// Platz um die Form herum für den Schatten
    let shadowPadding: CGFloat = 30
    /// Abstand zum oberen Rand im aufgeklappten Zustand ohne Notch
    let floatingTopInset: CGFloat = 4

    init(geometry: NotchGeometry) {
        self.geometry = geometry
    }

    var currentSize: CGSize {
        isExpanded ? expandedSize : geometry.collapsedSize
    }

    var currentTopInset: CGFloat {
        if geometry.hasNotch { return 0 }
        return isExpanded ? floatingTopInset : geometry.collapsedTopInset
    }

    /// Feste Fenstergröße (groß genug für den aufgeklappten Zustand + Schatten)
    var panelSize: CGSize {
        CGSize(width: expandedSize.width + 2 * shadowPadding,
               height: expandedSize.height + floatingTopInset + shadowPadding)
    }

    // MARK: Bereiche in Bildschirmkoordinaten (Ursprung unten links)

    private func screenRect(size: CGSize, topInset: CGFloat) -> CGRect {
        let frame = geometry.screenFrame
        return CGRect(x: frame.midX - size.width / 2,
                      y: frame.maxY - topInset - size.height,
                      width: size.width,
                      height: size.height)
    }

    /// Bereich, in dem die Maus das Aufklappen auslöst
    var collapsedHoverRect: CGRect {
        screenRect(size: geometry.collapsedSize, topInset: geometry.collapsedTopInset)
            .insetBy(dx: -8, dy: -4)
    }

    /// Bereich, den die Maus verlassen muss, damit zugeklappt wird
    var expandedHoverRect: CGRect {
        screenRect(size: expandedSize, topInset: geometry.hasNotch ? 0 : floatingTopInset)
            .insetBy(dx: -10, dy: -10)
    }
}
