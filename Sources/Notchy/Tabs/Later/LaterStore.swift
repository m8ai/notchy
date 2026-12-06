import AppKit
import LinkPresentation

/// Gemerkte Links, Notizen und Ideen.
/// Gespeichert als JSON unter ~/Library/Application Support/Notchy/Later/items.json.
@MainActor
final class LaterStore: ObservableObject {
    static let shared = LaterStore()
    static let tabID = "later"

    /// Neueste zuerst
    @Published private(set) var items: [LaterItem] = []
    /// Zuletzt gelöschter Eintrag (für „Rückgängig“)
    @Published private(set) var recentlyDeleted: LaterItem?
    /// Einträge, deren Seitentitel gerade geladen wird
    @Published private(set) var loadingTitles: Set<UUID> = []

    /// `--later-demo` / `--later-add`: Beispieldaten, nichts wird gespeichert
    let isDemo = CommandLine.arguments.contains("--later-demo") || CommandLine.arguments.contains("--later-add")
    private let fileURL: URL
    private var deleteTimer: Timer?

    private init() {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Notchy/Later", isDirectory: true)
        fileURL = dir.appendingPathComponent("items.json")
        if isDemo {
            items = Self.demoItems()
        } else {
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            load()
        }
    }

    // MARK: Tags

    /// Alle Tags mit Anzahl, häufigste zuerst
    var tagCounts: [(tag: String, count: Int)] {
        var counts: [String: Int] = [:]
        for item in items {
            for tag in item.tags { counts[tag, default: 0] += 1 }
        }
        return counts.map { (tag: $0.key, count: $0.value) }
            .sorted { $0.count != $1.count ? $0.count > $1.count : $0.tag < $1.tag }
    }

    // MARK: Ändern

    /// Legt einen Eintrag aus der Schnelleingabe an. `kind == nil` → automatisch (Link, falls eine Adresse drinsteht).
    @discardableResult
    func add(_ raw: String, kind: LaterItem.Kind?) -> LaterItem? {
        let input = LaterInput(raw)
        let item: LaterItem
        if let url = input.url, kind == nil || kind == .link {
            item = LaterItem(kind: .link, text: url.absoluteString,
                             title: input.remainder.isEmpty ? nil : input.remainder, tags: input.tags)
        } else {
            guard !input.text.isEmpty else { return nil }
            item = LaterItem(kind: kind == .link ? .note : (kind ?? .note), text: input.text, tags: input.tags)
        }
        items.insert(item, at: 0)
        save()
        if item.kind == .link, item.title == nil {
            fetchTitle(for: item)
        }
        return item
    }

    func update(_ item: LaterItem) {
        guard let index = items.firstIndex(where: { $0.id == item.id }) else { return }
        let old = items[index]
        var changed = item
        changed.updated = Date()
        if changed.kind != .link {
            changed.title = nil
        } else if changed.text != old.text, changed.title == old.title {
            // Neue Adresse, alter Titel passt nicht mehr
            changed.title = nil
        }
        items[index] = changed
        save()
        if changed.kind == .link, changed.title == nil {
            fetchTitle(for: changed)
        }
    }

    func delete(_ item: LaterItem) {
        items.removeAll { $0.id == item.id }
        recentlyDeleted = item
        save()
        deleteTimer?.invalidate()
        deleteTimer = Timer.scheduledTimer(withTimeInterval: 5, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.recentlyDeleted = nil }
        }
    }

    func undoDelete() {
        guard let item = recentlyDeleted else { return }
        recentlyDeleted = nil
        deleteTimer?.invalidate()
        items.append(item)
        items.sort { $0.created > $1.created }
        save()
    }

    // MARK: Aktionen

    func open(_ item: LaterItem) {
        guard let url = item.url else { return }
        NSWorkspace.shared.open(url)
    }

    func copy(_ item: LaterItem) {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(item.text, forType: .string)
    }

    // MARK: Seitentitel

    /// Lädt den Titel der Seite (LinkPresentation, ohne Bilder) und trägt ihn ein,
    /// falls bis dahin niemand einen eigenen Titel gesetzt hat.
    func fetchTitle(for item: LaterItem) {
        guard let url = item.url, url.scheme == "https" || url.scheme == "http" else { return }
        let id = item.id
        loadingTitles.insert(id)
        let provider = LPMetadataProvider()
        provider.timeout = 10
        provider.shouldFetchSubresources = false
        provider.startFetchingMetadata(for: url) { metadata, _ in
            let title = metadata?.title?.trimmingCharacters(in: .whitespacesAndNewlines)
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    LaterStore.shared.applyFetchedTitle(title, to: id, url: url)
                }
            }
        }
    }

    private func applyFetchedTitle(_ title: String?, to id: UUID, url: URL) {
        loadingTitles.remove(id)
        guard let title, !title.isEmpty,
              let index = items.firstIndex(where: { $0.id == id }),
              items[index].title == nil, items[index].url == url else { return }
        items[index].title = title
        save()
    }

    // MARK: Speichern

    private func load() {
        guard let data = try? Data(contentsOf: fileURL) else { return }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        if let loaded = try? decoder.decode([LaterItem].self, from: data) {
            items = loaded.sorted { $0.created > $1.created }
        }
    }

    private func save() {
        guard !isDemo else { return }
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let data = try? encoder.encode(items) {
            try? data.write(to: fileURL, options: .atomic)
        }
    }

    private static func demoItems() -> [LaterItem] {
        let now = Date()
        func ago(_ hours: Double) -> Date { now.addingTimeInterval(-hours * 3600) }
        return [
            LaterItem(kind: .link, text: "https://developer.apple.com/documentation/swiftui",
                      title: "SwiftUI | Apple Developer Documentation", tags: ["swift", "lesen"], date: ago(0.2)),
            LaterItem(kind: .idea, text: "Notch zeigt beim Laden den Akkustand an\nNur wenn das Netzteil gerade angesteckt wurde",
                      tags: ["notchy"], date: ago(3)),
            LaterItem(kind: .note, text: "Reifenwechsel im Oktober\nWinterreifen liegen im Keller links",
                      tags: ["auto"], date: ago(26)),
            LaterItem(kind: .link, text: "https://www.example.com/artikel/lange-adresse-zum-testen",
                      tags: ["lesen"], date: ago(50)),
            LaterItem(kind: .idea, text: "Kurzbefehl, der den Timer direkt startet", tags: ["notchy", "timer"], date: ago(120)),
            LaterItem(kind: .note, text: "Geschenkideen: Buch, Kopfhörer, Kochkurs", tags: [], date: ago(300)),
        ]
    }
}
