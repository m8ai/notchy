import AppKit
import Combine
import SwiftUI

/// Live-Anzeige im zugeklappten Notch (z. B. laufender Timer): Symbol links, Text rechts.
struct NotchActivity: Equatable {
    var systemImage: String
    var text: String
    var tint: Color
    /// Blinkt (z. B. abgelaufener Timer)
    var isAlert = false
}

@MainActor
final class NotchViewModel: ObservableObject {
    @Published var isExpanded = false
    /// Angeheftet: klappt nicht automatisch zu, wenn die Maus den Bereich verlässt.
    @Published var isPinned = false
    /// Vorübergehend offen halten, z. B. solange die AirPlay-Auswahl über den Notch hinausragt
    var isHeldOpen = false
    @Published var geometry: NotchGeometry
    /// Während z. B. einer Screenshot-Auswahl soll Hover den Notch nicht öffnen.
    @Published var isHoverSuppressed = false

    /// Live-Anzeige im zugeklappten Zustand; der Notch wird dafür etwas breiter.
    /// Gesetzt über `setActivity(_:source:priority:)`, angezeigt wird die mit der höchsten Priorität.
    @Published private(set) var activity: NotchActivity?
    private var activities: [String: (priority: Int, activity: NotchActivity)] = [:]

    /// Live-Anzeige einer Quelle setzen oder entfernen (nil). Höhere Priorität gewinnt
    /// (Timer 10, Kalender 5).
    func setActivity(_ activity: NotchActivity?, source: String, priority: Int) {
        if let activity {
            activities[source] = (priority, activity)
        } else {
            activities[source] = nil
        }
        let winner = activities.values.max { $0.priority < $1.priority }?.activity
        if self.activity != winner {
            self.activity = winner
        }
    }

    /// Vom NotchController gesetzt
    var collapseHandler: (() -> Void)?
    var expandHandler: (() -> Void)?

    /// Notch aufklappen, einen Tab zeigen und offen halten (z. B. Timer abgelaufen).
    func requestExpand(tabID: String) {
        UserDefaults.standard.set(tabID, forKey: Settings.selectedTabKey)
        isPinned = true
        expandHandler?()
    }

    /// Notch sofort zuklappen (löst auch das Anheften).
    func requestCollapse() {
        isPinned = false
        collapseHandler?()
    }

    /// Zwei Kopfzeilen (Titel + Tab-Leiste), darunter ca. 550 × 250 pt für den Tab
    let expandedSize = CGSize(width: 600, height: 346)
    /// Platz um die Form herum für den Schatten
    let shadowPadding: CGFloat = 30
    /// Abstand zum oberen Rand im aufgeklappten Zustand ohne Notch
    let floatingTopInset: CGFloat = 4

    init(geometry: NotchGeometry) {
        self.geometry = geometry
    }

    /// Zusätzliche Breite je Seite für die Live-Anzeige (nur bei echter Notch; die Pille ist breit genug)
    let activityWing: CGFloat = 72

    /// Größe der zugeklappten Form, mit Live-Anzeige breiter
    var collapsedShapeSize: CGSize {
        var size = geometry.collapsedSize
        if activity != nil && geometry.hasNotch {
            size.width += 2 * activityWing
        }
        return size
    }

    var currentSize: CGSize {
        isExpanded ? expandedSize : collapsedShapeSize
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
        screenRect(size: collapsedShapeSize, topInset: geometry.collapsedTopInset)
            .insetBy(dx: -8, dy: -4)
    }

    /// Bereich, den die Maus verlassen muss, damit zugeklappt wird
    var expandedHoverRect: CGRect {
        screenRect(size: expandedSize, topInset: geometry.hasNotch ? 0 : floatingTopInset)
            .insetBy(dx: -10, dy: -10)
    }
}
