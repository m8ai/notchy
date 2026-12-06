import AVFoundation
import Foundation
import ImageIO
import UniformTypeIdentifiers

enum ConversionError: LocalizedError {
    case unreadable
    case cannotWrite(String)
    case toolMissing(ExternalTool)
    case unsupportedVideo
    case failed(String)

    var errorDescription: String? {
        switch self {
        case .unreadable: "Datei kann nicht gelesen werden"
        case let .cannotWrite(format): "\(format) kann nicht geschrieben werden"
        case let .toolMissing(tool): "\(tool.rawValue) fehlt – Terminal: \(tool.installHint)"
        case .unsupportedVideo: "Format wird von macOS nicht unterstützt – mit ffmpeg geht es (brew install ffmpeg)"
        case let .failed(message): message
        }
    }
}

/// Die eigentlichen Umwandlungen. Bilder über ImageIO, Video/Audio über AVFoundation;
/// nur WebP, MP3 und von macOS nicht lesbare Videoformate über externe Werkzeuge.
enum Converter {

    // MARK: Ziel-Datei

    /// Gleicher Ordner wie das Original (sonst Downloads), ohne etwas zu überschreiben.
    static func outputURL(for input: URL, fileExtension ext: String) -> URL {
        let fm = FileManager.default
        var directory = input.deletingLastPathComponent()
        if !fm.isWritableFile(atPath: directory.path) {
            directory = fm.urls(for: .downloadsDirectory, in: .userDomainMask)[0]
        }
        let base = input.deletingPathExtension().lastPathComponent
        var candidate = directory.appendingPathComponent(base).appendingPathExtension(ext)
        var counter = 1
        while fm.fileExists(atPath: candidate.path) {
            let suffix = counter == 1 ? " (konvertiert)" : " (konvertiert \(counter))"
            candidate = directory.appendingPathComponent(base + suffix).appendingPathExtension(ext)
            counter += 1
        }
        return candidate
    }

    // MARK: Bilder

    static func convertImage(_ input: URL, to format: ImageFormat, output: URL) async throws {
        try await Task.detached(priority: .userInitiated) {
            guard let source = CGImageSourceCreateWithURL(input as CFURL, nil),
                  CGImageSourceGetCount(source) > 0 else { throw ConversionError.unreadable }

            switch format {
            case .png:
                try writeImage(source, type: .png, quality: nil, to: output)
            case .jpeg:
                try writeImage(source, type: .jpeg, quality: 0.88, to: output)
            case .heic:
                try writeImage(source, type: .heic, quality: 0.8, to: output)
            case .webp:
                guard ExternalTool.cwebp.isAvailable else { throw ConversionError.toolMissing(.cwebp) }
                // Erst verlustfrei nach PNG (liest auch HEIC & Co.), dann mit cwebp nach WebP
                let temp = FileManager.default.temporaryDirectory
                    .appendingPathComponent(UUID().uuidString).appendingPathExtension("png")
                defer { try? FileManager.default.removeItem(at: temp) }
                try writeImage(source, type: .png, quality: nil, to: temp)
                try await runTool(.cwebp, ["-quiet", "-q", "85", "-metadata", "icc", temp.path, "-o", output.path])
            }
        }.value
    }

    private static func writeImage(_ source: CGImageSource, type: UTType, quality: Double?, to url: URL) throws {
        guard let destination = CGImageDestinationCreateWithURL(url as CFURL, type.identifier as CFString, 1, nil) else {
            throw ConversionError.cannotWrite(type.preferredFilenameExtension?.uppercased() ?? type.identifier)
        }
        var props: [CFString: Any] = [:]
        if let quality { props[kCGImageDestinationLossyCompressionQuality] = quality }

        if type == .jpeg, let flattened = flattenedOnWhite(source) {
            // JPEG kennt keine Transparenz: auf Weiß legen statt schwarzer Flächen
            CGImageDestinationAddImage(destination, flattened, props as CFDictionary)
        } else {
            // übernimmt Metadaten inkl. Ausrichtung
            CGImageDestinationAddImageFromSource(destination, source, 0, props as CFDictionary)
        }
        guard CGImageDestinationFinalize(destination) else {
            try? FileManager.default.removeItem(at: url)
            throw ConversionError.failed("Bild konnte nicht geschrieben werden")
        }
    }

    /// Liefert nur dann ein Bild, wenn das Original Transparenz hat.
    private static func flattenedOnWhite(_ source: CGImageSource) -> CGImage? {
        guard let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { return nil }
        switch image.alphaInfo {
        case .none, .noneSkipFirst, .noneSkipLast: return nil
        default: break
        }
        // in richtiger Ausrichtung und voller Größe
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: max(image.width, image.height),
        ]
        let oriented = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) ?? image
        let w = oriented.width, h = oriented.height
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: oriented.colorSpace ?? CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
        ctx.draw(oriented, in: CGRect(x: 0, y: 0, width: w, height: h))
        return ctx.makeImage()
    }

    // MARK: Video

    static func convertVideo(_ input: URL, output: URL, progress: @escaping @Sendable (Double?) -> Void) async throws {
        let asset = AVURLAsset(url: input)
        let exportable = (try? await asset.load(.isExportable)) ?? false
        if exportable,
           let session = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetHighestQuality),
           session.supportedFileTypes.contains(.mp4) {
            session.outputURL = output
            session.outputFileType = .mp4
            session.shouldOptimizeForNetworkUse = true
            try await runExport(session, progress: progress)
        } else if ExternalTool.ffmpeg.isAvailable {
            progress(nil)
            try await runTool(.ffmpeg, ffmpegBase(input) + [
                "-c:v", "libx264", "-preset", "medium", "-crf", "20", "-pix_fmt", "yuv420p",
                "-c:a", "aac", "-b:a", "192k", "-movflags", "+faststart", output.path,
            ])
        } else {
            throw ConversionError.unsupportedVideo
        }
    }

    // MARK: Audio

    static func convertAudio(_ input: URL, to format: AudioFormat, output: URL,
                             progress: @escaping @Sendable (Double?) -> Void) async throws {
        switch format {
        case .m4a:
            let asset = AVURLAsset(url: input)
            let exportable = (try? await asset.load(.isExportable)) ?? false
            if exportable, let session = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetAppleM4A) {
                session.outputURL = output
                session.outputFileType = .m4a
                try await runExport(session, progress: progress)
            } else if ExternalTool.ffmpeg.isAvailable {
                progress(nil)
                try await runTool(.ffmpeg, ffmpegBase(input) + ["-vn", "-c:a", "aac", "-b:a", "256k", output.path])
            } else {
                throw ConversionError.unreadable
            }
        case .mp3:
            guard ExternalTool.ffmpeg.isAvailable else { throw ConversionError.toolMissing(.ffmpeg) }
            progress(nil)
            try await runTool(.ffmpeg, ffmpegBase(input) + ["-vn", "-c:a", "libmp3lame", "-q:a", "2", output.path])
        }
    }

    // MARK: Hilfen

    private static func runExport(_ session: AVAssetExportSession,
                                  progress: @escaping @Sendable (Double?) -> Void) async throws {
        let poller = Task {
            while !Task.isCancelled {
                progress(Double(session.progress))
                try? await Task.sleep(nanoseconds: 200_000_000)
            }
        }
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            session.exportAsynchronously { continuation.resume() }
        }
        poller.cancel()
        switch session.status {
        case .completed:
            progress(1)
        default:
            throw ConversionError.failed(session.error?.localizedDescription ?? "Export fehlgeschlagen")
        }
    }

    private static func ffmpegBase(_ input: URL) -> [String] {
        ["-nostdin", "-hide_banner", "-loglevel", "error", "-y", "-i", input.path]
    }

    private static func runTool(_ tool: ExternalTool, _ arguments: [String]) async throws {
        guard let path = tool.path else { throw ConversionError.toolMissing(tool) }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = arguments
        let errors = Pipe()
        process.standardError = errors
        process.standardOutput = FileHandle.nullDevice
        process.standardInput = FileHandle.nullDevice

        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            process.terminationHandler = { proc in
                let data = errors.fileHandleForReading.readDataToEndOfFile()
                if proc.terminationStatus == 0 {
                    continuation.resume()
                } else {
                    let message = String(decoding: data, as: UTF8.self)
                        .split(whereSeparator: \.isNewline).last.map(String.init)
                        ?? "\(tool.rawValue) ist mit Code \(proc.terminationStatus) beendet"
                    continuation.resume(throwing: ConversionError.failed(message))
                }
            }
            do {
                try process.run()
            } catch {
                continuation.resume(throwing: error)
            }
        }
    }
}
