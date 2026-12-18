import AppKit
import AVFoundation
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
///   --scroll-selftest              Scroll-Umkehr an künstlichen Ereignissen prüfen, Status ausgeben, beenden
///   --scroll-tap-selftest          Tap echt einschalten, je 1 Zeile hin und zurück scrollen, Ergebnis ausgeben, beenden
///   --perf-selftest                Laufzeit häufiger Abfragen messen (Kabel, Scroll, Berechtigung), ausgeben, beenden
///   --ambient-selftest             Alle Hintergrundgeräusche laden, Länge und Übergang der Schleife prüfen, beenden
///   --ambient <id>                 Hintergrundgeräusch starten (z. B. Rain; mit -ambientVolume 0 lautlos)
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
        if args.contains("--scroll-selftest") {
            scrollSelfTest()
        }
        if args.contains("--scroll-tap-selftest") {
            scrollTapSelfTest()
        }
        if args.contains("--perf-selftest") {
            perfSelfTest()
        }
        if args.contains("--ambient-selftest") {
            ambientSelfTest()
        }
        if let i = args.firstIndex(of: "--ambient"), i + 1 < args.count,
           let sound = AmbientSound.available.first(where: { $0.id == args[i + 1] }) {
            AmbientPlayer.shared.play(sound)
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

    private static func scrollSelfTest() {
        func show(_ e: CGEvent) -> String {
            "Zeilen \(e.getIntegerValueField(.scrollWheelEventDeltaAxis1))/\(e.getIntegerValueField(.scrollWheelEventDeltaAxis2)) · "
                + "Punkte \(e.getIntegerValueField(.scrollWheelEventPointDeltaAxis1))/\(e.getIntegerValueField(.scrollWheelEventPointDeltaAxis2)) · "
                + "Fest \(e.getDoubleValueField(.scrollWheelEventFixedPtDeltaAxis1))/\(e.getDoubleValueField(.scrollWheelEventFixedPtDeltaAxis2))"
        }
        for (name, units, horizontal) in [("Mausrad (Zeilen)", CGScrollEventUnit.line, true),
                                          ("Trackpad (Pixel)", .pixel, true),
                                          ("Trackpad, nur senkrecht", .pixel, false)] {
            guard let e = CGEvent(scrollWheelEvent2Source: nil, units: units, wheelCount: 2,
                                  wheel1: units == .line ? 3 : 24, wheel2: units == .line ? -1 : -10, wheel3: 0) else { continue }
            let before = show(e)
            ScrollReverser.invert(e, vertical: true, horizontal: horizontal)
            print("\(name): \(before)  →  \(show(e))  (stufenlos: \(e.getIntegerValueField(.scrollWheelEventIsContinuous)))")
        }
        let s = ScrollReverser.shared
        print("System natürlich: \(s.systemNatural) · Bedienungshilfen: \(s.isTrusted) · an: \(s.isEnabled)"
              + " · Trackpad \(s.trackpad.title) (umkehren: \(s.reverses(s.trackpad))) · Mausrad \(s.mouse.title) (umkehren: \(s.reverses(s.mouse)))")
        exit(0)
    }

    /// Prüft den echten Tap: Ein zweiter, nur lauschender Tap dahinter sieht, was ankommt.
    /// Erst mit, dann ohne Umkehr je +1 und −1 Zeile (netto kein Scrollen). Speichert nichts.
    private static func scrollTapSelfTest() {
        let s = ScrollReverser.shared
        s.mouse = s.systemNatural ? .classic : .natural // Mausrad soll umgekehrt werden
        // Umkehr-Tap zuerst anlegen: Der Lausch-Tap hängt sich dahinter und sieht das Ergebnis
        s.isEnabled = true
        print("Umkehr-Tap läuft: \(s.isRunning)")
        final class Seen: @unchecked Sendable { var values: [Int64] = [] }
        let box = Seen()
        let listen: CGEventTapCallBack = { _, type, event, info in
            if type == .scrollWheel, let info {
                Unmanaged<Seen>.fromOpaque(info).takeUnretainedValue()
                    .values.append(event.getIntegerValueField(.scrollWheelEventDeltaAxis1))
            }
            return Unmanaged.passUnretained(event)
        }
        guard let port = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .tailAppendEventTap, options: .listenOnly,
                                           eventsOfInterest: CGEventMask(1 << CGEventType.scrollWheel.rawValue),
                                           callback: listen, userInfo: Unmanaged.passUnretained(box).toOpaque()) else {
            print("Lausch-Tap nicht möglich (Bedienungshilfen?)")
            cleanupScrollTest()
        }
        CFRunLoopAddSource(CFRunLoopGetMain(), CFMachPortCreateRunLoopSource(nil, port, 0), .commonModes)
        CGEvent.tapEnable(tap: port, enable: true)
        func post(_ lines: Int32) {
            CGEvent(scrollWheelEvent2Source: nil, units: .line, wheelCount: 1, wheel1: lines, wheel2: 0, wheel3: 0)?
                .post(tap: .cghidEventTap)
        }
        var step = 0
        Timer.scheduledTimer(withTimeInterval: 0.3, repeats: true) { timer in
            MainActor.assumeIsolated {
                step += 1
                switch step {
                case 1: post(1)
                case 2: post(-1)
                case 3: s.isEnabled = false; print("Umkehr-Tap läuft: \(s.isRunning)")
                case 4: post(1)
                case 5: post(-1)
                case 7:
                    let v = box.values
                    print("mit Umkehr:  +1, −1 → \(v.prefix(2).map(String.init).joined(separator: ", "))")
                    print("ohne Umkehr: +1, −1 → \(v.dropFirst(2).map(String.init).joined(separator: ", "))")
                    let ok = v.count == 4 && v[0] == -v[2] && v[1] == -v[3] && v[2] > 0
                    print(ok ? "umgekehrt ✓" : "NICHT wie erwartet ✗")
                    timer.invalidate()
                    cleanupScrollTest()
                default: break
                }
            }
        }
    }

    /// Test-Einstellungen wieder entfernen (sie landen über didSet in den UserDefaults)
    private static func cleanupScrollTest() -> Never {
        for key in [ScrollReverser.enabledKey, ScrollReverser.mouseKey] {
            UserDefaults.standard.removeObject(forKey: key)
        }
        UserDefaults.standard.synchronize()
        exit(0)
    }

    private static func perfSelfTest() {
        func measure(_ name: String, _ runs: Int, _ body: () -> Void) {
            let start = DispatchTime.now().uptimeNanoseconds
            for _ in 0..<runs { body() }
            let micros = Double(DispatchTime.now().uptimeNanoseconds - start) / Double(runs) / 1000
            print(name.padding(toLength: 38, withPad: " ", startingAt: 0) + String(format: "%9.2f µs", micros))
        }
        let scroll = ScrollReverser.shared
        measure("Kabel: Anschlüsse lesen", 50) { _ = CableReader.ports() }
        measure("Kabel: Akku lesen", 50) { _ = CableReader.battery() }
        measure("Scroll: update()", 200) { scroll.update() }
        measure("Scroll: AXIsProcessTrusted", 200) { _ = AXIsProcessTrusted() }
        measure("Scroll: Systemeinstellung lesen", 200) { _ = ScrollReverser.readSystemNatural() }
        measure("Tabs: TabRegistry.isEnabled", 200) { _ = TabRegistry.isEnabled("scroll") }
        if let e = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 2, wheel1: 10, wheel2: 3, wheel3: 0) {
            let state = ScrollTapState()
            state.config = .init(reverseContinuous: true, reverseDiscrete: true, horizontal: true)
            measure("Scroll: je Ereignis (Lock + Umkehr)", 100_000) {
                let c = state.config
                if c.reverseContinuous { ScrollReverser.invert(e, vertical: true, horizontal: c.horizontal) }
            }
        }
        exit(0)
    }

    /// Lädt jede Datei wie der Player und vergleicht den Sprung am Schleifenübergang
    /// (letzte → erste Probe) mit dem typischen Sprung zwischen zwei Proben.
    private static func ambientSelfTest() {
        print("Vorhanden: \(AmbientSound.available.count) von \(AmbientSound.all.count)")
        for sound in AmbientSound.all {
            guard let buffer = AmbientPlayer.loopBuffer(url: sound.url), let data = buffer.floatChannelData else {
                print("\(sound.title): nicht lesbar ✗")
                continue
            }
            let n = Int(buffer.frameLength)
            var seam: Float = 0, typical: Float = 0
            for ch in 0..<Int(buffer.format.channelCount) {
                let x = data[ch]
                seam = max(seam, abs(x[0] - x[n - 1]))
                var sum: Float = 0
                for i in stride(from: 1, to: n, by: 7) { sum += abs(x[i] - x[i - 1]) }
                typical = max(typical, sum / Float(n / 7))
            }
            let ratio = typical > 0 ? seam / typical : 0
            print("\(sound.title.padding(toLength: 26, withPad: " ", startingAt: 0)) \(String(format: "%5.1f s", Double(n) / buffer.format.sampleRate))  Übergang \(String(format: "%4.1f", ratio))× typisch \(ratio < 6 ? "✓" : "⚠️")")
        }
        exit(0)
    }

    private static func cableDump() {
        let store = CableStore.shared
        store.refresh()
        for port in store.ports {
            print("\(port.name) [\(port.registryName)]: \(port.headline.title) · Verbindung: \(port.transportLabels.joined(separator: ", "))")
            for device in port.devices {
                print("  USB: \(device.name)\(device.isHub ? " (Hub)" : "") · \(device.speedLabel) · USB \(String(format: "%X.%02X", device.usbVersion >> 8, device.usbVersion & 0xFF))\(device.viaHub ? " · über Hub" : "")")
            }
            if let cable = port.cable {
                print("  Kabel: \(cable.speedLabel ?? "–") · \(cable.maxWatts.map { "\($0) W" } ?? "–") · \(cable.lengthLabel ?? "Länge ?") · \(cable.vendorLabel) · VDOs \(cable.vdos.map { String(format: "%08X", $0) })")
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
