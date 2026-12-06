import Foundation
import SwiftUI

struct ConversionJob: Identifiable {
    enum Status {
        case waiting
        case running(Double?) // nil = unbestimmt
        case done(URL)
        case failed(String)
    }

    let id = UUID()
    let input: URL
    let kind: MediaKind?
    let targetTitle: String
    let targetExtension: String
    fileprivate let imageFormat: ImageFormat
    fileprivate let audioFormat: AudioFormat
    var status: Status

    var isFinished: Bool {
        switch status {
        case .done, .failed: true
        default: false
        }
    }
}

/// Arbeitet die abgelegten Dateien nacheinander ab.
@MainActor
final class ConversionQueue: ObservableObject {
    static let shared = ConversionQueue()

    static let imageFormatKey = "convertImageFormat"
    static let audioFormatKey = "convertAudioFormat"

    @Published private(set) var jobs: [ConversionJob] = []
    private var isWorking = false

    var hasFinishedJobs: Bool { jobs.contains { $0.isFinished } }

    func add(_ urls: [URL]) {
        let defaults = UserDefaults.standard
        let imageFormat = ImageFormat(rawValue: defaults.string(forKey: Self.imageFormatKey) ?? "") ?? .jpeg
        let audioFormat = AudioFormat(rawValue: defaults.string(forKey: Self.audioFormatKey) ?? "") ?? .m4a

        for url in Self.expandFolders(urls) {
            let kind = MediaKind.detect(url)
            let (title, ext): (String, String) = switch kind {
            case .image: (imageFormat.title, imageFormat.fileExtension)
            case .video: ("MP4", "mp4")
            case .audio: (audioFormat.title, audioFormat.fileExtension)
            case nil: ("–", "")
            }
            jobs.append(ConversionJob(input: url, kind: kind, targetTitle: title, targetExtension: ext,
                                      imageFormat: imageFormat, audioFormat: audioFormat,
                                      status: kind == nil ? .failed("Dateityp wird nicht unterstützt") : .waiting))
        }
        runNext()
    }

    func clearFinished() {
        jobs.removeAll { $0.isFinished }
    }

    func remove(_ job: ConversionJob) {
        guard job.isFinished else { return }
        jobs.removeAll { $0.id == job.id }
    }

    /// Ordner: enthaltene Dateien (eine Ebene) übernehmen.
    private static func expandFolders(_ urls: [URL]) -> [URL] {
        urls.flatMap { url -> [URL] in
            var isDir: ObjCBool = false
            guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir), isDir.boolValue else { return [url] }
            let contents = (try? FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: nil,
                                                                         options: [.skipsHiddenFiles])) ?? []
            return contents.filter { MediaKind.detect($0) != nil }.sorted { $0.lastPathComponent < $1.lastPathComponent }
        }
    }

    private func update(_ id: UUID, _ status: ConversionJob.Status) {
        guard let index = jobs.firstIndex(where: { $0.id == id }) else { return }
        jobs[index].status = status
    }

    private func runNext() {
        guard !isWorking, let job = jobs.first(where: { if case .waiting = $0.status { true } else { false } }),
              let kind = job.kind else { return }
        isWorking = true
        update(job.id, .running(nil))

        let output = Converter.outputURL(for: job.input, fileExtension: job.targetExtension)
        let id = job.id
        let progress: @Sendable (Double?) -> Void = { value in
            Task { @MainActor in
                ConversionQueue.shared.updateProgress(id, value)
            }
        }

        Task {
            do {
                switch kind {
                case .image:
                    try await Converter.convertImage(job.input, to: job.imageFormat, output: output)
                case .video:
                    try await Converter.convertVideo(job.input, output: output, progress: progress)
                case .audio:
                    try await Converter.convertAudio(job.input, to: job.audioFormat, output: output, progress: progress)
                }
                update(id, .done(output))
            } catch {
                try? FileManager.default.removeItem(at: output)
                update(id, .failed(error.localizedDescription))
            }
            isWorking = false
            runNext()
        }
    }

    private func updateProgress(_ id: UUID, _ value: Double?) {
        guard let index = jobs.firstIndex(where: { $0.id == id }), case .running = jobs[index].status else { return }
        jobs[index].status = .running(value)
    }
}
