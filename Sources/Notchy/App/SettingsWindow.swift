import AppKit
import SwiftUI

@MainActor
final class SettingsWindowController {
    static let shared = SettingsWindowController()
    private var window: NSWindow?

    func show() {
        if window == nil {
            let hosting = NSHostingController(rootView: SettingsView())
            // Fenster bestimmt die Höhe, das Formular scrollt bei Bedarf (z. B. viele Kalender)
            hosting.sizingOptions = [.minSize]
            let w = NSWindow(contentViewController: hosting)
            w.title = "Notchy – Einstellungen"
            w.styleMask = [.titled, .closable, .resizable]
            w.isReleasedWhenClosed = false
            let available = (NSScreen.main?.visibleFrame.height ?? 900) - 60
            w.setContentSize(NSSize(width: 460, height: min(860, available)))
            w.center()
            window = w
        }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }
}

struct SettingsView: View {
    @State private var launchAtLogin = LoginItem.isEnabled
    @State private var loginError: String?
    @AppStorage(Settings.hoverDelayKey) private var hoverDelay: Double = 0.1
    @State private var confirmClear = false
    @AppStorage(Settings.tabOrderKey) private var tabOrder = ""
    @AppStorage(Settings.disabledTabsKey) private var disabledTabs = ""
    @State private var dropTargetID: String?

    var body: some View {
        Form {
            Section {
                AboutHeader()
            }

            Section("Allgemein") {
                Toggle("Beim Login starten", isOn: $launchAtLogin)
                    .onChange(of: launchAtLogin) { _, newValue in
                        guard newValue != LoginItem.isEnabled else { return }
                        do {
                            try LoginItem.setEnabled(newValue)
                            loginError = nil
                        } catch {
                            loginError = error.localizedDescription
                            launchAtLogin = LoginItem.isEnabled
                        }
                    }
                if let loginError {
                    Text(loginError).font(.caption).foregroundStyle(.red)
                }
                LabeledContent("Verzögerung beim Aufklappen") {
                    HStack {
                        Slider(value: $hoverDelay, in: 0...0.6, step: 0.05)
                            .frame(width: 160)
                        Text(String(format: "%.2f s", hoverDelay))
                            .monospacedDigit()
                            .frame(width: 48, alignment: .trailing)
                    }
                }
            }

            tabOrderSection

            CalendarSettingsSection()

            Section("Zwischenablage") {
                LabeledContent("Speicherort") {
                    Text(ClipboardStore.shared.directory.path)
                        .font(.caption)
                        .textSelection(.enabled)
                        .lineLimit(2)
                }
                Button(confirmClear ? "Wirklich alle Einträge löschen?" : "Verlauf löschen", role: .destructive) {
                    if confirmClear {
                        ClipboardStore.shared.clearAll()
                        confirmClear = false
                    } else {
                        confirmClear = true
                    }
                }
            }

        }
        .formStyle(.grouped)
        .frame(minWidth: 460, maxWidth: 460, minHeight: 360)
    }

    // MARK: Tabs: Auswahl und Reihenfolge

    private var disabledIDs: Set<String> {
        Set(disabledTabs.split(separator: ",").map(String.init))
    }

    private func setTab(_ id: String, enabled: Bool) {
        var off = disabledIDs
        if enabled { off.remove(id) } else { off.insert(id) }
        // Mindestens ein Tab bleibt an
        guard off.count < TabRegistry.all.count else { return }
        disabledTabs = TabRegistry.all.map(\.id).filter { off.contains($0) }.joined(separator: ",")
        CalendarStore.shared.updateActivity()
    }

    private var tabOrderSection: some View {
        let tabs = TabRegistry.ordered(tabOrder)
        let off = disabledIDs
        let enabledCount = tabs.count - tabs.filter { off.contains($0.id) }.count
        return Section {
            ForEach(Array(tabs.enumerated()), id: \.element.id) { index, tab in
                let isOn = !off.contains(tab.id)
                HStack(spacing: 10) {
                    Image(systemName: "line.3.horizontal")
                        .foregroundStyle(.tertiary)
                    Toggle("", isOn: Binding(get: { isOn }, set: { setTab(tab.id, enabled: $0) }))
                        .toggleStyle(.checkbox)
                        .labelsHidden()
                        .disabled(isOn && enabledCount == 1)
                        .help(isOn ? (enabledCount == 1 ? "Mindestens ein Tab bleibt an" : "Im Notch ausblenden")
                                   : "Im Notch zeigen")
                    Image(systemName: tab.systemImage)
                        .frame(width: 20)
                        .opacity(isOn ? 1 : 0.4)
                    Text(tab.title)
                        .foregroundStyle(isOn ? .primary : .secondary)
                    if !isOn {
                        Text("aus")
                            .font(.caption)
                            .foregroundStyle(.tertiary)
                    }
                    Spacer()
                    Button { move(from: index, to: index - 1) } label: { Image(systemName: "chevron.up") }
                        .disabled(index == 0)
                        .help("Nach vorne")
                    Button { move(from: index, to: index + 1) } label: { Image(systemName: "chevron.down") }
                        .disabled(index == tabs.count - 1)
                        .help("Nach hinten")
                }
                .buttonStyle(.borderless)
                .contentShape(Rectangle())
                // Ziehen: eigene Kennung, damit fremder Text nicht als Tab gilt
                .draggable(Self.dragPrefix + tab.id) {
                    Label(tab.title, systemImage: tab.systemImage)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(.regularMaterial, in: Capsule())
                }
                .dropDestination(for: String.self) { items, _ in
                    guard let item = items.first, item.hasPrefix(Self.dragPrefix) else { return false }
                    return drop(id: String(item.dropFirst(Self.dragPrefix.count)), onto: tab.id)
                } isTargeted: { targeted in
                    if targeted {
                        dropTargetID = tab.id
                    } else if dropTargetID == tab.id {
                        dropTargetID = nil
                    }
                }
                .listRowBackground(dropTargetID == tab.id ? Color.accentColor.opacity(0.25) : nil)
            }
        } header: {
            Text("Tabs")
        } footer: {
            HStack(alignment: .top) {
                Text("Haken = im Notch sichtbar. Ziehen oder mit den Pfeilen verschieben.")
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Spacer()
                Button("Zurücksetzen") {
                    tabOrder = ""
                    disabledTabs = ""
                    CalendarStore.shared.updateActivity()
                }
                .disabled(TabRegistry.orderString(tabs) == TabRegistry.orderString(TabRegistry.all) && off.isEmpty)
            }
            .font(.caption)
        }
    }

    private static let dragPrefix = "notchy-tab:"

    /// Gezogenen Tab an die Stelle des Ziel-Tabs setzen
    private func drop(id: String, onto targetID: String) -> Bool {
        dropTargetID = nil
        var tabs = TabRegistry.ordered(tabOrder)
        guard id != targetID,
              let from = tabs.firstIndex(where: { $0.id == id }),
              let to = tabs.firstIndex(where: { $0.id == targetID }) else { return false }
        let tab = tabs.remove(at: from)
        tabs.insert(tab, at: to)
        withAnimation { tabOrder = TabRegistry.orderString(tabs) }
        return true
    }

    private func move(from index: Int, to target: Int) {
        var tabs = TabRegistry.ordered(tabOrder)
        guard tabs.indices.contains(index), tabs.indices.contains(target) else { return }
        tabs.swapAt(index, target)
        withAnimation { tabOrder = TabRegistry.orderString(tabs) }
    }
}

/// Kopf der Einstellungen: Icon, Name, Leitsatz, Version.
private struct AboutHeader: View {
    private var version: String {
        let info = Bundle.main.infoDictionary ?? [:]
        let short = info["CFBundleShortVersionString"] as? String ?? "–"
        if let build = info["CFBundleVersion"] as? String {
            return "Version \(short) (Build \(build))"
        }
        return "Version \(short)"
    }

    private var copyright: String {
        Bundle.main.object(forInfoDictionaryKey: "NSHumanReadableCopyright") as? String ?? "© Alexander Mate"
    }

    var body: some View {
        HStack(spacing: 14) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: 64, height: 64)
            VStack(alignment: .leading, spacing: 3) {
                Text("Notchy")
                    .font(.title2.bold())
                Text("Everything you need, right at the notch.")
                    .foregroundStyle(.secondary)
                Text(version)
                    .font(.caption)
                    .foregroundStyle(.tertiary)
                Text(copyright)
                    .font(.caption)
                    .foregroundStyle(.tertiary)
                    .padding(.top, 12)
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 4)
    }
}

/// Kalender ein-/ausblenden und Ankündigung im Notch
private struct CalendarSettingsSection: View {
    @ObservedObject private var store = CalendarStore.shared
    @AppStorage(CalendarStore.liveActivityKey) private var announce = true
    @AppStorage(CalendarStore.hiddenCalendarsKey) private var hiddenRaw = ""

    var body: some View {
        Section {
            Toggle("Termine im Notch ankündigen", isOn: $announce)
                .onChange(of: announce) { _, _ in store.updateActivity() }
            Text("15 Minuten vor einem Termin zeigt der zugeklappte Notch „in … Min“.")
                .font(.caption)
                .foregroundStyle(.secondary)

            switch store.access {
            case .granted:
                ForEach(groupedCalendars, id: \.source) { group in
                    VStack(alignment: .leading, spacing: 6) {
                        Text(group.source)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                        ForEach(group.calendars) { calendar in
                            Toggle(isOn: Binding(
                                get: { !hidden.contains(calendar.id) },
                                set: { store.setCalendar(calendar.id, visible: $0) })) {
                                HStack(spacing: 7) {
                                    Circle().fill(calendar.color).frame(width: 9, height: 9)
                                    Text(calendar.title)
                                }
                            }
                            .toggleStyle(.checkbox)
                        }
                    }
                }
            case .notDetermined:
                HStack {
                    Text("Notchy hat noch keinen Zugriff auf den Kalender.")
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("Zugriff erlauben") { store.requestAccess() }
                }
            case .denied:
                HStack {
                    Text("Kein Zugriff auf den Kalender.")
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("Systemeinstellungen") { NSWorkspace.shared.open(CalendarStore.privacySettingsURL) }
                }
            }
        } header: {
            Text("Kalender")
        }
        .onAppear { store.refreshAccess() }
    }

    private var hidden: Set<String> {
        Set(hiddenRaw.split(separator: ",").map(String.init))
    }

    private var groupedCalendars: [(source: String, calendars: [CalendarInfo])] {
        var result: [(source: String, calendars: [CalendarInfo])] = []
        for calendar in store.calendars {
            if let index = result.firstIndex(where: { $0.source == calendar.source }) {
                result[index].calendars.append(calendar)
            } else {
                result.append((calendar.source, [calendar]))
            }
        }
        return result
    }
}
