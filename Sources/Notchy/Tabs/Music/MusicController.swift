import AppKit
import ApplicationServices
import CoreGraphics

enum MusicPlayer: String, CaseIterable, Identifiable {
    case appleMusic, spotify, tidal
    var id: String { rawValue }

    var bundleID: String {
        switch self {
        case .appleMusic: "com.apple.Music"
        case .spotify: "com.spotify.client"
        case .tidal: "com.tidal.desktop"
        }
    }

    var displayName: String {
        switch self {
        case .appleMusic: "Apple Music"
        case .spotify: "Spotify"
        case .tidal: "Tidal"
        }
    }

    /// Name für `tell application` (nur Music/Spotify sind per AppleScript steuerbar)
    var scriptName: String? {
        switch self {
        case .appleMusic: "Music"
        case .spotify: "Spotify"
        case .tidal: nil
        }
    }

    var appURL: URL? { NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) }
    var isInstalled: Bool { appURL != nil }
    var isRunning: Bool { !NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).isEmpty }
    var icon: NSImage? { appURL.map { NSWorkspace.shared.icon(forFile: $0.path) } }
}

struct NowPlaying: Equatable {
    var player: MusicPlayer
    var title: String
    var artist: String
    var album: String
    /// nil = unbekannt (Tidal)
    var isPlaying: Bool?
    var position: Double?
    var duration: Double?
    var trackID: String
    var artworkURL: URL?
    /// Zeitpunkt, zu dem `position` galt (zum Hochzählen während der Wiedergabe)
    var positionDate = Date()

    func currentPosition(at date: Date = Date()) -> Double? {
        guard let position else { return nil }
        guard isPlaying == true else { return position }
        let value = position + date.timeIntervalSince(positionDate)
        return duration.map { min(value, $0) } ?? value
    }
}

/// Liest den aktuellen Titel und steuert Apple Music, Spotify oder Tidal.
///
/// - Music/Spotify: AppleScript (Berechtigung „Automation“) + verteilte Benachrichtigungen
///   der Apps für sofortige Updates.
/// - Tidal: kein AppleScript. Titel aus dem Fenstertitel (Berechtigung „Bildschirmaufnahme“),
///   Steuerung über Medientasten (Berechtigung „Bedienungshilfen“).
@MainActor
final class MusicController: ObservableObject {
    static let shared = MusicController()
    static let automationSettingsURL = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation")!

    @Published private(set) var runningPlayers: [MusicPlayer] = []
    @Published private(set) var states: [MusicPlayer: NowPlaying] = [:]
    @Published private(set) var artworks: [MusicPlayer: (trackID: String, image: NSImage)] = [:]
    /// Vom Nutzer gewählter Player (nil = automatisch)
    @Published var selectedPlayer: MusicPlayer?
    /// Player, für die die Automation-Berechtigung fehlt
    @Published private(set) var automationDenied: Set<MusicPlayer> = []
    @Published private(set) var accessibilityGranted = AXIsProcessTrusted()

    private let scriptQueue = DispatchQueue(label: "notchy.music.applescript", qos: .userInitiated)
    private var timer: Timer?
    private var lastActive: [MusicPlayer: Date] = [:]
    private var artworkRequests: Set<String> = []
    /// Player mit noch laufender Statusabfrage
    private var pendingStates: Set<MusicPlayer> = []
    private var observers: [NSObjectProtocol] = []

    nonisolated private static let separator = "\u{1E}"

    private init() {
        let distributed = DistributedNotificationCenter.default()
        observers.append(distributed.addObserver(forName: Notification.Name("com.apple.Music.playerInfo"), object: nil, queue: .main) { [weak self] note in
            MainActor.assumeIsolated { self?.handleNotification(note.userInfo, player: .appleMusic) }
        })
        observers.append(distributed.addObserver(forName: Notification.Name("com.spotify.client.PlaybackStateChanged"), object: nil, queue: .main) { [weak self] note in
            MainActor.assumeIsolated { self?.handleNotification(note.userInfo, player: .spotify) }
        })
        let workspace = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
            observers.append(workspace.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.refreshRunning() }
            })
        }
        refreshRunning()
    }

    // MARK: Aktiver Player

    var activePlayer: MusicPlayer? {
        if let selectedPlayer, runningPlayers.contains(selectedPlayer) { return selectedPlayer }
        if let playing = runningPlayers.first(where: { states[$0]?.isPlaying == true }) { return playing }
        return runningPlayers.max { (lastActive[$0] ?? .distantPast) < (lastActive[$1] ?? .distantPast) }
    }

    var nowPlaying: NowPlaying? {
        activePlayer.flatMap { states[$0] }
    }

    var artwork: NSImage? {
        guard let np = nowPlaying, let art = artworks[np.player], art.trackID == np.trackID else { return nil }
        return art.image
    }

    // MARK: Abfragen

    /// Solange der Tab sichtbar ist, jede Sekunde abfragen.
    func startPolling() {
        accessibilityGranted = AXIsProcessTrusted()
        refreshRunning()
        poll()
        guard timer == nil else { return }
        let t = Timer(timeInterval: 1.0, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.poll() }
        }
        t.tolerance = 0.3
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    func stopPolling() {
        timer?.invalidate()
        timer = nil
    }

    private func refreshRunning() {
        let running = MusicPlayer.allCases.filter(\.isRunning)
        if running != runningPlayers { runningPlayers = running }
        for player in MusicPlayer.allCases where !running.contains(player) && states[player] != nil {
            states[player] = nil
        }
    }

    private func poll() {
        refreshRunning()
        for player in runningPlayers {
            if player == .tidal {
                update(.tidal, with: readTidalWindowTitle())
            } else if !automationDenied.contains(player) {
                fetchState(player)
            }
        }
    }

    private func update(_ player: MusicPlayer, with state: NowPlaying?) {
        let old = states[player]
        // Läuft derselbe Titel einfach weiter, zählt die Anzeige selbst hoch: nichts neu zeichnen
        if !Self.isContinuation(old, state) { states[player] = state }
        if let state, state.isPlaying == true || old?.trackID != state.trackID {
            lastActive[player] = Date()
        }
        // Cover nur bei offenem Tab laden; beim Öffnen wird ohnehin neu abgefragt
        if timer != nil, let state, !state.trackID.isEmpty, artworks[player]?.trackID != state.trackID {
            loadArtwork(for: state)
        }
    }

    /// Gleicher Titel und Zustand, und die Position passt zur hochgezählten (auf 0,5 s genau)
    nonisolated static func isContinuation(_ old: NowPlaying?, _ new: NowPlaying?) -> Bool {
        guard let old, let new else { return old == nil && new == nil }
        var aligned = new
        aligned.position = old.position
        aligned.positionDate = old.positionDate
        guard aligned == old else { return false }
        guard let expected = old.currentPosition(at: new.positionDate), let position = new.position else {
            return old.position == nil && new.position == nil
        }
        return abs(expected - position) < 0.5
    }

    /// Die Mitteilung von Music nennt die ID als Zahl, AppleScript als 16-stelligen Hex-Text.
    /// Ohne Umrechnung sähe derselbe Titel wie ein neuer aus, und das Cover lüde doppelt.
    nonisolated static func persistentID(_ number: NSNumber) -> String {
        String(format: "%016llX", UInt64(bitPattern: number.int64Value))
    }

    private func handleNotification(_ info: [AnyHashable: Any]?, player: MusicPlayer) {
        guard let info else { return }
        let stateString = (info["Player State"] as? String ?? "").lowercased()
        if stateString == "stopped" {
            update(player, with: nil)
            return
        }
        let durationMS = (info["Total Time"] as? NSNumber ?? info["Duration"] as? NSNumber)?.doubleValue
        let trackID = (info["Track ID"] as? String) ?? (info["PersistentID"] as? NSNumber).map(Self.persistentID) ?? ""
        var state = states[player] ?? NowPlaying(player: player, title: "", artist: "", album: "", trackID: trackID)
        state.title = info["Name"] as? String ?? state.title
        state.artist = info["Artist"] as? String ?? state.artist
        state.album = info["Album"] as? String ?? state.album
        state.isPlaying = stateString == "playing"
        if let durationMS { state.duration = durationMS / 1000 }
        if let position = info["Playback Position"] as? NSNumber {
            state.position = position.doubleValue
            state.positionDate = Date()
        } else if state.trackID != trackID {
            state.position = 0
            state.positionDate = Date()
        } else if let current = state.currentPosition() {
            state.position = current
            state.positionDate = Date()
        }
        if state.trackID != trackID { state.artworkURL = nil }
        state.trackID = trackID
        update(player, with: state)
    }

    // MARK: AppleScript (Music, Spotify)

    private func stateScript(for player: MusicPlayer) -> String? {
        guard let name = player.scriptName else { return nil }
        let sep = "(character id 30)"
        let artworkField = player == .spotify ? " & \(sep) & (artwork url of t)" : ""
        let durationExpr = player == .spotify ? "((duration of t) / 1000)" : "(duration of t)"
        let idExpr = player == .spotify ? "(id of t)" : "(persistent ID of t)"
        return """
        if application "\(name)" is not running then return "notrunning"
        tell application "\(name)"
            if player state is stopped then return "stopped"
            try
                set t to current track
                return (player state as string) & \(sep) & (name of t) & \(sep) & (artist of t) & \(sep) & (album of t) & \(sep) & (player position as string) & \(sep) & (\(durationExpr) as string) & \(sep) & \(idExpr)\(artworkField)
            on error
                return "stopped"
            end try
        end tell
        """
    }

    private func fetchState(_ player: MusicPlayer) {
        // Antwortet ein Player nicht, sollen sich die Abfragen nicht aufstauen
        guard !pendingStates.contains(player), let source = stateScript(for: player) else { return }
        pendingStates.insert(player)
        runScript(source) { [weak self] result, errorCode in
            guard let self else { return }
            self.pendingStates.remove(player)
            if errorCode == -1743 {
                self.automationDenied.insert(player)
                return
            }
            guard let text = result?.stringValue else { return }
            self.update(player, with: Self.parse(text, player: player))
        }
    }

    nonisolated private static func parse(_ text: String, player: MusicPlayer) -> NowPlaying? {
        let parts = text.components(separatedBy: separator)
        guard parts.count >= 7 else { return nil }
        func number(_ s: String) -> Double? {
            Double(s.replacingOccurrences(of: ",", with: ".").trimmingCharacters(in: .whitespaces))
        }
        return NowPlaying(player: player,
                          title: parts[1],
                          artist: parts[2],
                          album: parts[3],
                          isPlaying: parts[0].lowercased().contains("playing"),
                          position: number(parts[4]),
                          duration: number(parts[5]),
                          trackID: parts[6],
                          artworkURL: parts.count > 7 ? URL(string: parts[7]) : nil)
    }

    private func runScript(_ source: String, completion: @escaping @MainActor (NSAppleEventDescriptor?, Int?) -> Void) {
        scriptQueue.async {
            var error: NSDictionary?
            let result = NSAppleScript(source: source)?.executeAndReturnError(&error)
            let code = error?[NSAppleScript.errorNumber] as? Int
            DispatchQueue.main.async {
                MainActor.assumeIsolated { completion(code == nil ? result : nil, code) }
            }
        }
    }

    // MARK: Cover

    /// Verkleinert laden: gezeigt werden 150 × 150 pt, manche Cover haben 3000 × 3000 Pixel (36 MB)
    nonisolated static func artworkImage(_ data: Data) -> NSImage? {
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: 450,
            kCGImageSourceCreateThumbnailWithTransform: true,
        ]
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
            return NSImage(data: data)
        }
        return NSImage(cgImage: cg, size: NSSize(width: cg.width / 3, height: cg.height / 3))
    }

    private func loadArtwork(for state: NowPlaying) {
        let key = "\(state.player.rawValue):\(state.trackID)"
        guard !artworkRequests.contains(key) else { return }
        artworkRequests.insert(key)
        // Verkleinern im Hintergrund, bei großen Covern dauert es über 50 ms
        let finish: @MainActor (Data?) -> Void = { [weak self] data in
            Task {
                let image = await Task.detached(priority: .userInitiated) { data.flatMap(Self.artworkImage) }.value
                guard let self else { return }
                self.artworkRequests.remove(key)
                if let image { self.artworks[state.player] = (state.trackID, image) }
            }
        }

        switch state.player {
        case .appleMusic:
            runScript("tell application \"Music\" to get raw data of artwork 1 of current track") { result, _ in
                finish(result?.data)
            }
        case .spotify:
            guard let url = state.artworkURL else { finish(nil); return }
            Task { finish(try? await URLSession.shared.data(from: url).0) }
        case .tidal:
            finish(nil)
        }
    }

    // MARK: Tidal

    /// Tidal zeigt im Fenstertitel „Titel - Interpret“ (im Leerlauf „TIDAL“).
    private func readTidalWindowTitle() -> NowPlaying? {
        guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: MusicPlayer.tidal.bundleID).first,
              let windows = CGWindowListCopyWindowInfo([.optionAll, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]]
        else { return nil }
        let titles = windows
            .filter { ($0[kCGWindowOwnerPID as String] as? pid_t) == app.processIdentifier }
            .filter { ($0[kCGWindowLayer as String] as? Int) == 0 }
            .compactMap { $0[kCGWindowName as String] as? String }
            .filter { !$0.isEmpty && $0.uppercased() != "TIDAL" }
        guard let title = titles.first else { return nil }
        var song = title, artist = ""
        if let range = title.range(of: " - ", options: .backwards) {
            song = String(title[..<range.lowerBound])
            artist = String(title[range.upperBound...])
        }
        let old = states[.tidal]
        return NowPlaying(player: .tidal, title: song, artist: artist, album: "",
                          isPlaying: nil, position: nil, duration: nil,
                          trackID: title, positionDate: old?.positionDate ?? Date())
    }

    // MARK: Steuerung

    enum Command { case playPause, next, previous }

    func send(_ command: Command) {
        guard let player = activePlayer else { return }
        if let name = player.scriptName {
            let verb = switch command {
            case .playPause: "playpause"
            case .next: "next track"
            case .previous: "previous track"
            }
            runScript("if application \"\(name)\" is running then tell application \"\(name)\" to \(verb)") { [weak self] _, code in
                guard let self else { return }
                if code == -1743 { self.automationDenied.insert(player) }
                self.fetchState(player)
            }
            // sofortiges Feedback
            if command == .playPause, var state = states[player] {
                state.position = state.currentPosition()
                state.positionDate = Date()
                state.isPlaying = !(state.isPlaying ?? false)
                states[player] = state
            }
        } else {
            sendMediaKey(command)
        }
    }

    /// Simuliert die Medientasten der Tastatur (gehen an die App, die zuletzt abgespielt hat).
    private func sendMediaKey(_ command: Command) {
        guard AXIsProcessTrusted() else {
            requestAccessibility()
            return
        }
        let key: Int = switch command {
        case .playPause: 16 // NX_KEYTYPE_PLAY
        case .next: 17      // NX_KEYTYPE_NEXT
        case .previous: 18  // NX_KEYTYPE_PREVIOUS
        }
        for down in [true, false] {
            let flags = NSEvent.ModifierFlags(rawValue: down ? 0xA00 : 0xB00)
            let data1 = (key << 16) | ((down ? 0xA : 0xB) << 8)
            NSEvent.otherEvent(with: .systemDefined, location: .zero, modifierFlags: flags,
                               timestamp: 0, windowNumber: 0, context: nil,
                               subtype: 8, data1: data1, data2: -1)?
                .cgEvent?.post(tap: .cghidEventTap)
        }
    }

    func requestAccessibility() {
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        accessibilityGranted = AXIsProcessTrustedWithOptions(options)
    }

    func retryAutomation() {
        automationDenied.removeAll()
        NSWorkspace.shared.open(Self.automationSettingsURL)
    }

    func launch(_ player: MusicPlayer) {
        guard let url = player.appURL else { return }
        NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
    }
}
