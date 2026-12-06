import AppKit
import CoreGraphics
import ImageIO

/// Nimmt Screenshots über das systemeigene `screencapture` auf (gleiche Auswahl wie ⌘⇧4)
/// und merkt sich die letzten Aufnahmen unter ~/Library/Application Support/Notchy/Screenshots.
@MainActor
final class ScreenshotService: ObservableObject {
    static let shared = ScreenshotService()
    static let maxRecent = 12
    static let privacySettingsURL = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")!

    enum Mode {
        case region, window, screen

        var arguments: [String] {
            switch self {
            case .region: ["-i"]          // Bereich ziehen; Leertaste wechselt zu Fenster
            case .window: ["-i", "-w"]    // nur Fensterauswahl
            case .screen: ["-m"]          // Hauptbildschirm
            }
        }
    }

    @Published private(set) var recent: [URL] = []
    @Published private(set) var isCapturing = false
    @Published private(set) var hasPermission = CGPreflightScreenCaptureAccess()

    let directory: URL
    private let thumbnails = NSCache<NSURL, NSImage>()

    private init() {
        directory = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Notchy/Screenshots", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        reloadRecent()
    }

    // MARK: Berechtigung

    func refreshPermission() {
        hasPermission = CGPreflightScreenCaptureAccess()
    }

    /// Fragt die Berechtigung an (Systemdialog nur beim ersten Mal), sonst öffnet sie die Systemeinstellungen.
    @discardableResult
    func requestPermission() -> Bool {
        let granted = CGRequestScreenCaptureAccess()
        hasPermission = granted
        if !granted {
            NSWorkspace.shared.open(Self.privacySettingsURL)
        }
        return granted
    }

    /// macOS meldet eine neu erteilte Berechtigung oft erst nach einem Neustart der App.
    func relaunchApp() {
        let path = Bundle.main.bundlePath
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/bin/sh")
        task.arguments = ["-c", "sleep 0.7; /usr/bin/open \"$0\"", path]
        try? task.run()
        NSApp.terminate(nil)
    }

    // MARK: Aufnahme

    func capture(_ mode: Mode, notch: NotchViewModel) {
        guard !isCapturing else { return }
        if !hasPermission && !requestPermission() { return }

        isCapturing = true
        notch.isHoverSuppressed = true // Notch soll während der Auswahl nicht aufklappen
        notch.requestCollapse()

        let url = directory.appendingPathComponent(Self.fileName())
        // kurz warten, bis der Notch zugeklappt ist
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
            process.arguments = mode.arguments + [url.path]
            process.terminationHandler = { _ in
                DispatchQueue.main.async {
                    MainActor.assumeIsolated {
                        self.finishCapture(url: url, notch: notch)
                    }
                }
            }
            do {
                try process.run()
            } catch {
                NSLog("Notchy: screencapture konnte nicht gestartet werden: \(error)")
                self.finishCapture(url: url, notch: notch)
            }
        }
    }

    private func finishCapture(url: URL, notch: NotchViewModel) {
        isCapturing = false
        notch.isHoverSuppressed = false
        // Abbruch mit Esc → keine Datei
        guard FileManager.default.fileExists(atPath: url.path) else { return }
        reloadRecent()
        EditorWindowController.open(url: url)
    }

    private static func fileName() -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "de_DE")
        f.dateFormat = "yyyy-MM-dd 'um' HH.mm.ss"
        return "Bildschirmfoto \(f.string(from: Date())).png"
    }

    // MARK: Letzte Aufnahmen

    func reloadRecent() {
        let fm = FileManager.default
        let files = (try? fm.contentsOfDirectory(at: directory,
                                                  includingPropertiesForKeys: [.creationDateKey],
                                                  options: [.skipsHiddenFiles])) ?? []
        let sorted = files
            .filter { $0.pathExtension.lowercased() == "png" }
            .sorted { creationDate($0) > creationDate($1) }
        for old in sorted.dropFirst(Self.maxRecent) {
            try? fm.removeItem(at: old)
            thumbnails.removeObject(forKey: old as NSURL)
        }
        recent = Array(sorted.prefix(Self.maxRecent))
    }

    private func creationDate(_ url: URL) -> Date {
        (try? url.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? .distantPast
    }

    func thumbnail(for url: URL) -> NSImage? {
        if let cached = thumbnails.object(forKey: url as NSURL) { return cached }
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: 320,
            kCGImageSourceCreateThumbnailWithTransform: true,
        ]
        guard let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        let image = NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
        thumbnails.setObject(image, forKey: url as NSURL)
        return image
    }

    func copyToPasteboard(_ url: URL) {
        guard let data = try? Data(contentsOf: url) else { return }
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setData(data, forType: .png)
    }

    func delete(_ url: URL) {
        try? FileManager.default.trashItem(at: url, resultingItemURL: nil)
        thumbnails.removeObject(forKey: url as NSURL)
        reloadRecent()
    }
}
