import AppKit
import SwiftUI

/// Versteckte Startoptionen zum Testen ohne Mausbedienung:
///   --pin-open                     Notch angeheftet offen starten
///   --open-settings                Einstellungsfenster öffnen
///   --open-editor <bild.png>       Bild direkt im Screenshot-Editor öffnen
///   --editor-selftest <in> <out>   Markierungen zeichnen, zuschneiden, als PNG sichern, beenden
///   --timer <dauer>                Timer starten, z. B. „8s“, „7:30“, „5“
///   --parse-durations <a> <b> …    Eingaben wie „7:30“ auswerten, ausgeben, beenden
///   --stage <dateien …>            Dateien im File-Tools-Tab ablegen (ohne Aktion)
///   --filetool <aktion> <dateien …> File-Tools-Aktion ausführen, Ergebnis ausgeben, beenden
///                                  Aktionen: convert, resize, compress, copyText, makePDF, zip
///                                  (Optionen z. B. `-fileToolsConvertFormat heic -fileToolsResizePreset half`)
///   --stage-text <text>            Text/Link im Quick-Tools-Tab ablegen
///   --calendar-demo                Kalender mit Beispielterminen (kein Zugriff auf den echten Kalender)
///   --later-demo                   Later-Tab mit Beispieldaten, nichts wird gespeichert
///   --later-parse <a> <b> …        Later-Schnelleingaben auswerten, ausgeben, beenden
///   --later-add <eingabe>          Eingabe im Demo-Speicher merken, Titel laden, Ergebnis ausgeben, beenden
///   --cable-demo                   Kabel-Tab mit Beispielanschlüssen (Dock, Netzteil mit zu schwachem Kabel)
///   --cable-dump                   USB-C-/MagSafe-Anschlüsse auslesen, ausgeben, beenden (mit --cable-demo: Beispiele)
@MainActor
enum DebugHooks {
    static func run() {
        let args = CommandLine.arguments
        if args.contains("--open-settings") {
            SettingsWindowController.shared.show()
        }
        if let i = args.firstIndex(of: "--open-editor"), i + 1 < args.count {
            EditorWindowController.open(url: URL(fileURLWithPath: args[i + 1]))
        }
        if let i = args.firstIndex(of: "--editor-selftest"), i + 2 < args.count {
            editorSelfTest(input: URL(fileURLWithPath: args[i + 1]), output: URL(fileURLWithPath: args[i + 2]))
        }
        if let i = args.firstIndex(of: "--timer"), i + 1 < args.count, let seconds = TimerStore.parse(args[i + 1]) {
            TimerStore.shared.duration = seconds
            TimerStore.shared.start()
        }
        if let i = args.firstIndex(of: "--parse-durations") {
            for text in args[(i + 1)...] {
                print("\(text) → \(TimerStore.parse(text).map { "\($0) s" } ?? "ungültig")")
            }
            exit(0)
        }
        if let i = args.firstIndex(of: "--later-parse") {
            for text in args[(i + 1)...] {
                let input = LaterInput(text)
                print("„\(text)“ → Text: „\(input.text)“ · Tags: \(input.tags) · Link: \(input.url?.absoluteString ?? "–") · Rest: „\(input.remainder)“")
            }
            exit(0)
        }
        if let i = args.firstIndex(of: "--later-add"), i + 1 < args.count {
            let store = LaterStore.shared
            guard let item = store.add(args[i + 1], kind: nil) else { print("nichts gemerkt"); exit(1) }
            Timer.scheduledTimer(withTimeInterval: 0.2, repeats: true) { _ in
                MainActor.assumeIsolated {
                    guard !store.loadingTitles.contains(item.id) else { return }
                    let saved = store.items.first { $0.id == item.id } ?? item
                    print("\(saved.kind.title): „\(saved.headline)“ · \(saved.detail) · Tags: \(saved.tags)")
                    exit(0)
                }
            }
        }
        if args.contains("--cable-dump") {
            cableDump()
        }
        if let i = args.firstIndex(of: "--stage-text"), i + 1 < args.count {
            FileToolsModel.shared.addText(args[i + 1])
        }
        if let i = args.firstIndex(of: "--stage") {
            FileToolsModel.shared.add(args[(i + 1)...].filter { !$0.hasPrefix("-") }.map { URL(fileURLWithPath: $0) })
        }
        if let i = args.firstIndex(of: "--filetool"), i + 1 < args.count, let action = FileAction(rawValue: args[i + 1]) {
            fileToolTest(action, args[(i + 2)...].filter { !$0.hasPrefix("-") }.map { URL(fileURLWithPath: $0) })
        }
    }

    private static func cableDump() {
        let store = CableStore.shared
        store.refresh()
        for port in store.ports {
            print("\(port.name): \(port.headline.title) · Verbindung: \(port.transportLabels.joined(separator: ", "))")
            if let cable = port.cable {
                print("  Kabel: \(cable.speedLabel ?? "–") · \(cable.maxWatts.map { "\($0) W" } ?? "–") · \(cable.vendorLabel) · VDOs \(cable.vdos.map { String(format: "%08X", $0) })")
            }
            if let partner = port.partner {
                print("  Gerät: \(partner.partnerKind ?? "–") · \(partner.vendorLabel) · VDOs \(partner.vdos.map { String(format: "%08X", $0) })")
            }
            if let power = port.power {
                print("  Netzteil: max. \(Int(power.maxWatts)) W · aktuell \(power.winning?.label ?? "–") · Stufen \(power.options.map(\.label))")
            }
            for hint in port.hints { print("  Hinweis: \(hint.text)") }
        }
        print("Akku: extern \(store.battery.external), lädt \(store.battery.charging), voll \(store.battery.full)")
        exit(0)
    }

    private static func fileToolTest(_ action: FileAction, _ urls: [URL]) {
        let model = FileToolsModel.shared
        model.add(urls)
        model.run(action)
        Timer.scheduledTimer(withTimeInterval: 0.2, repeats: true) { _ in
            MainActor.assumeIsolated {
                guard !model.isRunning else { return }
                if let message = model.message { print("MELDUNG  \(message)") }
                for url in model.results { print("ERGEBNIS \(url.lastPathComponent) (\(FileOutput.formatSize(FileOutput.size(of: url))))") }
                for problem in model.problems { print("PROBLEM  \(problem)") }
                exit(0)
            }
        }
    }

    private static func editorSelfTest(input: URL, output: URL) {
        guard let doc = EditorDocument(url: input) else {
            NSLog("Notchy-Selbsttest: Bild nicht lesbar")
            exit(1)
        }
        doc.persistsSettings = false
        let w = CGFloat(doc.image.width), h = CGFloat(doc.image.height)
        func add(_ color: Color, _ shape: Annotation.Shape) {
            doc.color = color
            doc.add(doc.makeAnnotation(shape))
        }
        let palette = EditorDocument.palette
        add(palette[0], .arrow(from: CGPoint(x: w * 0.2, y: h * 0.7), to: CGPoint(x: w * 0.45, y: h * 0.4)))
        add(palette[2], .rectangle(CGRect(x: w * 0.5, y: h * 0.3, width: w * 0.3, height: h * 0.3)))
        add(palette[4], .ellipse(CGRect(x: w * 0.15, y: h * 0.45, width: w * 0.2, height: h * 0.15)))
        add(palette[5], .line(from: CGPoint(x: w * 0.12, y: h * 0.8), to: CGPoint(x: w * 0.85, y: h * 0.8)))
        add(palette[2], .highlighter((0..<30).map { CGPoint(x: w * 0.3 + CGFloat($0) * w * 0.01, y: h * 0.22) }))
        doc.strokeSize = .large
        let wave: [CGPoint] = (0..<40).map { i -> CGPoint in
            let x: CGFloat = w * 0.15 + CGFloat(i) * w * 0.015
            let y: CGFloat = h * 0.25 + sin(CGFloat(i) / 4) * h * 0.05
            return CGPoint(x: x, y: y)
        }
        add(palette[3], .pen(wave))
        add(.white, .text(at: CGPoint(x: w * 0.52, y: h * 0.65), "Notchy Selbsttest"))
        add(palette[4], .counter(center: CGPoint(x: w * 0.5, y: h * 0.3), number: doc.nextCounterNumber))
        add(palette[4], .counter(center: CGPoint(x: w * 0.5, y: h * 0.6), number: doc.nextCounterNumber))
        add(.black, .blur(CGRect(x: w * 0.6, y: h * 0.4, width: w * 0.15, height: h * 0.1)))
        add(.black, .pixelate(CGRect(x: w * 0.25, y: h * 0.55, width: w * 0.15, height: h * 0.1)))
        // Verschieben + Widerrufen/Wiederholen
        if let first = doc.annotations.first {
            doc.beginChange()
            doc.replace(first.translated(by: CGSize(width: w * 0.05, height: 0)))
            doc.undo()
            doc.redo()
        }
        doc.crop(to: CGRect(x: w * 0.1, y: h * 0.15, width: w * 0.8, height: h * 0.7))

        // 1) ohne Hintergrund
        guard let plain = doc.exportData() else { NSLog("Notchy-Selbsttest: Rendern fehlgeschlagen"); exit(2) }
        try? plain.write(to: output)
        print("schlicht: \(Int(doc.exportPixelSize.width))×\(Int(doc.exportPixelSize.height))")

        // 2) verschönert: Verlauf, 16:9, Fensterrahmen, Neigung
        var settings = BeautifySettings()
        settings.background = .sunset
        settings.aspect = .wide
        settings.padding = 0.1
        settings.corners = 14
        settings.shadow = 0.6
        settings.tilt = 8
        settings.windowFrame = true
        settings.exportScale = 1
        doc.beautify = settings
        let pretty = output.deletingPathExtension().appendingPathExtension("schoen.png")
        try? doc.exportData()?.write(to: pretty)
        print("schön: \(Int(doc.exportPixelSize.width))×\(Int(doc.exportPixelSize.height))")

        // 3) JPEG, transparent → weiß hinterlegt
        settings.background = .transparent
        settings.tilt = 0
        settings.exportFormat = .jpeg
        settings.aspect = .square
        doc.beautify = settings
        let jpeg = output.deletingPathExtension().appendingPathExtension("quadrat.jpg")
        try? doc.exportData()?.write(to: jpeg)
        print("jpeg: \(Int(doc.exportPixelSize.width))×\(Int(doc.exportPixelSize.height))")
        exit(0)
    }
}
