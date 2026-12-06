import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Bild-Werkzeuge über ImageIO (läuft im Hintergrund).
enum ImageTools {

    static func convert(_ input: URL, to format: ImageFormat) throws -> URL {
        let source = try open(input)
        let base = input.deletingPathExtension().lastPathComponent
        let output = FileOutput.unique(in: FileOutput.directory(for: input), name: base, ext: fileExtension(format.type))
        let quality: Double? = switch format {
        case .png: nil
        case .jpeg: 0.88
        case .heic: 0.8
        }
        if format == .jpeg, hasTransparency(source), let flat = orientedImage(source).flatMap(flattenedOnWhite) {
            // JPEG kennt keine Transparenz: auf Weiß legen statt schwarzer Flächen
            try write(flat, type: .jpeg, quality: quality, to: output)
        } else {
            try write(source, type: format.type, quality: quality, to: output)
        }
        return output
    }

    static func resize(_ input: URL, preset: ResizePreset) throws -> URL {
        let source = try open(input)
        guard let (w, h) = pixelSize(source) else { throw ToolError("Bildgröße unbekannt") }
        let edge = preset.longEdge(original: max(w, h))
        guard let image = orientedImage(source, maxPixelSize: edge) else { throw ToolError("Bild kann nicht verkleinert werden") }
        let type = writableType(of: source)
        let base = input.deletingPathExtension().lastPathComponent
        let output = FileOutput.unique(in: FileOutput.directory(for: input),
                                       name: "\(base) (\(image.width)×\(image.height))",
                                       ext: fileExtension(type))
        try write(image, type: type, quality: type == .png ? nil : 0.9, to: output)
        return output
    }

    /// Liefert Ausgabe und Größen vorher/nachher.
    static func compress(_ input: URL, level: CompressLevel) throws -> (URL, Int64, Int64) {
        let source = try open(input)
        let sourceType = CGImageSourceGetType(source).flatMap { UTType($0 as String) }
        // JPEG/HEIC bleiben, was sie sind; alles andere wird JPEG (oder HEIC bei Transparenz)
        let target: UTType = if sourceType == .jpeg || sourceType == .heic {
            sourceType!
        } else {
            hasTransparency(source) ? .heic : .jpeg
        }
        let base = input.deletingPathExtension().lastPathComponent
        let output = FileOutput.unique(in: FileOutput.directory(for: input), name: "\(base) (komprimiert)",
                                       ext: fileExtension(target))

        if let limit = level.maxLongEdge, let (w, h) = pixelSize(source), max(w, h) > limit,
           let image = orientedImage(source, maxPixelSize: limit) {
            try write(image, type: target, quality: level.quality, to: output)
        } else {
            try write(source, type: target, quality: level.quality, to: output)
        }
        return (output, FileOutput.size(of: input), FileOutput.size(of: output))
    }

    // MARK: Hilfen (auch für Texterkennung & PDF)

    static func open(_ url: URL) throws -> CGImageSource {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil), CGImageSourceGetCount(source) > 0 else {
            throw ToolError("Bild kann nicht gelesen werden")
        }
        return source
    }

    static func pixelSize(_ source: CGImageSource) -> (Int, Int)? {
        guard let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let w = (props[kCGImagePropertyPixelWidth] as? NSNumber)?.intValue,
              let h = (props[kCGImagePropertyPixelHeight] as? NSNumber)?.intValue else { return nil }
        return (w, h)
    }

    /// Bild in richtiger Ausrichtung, optional verkleinert.
    static func orientedImage(_ source: CGImageSource, maxPixelSize: Int? = nil) -> CGImage? {
        var options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
        ]
        let size = maxPixelSize ?? pixelSize(source).map { max($0.0, $0.1) }
        if let size { options[kCGImageSourceThumbnailMaxPixelSize] = size }
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }

    /// Hat das Bild wirklich durchsichtige Stellen? (PNG-Bildschirmfotos haben z. B. immer
    /// einen Alphakanal, der aber überall deckend ist.) Prüft eine verkleinerte Kopie.
    static func hasTransparency(_ source: CGImageSource) -> Bool {
        guard let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              (props[kCGImagePropertyHasAlpha] as? Bool) == true,
              let image = orientedImage(source, maxPixelSize: 256) else { return false }
        let w = image.width, h = image.height
        var pixels = [UInt8](repeating: 255, count: w * h * 4)
        let drawn: Bool = pixels.withUnsafeMutableBytes { buffer in
            guard let ctx = CGContext(data: buffer.baseAddress, width: w, height: h, bitsPerComponent: 8,
                                      bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            ctx.clear(CGRect(x: 0, y: 0, width: w, height: h))
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        guard drawn else { return true }
        return stride(from: 3, to: pixels.count, by: 4).contains { pixels[$0] < 250 }
    }

    /// Übliche Endung („jpg“ statt „jpeg“)
    static func fileExtension(_ type: UTType) -> String {
        if type == .jpeg { return "jpg" }
        return type.preferredFilenameExtension ?? "png"
    }

    /// Format des Originals, falls ImageIO es schreiben kann (sonst PNG).
    private static func writableType(of source: CGImageSource) -> UTType {
        let writable = Set(CGImageDestinationCopyTypeIdentifiers() as? [String] ?? [])
        if let id = CGImageSourceGetType(source) as String?, writable.contains(id), let type = UTType(id),
           [.png, .jpeg, .heic, .tiff].contains(type) {
            return type
        }
        return .png
    }

    private static func flattenedOnWhite(_ image: CGImage) -> CGImage? {
        let w = image.width, h = image.height
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        return ctx.makeImage()
    }

    private static func destination(_ url: URL, type: UTType) throws -> CGImageDestination {
        guard let dest = CGImageDestinationCreateWithURL(url as CFURL, type.identifier as CFString, 1, nil) else {
            throw ToolError("\(type.preferredFilenameExtension?.uppercased() ?? "Format") kann nicht geschrieben werden")
        }
        return dest
    }

    private static func finalize(_ dest: CGImageDestination, _ url: URL) throws {
        guard CGImageDestinationFinalize(dest) else {
            try? FileManager.default.removeItem(at: url)
            throw ToolError("Bild konnte nicht gespeichert werden")
        }
    }

    /// Schreibt das Bild aus der Quelle (Metadaten inkl. Ausrichtung bleiben erhalten).
    private static func write(_ source: CGImageSource, type: UTType, quality: Double?, to url: URL) throws {
        let dest = try destination(url, type: type)
        var props: [CFString: Any] = [:]
        if let quality { props[kCGImageDestinationLossyCompressionQuality] = quality }
        CGImageDestinationAddImageFromSource(dest, source, 0, props as CFDictionary)
        try finalize(dest, url)
    }

    private static func write(_ image: CGImage, type: UTType, quality: Double?, to url: URL) throws {
        let dest = try destination(url, type: type)
        var props: [CFString: Any] = [:]
        if let quality { props[kCGImageDestinationLossyCompressionQuality] = quality }
        CGImageDestinationAddImage(dest, image, props as CFDictionary)
        try finalize(dest, url)
    }
}
