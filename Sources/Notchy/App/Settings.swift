import Foundation

/// Zentrale Schlüssel für UserDefaults / @AppStorage.
enum Settings {
    static let hoverDelayKey = "hoverDelay"
    static let selectedTabKey = "selectedTab"
    /// Tab-Reihenfolge als kommagetrennte IDs (leer = Standard aus `TabRegistry.all`)
    static let tabOrderKey = "tabOrder"
    /// Ausgeschaltete Tabs als kommagetrennte IDs (erscheinen nicht im Notch)
    static let disabledTabsKey = "disabledTabs"

    static func registerDefaults() {
        UserDefaults.standard.register(defaults: [
            hoverDelayKey: 0.1,
        ])
    }

    static var hoverDelay: TimeInterval {
        UserDefaults.standard.double(forKey: hoverDelayKey)
    }
}
