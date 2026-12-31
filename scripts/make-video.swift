// Regie für das Notchy-Vorstellungsvideo. Aufruf über scripts/make-video.sh, nicht direkt.
//   make-video <dry|record> <icon.png> <ausgabe.mp4> <arbeitsordner>
//
// Legt einen eigenen Hintergrund über den Bildschirm (über der Menüleiste, unter dem
// Notchy-Panel), zeigt Titel und Untertitel, steuert die Maus per CGEvent und startet einen
// echten Datei-Drag. Notchy muss mit --calendar-demo --later-demo laufen, Later-Tab gewählt.
// „dry“ nimmt nicht auf, sondern legt Screenshots der Szenen in den Arbeitsordner.
// Am Ende wird der gestartete Timer wieder abgebrochen (auch seine geplante Mitteilung).
//
// Die Klickpunkte sind für das MacBook Air 13" (1710 × 1112 pt) und die aktuelle Oberfläche
// gemessen, relativ zur Bildschirmmitte. Ändert sich das Layout, mit „dry“ prüfen und anpassen.
import AppKit
import AVFoundation
import SwiftUI

let args = CommandLine.arguments
let mode = args[1]
let iconPath = args[2]
let outPath = args[3]
let workDir = args[4]
let dry = mode == "dry"
let rawPath = workDir + "/raw.mov"

let screen = NSScreen.screens.first { $0.safeAreaInsets.top > 0 } ?? NSScreen.main!
let H = screen.frame.height
let cx = (screen.frame.width / 2).rounded()
/// Aufnahmebereich 16:9 (oben links, Punkte) → 2048 × 1152 Pixel, exportiert als 1080p
let region = CGRect(x: cx - 512, y: 0, width: 1024, height: 576)

// MARK: Positionen (oben links, Punkte, relativ zur Bildschirmmitte)
func at(_ dx: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: cx + dx, y: y) }
let NOTCH = at(0, 14)
/// Tab-Symbole links vom aktiven Tab (deren Position hängt nicht vom aktiven Tab ab)
func TAB(_ i: Int) -> CGPoint { at([-257, -221.5, -185, -149, -113, -78, -41, -5.5][i], 58.5) }
let LATER_ROW2 = at(50, 219)
let LATER_TAG = at(-18.5, 131)           // Tag-Chip „#notchy“ der Later-Beispieldaten
let TIMER_25 = at(-64, 225)
let TIMER_START = at(229, 259.5)
let CAL_JOIN_ROW = at(145, 243)          // Termin mit Beitreten-Knopf in der Liste
let FILE_ICON = at(407, 420)
let DROP = at(0, 230)
let REST = at(300, 545)                  // Ruheposition der Maus, abseits der Untertitel
let TIMER_TAB_AFTER_QT = at(44, 58.5)    // Timer-Symbol, wenn Quick Tools aktiv ist
let TIMER_CANCEL = at(134, 223)

/// Tag in der Monatsübersicht: ein Tag mit Beispieltermin im aktuellen Monat
let CAL_DAY: CGPoint = {
    var cal = Calendar(identifier: .gregorian)
    cal.firstWeekday = 2
    cal.minimumDaysInFirstWeek = 4
    let today = cal.startOfDay(for: Date())
    let monthStart = cal.dateInterval(of: .month, for: today)!.start
    let gridStart = cal.dateInterval(of: .weekOfYear, for: monthStart)!.start
    let day = [12, 3, 1, -2, -5].lazy
        .compactMap { cal.date(byAdding: .day, value: $0, to: today) }
        .first { cal.isDate($0, equalTo: today, toGranularity: .month) } ?? today
    let index = cal.dateComponents([.day], from: gridStart, to: day).day!
    return at(-235 + 30.25 * CGFloat(index % 7), 139 + 27 * CGFloat(index / 7))
}()

// MARK: Beispielbild

func makeBeachImage(_ url: URL) {
    let w = 1600, h = 1067
    let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                        space: CGColorSpace(name: CGColorSpace.sRGB)!,
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    func c(_ hex: UInt32, _ a: CGFloat = 1) -> CGColor {
        CGColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
                blue: CGFloat(hex & 0xFF) / 255, alpha: a)
    }
    let sky = CGGradient(colorsSpace: nil, colors: [c(0x2B1B5A), c(0xC2477B), c(0xFF9A5A)] as CFArray,
                         locations: [0, 0.55, 1])!
    ctx.drawLinearGradient(sky, start: CGPoint(x: 0, y: h), end: CGPoint(x: 0, y: 420), options: [])
    ctx.setFillColor(c(0xFFD27A))
    ctx.fillEllipse(in: CGRect(x: 980, y: 380, width: 260, height: 260))
    let sea = CGGradient(colorsSpace: nil, colors: [c(0x2A5D9F), c(0x15325E)] as CFArray, locations: [0, 1])!
    ctx.saveGState()
    ctx.clip(to: CGRect(x: 0, y: 200, width: w, height: 300))
    ctx.drawLinearGradient(sea, start: at(-855, 500), end: at(-855, 200), options: [])
    ctx.restoreGState()
    ctx.setFillColor(c(0xFFC37A, 0.55))
    for i in 0..<9 {
        ctx.fill(CGRect(x: 1010 + (i % 2) * 30, y: 470 - i * 30, width: 200 - i * 14, height: 7))
    }
    let sand = CGGradient(colorsSpace: nil, colors: [c(0xE8C28E), c(0xC99A62)] as CFArray, locations: [0, 1])!
    ctx.saveGState()
    ctx.clip(to: CGRect(x: 0, y: 0, width: w, height: 200))
    ctx.drawLinearGradient(sand, start: at(-855, 200), end: at(-855, 0), options: [])
    ctx.restoreGState()
    let rep = NSBitmapImageRep(cgImage: ctx.makeImage()!)
    try! rep.representation(using: .jpeg, properties: [.compressionFactor: 0.85])!.write(to: url)
}

let beachURL = URL(fileURLWithPath: workDir).appendingPathComponent("Strand.jpg")
makeBeachImage(beachURL)

// MARK: Hintergrund

final class Stage: ObservableObject {
    @Published var showTitle = false
    @Published var caption: String?
    @Published var subcaption: String?
}
let stage = Stage()

struct Backdrop: View {
    @ObservedObject var stage: Stage
    let icon: NSImage
    let regionCenterX: CGFloat
    let height: CGFloat

    var body: some View {
        ZStack(alignment: .topLeading) {
            LinearGradient(colors: [Color(hex: 0x0A0F24), Color(hex: 0x1A1640), Color(hex: 0x0B2A44)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
            Circle().fill(Color(hex: 0x8A5CF6).opacity(0.35)).frame(width: 520).blur(radius: 140)
                .position(x: regionCenterX - 360, y: 470)
            Circle().fill(Color(hex: 0x2EC4F0).opacity(0.28)).frame(width: 480).blur(radius: 140)
                .position(x: regionCenterX + 380, y: 300)
            Circle().fill(Color(hex: 0x4F7CF7).opacity(0.25)).frame(width: 600).blur(radius: 160)
                .position(x: regionCenterX, y: 620)

            // Titelkarte
            VStack(spacing: 14) {
                Image(nsImage: icon).resizable().frame(width: 112, height: 112)
                    .shadow(color: .black.opacity(0.4), radius: 18, y: 8)
                Text("Notchy")
                    .font(.system(size: 46, weight: .bold, design: .rounded))
                Text("Everything you need, right at the notch.")
                    .font(.system(size: 21, weight: .medium, design: .rounded))
                    .foregroundStyle(.white.opacity(0.75))
            }
            .foregroundStyle(.white)
            .opacity(stage.showTitle ? 1 : 0)
            .scaleEffect(stage.showTitle ? 1 : 0.96)
            .position(x: regionCenterX, y: 300)

            // Untertitel
            VStack(spacing: 6) {
                if let caption = stage.caption {
                    Text(caption)
                        .font(.system(size: 24, weight: .semibold, design: .rounded))
                        .foregroundStyle(.white)
                        .id("c" + caption)
                        .transition(.opacity.combined(with: .offset(y: 6)))
                }
                if let sub = stage.subcaption {
                    Text(sub)
                        .font(.system(size: 16, weight: .medium, design: .rounded))
                        .foregroundStyle(.white.opacity(0.7))
                        .id("s" + sub)
                        .transition(.opacity)
                }
            }
            .multilineTextAlignment(.center)
            .frame(width: 760)
            .position(x: regionCenterX, y: 470)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .ignoresSafeArea()
    }
}

extension Color {
    init(hex: UInt32) {
        self.init(.sRGB, red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255)
    }
}

/// „Datei auf dem Schreibtisch“: echtes Ziehen mit NSDraggingSession
final class FileDragView: NSView, NSDraggingSource {
    let url: URL
    let thumb: NSImage
    var dragging = false

    init(frame: NSRect, url: URL) {
        self.url = url
        thumb = NSImage(contentsOf: url)!
        super.init(frame: frame)
        wantsLayer = true
    }
    required init?(coder: NSCoder) { fatalError() }

    private var thumbRect: NSRect {
        let w: CGFloat = 76, h: CGFloat = 51
        return NSRect(x: (bounds.width - w) / 2, y: bounds.height - h - 6, width: w, height: h)
    }

    override func draw(_ dirtyRect: NSRect) {
        let r = thumbRect
        NSGraphicsContext.current?.saveGraphicsState()
        let shadow = NSShadow()
        shadow.shadowBlurRadius = 6
        shadow.shadowOffset = NSSize(width: 0, height: -2)
        shadow.shadowColor = NSColor.black.withAlphaComponent(0.5)
        shadow.set()
        NSColor.white.setFill()
        NSBezierPath(rect: r.insetBy(dx: -3, dy: -3)).fill()
        NSGraphicsContext.current?.restoreGraphicsState()
        thumb.draw(in: r)
        let style = NSMutableParagraphStyle()
        style.alignment = .center
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 12, weight: .medium),
            .foregroundColor: NSColor.white,
            .paragraphStyle: style,
        ]
        ("Strand.jpg" as NSString).draw(in: NSRect(x: 0, y: 4, width: bounds.width, height: 18), withAttributes: attrs)
    }

    override func mouseDown(with event: NSEvent) { dragging = false }

    override func mouseDragged(with event: NSEvent) {
        guard !dragging else { return }
        dragging = true
        let item = NSDraggingItem(pasteboardWriter: url as NSURL)
        let image = NSImage(size: thumbRect.size)
        image.lockFocus()
        thumb.draw(in: NSRect(origin: .zero, size: thumbRect.size))
        image.unlockFocus()
        item.setDraggingFrame(thumbRect, contents: image)
        beginDraggingSession(with: [item], event: event, source: self)
    }

    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        .copy
    }
}

// MARK: Fenster

let app = NSApplication.shared
app.setActivationPolicy(.accessory)

let window = NSWindow(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false, screen: screen)
window.level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 2) // über Menüleiste/Statusleiste, unter Notchy (+3)
window.backgroundColor = .black
window.isOpaque = true
window.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
window.ignoresMouseEvents = false
window.hasShadow = false

let container = NSView(frame: NSRect(origin: .zero, size: screen.frame.size))
let hosting = NSHostingView(rootView: Backdrop(stage: stage, icon: NSImage(contentsOfFile: iconPath)!,
                                               regionCenterX: region.midX, height: H))
hosting.frame = container.bounds
hosting.autoresizingMask = [.width, .height]
container.addSubview(hosting)
let fileSize = NSSize(width: 110, height: 86)
let fileView = FileDragView(frame: NSRect(x: FILE_ICON.x - fileSize.width / 2,
                                          y: H - FILE_ICON.y - fileSize.height / 2,
                                          width: fileSize.width, height: fileSize.height), url: beachURL)
fileView.alphaValue = 0
container.addSubview(fileView)
window.contentView = container
window.setFrame(screen.frame, display: true)
window.orderFrontRegardless()

// MARK: Maus

var cursor = REST
var buttonDown = false
let src = CGEventSource(stateID: .hidSystemState)

func post(_ type: CGEventType, _ p: CGPoint) {
    CGEvent(mouseEventSource: src, mouseType: type, mouseCursorPosition: p, mouseButton: .left)?.post(tap: .cghidEventTap)
}

func wait(_ s: Double) { usleep(UInt32(s * 1_000_000)) }

func move(_ to: CGPoint, _ duration: Double = 0.8) {
    let from = cursor
    let steps = max(1, Int(duration * 90))
    for i in 1...steps {
        var t = Double(i) / Double(steps)
        t = t < 0.5 ? 4 * t * t * t : 1 - pow(-2 * t + 2, 3) / 2 // ease in-out
        let p = CGPoint(x: from.x + (to.x - from.x) * t, y: from.y + (to.y - from.y) * t)
        post(buttonDown ? .leftMouseDragged : .mouseMoved, p)
        usleep(UInt32(duration / Double(steps) * 1_000_000))
    }
    cursor = to
}

func click(_ point: CGPoint, travel: Double = 0.6) {
    move(point, travel)
    wait(0.12)
    post(.leftMouseDown, point); usleep(90_000)
    post(.leftMouseUp, point)
}

func ui(_ animation: Animation = .easeInOut(duration: 0.45), _ change: @escaping () -> Void) {
    DispatchQueue.main.async { withAnimation(animation) { change() } }
}

func caption(_ text: String?, _ sub: String? = nil) {
    ui { stage.caption = text; stage.subcaption = sub }
}

// MARK: Schutz: Nichts aufnehmen, was nicht hinter dem eigenen Hintergrund liegt

var recorder: Process?

/// Liegt der eigene Hintergrund sichtbar auf dem aktiven Schreibtisch? (Nicht der Fall z. B.,
/// wenn eine App im Vollbild läuft oder der Schreibtisch gewechselt wurde.)
func backdropVisible() -> Bool {
    let number = DispatchQueue.main.sync { window.windowNumber }
    let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
    return list.contains { ($0[kCGWindowNumber as String] as? Int) == number }
}

/// Bricht ab und verwirft eine laufende Aufnahme, falls der Hintergrund nicht sichtbar ist
func ensureBackdrop() {
    guard !backdropVisible() else { return }
    if let recorder, recorder.isRunning {
        recorder.interrupt() // screencapture verwirft die Aufnahme beim Abbruch
        recorder.waitUntilExit()
    }
    try? FileManager.default.removeItem(atPath: rawPath)
    let message = "Abgebrochen: Der Hintergrund ist nicht sichtbar (Vollbild-App oder anderer Schreibtisch?).\n"
        + "Es wurde nichts gespeichert. Falls der Demo-Timer schon lief: in Notchy im Timer-Tab abbrechen.\n"
    FileHandle.standardError.write(Data(message.utf8))
    exit(2)
}

func shot(_ name: String) {
    guard dry else { return }
    ensureBackdrop()
    let p = Process()
    p.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
    p.arguments = ["-x", "-C", "-R", "\(Int(region.minX)),\(Int(region.minY)),\(Int(region.width)),\(Int(region.height))",
                   workDir + "/dry-\(name).png"]
    try? p.run(); p.waitUntilExit()
}

var marks: [String] = []
var recordStart = Date()
func mark(_ name: String) { ensureBackdrop(); marks.append(String(format: "%.2f %@", Date().timeIntervalSince(recordStart), name)) }

/// Timer abbrechen (entfernt auch die geplante Mitteilung), Notch zuklappen
func cleanupTimer() {
    guard backdropVisible() else {
        FileHandle.standardError.write(Data("Hintergrund nicht sichtbar – Timer bitte in Notchy selbst abbrechen.\n".utf8))
        return
    }
    caption(nil)
    move(NOTCH, 0.6)
    wait(1.2)
    click(TIMER_TAB_AFTER_QT, travel: 0.4)
    wait(1.0)
    click(TIMER_CANCEL, travel: 0.4)
    wait(0.8)
    let p = Process()
    p.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
    p.arguments = ["-x", "-R", "\(Int(region.minX)),\(Int(region.minY)),\(Int(region.width)),\(Int(region.height))",
                   workDir + "/cleanup-\(mode).png"]
    try? p.run(); p.waitUntilExit()
    move(REST, 0.6)
    wait(0.8)
}

/// Ruhigen Anfang abschneiden und als MP4 (1080p, H.264) speichern
func export(from: String, to: String, start: Double) {
    try? FileManager.default.removeItem(atPath: to)
    let asset = AVURLAsset(url: URL(fileURLWithPath: from))
    guard let session = AVAssetExportSession(asset: asset, presetName: AVAssetExportPreset1920x1080) else { return }
    session.shouldOptimizeForNetworkUse = true
    session.timeRange = CMTimeRange(start: CMTime(seconds: start, preferredTimescale: 600), duration: .positiveInfinity)
    let done = DispatchSemaphore(value: 0)
    Task {
        do {
            try await session.export(to: URL(fileURLWithPath: to), as: .mp4)
            print("✓ \(to)")
        } catch {
            print("Export fehlgeschlagen: \(error.localizedDescription)")
        }
        done.signal()
    }
    done.wait()
}

// MARK: Ablauf

Thread {
    // Warten, bis der Hintergrund wirklich sichtbar ist – erst dann Maus bewegen und aufnehmen
    for _ in 0..<30 where !backdropVisible() { wait(0.1) }
    ensureBackdrop()
    wait(0.5)
    post(.mouseMoved, REST)
    cursor = REST

    if !dry {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        // Feste Länge: Bei einem Abbruch (SIGINT) verwirft screencapture die Aufnahme
        p.arguments = ["-v", "-C", "-x", "-V", "57",
                       "-R", "\(Int(region.minX)),\(Int(region.minY)),\(Int(region.width)),\(Int(region.height))", rawPath]
        try! p.run()
        recorder = p
    }
    recordStart = Date()
    wait(1.5)

    // Intro
    mark("intro")
    ui(.easeOut(duration: 0.8)) { stage.showTitle = true }
    wait(3.6)
    shot("01-intro")
    ui(.easeIn(duration: 0.5)) { stage.showTitle = false }
    wait(0.5)
    caption("Lebt im Notch deines MacBooks", "Termine kündigen sich schon im zugeklappten Notch an")
    wait(2.6)

    // Aufklappen + Later
    mark("later")
    caption("Maus an den Notch – Notchy klappt auf")
    move(at(0, 120), 0.9)
    move(NOTCH, 0.5)
    wait(1.0)
    caption("Later", "Links, Notizen und Ideen merken – mit #Tags und Suche")
    move(LATER_ROW2, 0.7)
    wait(1.3)
    click(LATER_TAG, travel: 0.6)
    wait(1.6)
    shot("02-later")
    click(LATER_TAG, travel: 0.2)
    wait(0.7)

    // Timer
    mark("timer")
    caption("Timer", "Läuft im zugeklappten Notch weiter")
    click(TAB(6), travel: 0.7)
    wait(0.9)
    click(TIMER_25, travel: 0.6)
    wait(0.5)
    click(TIMER_START, travel: 0.6)
    wait(1.1)
    shot("03-timer")
    move(at(250, 545), 0.8)
    wait(2.6)
    shot("04-collapsed")

    // Kalender
    mark("calendar")
    caption("Kalender", "Monatsübersicht mit Kalenderwochen, Beitreten-Knopf für Meetings")
    move(NOTCH, 0.8)
    wait(0.8)
    click(TAB(3), travel: 0.5)
    wait(1.2)
    move(CAL_JOIN_ROW, 0.7)
    wait(1.2)
    click(CAL_DAY, travel: 0.7)
    wait(1.5)
    shot("05-calendar")
    click(CAL_DAY, travel: 0.2)
    wait(0.6)
    move(at(330, 545), 0.8)
    wait(1.0)

    // Quick Tools per Drag
    mark("quicktools")
    caption("Quick Tools", "Dateien, Text oder Links einfach auf den Notch ziehen")
    DispatchQueue.main.async { NSAnimationContext.runAnimationGroup { $0.duration = 0.4; fileView.animator().alphaValue = 1 } }
    wait(0.9)
    move(FILE_ICON, 0.7)
    wait(0.2)
    post(.leftMouseDown, FILE_ICON)
    buttonDown = true
    wait(0.25)
    move(CGPoint(x: FILE_ICON.x - 6, y: FILE_ICON.y - 6), 0.15)
    move(at(45, 40), 1.2)
    move(at(5, 18), 0.3)
    wait(0.9)
    move(DROP, 0.5)
    wait(0.5)
    shot("06-drop")
    post(.leftMouseUp, DROP)
    buttonDown = false
    DispatchQueue.main.async { fileView.alphaValue = 0 }
    wait(1.0)
    caption("Quick Tools", "Konvertieren, verkleinern, komprimieren, Text erkennen, PDF, AirDrop")
    move(at(-155, 250), 0.7)
    move(at(155, 250), 1.4)
    wait(0.8)
    shot("07-tools")

    // Outro
    mark("outro")
    caption(nil)
    move(at(0, 540), 0.9)
    wait(0.6)
    ui(.easeOut(duration: 0.8)) { stage.showTitle = true }
    wait(4.0)
    shot("08-outro")
    mark("end")
    if let recorder {
        // Bis zum Ende der festen Aufnahmelänge weiter prüfen
        while recorder.isRunning { ensureBackdrop(); wait(0.5) }
    }
    cleanupTimer()
    if !dry { export(from: rawPath, to: outPath, start: 1.0) }
    try? marks.joined(separator: "\n").write(toFile: workDir + "/marks-\(mode).txt", atomically: true, encoding: .utf8)
    DispatchQueue.main.async { app.terminate(nil) }
}.start()

app.run()
