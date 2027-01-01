import AppKit
import AVFoundation
import AVKit
import Combine
import SwiftUI

/// Versteckte Startoptionen zum Testen ohne Mausbedienung:
///   --pin-open                     Notch angeheftet offen starten
///   --open-settings                Einstellungsfenster öffnen
///   --open-editor <bild.png>       Bild direkt im Screenshot-Editor öffnen
///   --editor-selftest <in> <out>   Markierungen zeichnen, zuschneiden, als PNG sichern, beenden
///   --timer <dauer>                Timer starten, z. B. „8s“, „7:30“, „5“
///   --clipboard-selftest           Text und Bilder über eine eigene Zwischenablage erfassen (echter Verlauf bleibt unberührt)
///   --anim-selftest [--focused]    Notch 6-mal auf- und zuklappen, Bildabstände messen, ausgeben, beenden
///                                  (--focused: Fenster hat dabei den Tastaturfokus)
///   --timer-selftest               Sekundentakt, Pause, Weiter und Ablauf prüfen (ca. 6 s, ein Ton), ausgeben, beenden
///   --timer-cancel                 Laufenden Timer samt geplanter Mitteilung abbrechen (Aufräumen nach Tests)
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
///   --perf-selftest                Laufzeit häufiger Abfragen messen (Kabel, Scroll, Bilder, Musik-Status …), ausgeben, beenden
///   --ambient-selftest             Alle Hintergrundgeräusche laden, Länge und Übergang der Schleife prüfen, beenden
///   --ambient <id>                 Hintergrundgeräusch starten (z. B. Rain; mit -ambientVolume 0 lautlos)
///   --radio-demo                   Radio-Tab mit Beispielsendern, nichts wird gespeichert
///   --radio-play                   Dazu den ersten Sender stumm abspielen
///   --radio-airplay                Dazu nach 2 s die AirPlay-Auswahl öffnen (wählt nichts aus) und prüfen, ob der Notch offen bleibt
///   --radio-selftest               Sendersuche, Wiedergabe, Lautsprecherwechsel und Fehler stumm prüfen (ca. 15 s), beenden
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
        if args.contains("--anim-selftest"), let notch = TimerStore.shared.notch {
            AnimationProbe.shared.run(notch, focused: args.contains("--focused"))
        }
        if args.contains("--timer-selftest") {
            timerSelfTest()
        }
        if args.contains("--clipboard-selftest") {
            clipboardSelfTest()
        }
        if args.contains("--timer-cancel") {
            TimerStore.shared.cancel()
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
        if args.contains("--radio-play"), let station = RadioPlayer.shared.stations.first {
            RadioPlayer.shared.player.isMuted = true
            RadioPlayer.shared.play(station)
        }
        if args.contains("--radio-airplay") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                func button(in view: NSView, inPicker: Bool = false) -> NSButton? {
                    if inPicker, let button = view as? NSButton { return button }
                    let picker = inPicker || view is AVRoutePickerView
                    return view.subviews.lazy.compactMap { button(in: $0, inPicker: picker) }.first
                }
                let found = NSApp.windows.lazy.compactMap { $0.contentView.flatMap { button(in: $0) } }.first
                print("AirPlay-Knopf: \(found == nil ? "nicht gefunden" : "gedrückt")")
                found?.performClick(nil)
                // Bleibt der Notch offen, solange die Auswahl offen ist, auch ohne Anheften?
                DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
                    guard let notch = RadioPlayer.shared.notch else { return }
                    notch.isPinned = false
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
                        print("Auswahl offen: \(notch.isHeldOpen) · Maus im Notch: \(notch.expandedHoverRect.contains(NSEvent.mouseLocation)) · Notch offen: \(notch.isExpanded)")
                        fflush(stdout)
                    }
                }
            }
        }
        if args.contains("--radio-selftest") {
            Task { await radioSelfTest() }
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
        backgroundWorkSelfTest(measure)
        exit(0)
    }

    private static func clipboardSelfTest() {
        func check(_ name: String, _ ok: Bool) { print("\(name) \(ok ? "✓" : "✗")") }
        func wait(_ seconds: Double) { RunLoop.main.run(until: Date().addingTimeInterval(seconds)) }
        let store = ClipboardStore.shared
        let pb = store.pasteboard
        func image(_ gray: CGFloat, size: Int) -> Data? {
            guard let ctx = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
            ctx.setFillColor(gray: gray, alpha: 1)
            ctx.fill(CGRect(x: 0, y: 0, width: size, height: size))
            return ctx.makeImage().flatMap { NSBitmapImageRep(cgImage: $0).tiffRepresentation }
        }
        func put(_ data: Data?) {
            pb.clearContents()
            pb.setData(data, forType: .tiff)
        }
        guard pb.name != .general, store.entries.isEmpty else { print("Kein eigener Testbereich ✗"); exit(1) }

        let first = image(0.2, size: 400)
        put(first)
        wait(1.5)
        let entry = store.entries.first
        check("Bild (TIFF) erfasst", entry?.kind == .image && entry?.imagePixelWidth == 400
            && entry.flatMap(store.imageURL(for:)).map { FileManager.default.fileExists(atPath: $0.path) } == true
            && entry.flatMap(store.thumbnail(for:)) != nil)
        pb.clearContents()
        pb.setString("Text danach", forType: .string)
        wait(1)
        check("Text steht über dem Bild", store.entries.map(\.kind) == [.text, .image])
        put(first)
        wait(1.5)
        check("Gleiches Bild rückt nach oben, kein Doppel", store.entries.map(\.kind) == [.image, .text])
        // Großes Bild erfassen und sofort leeren: Es darf nicht nachträglich auftauchen
        put(image(0.7, size: 5000))
        let count = pb.changeCount
        while !store.hasSeen(changeCount: count) { wait(0.005) }
        store.clearAll()
        wait(1.5)
        check("Leeren verwirft laufendes Bild", store.entries.isEmpty)
        pb.releaseGlobally()
        try? FileManager.default.removeItem(at: store.directory)
        exit(0)
    }

    private static func timerSelfTest() {
        func check(_ name: String, _ ok: Bool) { print("\(name) \(ok ? "✓" : "✗")") }
        let timer = TimerStore.shared
        var shown: [String] = [], updates = 0
        let observer = timer.$now.dropFirst().sink { _ in
            updates += 1
            DispatchQueue.main.async { shown.append(TimerStore.format(timer.remaining)) }
        }
        func wait(_ seconds: Double) { RunLoop.main.run(until: Date().addingTimeInterval(seconds)) }

        timer.duration = 5
        timer.start()
        wait(2.5)
        print("Anzeige: \(shown.joined(separator: " → "))")
        check("Eine Aktualisierung je Sekunde (\(updates) in 2,5 s)", shown == ["00:05", "00:04", "00:03"] && updates == 3)
        timer.pause()
        let paused = updates
        wait(1.2)
        check("Pause: keine Aktualisierung", updates == paused)
        timer.resume()
        timer.addMinute()
        check("Weiter und +1 Min: \(TimerStore.format(timer.remaining))", timer.remaining > 62 && timer.remaining <= 63)
        timer.cancel()
        timer.duration = 1
        timer.start()
        let end = timer.endDate ?? .distantPast
        var finished: Date?
        let phaseObserver = timer.$phase.sink { if $0 == .finished { finished = Date() } }
        wait(1.5)
        let late = finished.map { $0.timeIntervalSince(end) } ?? .infinity
        check(String(format: "Ablauf %.0f ms nach dem Ende", late * 1000), late >= 0 && late < 0.1)
        phaseObserver.cancel()
        timer.dismiss()
        observer.cancel()
        exit(0)
    }

    /// Bilder, Musik-Status und Sammel-Laden mit künstlichen Daten prüfen (ohne Zwischenablage, Player oder Kalender)
    private static func backgroundWorkSelfTest(_ measure: (String, Int, () -> Void) -> Void) {
        func check(_ name: String, _ ok: Bool) { print("\(name) \(ok ? "✓" : "✗")") }

        // Bild in Bildschirmgröße mit feinem Muster, damit das Packen nicht zu leicht ist
        let width = 3420, height = 2224
        if let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                               space: CGColorSpace(name: CGColorSpace.sRGB)!,
                               bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue), let data = ctx.data {
            let pixels = data.bindMemory(to: UInt32.self, capacity: width * height)
            var seed: UInt32 = 1
            for i in 0..<(width * height) {
                seed = seed &* 1_664_525 &+ 1_013_904_223
                pixels[i] = UInt32(i % width / 14) &* 0x010101 &+ ((seed >> 24) & 0x07)
            }
            if let cg = ctx.makeImage(), let tiff = NSBitmapImageRep(cgImage: cg).tiffRepresentation {
                var image: ClipboardStore.PreparedImage?
                measure("Zwischenablage: Bild aufbereiten", 1) { image = ClipboardStore.prepareImage(tiff) }
                check("  TIFF → PNG, Größe stimmt", image?.width == width && image?.height == height
                    && NSBitmapImageRep(data: image?.png ?? Data())?.pixelsWide == width)
                if let png = image?.png {
                    check("  PNG bleibt unverändert", ClipboardStore.prepareImage(png)?.png == png)
                    var cover: NSImage?
                    measure("Musik: Cover verkleinern", 1) { cover = MusicController.artworkImage(png) }
                    check("  Cover höchstens 450 Pixel", (cover?.representations.first?.pixelsWide ?? .max) <= 450)
                }
            }
        }

        let start = Date()
        var old = NowPlaying(player: .appleMusic, title: "A", artist: "B", album: "C", isPlaying: true,
                             position: 10, duration: 200, trackID: "1")
        old.positionDate = start
        func later(_ position: Double, playing: Bool = true, id: String = "1") -> NowPlaying {
            var np = old
            np.position = position
            np.isPlaying = playing
            np.trackID = id
            np.positionDate = start.addingTimeInterval(1)
            return np
        }
        check("Musik: läuft weiter → kein Neuzeichnen", MusicController.isContinuation(old, later(11.1)))
        check("Musik: Spulen, Pause, neuer Titel → neu",
              !MusicController.isContinuation(old, later(60)) && !MusicController.isContinuation(old, later(11, playing: false))
                && !MusicController.isContinuation(old, later(11, id: "2")) && !MusicController.isContinuation(old, nil))
        check("Musik: ID-Umrechnung", MusicController.persistentID(NSNumber(value: Int64(-1))) == "FFFFFFFFFFFFFFFF"
            && MusicController.persistentID(NSNumber(value: Int64(0x1A2B))) == "0000000000001A2B")

        var runs = 0
        let throttle = ReloadThrottle(interval: 0.2) { runs += 1 }
        for _ in 0..<20 { throttle.trigger() }
        let immediately = runs
        RunLoop.main.run(until: Date().addingTimeInterval(0.5))
        check("Kalender: 20 Änderungen → 2-mal laden (\(runs))", immediately == 1 && runs == 2)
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
        // Wiedergabe nur lautlos prüfen: `--ambient-selftest -ambientVolume 0`
        let player = AmbientPlayer.shared
        if player.volume == 0, let sound = AmbientSound.available.first {
            func wait(_ seconds: Double) { RunLoop.main.run(until: Date().addingTimeInterval(seconds)) }
            var ok = true
            for _ in 0..<2 { // zweimal: nach dem Stoppen ist der Speicher geleert und muss neu geladen werden
                player.play(sound)
                wait(1)
                ok = ok && player.isPlaying && player.isEngineRunning && player.errorMessage == nil
                player.stop()
                wait(1)
                ok = ok && !player.isPlaying && !player.isEngineRunning
            }
            print("Abspielen, Stoppen, erneut abspielen \(ok ? "✓" : "✗")")
        }
        exit(0)
    }

    /// Prüft das Radio mit echten Sendern, aber stumm. Gespeichert wird dabei nichts.
    private static func radioSelfTest() async {
        let radio = RadioPlayer.shared, outputs = AudioOutputs.shared
        radio.player.isMuted = true
        func check(_ text: String, _ ok: Bool) { print("\(text) \(ok ? "✓" : "✗")") }
        func wait(_ seconds: Double, until done: () -> Bool = { false }) async -> Double {
            let start = Date()
            while Date().timeIntervalSince(start) < seconds, !done() { try? await Task.sleep(for: .milliseconds(50)) }
            return Date().timeIntervalSince(start)
        }

        check("Adressen: eigene erkannt, Text nicht", RadioStation(address: "http://a.example.com:8000/live") != nil
              && RadioStation(address: "Fun Radio") == nil && RadioStation(address: "ftp://a.b/c") == nil)
        let sample = #"[{"name":" A ","url_resolved":"http://x.y/1","codec":"MP3","bitrate":128,"hls":0,"countrycode":"DE"},{"name":"A","url_resolved":"https://x.y/1","codec":"MP3"},{"name":"B","url_resolved":"https://x.y/2","codec":"OGG","hls":0}]"#
        let parsed = RadioDirectory.stations(from: Data(sample.utf8))
        check("Verzeichnis: Doppelte zusammengefasst (https), Ogg weg", parsed.map(\.id) == ["https://x.y/1"])

        async let found = try? RadioDirectory.search(name: "fun radio")
        async let popular = try? RadioDirectory.popular(country: "DE")
        async let diggi = try? RadioDirectory.search(name: "1live diggi")
        let (hits, top, insecure) = await (found ?? [], popular ?? [], diggi ?? [])
        check("Suche „fun radio“: \(hits.count) Treffer", hits.contains { $0.name.lowercased().contains("fun radio") })
        check("Beliebt in Deutschland: \(top.count)", top.count > 20)

        // Hintergrundgeräusch läuft (lautlos) und muss dem Radio weichen
        let ambient = AmbientPlayer.shared
        if ambient.volume == 0, let sound = AmbientSound.available.first { ambient.play(sound) }
        let ambientRan = ambient.isPlaying
        radio.play(RadioStation.defaults[0])
        check("Geräusch stoppt beim Radiostart (lief: \(ambientRan))", ambientRan && !ambient.isPlaying)
        var time = await wait(12) { radio.state == .playing }
        check(String(format: "Fun Radio läuft nach %.1f s", time), radio.state == .playing)

        print("Lautsprecher: \(outputs.devices.map(\.name)) · Standard: \(outputs.defaultName ?? "–")")
        if let device = outputs.devices.first {
            radio.selectOutput(device.id)
            let before = radio.player.currentTime().seconds
            _ = await wait(2)
            check("Fest auf „\(device.name)“, läuft weiter", radio.state == .playing
                  && radio.player.audioOutputDeviceUniqueID == device.id && radio.player.currentTime().seconds > before + 1)
            radio.checkRoute()
            check("Ton am Mac erkannt, kein AirPlay", AudioOutputs.isPlayingLocally() == true && !radio.isAirPlay)
            radio.chooseDevice(outputs.defaultID ?? device.id)
            check("Standardausgabe angeklickt: folgt dem Mac, hervorgehoben", radio.outputID.isEmpty && radio.state == .playing
                  && radio.selectedDevice(defaultID: outputs.defaultID) == outputs.defaultID)
            let old = radio.player
            radio.willChooseAirPlay() // wie nach dem Öffnen der AirPlay-Auswahl
            radio.chooseDevice(outputs.defaultID ?? device.id)
            time = await wait(12) { radio.state == .playing }
            check(String(format: "Von AirPlay zurück zum Mac: neuer Player läuft nach %.1f s", time),
                  radio.player !== old && radio.state == .playing && radio.player.isMuted)
            radio.outputsChanged(present: [], defaultID: nil)
            check("Lautsprecher getrennt: angehalten, „\(radio.errorMessage ?? "–")“", !radio.isOn && radio.errorMessage != nil)
            radio.selectOutput("")
        }

        if let station = insecure.first(where: { $0.url.scheme == "http" }) {
            radio.play(station)
            time = await wait(12) { radio.state == .playing }
            check(String(format: "Unverschlüsselt („%@“) läuft nach %.1f s", station.name, time), radio.state == .playing)
            radio.outputsChanged(present: outputs.allIDs.union(["neu"]), defaultID: "neu")
            check("Nur Standardgerät gewechselt: läuft weiter", radio.isOn)
            _ = await wait(5) { radio.nowPlaying != nil }
            print("Titel: \(radio.nowPlaying ?? "–")")
        } else {
            print("Kein unverschlüsselter Sender gefunden, nicht geprüft")
        }
        if ambient.volume == 0, let sound = AmbientSound.available.first {
            ambient.play(sound)
            check("Radio stoppt beim Geräuschstart", !radio.isOn && radio.player.currentItem == nil)
            ambient.stop()
        }

        radio.play(RadioStation(name: "Kaputt", url: URL(string: "https://icecast.funradio.fr/gibt-es-nicht")!))
        time = await wait(20) { !radio.isOn }
        check(String(format: "Toter Sender gibt nach %.1f s auf: „%@“", time, radio.errorMessage ?? "–"), radio.errorMessage != nil)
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

/// Misst beim Auf- und Zuklappen, in welchen Abständen der Haupt-Thread Bilder liefern kann.
@MainActor
final class AnimationProbe: NSObject {
    static let shared = AnimationProbe()
    private var link: CADisplayLink?
    private var stamps: [CFTimeInterval] = []

    @objc private func frame(_ link: CADisplayLink) { stamps.append(CACurrentMediaTime()) }

    func run(_ notch: NotchViewModel, focused: Bool) {
        guard let panel = NSApp.windows.first(where: { $0 is NotchPanel }), let view = panel.contentView else { exit(1) }
        let link = view.displayLink(target: self, selector: #selector(frame(_:)))
        link.add(to: .main, forMode: .common)
        self.link = link
        Task {
            try? await Task.sleep(for: .seconds(1))
            for round in 1...6 {
                stamps = []
                notch.isPinned = true
                notch.expandHandler?()
                try? await Task.sleep(for: .seconds(0.6))
                report("Runde \(round) auf")
                if focused { panel.makeKey() }
                try? await Task.sleep(for: .seconds(0.5))
                stamps = []
                let start = CACurrentMediaTime()
                notch.requestCollapse()
                let blocked = (CACurrentMediaTime() - start) * 1000
                try? await Task.sleep(for: .seconds(0.6))
                report("Runde \(round) zu ", extra: String(format: " · Aufruf %.1f ms", blocked))
                try? await Task.sleep(for: .seconds(0.3))
            }
            exit(0)
        }
    }

    private func report(_ name: String, extra: String = "") {
        let gaps = zip(stamps.dropFirst(), stamps).map { ($0 - $1) * 1000 }
        guard let longest = gaps.max(), let typical = gaps.sorted().dropFirst(gaps.count / 2).first else { return }
        let late = gaps.filter { $0 > typical * 1.5 }
        print("\(name): \(stamps.count) Bilder · üblich \(String(format: "%.1f", typical)) ms · längste Lücke \(String(format: "%.1f", longest)) ms · verspätet \(late.count)\(extra)")
    }
}
