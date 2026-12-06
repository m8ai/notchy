import AppKit
import SwiftUI

/// Zustand des Quick-Tools-Tabs: abgelegte Dateien oder Text/Link → Aktion wählen → Ergebnis.
@MainActor
final class FileToolsModel: ObservableObject {
    static let shared = FileToolsModel()

    static let convertFormatKey = "fileToolsConvertFormat"
    static let resizePresetKey = "fileToolsResizePreset"
    static let compressLevelKey = "fileToolsCompressLevel"

    @Published private(set) var files: [URL] = []
    /// Abgelegter Text oder Link (statt Dateien)
    @Published private(set) var text: String?
    @Published private(set) var lastTextAction: TextAction?
    /// Aktion, deren Einstellungen gerade gezeigt werden
    @Published var pendingAction: FileAction?
    @Published private(set) var isRunning = false
    @Published private(set) var progressText: String?
    @Published private(set) var lastAction: FileAction?
    @Published private(set) var results: [URL] = []
    @Published private(set) var message: String?
    @Published private(set) var problems: [String] = []

    var hasResult: Bool { message != nil || !results.isEmpty || !problems.isEmpty }

    // MARK: Dateien

    func add(_ urls: [URL]) {
        if hasResult || text != nil { reset() }
        for url in urls where !files.contains(url) {
            files.append(url)
        }
    }

    func reset() {
        files = []
        text = nil
        backToActions()
    }

    func backToActions() {
        pendingAction = nil
        lastAction = nil
        lastTextAction = nil
        results = []
        message = nil
        problems = []
        progressText = nil
    }

    func applicableFiles(for action: FileAction) -> [URL] {
        files.filter { action.accepts(FileKind.of($0)) }
    }

    func isAvailable(_ action: FileAction) -> Bool {
        !applicableFiles(for: action).isEmpty
    }

    /// Klick auf eine Aktion: mit Einstellungen erst die Auswahl zeigen, sonst sofort ausführen.
    func choose(_ action: FileAction) {
        if action.hasOptions {
            pendingAction = action
        } else {
            run(action)
        }
    }

    // MARK: Text und Links

    func addText(_ newText: String) {
        let trimmed = newText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        reset()
        text = trimmed
    }

    /// Der Text, falls er genau eine Adresse ist (oder enthält)
    var textLink: URL? {
        guard let text else { return nil }
        return LaterInput(text).url
    }

    func isAvailable(_ action: TextAction) -> Bool {
        !action.needsLink || textLink != nil
    }

    func run(_ action: TextAction) {
        guard let text, isAvailable(action) else { return }
        lastTextAction = action
        problems = []
        message = nil
        switch action {
        case .later:
            if LaterStore.shared.add(text, kind: nil) != nil {
                message = "In Later gemerkt"
            } else {
                problems.append("Nichts zu merken")
            }
        case .copy:
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(text, forType: .string)
            message = "Kopiert – \(text.count) Zeichen"
        case .open:
            if let url = textLink {
                NSWorkspace.shared.open(url)
                message = "Im Browser geöffnet"
            }
        case .airDrop:
            let item: Any = textLink.map { $0 as NSURL } ?? text as NSString
            guard let service = NSSharingService(named: .sendViaAirDrop), service.canPerform(withItems: [item]) else {
                problems.append("AirDrop ist nicht verfügbar (WLAN und Bluetooth an?)")
                return
            }
            NSApp.activate(ignoringOtherApps: true)
            service.perform(withItems: [item])
            message = "AirDrop geöffnet – Empfänger im Fenster wählen"
        }
    }

    // MARK: Ausführen

    func run(_ action: FileAction) {
        let targets = applicableFiles(for: action)
        guard !targets.isEmpty, !isRunning else { return }
        let skipped = files.count - targets.count
        pendingAction = nil
        lastAction = action
        results = []
        problems = []
        message = nil

        if action == .airDrop {
            shareViaAirDrop(targets)
            noteSkipped(skipped, action)
            return
        }

        isRunning = true
        let defaults = UserDefaults.standard
        let format = ImageFormat(rawValue: defaults.string(forKey: Self.convertFormatKey) ?? "") ?? .jpeg
        let preset = ResizePreset(rawValue: defaults.string(forKey: Self.resizePresetKey) ?? "") ?? .px1920
        let level = CompressLevel(rawValue: defaults.string(forKey: Self.compressLevelKey) ?? "") ?? .medium

        Task {
            switch action {
            case .convert:
                await perFile(targets) { (try ImageTools.convert($0, to: format), 0, 0) }
            case .resize:
                await perFile(targets) { (try ImageTools.resize($0, preset: preset), 0, 0) }
            case .compress:
                var before: Int64 = 0, after: Int64 = 0
                await perFile(targets) { url in
                    FileKind.of(url) == .pdf
                        ? try DocumentTools.compressPDF(url)
                        : try ImageTools.compress(url, level: level)
                } done: { _, b, a in
                    before += b
                    after += a
                }
                if before > 0, after > 0 {
                    let percent = Int((1 - Double(after) / Double(before)) * 100)
                    message = after < before
                        ? "\(FileOutput.formatSize(before)) → \(FileOutput.formatSize(after)) (−\(percent) %)"
                        : "Keine Ersparnis: \(FileOutput.formatSize(before)) → \(FileOutput.formatSize(after))"
                }
            case .copyText:
                progressText = "Text wird erkannt …"
                do {
                    let text = try await Task.detached(priority: .userInitiated) {
                        try DocumentTools.extractText(from: targets)
                    }.value
                    if text.isEmpty {
                        problems.append("Kein Text gefunden")
                    } else {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(text, forType: .string)
                        message = "Text kopiert – \(text.count) Zeichen"
                    }
                } catch {
                    problems.append(error.localizedDescription)
                }
            case .makePDF:
                await single { try DocumentTools.makePDF(from: targets) }
            case .zip:
                await single { try DocumentTools.zip(targets) }
            case .airDrop:
                break
            }
            noteSkipped(skipped, action)
            progressText = nil
            isRunning = false
        }
    }

    /// Wendet die Arbeit nacheinander auf jede Datei an (im Hintergrund).
    /// `work` liefert Ausgabe sowie Größe vorher/nachher; `done` läuft danach auf dem Haupt-Thread.
    private func perFile(_ urls: [URL],
                         _ work: @escaping @Sendable (URL) throws -> (URL, Int64, Int64),
                         done: (URL, Int64, Int64) -> Void = { _, _, _ in }) async {
        for (index, url) in urls.enumerated() {
            progressText = urls.count > 1 ? "\(index + 1) von \(urls.count) …" : "Wird bearbeitet …"
            do {
                let (output, before, after) = try await Task.detached(priority: .userInitiated) { try work(url) }.value
                results.append(output)
                done(output, before, after)
            } catch {
                problems.append("\(url.lastPathComponent): \(error.localizedDescription)")
            }
        }
    }

    private func single(_ work: @escaping @Sendable () throws -> URL) async {
        progressText = "Wird bearbeitet …"
        do {
            results.append(try await Task.detached(priority: .userInitiated) { try work() }.value)
        } catch {
            problems.append(error.localizedDescription)
        }
    }

    private func noteSkipped(_ count: Int, _ action: FileAction) {
        guard count > 0 else { return }
        problems.append("\(count) \(count == 1 ? "Datei" : "Dateien") übersprungen – „\(action.title)“ ist nur für \(action.accepts)")
    }

    private func shareViaAirDrop(_ urls: [URL]) {
        guard let service = NSSharingService(named: .sendViaAirDrop), service.canPerform(withItems: urls) else {
            problems.append("AirDrop ist nicht verfügbar (WLAN und Bluetooth an?)")
            return
        }
        NSApp.activate(ignoringOtherApps: true)
        service.perform(withItems: urls)
        message = "AirDrop geöffnet – Empfänger im Fenster wählen"
    }
}
