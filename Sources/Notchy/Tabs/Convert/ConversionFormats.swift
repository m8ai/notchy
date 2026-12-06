import Foundation
import UniformTypeIdentifiers

enum MediaKind: String {
    case image, video, audio

    var title: String {
        switch self {
        case .image: "Bild"
        case .video: "Video"
        case .audio: "Audio"
        }
    }

    var systemImage: String {
        switch self {
        case .image: "photo"
        case .video: "film"
        case .audio: "waveform"
        }
    }

    private static let extraVideo: Set<String> = ["mkv", "webm", "avi", "flv", "wmv", "mpg", "mpeg", "ts", "m2ts", "3gp", "ogv"]
    private static let extraAudio: Set<String> = ["opus", "ogg", "oga", "wma", "ape", "flac"]

    static func detect(_ url: URL) -> MediaKind? {
        let ext = url.pathExtension.lowercased()
        if let type = UTType(filenameExtension: ext) {
            if type.conforms(to: .image) { return .image }
            if type.conforms(to: .audio) { return .audio }
            if type.conforms(to: .movie) || type.conforms(to: .video) || type.conforms(to: .audiovisualContent) { return .video }
        }
        if extraVideo.contains(ext) { return .video }
        if extraAudio.contains(ext) { return .audio }
        return nil
    }
}

enum ImageFormat: String, CaseIterable, Identifiable {
    case png, jpeg, heic, webp
    var id: String { rawValue }

    var title: String {
        switch self {
        case .png: "PNG"
        case .jpeg: "JPG"
        case .heic: "HEIC"
        case .webp: "WebP"
        }
    }

    var fileExtension: String {
        switch self {
        case .png: "png"
        case .jpeg: "jpg"
        case .heic: "heic"
        case .webp: "webp"
        }
    }

    /// macOS kann WebP nicht schreiben → externes Werkzeug
    var requiredTool: ExternalTool? { self == .webp ? .cwebp : nil }
}

enum AudioFormat: String, CaseIterable, Identifiable {
    case m4a, mp3
    var id: String { rawValue }
    var title: String { rawValue.uppercased() }
    var fileExtension: String { rawValue }

    /// macOS hat keinen MP3-Encoder → externes Werkzeug
    var requiredTool: ExternalTool? { self == .mp3 ? .ffmpeg : nil }
}

/// Kommandozeilen-Werkzeuge, die nur für Formate genutzt werden, die macOS selbst nicht kann.
enum ExternalTool: String {
    case ffmpeg, cwebp

    private static let searchPaths = ["/opt/homebrew/bin", "/usr/local/bin", "/opt/local/bin"]

    var path: String? {
        Self.searchPaths
            .map { "\($0)/\(rawValue)" }
            .first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    var isAvailable: Bool { path != nil }

    var installHint: String {
        switch self {
        case .ffmpeg: "brew install ffmpeg"
        case .cwebp: "brew install webp"
        }
    }
}
