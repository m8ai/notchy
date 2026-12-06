import AppKit

/// Versteckte Startoptionen zum Testen ohne Mausbedienung:
///   --pin-open                     Notch angeheftet offen starten
///   --open-editor <bild.png>       Bild direkt im Screenshot-Editor öffnen
///   --editor-selftest <in> <out>   Markierungen zeichnen, zuschneiden, als PNG sichern, beenden
///   --timer <dauer>                Timer starten, z. B. „8s“, „7:30“, „5“
///   --parse-durations <a> <b> …    Eingaben wie „7:30“ auswerten, ausgeben, beenden
///   --stage <dateien …>            Dateien im File-Tools-Tab ablegen (ohne Aktion)
///   --filetool <aktion> <dateien …> File-Tools-Aktion ausführen, Ergebnis ausgeben, beenden
///                                  Aktionen: convert, resize, compress, copyText, makePDF, zip
///                                  (Optionen z. B. `-fileToolsConvertFormat heic -fileToolsResizePreset half`)
@MainActor
enum DebugHooks {
    static func run() {
        let args = CommandLine.arguments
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
        if let i = args.firstIndex(of: "--stage") {
            FileToolsModel.shared.add(args[(i + 1)...].filter { !$0.hasPrefix("-") }.map { URL(fileURLWithPath: $0) })
        }
        if let i = args.firstIndex(of: "--filetool"), i + 1 < args.count, let action = FileAction(rawValue: args[i + 1]) {
            fileToolTest(action, args[(i + 2)...].filter { !$0.hasPrefix("-") }.map { URL(fileURLWithPath: $0) })
        }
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
        let w = CGFloat(doc.image.width), h = CGFloat(doc.image.height)
        doc.color = .red
        doc.add(doc.makeAnnotation(.arrow(from: CGPoint(x: w * 0.2, y: h * 0.7), to: CGPoint(x: w * 0.45, y: h * 0.4))))
        doc.color = .yellow
        doc.add(doc.makeAnnotation(.rectangle(CGRect(x: w * 0.5, y: h * 0.3, width: w * 0.3, height: h * 0.3))))
        doc.color = .green
        doc.strokeSize = .large
        doc.add(doc.makeAnnotation(.pen((0..<40).map { CGPoint(x: w * 0.15 + CGFloat($0) * w * 0.015, y: h * 0.25 + sin(CGFloat($0) / 4) * h * 0.05) })))
        doc.color = .white
        doc.add(doc.makeAnnotation(.text(at: CGPoint(x: w * 0.52, y: h * 0.65), "Notchy Selbsttest")))
        doc.crop(to: CGRect(x: w * 0.1, y: h * 0.15, width: w * 0.8, height: h * 0.7))
        guard let png = doc.renderPNG() else {
            NSLog("Notchy-Selbsttest: Rendern fehlgeschlagen")
            exit(2)
        }
        try? png.write(to: output)
        exit(0)
    }
}
