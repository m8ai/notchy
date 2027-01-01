import AppKit
import AVFoundation
import Combine

/// Spielt Webradio über AVPlayer, auf Wunsch auf einem bestimmten Lautsprecher.
/// Der übrige Ton des Macs bleibt, wo er ist.
@MainActor
final class RadioPlayer: ObservableObject {
    static let shared = RadioPlayer()
    static let tabID = "radio"

    static let stationsKey = "radioStations"
    static let currentKey = "radioCurrent"
    static let volumeKey = "radioVolume"
    static let outputKey = "radioOutput"
    static let outputNameKey = "radioOutputName"

    enum State { case stopped, connecting, playing }

    /// Gespeicherte Sender in der Reihenfolge der Kacheln
    @Published private(set) var stations: [RadioStation]
    @Published private(set) var current: RadioStation?
    @Published private(set) var state = State.stopped
    /// Was gerade läuft, falls der Sender es mitschickt
    @Published private(set) var nowPlaying: String?
    @Published private(set) var errorMessage: String?
    @Published var volume: Double {
        didSet {
            save(volume, Self.volumeKey)
            player.volume = Float(volume)
        }
    }
    /// Ton kommt gerade aus einem AirPlay-Lautsprecher (abgeleitet, siehe `checkRoute`)
    @Published private(set) var isAirPlay = false
    /// Kennung des gewählten Lautsprechers; leer = Standardausgabe des Macs bzw. AirPlay
    @Published private(set) var outputID: String
    /// Name dazu, damit ein getrenntes Gerät in der Auswahl erkennbar bleibt
    private(set) var outputName: String

    weak var notch: NotchViewModel? {
        didSet { updateActivity() }
    }

    /// Ein Player für alle Sender, damit die AirPlay-Auswahl beim Senderwechsel erhalten bleibt.
    /// Zurück zum Mac geht es mit einem neuen Player, siehe `selectOutput`.
    private(set) lazy var player: AVPlayer = makePlayer()
    /// Mit `--radio-demo` bzw. `--radio-selftest` wird nichts gespeichert
    private let isDemo = CommandLine.arguments.contains("--radio-demo") || CommandLine.arguments.contains("--radio-selftest")
    private var cancellables: Set<AnyCancellable> = []
    private var itemCancellables: Set<AnyCancellable> = []
    private var metadata: MetadataReader?
    private var retryTask: Task<Void, Never>?
    private var attempts = 0
    /// Gerät, auf dem der Ton gerade herauskommt. Verschwindet es, hält das Radio an.
    private var activeOutputID: String?
    /// Seit dem Anlegen des Players war die AirPlay-Auswahl offen; er kann also an AirPlay hängen
    private var mayUseAirPlay = false
    private var outputTask: Task<Void, Never>?

    private static let maxAttempts = 3
    /// So lange darf ein Sender zum Verbinden brauchen
    private static let connectTimeout: TimeInterval = 15

    var isOn: Bool { state != .stopped }

    private init() {
        let d = UserDefaults.standard
        let saved = isDemo ? nil : d.data(forKey: Self.stationsKey).flatMap { try? JSONDecoder().decode([RadioStation].self, from: $0) }
        stations = saved ?? (CommandLine.arguments.contains("--radio-demo") ? RadioStation.demo : RadioStation.defaults)
        current = isDemo ? nil : d.data(forKey: Self.currentKey).flatMap { try? JSONDecoder().decode(RadioStation.self, from: $0) }
        volume = d.object(forKey: Self.volumeKey) != nil ? min(max(d.double(forKey: Self.volumeKey), 0), 1) : 0.5
        outputID = isDemo ? "" : d.string(forKey: Self.outputKey) ?? ""
        outputName = isDemo ? "" : d.string(forKey: Self.outputNameKey) ?? ""
        if current == nil { current = stations.first }
    }

    private func save(_ value: Any, _ key: String) {
        if !isDemo { UserDefaults.standard.set(value, forKey: key) }
    }

    private func makePlayer() -> AVPlayer {
        let player = AVPlayer()
        player.volume = Float(volume)
        player.audioOutputDeviceUniqueID = outputID.isEmpty ? nil : outputID
        player.publisher(for: \.timeControlStatus).receive(on: DispatchQueue.main).sink { [weak self] _ in
            // Aktuellen Stand lesen, nicht den gemeldeten: Der kann noch vom vorigen Sender stammen
            MainActor.assumeIsolated { self?.statusChanged() }
        }.store(in: &cancellables)
        // Beim Zuklappen des Macs anhalten, sonst spielt das Radio nach dem Aufwachen plötzlich weiter
        NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.willSleepNotification).sink { [weak self] _ in
            MainActor.assumeIsolated { self?.stop() }
        }.store(in: &cancellables)
        return player
    }

    /// Die AirPlay-Wahl gehört zum Player und lässt sich nicht von außen aufheben. Ein neuer spielt wieder am Mac.
    private func replacePlayer() {
        let wasOn = isOn, muted = player.isMuted
        itemCancellables.removeAll()
        cancellables.removeAll()
        player.pause()
        player.replaceCurrentItem(with: nil)
        player = makePlayer()
        player.isMuted = muted
        mayUseAirPlay = false
        isAirPlay = false
        if wasOn {
            attempts = 0
            connect()
        }
    }

    // MARK: Sender verwalten

    func isSaved(_ station: RadioStation) -> Bool {
        stations.contains { $0.id == station.id }
    }

    func toggleSaved(_ station: RadioStation) {
        if isSaved(station) {
            stations.removeAll { $0.id == station.id }
        } else {
            stations.append(station)
        }
        if let data = try? JSONEncoder().encode(stations) { save(data, Self.stationsKey) }
    }

    // MARK: Bedienung

    func toggle() {
        if isOn {
            stop()
        } else if let current {
            play(current)
        }
    }

    /// Kachel oder Suchtreffer angeklickt: läuft der Sender schon, hält er an
    func select(_ station: RadioStation) {
        isOn && station.id == current?.id ? stop() : play(station)
    }

    func play(_ station: RadioStation) {
        current = station
        if let data = try? JSONEncoder().encode(station) { save(data, Self.currentKey) }
        AudioOutputs.shared.onChange = { [weak self] in self?.outputsChanged() }
        AudioOutputs.shared.start()
        guard outputID.isEmpty || AudioOutputs.shared.allIDs.contains(outputID) else {
            stop()
            errorMessage = "„\(outputName)“ ist nicht verbunden."
            return
        }
        activeOutputID = outputID.isEmpty ? AudioOutputs.shared.defaultID : outputID
        AmbientPlayer.shared.stop() // beides zusammen will man nicht hören
        attempts = 0
        connect()
    }

    /// Hält an und trennt die Verbindung: Beim Weiterhören soll das laufende Programm kommen.
    func stop() {
        retryTask?.cancel()
        retryTask = nil
        outputTask?.cancel()
        outputTask = nil
        guard isOn else { return }
        itemCancellables.removeAll()
        state = .stopped
        nowPlaying = nil
        errorMessage = nil
        player.pause()
        player.replaceCurrentItem(with: nil)
        updateActivity()
    }

    /// In der Liste hervorgehobenes Gerät am Mac (nil bei AirPlay)
    func selectedDevice(defaultID: String?) -> String? {
        isAirPlay ? nil : (outputID.isEmpty ? defaultID : outputID)
    }

    /// Gerät am Mac angeklickt. Ist es die Standardausgabe, folgt das Radio ihr auch weiterhin,
    /// z. B. auf AirPods, sobald man sie verbindet. Jedes andere Gerät bleibt fest gewählt.
    func chooseDevice(_ id: String) {
        selectOutput(id == AudioOutputs.shared.defaultID ? "" : id)
        if mayUseAirPlay { replacePlayer() }
    }

    /// Vor dem Öffnen der AirPlay-Auswahl: Ein fest gewähltes Gerät würde ihr in die Quere kommen
    func willChooseAirPlay() {
        mayUseAirPlay = true
        if !outputID.isEmpty { selectOutput("") }
    }

    /// macOS sagt der App nicht, ob AirPlay gewählt ist. Läuft das Radio, ohne dass Notchy Ton
    /// auf einem Gerät am Mac ausgibt, muss es AirPlay sein.
    func checkRoute() {
        guard state == .playing, let local = AudioOutputs.isPlayingLocally() else { return }
        let airPlay = mayUseAirPlay && !local
        if isAirPlay != airPlay { isAirPlay = airPlay }
    }

    /// Ton auf ein bestimmtes Gerät legen; leer = Standardausgabe des Macs bzw. AirPlay
    func selectOutput(_ id: String) {
        outputID = id
        outputName = AudioOutputs.shared.devices.first { $0.id == id }?.name ?? ""
        save(outputID, Self.outputKey)
        save(outputName, Self.outputNameKey)
        errorMessage = nil
        player.audioOutputDeviceUniqueID = id.isEmpty ? nil : id
        outputTask?.cancel()
        activeOutputID = id.isEmpty ? AudioOutputs.shared.defaultID : id
    }

    // MARK: Verbindung

    private func connect() {
        guard let station = current else { return }
        retryTask?.cancel()
        itemCancellables.removeAll()
        errorMessage = nil
        nowPlaying = nil
        state = .connecting
        updateActivity()

        let item = AVPlayerItem(url: station.url)
        let reader = MetadataReader { [weak self] text in
            guard let self, self.isOn, self.player.currentItem === item else { return }
            if self.nowPlaying != text { self.nowPlaying = text }
        }
        let output = AVPlayerItemMetadataOutput(identifiers: nil)
        output.setDelegate(reader, queue: .main)
        item.add(output)
        metadata = reader

        item.publisher(for: \.status).receive(on: DispatchQueue.main).sink { [weak self] status in
            if status == .failed { MainActor.assumeIsolated { self?.connectionLost() } }
        }.store(in: &itemCancellables)
        // Ein Sender endet nie: „zu Ende“ heißt, die Verbindung ist abgerissen
        for name in [AVPlayerItem.failedToPlayToEndTimeNotification, AVPlayerItem.didPlayToEndTimeNotification] {
            NotificationCenter.default.publisher(for: name, object: item).receive(on: DispatchQueue.main).sink { [weak self] _ in
                MainActor.assumeIsolated { self?.connectionLost() }
            }.store(in: &itemCancellables)
        }
        player.replaceCurrentItem(with: item)
        player.play()
        watchConnecting()
    }

    /// Meldet sich der Sender nicht rechtzeitig, zählt das als Abbruch
    private func watchConnecting() {
        retryTask?.cancel()
        retryTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(Self.connectTimeout))
            guard !Task.isCancelled, let self, self.state == .connecting else { return }
            self.connectionLost()
        }
    }

    private func statusChanged() {
        guard isOn, player.currentItem != nil else { return }
        switch player.timeControlStatus {
        case .playing:
            attempts = 0
            retryTask?.cancel()
            if state != .playing { state = .playing }
        case .waitingToPlayAtSpecifiedRate:
            if state == .playing {
                state = .connecting
                watchConnecting()
            }
        case .paused:
            // Nicht von uns: z. B. am AirPlay-Lautsprecher angehalten
            if state == .playing { stop() }
        @unknown default:
            break
        }
    }

    private func connectionLost() {
        guard isOn else { return }
        itemCancellables.removeAll()
        attempts += 1
        guard attempts < Self.maxAttempts else {
            let name = current?.name ?? "Sender"
            stop()
            errorMessage = "„\(name)“ ist nicht erreichbar."
            return
        }
        state = .connecting
        retryTask?.cancel()
        retryTask = Task { [weak self, attempts] in
            try? await Task.sleep(for: .seconds(Double(attempts) * 2))
            guard !Task.isCancelled else { return }
            self?.connect()
        }
    }

    // MARK: Lautsprecher

    private func outputsChanged() {
        let outputs = AudioOutputs.shared
        outputsChanged(present: outputs.allIDs, defaultID: outputs.defaultID)
    }

    /// Verschwindet der benutzte Lautsprecher (z. B. Kopfhörer getrennt), hält das Radio an,
    /// statt laut über den Mac weiterzuspielen. Wechselt der Nutzer nur das Standardgerät, läuft es weiter.
    func outputsChanged(present: Set<String>, defaultID: String?) {
        guard isOn, !isAirPlay, let active = activeOutputID else { return }
        if !present.contains(active) {
            stop()
            errorMessage = "Lautsprecher getrennt, Radio angehalten."
        } else if outputID.isEmpty, defaultID != active {
            // macOS meldet das neue Standardgerät oft kurz vor dem Verschwinden des alten: erst abwarten
            outputTask?.cancel()
            outputTask = Task { [weak self] in
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled, let self, self.outputID.isEmpty else { return }
                self.activeOutputID = defaultID
            }
        }
    }

    // MARK: Anzeige im zugeklappten Notch

    private func updateActivity() {
        guard let notch else { return }
        let activity = isOn
            ? NotchActivity(systemImage: "radio", text: current?.name ?? "Radio", tint: .pink)
            : nil
        // Wie Hintergrundgeräusche unter Timer (10) und Kalender (5)
        notch.setActivity(activity, source: "radio", priority: 3)
    }
}

/// Liest Titel und Interpret aus dem Stream (ICY bei MP3/AAC, ID3 bei HLS).
private final class MetadataReader: NSObject, AVPlayerItemMetadataOutputPushDelegate {
    private let onChange: @MainActor (String?) -> Void

    init(onChange: @escaping @MainActor (String?) -> Void) {
        self.onChange = onChange
    }

    func metadataOutput(_ output: AVPlayerItemMetadataOutput, didOutputTimedMetadataGroups groups: [AVTimedMetadataGroup],
                        from track: AVPlayerItemTrack?) {
        guard let items = groups.last?.items else { return }
        Task { @MainActor [onChange] in
            var title: String?, artist: String?, found = false
            for item in items {
                let isTitle = item.identifier == .icyMetadataStreamTitle || item.identifier == .id3MetadataTitleDescription
                    || item.commonKey == .commonKeyTitle
                let isArtist = item.identifier == .id3MetadataLeadPerformer || item.commonKey == .commonKeyArtist
                guard isTitle || isArtist else { continue }
                found = true
                let text = (try? await item.load(.stringValue))?.trimmingCharacters(in: .whitespacesAndNewlines)
                guard let text, text.contains(where: \.isLetter) else { continue }
                if isTitle { title = text } else { artist = text }
            }
            guard found else { return }
            onChange([artist, title].compactMap { $0 }.joined(separator: " – ").nilIfEmpty)
        }
    }
}

private extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
}
