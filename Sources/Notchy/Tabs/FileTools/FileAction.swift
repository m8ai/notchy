import Foundation
import UniformTypeIdentifiers

/// Grobe Art einer Datei, danach richtet sich, welche Aktionen möglich sind.
enum FileKind {
    case image, pdf, text, other

    static func of(_ url: URL) -> FileKind {
        var isDir: ObjCBool = false
        if FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir), isDir.boolValue { return .other }
        let ext = url.pathExtension.lowercased()
        guard let type = UTType(filenameExtension: ext) else { return .other }
        if type.conforms(to: .pdf) { return .pdf }
        if type.conforms(to: .image) { return .image }
        if type.conforms(to: .text) || type.conforms(to: .rtf) || type.conforms(to: .rtfd)
            || ["docx", "doc", "odt", "webarchive"].contains(ext) { return .text }
        return .other
    }
}

enum FileAction: String, CaseIterable, Identifiable {
    case convert, resize, compress, copyText, makePDF, airDrop, zip
    var id: String { rawValue }

    var title: String {
        switch self {
        case .convert: "Konvertieren"
        case .resize: "Resize"
        case .compress: "Komprimieren"
        case .copyText: "Text kopieren"
        case .makePDF: "PDF erstellen"
        case .airDrop: "AirDrop"
        case .zip: "ZIP"
        }
    }

    var systemImage: String {
        switch self {
        case .convert: "arrow.triangle.2.circlepath"
        case .resize: "arrow.up.left.and.arrow.down.right"
        case .compress: "arrow.down.right.and.arrow.up.left"
        case .copyText: "text.viewfinder"
        case .makePDF: "doc.richtext"
        case .airDrop: "dot.radiowaves.left.and.right"
        case .zip: "doc.zipper"
        }
    }

    /// Wofür die Aktion gedacht ist (Hinweis bei nicht passenden Dateien)
    var accepts: String {
        switch self {
        case .convert, .resize: "Bilder"
        case .compress: "Bilder und PDFs"
        case .copyText: "Bilder, PDFs und Textdokumente"
        case .makePDF: "Bilder und PDFs"
        case .airDrop, .zip: "alle Dateien"
        }
    }

    func accepts(_ kind: FileKind) -> Bool {
        switch self {
        case .convert, .resize: kind == .image
        case .compress, .makePDF: kind == .image || kind == .pdf
        case .copyText: kind == .image || kind == .pdf || kind == .text
        case .airDrop, .zip: true
        }
    }

    /// Aktionen mit Einstellungen zeigen erst eine Auswahl, die anderen laufen sofort.
    var hasOptions: Bool {
        [.convert, .resize, .compress].contains(self)
    }
}

enum ImageFormat: String, CaseIterable, Identifiable {
    case png, jpeg, heic
    var id: String { rawValue }

    var title: String {
        switch self {
        case .png: "PNG"
        case .jpeg: "JPG"
        case .heic: "HEIC"
        }
    }

    var type: UTType {
        switch self {
        case .png: .png
        case .jpeg: .jpeg
        case .heic: .heic
        }
    }
}

enum ResizePreset: String, CaseIterable, Identifiable {
    case half, threeQuarter, px1920, px1280, px800
    var id: String { rawValue }

    var title: String {
        switch self {
        case .half: "50 %"
        case .threeQuarter: "75 %"
        case .px1920: "1920 px"
        case .px1280: "1280 px"
        case .px800: "800 px"
        }
    }

    /// Ziel für die längere Bildseite (nie größer als das Original)
    func longEdge(original: Int) -> Int {
        let target: Int = switch self {
        case .half: original / 2
        case .threeQuarter: original * 3 / 4
        case .px1920: 1920
        case .px1280: 1280
        case .px800: 800
        }
        return max(1, min(target, original))
    }
}

enum CompressLevel: String, CaseIterable, Identifiable {
    case light, medium, strong
    var id: String { rawValue }

    var title: String {
        switch self {
        case .light: "Leicht"
        case .medium: "Mittel"
        case .strong: "Stark"
        }
    }

    var quality: Double {
        switch self {
        case .light: 0.75
        case .medium: 0.55
        case .strong: 0.35
        }
    }

    /// „Stark“ verkleinert zusätzlich sehr große Bilder
    var maxLongEdge: Int? { self == .strong ? 2560 : nil }
}

/// Aktionen für abgelegten Text oder Link
enum TextAction: String, CaseIterable, Identifiable {
    case later, copy, open, airDrop
    var id: String { rawValue }

    var title: String {
        switch self {
        case .later: "In Later speichern"
        case .copy: "Kopieren"
        case .open: "Im Browser öffnen"
        case .airDrop: "AirDrop"
        }
    }

    var systemImage: String {
        switch self {
        case .later: "bookmark"
        case .copy: "doc.on.doc"
        case .open: "safari"
        case .airDrop: "dot.radiowaves.left.and.right"
        }
    }

    /// Nur für Links sinnvoll
    var needsLink: Bool { self == .open }
}
