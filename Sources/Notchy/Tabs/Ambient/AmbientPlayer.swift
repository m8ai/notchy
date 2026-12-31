import AVFoundation
import SwiftUI

/// Ein Hintergrundgeräusch von macOS (Bedienungshilfen → Audio → Hintergrundgeräusche).
/// Die Klänge liegen dem System bei; die Namen entsprechen denen in den Systemeinstellungen.
struct AmbientSound: Identifiable, Equatable {
    /// Dateiname ohne Endung, wie bei macOS (z. B. „Rain“)
    let id: String
    let title: String
    /// Kurzform für die Anzeige im zugeklappten Notch
    let shortTitle: String
    let systemImage: String

    static let folder = URL(fileURLWithPath: "/System/Library/PrivateFrameworks/HearingUtilities.framework/Resources")

    var url: URL { Self.folder.appendingPathComponent(id + ".m4a") }

    static let all: [AmbientSound] = [
        AmbientSound(id: "WhiteNoise", title: "Helles Rauschen", shortTitle: "Hell", systemImage: "speaker.wave.3"),
        AmbientSound(id: "PinkNoise", title: "Ausgewogenes Rauschen", shortTitle: "Rauschen", systemImage: "speaker.wave.2"),
        AmbientSound(id: "BrownNoise", title: "Dunkles Rauschen", shortTitle: "Dunkel", systemImage: "speaker.wave.1"),
        AmbientSound(id: "Ocean", title: "Ozean", shortTitle: "Ozean", systemImage: "water.waves"),
        AmbientSound(id: "Rain", title: "Regen", shortTitle: "Regen", systemImage: "cloud.rain"),
        AmbientSound(id: "RainOnRoof", title: "Regen auf dem Dach", shortTitle: "Dach", systemImage: "umbrella"),
        AmbientSound(id: "Stream", title: "Fluss", shortTitle: "Fluss", systemImage: "drop"),
        AmbientSound(id: "Night", title: "Nacht", shortTitle: "Nacht", systemImage: "moon.stars"),
        AmbientSound(id: "QuietNight", title: "Ruhige Nacht", shortTitle: "Ruhig", systemImage: "moon.zzz"),
        AmbientSound(id: "Fire", title: "Feuer", shortTitle: "Feuer", systemImage: "flame"),
        AmbientSound(id: "Steam", title: "Dampf", shortTitle: "Dampf", systemImage: "smoke"),
        AmbientSound(id: "Babble", title: "Gespräche im Hintergrund", shortTitle: "Stimmen", systemImage: "person.2.wave.2"),
        AmbientSound(id: "Airplane", title: "Flugzeug", shortTitle: "Flug", systemImage: "airplane"),
        AmbientSound(id: "Train", title: "Bahn", shortTitle: "Bahn", systemImage: "tram"),
        AmbientSound(id: "Bus", title: "Bus", shortTitle: "Bus", systemImage: "bus"),
        AmbientSound(id: "Boat", title: "Boot", shortTitle: "Boot", systemImage: "ferry"),
    ]

    /// Nur Klänge, deren Datei auf diesem Mac vorhanden ist
    static let available: [AmbientSound] = all.filter { FileManager.default.fileExists(atPath: $0.url.path) }
}

/// Spielt ein Hintergrundgeräusch in einer nahtlosen Schleife (AVAudioEngine, ganze Datei im Speicher).
/// Die Engine läuft nur während der Wiedergabe.
@MainActor
final class AmbientPlayer: ObservableObject {
    static let shared = AmbientPlayer()
    static let tabID = "ambient"

    static let soundKey = "ambientSound"
    static let volumeKey = "ambientVolume"
    static let stopAfterKey = "ambientStopAfter"

    /// Auswahl für „Stoppen nach“ in Minuten (0 = aus)
    static let stopOptions = [0, 15, 30, 60, 90, 120]

    @Published private(set) var current: AmbientSound
    @Published private(set) var isPlaying = false
    @Published var volume: Double {
        didSet {
            UserDefaults.standard.set(volume, forKey: Self.volumeKey)
            if fadeTimer == nil { player.volume = Float(volume) }
        }
    }
    /// Minuten bis zum Ausschalten (0 = aus); gilt ab dem nächsten Start bzw. sofort, wenn es läuft
    @Published var stopAfter: Int {
        didSet {
            UserDefaults.standard.set(stopAfter, forKey: Self.stopAfterKey)
            if isPlaying { scheduleStop() }
        }
    }
    @Published private(set) var stopDate: Date?
    @Published private(set) var errorMessage: String?

    weak var notch: NotchViewModel? {
        didSet { updateActivity() }
    }

    /// Erst beim ersten Abspielen angelegt, damit Notchy das Audiosystem sonst gar nicht lädt
    private lazy var engine: AVAudioEngine = makeEngine()
    private let player = AVAudioPlayerNode()
    /// Für `--ambient-selftest`
    var isEngineRunning: Bool { engine.isRunning }
    private var buffers: [String: AVAudioPCMBuffer] = [:]
    private var fadeTimer: Timer?
    private var stopTimer: Timer?
    private var configObserver: NSObjectProtocol?

    private init() {
        let d = UserDefaults.standard
        let saved = d.string(forKey: Self.soundKey)
        current = AmbientSound.available.first { $0.id == saved } ?? AmbientSound.available.first ?? AmbientSound.all[1]
        volume = d.object(forKey: Self.volumeKey) != nil ? min(max(d.double(forKey: Self.volumeKey), 0), 1) : 0.5
        stopAfter = d.integer(forKey: Self.stopAfterKey)
    }

    private func makeEngine() -> AVAudioEngine {
        let engine = AVAudioEngine()
        engine.attach(player)
        // Kopfhörer ein/aus, anderes Ausgabegerät: Engine stoppt, also neu verbinden und weiterspielen
        configObserver = NotificationCenter.default.addObserver(
            forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main
        ) { _ in
            MainActor.assumeIsolated { AmbientPlayer.shared.restartAfterConfigChange() }
        }
        return engine
    }

    // MARK: Bedienung

    func toggle() {
        isPlaying ? stop() : play(current)
    }

    /// Klang wählen: läuft schon etwas, wird übergeblendet, sonst startet er
    func select(_ sound: AmbientSound) {
        if sound == current && isPlaying {
            stop()
            return
        }
        UserDefaults.standard.set(sound.id, forKey: Self.soundKey)
        if isPlaying {
            fade(to: 0, duration: 0.35) { [weak self] in
                self?.current = sound
                self?.startPlayback()
            }
        } else {
            current = sound
            play(sound)
        }
    }

    func play(_ sound: AmbientSound) {
        current = sound
        startPlayback()
        if isPlaying { scheduleStop() }
    }

    func stop() {
        guard isPlaying else { return }
        isPlaying = false
        stopTimer?.invalidate()
        stopTimer = nil
        stopDate = nil
        updateActivity()
        fade(to: 0, duration: 0.6) { [weak self] in
            guard let self, !self.isPlaying else { return }
            self.player.stop()
            self.engine.stop()
            self.buffers.removeAll() // neu laden dauert nur wenige Millisekunden
        }
    }

    // MARK: Wiedergabe

    private func startPlayback() {
        guard let buffer = buffer(for: current) else {
            errorMessage = "„\(current.title)“ ließ sich nicht laden."
            isPlaying = false
            updateActivity()
            return
        }
        errorMessage = nil
        RadioPlayer.shared.stop() // beides zusammen will man nicht hören
        player.stop()
        engine.disconnectNodeOutput(player)
        engine.connect(player, to: engine.mainMixerNode, format: buffer.format)
        do {
            if !engine.isRunning { try engine.start() }
        } catch {
            errorMessage = "Audioausgabe nicht verfügbar."
            isPlaying = false
            updateActivity()
            return
        }
        player.volume = 0
        player.scheduleBuffer(buffer, at: nil, options: .loops)
        player.play()
        isPlaying = true
        updateActivity()
        fade(to: Float(volume), duration: 0.8)
    }

    private func restartAfterConfigChange() {
        guard isPlaying else { return }
        startPlayback()
    }

    private func buffer(for sound: AmbientSound) -> AVAudioPCMBuffer? {
        if let cached = buffers[sound.id] { return cached }
        guard let buffer = Self.loopBuffer(url: sound.url) else { return nil }
        // Höchstens zwei Klänge im Speicher halten (je ca. 4–8 MB)
        if buffers.count >= 2 { buffers.removeAll() }
        buffers[sound.id] = buffer
        return buffer
    }

    /// Ganze Datei als PCM laden (AVAudioFile entfernt den AAC-Vorlauf) und das Ende über 0,1 s
    /// in den Anfang überblenden (gleiche Leistung, Sinus/Kosinus). So springt die Schleife nicht.
    nonisolated static func loopBuffer(url: URL, crossfade: Double = 0.1) -> AVAudioPCMBuffer? {
        guard let file = try? AVAudioFile(forReading: url),
              let source = AVAudioPCMBuffer(pcmFormat: file.processingFormat,
                                            frameCapacity: AVAudioFrameCount(file.length)),
              (try? file.read(into: source)) != nil, let input = source.floatChannelData else { return nil }
        let n = Int(source.frameLength)
        let fade = min(Int(crossfade * source.format.sampleRate), n / 4)
        guard fade > 0, let output = AVAudioPCMBuffer(pcmFormat: source.format, frameCapacity: AVAudioFrameCount(n - fade)),
              let out = output.floatChannelData else { return source }
        output.frameLength = AVAudioFrameCount(n - fade)
        for ch in 0..<Int(source.format.channelCount) {
            let x = input[ch], y = out[ch]
            for i in 0..<fade {
                let t = Float(i) / Float(fade) * .pi / 2
                y[i] = x[i] * sin(t) + x[n - fade + i] * cos(t)
            }
            for i in fade..<(n - fade) { y[i] = x[i] }
        }
        return output
    }

    private func fade(to target: Float, duration: TimeInterval, completion: (() -> Void)? = nil) {
        fadeTimer?.invalidate()
        let start = player.volume
        let steps = max(1, Int(duration / 0.03))
        var step = 0
        let timer = Timer(timeInterval: duration / Double(steps), repeats: true) { [weak self] timer in
            MainActor.assumeIsolated {
                guard let self else { return timer.invalidate() }
                step += 1
                let t = Float(step) / Float(steps)
                self.player.volume = start + (target - start) * t
                if step >= steps {
                    timer.invalidate()
                    self.fadeTimer = nil
                    completion?()
                }
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        fadeTimer = timer
    }

    private func scheduleStop() {
        stopTimer?.invalidate()
        stopTimer = nil
        guard stopAfter > 0 else {
            stopDate = nil
            return
        }
        let date = Date().addingTimeInterval(TimeInterval(stopAfter * 60))
        stopDate = date
        let timer = Timer(fire: date, interval: 0, repeats: false) { _ in
            MainActor.assumeIsolated { AmbientPlayer.shared.stop() }
        }
        timer.tolerance = 5
        RunLoop.main.add(timer, forMode: .common)
        stopTimer = timer
    }

    // MARK: Anzeige im zugeklappten Notch

    private func updateActivity() {
        guard let notch else { return }
        let activity = isPlaying
            ? NotchActivity(systemImage: current.systemImage, text: current.shortTitle, tint: .teal)
            : nil
        // Unter Timer (10) und Kalender (5)
        notch.setActivity(activity, source: "ambient", priority: 3)
    }
}
