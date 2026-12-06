import AppKit
import ImageIO
import PDFKit
import Vision

/// Texterkennung, PDF und ZIP – alles mit Bordmitteln (Vision, PDFKit, ditto).
enum DocumentTools {

    // MARK: Text

    static func extractText(from urls: [URL]) throws -> String {
        let parts = try urls.map { url -> String in
            switch FileKind.of(url) {
            case .image:
                guard let image = ImageTools.orientedImage(try ImageTools.open(url)) else { return "" }
                return try recognizeText(in: image)
            case .pdf:
                return try pdfText(url)
            case .text:
                return try documentText(url)
            case .other:
                return ""
            }
        }
        return parts
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: "\n\n")
    }

    /// Texterkennung (OCR) über Vision, Deutsch und Englisch.
    static func recognizeText(in image: CGImage) throws -> String {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true
        request.recognitionLanguages = ["de-DE", "en-US"]
        try VNImageRequestHandler(cgImage: image, options: [:]).perform([request])
        return (request.results ?? [])
            .compactMap { $0.topCandidates(1).first?.string }
            .joined(separator: "\n")
    }

    /// Eingebetteter Text; bei gescannten PDFs ohne Text per Texterkennung.
    private static func pdfText(_ url: URL) throws -> String {
        guard let doc = PDFDocument(url: url) else { throw ToolError("PDF kann nicht gelesen werden") }
        let embedded = doc.string ?? ""
        if !embedded.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return embedded }

        var pages: [String] = []
        for index in 0..<min(doc.pageCount, 50) {
            guard let page = doc.page(at: index) else { continue }
            let bounds = page.bounds(for: .mediaBox)
            let scale = min(3, 2400 / max(bounds.width, bounds.height, 1))
            let thumb = page.thumbnail(of: CGSize(width: bounds.width * scale, height: bounds.height * scale), for: .mediaBox)
            if let cg = thumb.cgImage(forProposedRect: nil, context: nil, hints: nil) {
                pages.append(try recognizeText(in: cg))
            }
        }
        return pages.joined(separator: "\n\n")
    }

    /// Text-, RTF-, Word- und ähnliche Dokumente.
    private static func documentText(_ url: URL) throws -> String {
        if let attributed = try? NSAttributedString(url: url, options: [:], documentAttributes: nil) {
            return attributed.string
        }
        return try String(contentsOf: url, encoding: .utf8)
    }

    // MARK: PDF

    /// Fügt Bilder (je eine A4-Seite) und PDFs in Reihenfolge zu einem PDF zusammen.
    static func makePDF(from urls: [URL]) throws -> URL {
        let doc = PDFDocument()
        for url in urls {
            switch FileKind.of(url) {
            case .pdf:
                guard let source = PDFDocument(url: url) else { throw ToolError("\(url.lastPathComponent) kann nicht gelesen werden") }
                for index in 0..<source.pageCount {
                    if let page = source.page(at: index)?.copy() as? PDFPage {
                        doc.insert(page, at: doc.pageCount)
                    }
                }
            case .image:
                guard let cg = ImageTools.orientedImage(try ImageTools.open(url)) else { continue }
                let image = NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
                let landscape = cg.width > cg.height
                let a4 = landscape ? CGRect(x: 0, y: 0, width: 842, height: 595) : CGRect(x: 0, y: 0, width: 595, height: 842)
                let options: [PDFPage.ImageInitializationOption: Any] = [
                    .mediaBox: NSValue(rect: a4),
                    .compressionQuality: 0.85,
                    .upscaleIfSmaller: false,
                ]
                if let page = PDFPage(image: image, options: options) {
                    doc.insert(page, at: doc.pageCount)
                }
            default:
                continue
            }
        }
        guard doc.pageCount > 0, let first = urls.first else { throw ToolError("Keine Seiten erzeugt") }
        let name = urls.count == 1 ? first.deletingPathExtension().lastPathComponent : "Zusammengefügt"
        let output = FileOutput.unique(in: FileOutput.directory(for: first), name: name, ext: "pdf")
        guard doc.write(to: output) else { throw ToolError("PDF konnte nicht gespeichert werden") }
        return output
    }

    /// Bilder im PDF als JPEG in Bildschirmauflösung speichern.
    static func compressPDF(_ input: URL) throws -> (URL, Int64, Int64) {
        guard let doc = PDFDocument(url: input) else { throw ToolError("PDF kann nicht gelesen werden") }
        let base = input.deletingPathExtension().lastPathComponent
        let output = FileOutput.unique(in: FileOutput.directory(for: input), name: "\(base) (komprimiert)", ext: "pdf")
        let options: [PDFDocumentWriteOption: Any] = [
            .saveImagesAsJPEGOption: true,
            .optimizeImagesForScreenOption: true,
        ]
        guard doc.write(to: output, withOptions: options) else { throw ToolError("PDF konnte nicht gespeichert werden") }
        return (output, FileOutput.size(of: input), FileOutput.size(of: output))
    }

    // MARK: ZIP

    /// Wie „Komprimieren“ im Finder: eine Datei → „Name.zip“, mehrere → „Archiv.zip“.
    static func zip(_ urls: [URL]) throws -> URL {
        guard let first = urls.first else { throw ToolError("Keine Dateien") }
        let fm = FileManager.default
        let directory = FileOutput.directory(for: first)

        if urls.count == 1 {
            let output = FileOutput.unique(in: directory, name: first.lastPathComponent, ext: "zip")
            try ditto(["-c", "-k", "--sequesterRsrc", "--keepParent", first.path, output.path])
            return output
        }

        // Mehrere Dateien: in einen temporären Ordner klonen (APFS: kostet keinen Platz)
        let staging = fm.temporaryDirectory.appendingPathComponent("Notchy-ZIP-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: staging, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: staging) }
        for url in urls {
            let ext = url.pathExtension
            let name = url.deletingPathExtension().lastPathComponent
            let target = FileOutput.unique(in: staging, name: name, ext: ext)
            try fm.copyItem(at: url, to: target)
        }
        let output = FileOutput.unique(in: directory, name: "Archiv", ext: "zip")
        try ditto(["-c", "-k", "--sequesterRsrc", staging.path, output.path])
        return output
    }

    private static func ditto(_ arguments: [String]) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        process.arguments = arguments
        let errors = Pipe()
        process.standardError = errors
        try process.run()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            let message = String(decoding: errors.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
            throw ToolError(message.isEmpty ? "ZIP fehlgeschlagen" : message)
        }
    }
}
