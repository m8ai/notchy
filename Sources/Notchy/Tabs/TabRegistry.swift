import SwiftUI

/// Ein Tab im aufgeklappten Notch.
///
/// Neuen Tab hinzufügen:
/// 1. Ordner `Sources/Notchy/Tabs/<Name>/` mit einer SwiftUI-View anlegen.
/// 2. Unten in `TabRegistry.all` einen Eintrag ergänzen.
/// Fertig – Kopfzeile und Auswahl kümmern sich um den Rest.
/// Die View bekommt das `NotchViewModel` als EnvironmentObject (z. B. für `requestCollapse()`).
struct NotchTab: Identifiable {
    /// Stabile ID (wird für den zuletzt gewählten Tab gespeichert)
    let id: String
    let title: String
    /// SF-Symbol-Name für die Kopfzeile
    let systemImage: String
    let content: @MainActor () -> AnyView
}

@MainActor
enum TabRegistry {
    static let all: [NotchTab] = [
        NotchTab(id: "clipboard", title: "Zwischenablage", systemImage: "doc.on.clipboard") {
            AnyView(ClipboardTabView())
        },
        NotchTab(id: "screenshot", title: "Screenshot", systemImage: "camera.viewfinder") {
            AnyView(ScreenshotTabView())
        },
    ]
}
