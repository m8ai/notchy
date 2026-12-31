import SwiftUI

/// Ein Tab im aufgeklappten Notch.
///
/// Neuen Tab hinzufügen:
/// 1. Ordner `Sources/Notchy/Tabs/<Name>/` mit einer SwiftUI-View anlegen.
/// 2. Unten in `TabRegistry.all` einen Eintrag ergänzen.
/// Fertig – Tab-Leiste und Auswahl kümmern sich um den Rest.
/// Die View bekommt das `NotchViewModel` als EnvironmentObject (z. B. für `requestCollapse()`).
struct NotchTab: Identifiable {
    /// Stabile ID (wird für den zuletzt gewählten Tab gespeichert)
    let id: String
    let title: String
    /// Kürzerer Name für Kopfzeile und Tab-Leiste (nil = `title`); in den Einstellungen steht immer `title`
    var shortTitle: String?
    var barTitle: String { shortTitle ?? title }
    /// SF-Symbol-Name für Titel und Tab-Leiste
    let systemImage: String
    /// Tab nimmt Dateien an: Zieht man Dateien auf den Notch, öffnet er sich mit diesem Tab.
    var acceptsFileDrops = false
    /// Tab nimmt Links und Text an (aus dem Browser oder einer anderen App gezogen).
    var acceptsLinkDrops = false
    let content: @MainActor () -> AnyView

    init(id: String, title: String, shortTitle: String? = nil, systemImage: String, acceptsFileDrops: Bool = false,
         acceptsLinkDrops: Bool = false, content: @escaping @MainActor () -> AnyView) {
        self.id = id
        self.title = title
        self.shortTitle = shortTitle
        self.systemImage = systemImage
        self.acceptsFileDrops = acceptsFileDrops
        self.acceptsLinkDrops = acceptsLinkDrops
        self.content = content
    }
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
        // ID bleibt „filetools“, damit gespeicherte Auswahl/Reihenfolge erhalten bleibt
        NotchTab(id: "filetools", title: "Quick Tools", systemImage: "bolt",
                 acceptsFileDrops: true, acceptsLinkDrops: true) {
            AnyView(FileToolsTabView())
        },
        NotchTab(id: CalendarStore.tabID, title: "Kalender", systemImage: "calendar") {
            AnyView(CalendarTabView())
        },
        NotchTab(id: "reminders", title: "Erinnerungen", systemImage: "checklist") {
            AnyView(RemindersTabView())
        },
        NotchTab(id: "music", title: "Musik", systemImage: "music.note") {
            AnyView(MusicTabView())
        },
        NotchTab(id: TimerStore.tabID, title: "Timer", systemImage: "timer") {
            AnyView(TimerTabView())
        },
        NotchTab(id: LaterStore.tabID, title: "Later", systemImage: "bookmark") {
            AnyView(LaterTabView())
        },
        NotchTab(id: CableStore.tabID, title: "Kabel", systemImage: "cable.connector") {
            AnyView(CableTabView())
        },
        NotchTab(id: ScrollReverser.tabID, title: "Scrollen", systemImage: "arrow.up.arrow.down") {
            AnyView(ScrollTabView())
        },
        NotchTab(id: AmbientPlayer.tabID, title: "Hintergrundgeräusche", shortTitle: "Geräusche",
                 systemImage: "waveform") {
            AnyView(AmbientTabView())
        },
        NotchTab(id: RadioPlayer.tabID, title: "Radio", systemImage: "radio") {
            AnyView(RadioTabView())
        },
    ]

    /// Tabs in der vom Nutzer gewählten Reihenfolge (`Settings.tabOrderKey`).
    /// Unbekannte IDs fallen weg, neue Tabs kommen hinten dazu.
    static func ordered(_ order: String) -> [NotchTab] {
        let ids = order.split(separator: ",").map(String.init)
        var result = ids.compactMap { id in all.first { $0.id == id } }
        result += all.filter { tab in !result.contains { $0.id == tab.id } }
        return result
    }

    /// Eingeschaltete Tabs in Nutzer-Reihenfolge. Sind alle aus, zählen alle als an.
    static func visible(order: String, disabled: String) -> [NotchTab] {
        let off = Set(disabled.split(separator: ",").map(String.init))
        let tabs = ordered(order).filter { !off.contains($0.id) }
        return tabs.isEmpty ? ordered(order) : tabs
    }

    /// Eingeschaltete Tabs nach den gespeicherten Einstellungen
    static var visible: [NotchTab] {
        let d = UserDefaults.standard
        return visible(order: d.string(forKey: Settings.tabOrderKey) ?? "",
                       disabled: d.string(forKey: Settings.disabledTabsKey) ?? "")
    }

    static func isEnabled(_ id: String) -> Bool {
        visible.contains { $0.id == id }
    }

    static func orderString(_ tabs: [NotchTab]) -> String {
        tabs.map(\.id).joined(separator: ",")
    }
}
