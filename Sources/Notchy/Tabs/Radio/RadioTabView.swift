import AVKit
import SwiftUI

/// Radio: Sender suchen, merken und abspielen, Lautstärke, Lautsprecher.
struct RadioTabView: View {
    @ObservedObject private var radio = RadioPlayer.shared
    @ObservedObject private var outputs = AudioOutputs.shared
    @StateObject private var search = RadioSearch()

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            controls
                .frame(width: 168)
            VStack(spacing: 8) {
                searchBar
                if search.isActive { results } else { favorites }
            }
        }
        .onAppear {
            outputs.start()
            // Nur zum Testen: `--radio-demo -radioQuery "fun radio"`
            if CommandLine.arguments.contains("--radio-demo"),
               let text = UserDefaults.standard.string(forKey: "radioQuery") { search.query = text }
        }
    }

    // MARK: Bedienung links

    private var controls: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Button {
                    radio.toggle()
                } label: {
                    Image(systemName: radio.isOn ? "pause.fill" : "play.fill")
                        .font(.system(size: 18, weight: .semibold))
                        .frame(width: 44, height: 44)
                        .background(Circle().fill(radio.isOn ? Color.pink : Color.white.opacity(0.15)))
                        .foregroundStyle(radio.isOn ? Color.black : .white)
                }
                .buttonStyle(.plain)
                .disabled(radio.current == nil)
                .help(radio.isOn ? "Anhalten" : "Abspielen")

                VStack(alignment: .leading, spacing: 2) {
                    Text(radio.current?.name ?? "Kein Sender")
                        .font(.system(size: 12, weight: .semibold))
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(statusText)
                        .font(.system(size: 10))
                        .foregroundStyle(radio.state == .playing ? Color.pink : .white.opacity(0.5))
                }
                Spacer(minLength: 0)
                if let station = radio.current {
                    SaveButton(isSaved: radio.isSaved(station)) { radio.toggleSaved(station) }
                }
            }

            if let title = radio.nowPlaying {
                Text(title)
                    .font(.system(size: 10.5))
                    .foregroundStyle(.white.opacity(0.75))
                    .lineLimit(2)
                    .help(title)
            }

            HStack(spacing: 6) {
                Image(systemName: "speaker.fill")
                    .font(.system(size: 9))
                    .foregroundStyle(.white.opacity(0.5))
                Slider(value: $radio.volume, in: 0...1)
                    .controlSize(.small)
                Image(systemName: "speaker.wave.3.fill")
                    .font(.system(size: 9))
                    .foregroundStyle(.white.opacity(0.5))
            }

            if let error = radio.errorMessage {
                Text(error)
                    .font(.system(size: 10))
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }

            speakers
        }
        .padding(.top, 4)
    }

    // MARK: Lautsprecher

    /// Geräte am Mac direkt anklickbar, darunter immer sichtbar der Weg zu AirPlay.
    /// AirPlay-Lautsprecher einzeln aufzulisten geht nicht: macOS nennt sie nur in seinem eigenen Fenster.
    private var speakers: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("LAUTSPRECHER")
                .font(.system(size: 9, weight: .semibold))
                .foregroundStyle(.white.opacity(0.45))
            ViewThatFits(in: .vertical) {
                speakerRows
                ScrollView { speakerRows }
                    .scrollIndicators(.never)
            }
            AirPlayRow(player: radio.player, isSelected: radio.isAirPlay)
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .task { // nur solange der Tab offen ist
            while !Task.isCancelled {
                radio.checkRoute()
                try? await Task.sleep(for: .seconds(1.5))
            }
        }
    }

    private var speakerRows: some View {
        VStack(spacing: 2) {
            ForEach(outputs.devices) { device in
                speakerRow(device.id, name: device.name, symbol: device.systemImage, help: device.name)
            }
            if !radio.outputID.isEmpty, !outputs.devices.contains(where: { $0.id == radio.outputID }) {
                speakerRow(radio.outputID, name: radio.outputName, symbol: "speaker.slash",
                           help: "\(radio.outputName) ist nicht verbunden")
            }
        }
    }

    private func speakerRow(_ id: String, name: String, symbol: String, help: String) -> some View {
        let isSelected = radio.selectedDevice(defaultID: outputs.defaultID) == id
        return Button { radio.chooseDevice(id) } label: {
            SpeakerLabel(name: name, isSelected: isSelected) {
                Image(systemName: symbol).font(.system(size: 10))
            }
        }
        .buttonStyle(.plain)
        .help(help)
    }

    private var statusText: String {
        switch radio.state {
        case .stopped: return "aus"
        case .connecting: return "verbindet …"
        case .playing: return "läuft"
        }
    }

    // MARK: Suche

    private var searchBar: some View {
        HStack(spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.white.opacity(0.5))
                TextField("Sender suchen oder Adresse einfügen", text: $search.query)
                    .textFieldStyle(.plain)
                if !search.query.isEmpty {
                    Button { search.query = "" } label: {
                        Image(systemName: "xmark.circle.fill")
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.white.opacity(0.5))
                }
            }
            .font(.system(size: 12))
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 7))

            Button(search.isActive ? "Fertig" : "Beliebt") {
                search.isActive ? search.close() : search.showPopular()
            }
            .buttonStyle(.plain)
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(.white.opacity(0.6))
            .help(search.isActive ? "Zurück zu deinen Sendern" : "Meistgehörte Sender in deinem Land")
        }
    }

    @ViewBuilder private var results: some View {
        if !search.stations.isEmpty {
            ScrollView {
                LazyVStack(spacing: 4) {
                    ForEach(search.stations) { station in
                        StationRow(station: station,
                                   isPlaying: radio.isOn && station.id == radio.current?.id,
                                   isSaved: radio.isSaved(station),
                                   onPlay: { radio.select(station) },
                                   onSave: { radio.toggleSaved(station) })
                    }
                }
            }
            .scrollIndicators(.never)
        } else if search.isLoading {
            ProgressView()
                .controlSize(.small)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            note(search.failed ? "wifi.slash" : "magnifyingglass",
                 search.failed ? "Das Senderverzeichnis ist nicht erreichbar."
                               : "Keine Treffer. Such nach dem Sendernamen, z. B. „Fun Radio“.")
        }
    }

    // MARK: Gemerkte Sender

    @ViewBuilder private var favorites: some View {
        if radio.stations.isEmpty {
            note("star", "Noch keine Sender. Oben suchen und mit dem Stern merken.")
        } else {
            ScrollView {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 3), spacing: 6) {
                    ForEach(radio.stations) { station in
                        StationTile(station: station,
                                    isPlaying: radio.isOn && station.id == radio.current?.id,
                                    onPlay: { radio.select(station) },
                                    onRemove: { radio.toggleSaved(station) })
                    }
                }
            }
            .scrollIndicators(.never)
        }
    }

    private func note(_ symbol: String, _ text: String) -> some View {
        VStack(spacing: 6) {
            Image(systemName: symbol)
                .font(.system(size: 22))
            Text(text)
                .font(.system(size: 12))
                .multilineTextAlignment(.center)
        }
        .foregroundStyle(.white.opacity(0.4))
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// Zustand der Sendersuche; sucht erst, wenn kurz nicht getippt wurde.
@MainActor
final class RadioSearch: ObservableObject {
    @Published var query = "" {
        didSet { if query != oldValue { queryChanged() } }
    }
    @Published private(set) var stations: [RadioStation] = []
    @Published private(set) var isActive = false
    @Published private(set) var isLoading = false
    @Published private(set) var failed = false
    private var task: Task<Void, Never>?

    private func queryChanged() {
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return close() }
        if let own = RadioStation(address: text) {
            task?.cancel()
            isActive = true
            isLoading = false
            failed = false
            stations = [own]
            return
        }
        guard text.count >= 2 else { return }
        load(delay: 0.4) { try await RadioDirectory.search(name: text) }
    }

    func showPopular() {
        let country = Locale.current.region?.identifier ?? "DE"
        load(delay: 0) { try await RadioDirectory.popular(country: country) }
    }

    func close() {
        task?.cancel()
        isActive = false
        isLoading = false
        failed = false
        stations = []
        if !query.isEmpty { query = "" }
    }

    private func load(delay: Double, _ request: @escaping () async throws -> [RadioStation]) {
        task?.cancel()
        isActive = true
        isLoading = true
        failed = false
        task = Task {
            if delay > 0 { try? await Task.sleep(for: .seconds(delay)) }
            guard !Task.isCancelled else { return }
            let result = try? await request()
            guard !Task.isCancelled else { return }
            stations = result ?? []
            failed = result == nil
            isLoading = false
        }
    }
}

// MARK: Bausteine

private struct SaveButton: View {
    let isSaved: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: isSaved ? "star.fill" : "star")
                .font(.system(size: 12))
                .foregroundStyle(isSaved ? Color.yellow : .white.opacity(0.5))
                .frame(width: 22, height: 22)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(isSaved ? "Aus deinen Sendern entfernen" : "Sender merken")
    }
}

private struct StationRow: View {
    let station: RadioStation
    let isPlaying: Bool
    let isSaved: Bool
    let onPlay: () -> Void
    let onSave: () -> Void
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 8) {
            Button(action: onPlay) {
                HStack(spacing: 8) {
                    Image(systemName: isPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: 10))
                        .frame(width: 14)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(station.name)
                            .font(.system(size: 12, weight: .medium))
                            .lineLimit(1)
                        Text([station.countryName, station.quality].compactMap { $0 }.joined(separator: " · "))
                            .font(.system(size: 10))
                            .foregroundStyle(.white.opacity(0.45))
                            .lineLimit(1)
                    }
                    Spacer(minLength: 0)
                }
                .foregroundStyle(isPlaying ? Color.pink : .white)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(isPlaying ? "Anhalten" : "Anhören")
            SaveButton(isSaved: isSaved, action: onSave)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .background(Color.white.opacity(hovering ? 0.09 : 0.05), in: RoundedRectangle(cornerRadius: 7))
        .onHover { hovering = $0 }
    }
}

private struct StationTile: View {
    let station: RadioStation
    let isPlaying: Bool
    let onPlay: () -> Void
    let onRemove: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: onPlay) {
            VStack(spacing: 4) {
                Text(station.initials)
                    .font(.system(size: 11, weight: .bold))
                    .frame(width: 28, height: 28)
                    .background(Circle().fill(isPlaying ? Color.pink.opacity(0.3) : Color.white.opacity(0.12)))
                Text(station.name)
                    .font(.system(size: 10, weight: isPlaying ? .semibold : .regular))
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .minimumScaleFactor(0.85)
            }
            .foregroundStyle(isPlaying ? Color.pink : .white.opacity(0.85))
            .padding(.horizontal, 6)
            .frame(maxWidth: .infinity, minHeight: 68, maxHeight: 68)
            .background(
                RoundedRectangle(cornerRadius: 8)
                    .fill(Color.white.opacity(isPlaying ? 0.14 : (hovering ? 0.09 : 0.05)))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8)
                    .strokeBorder(Color.pink.opacity(isPlaying ? 0.6 : 0), lineWidth: 1)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .overlay(alignment: .topTrailing) {
            if hovering {
                Button(action: onRemove) {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 12))
                        .foregroundStyle(.white.opacity(0.6))
                        .padding(4)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Aus deinen Sendern entfernen")
            }
        }
        .onHover { hovering = $0 }
        .help(isPlaying ? "Anhalten" : "\(station.name) abspielen")
    }
}

/// Zeile in der Lautsprecherliste: Symbol, Name, Haken
private struct SpeakerLabel<Icon: View>: View {
    let name: String
    let isSelected: Bool
    @ViewBuilder let icon: Icon
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 6) {
            icon.frame(width: 16)
            Text(name)
                .font(.system(size: 11, weight: isSelected ? .semibold : .regular))
                .lineLimit(1)
                .minimumScaleFactor(0.85)
            Spacer(minLength: 0)
            if isSelected {
                Image(systemName: "checkmark")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(Color.pink)
            }
        }
        .foregroundStyle(.white.opacity(isSelected ? 1 : 0.7))
        .padding(.horizontal, 6)
        .frame(height: 21)
        .background(Color.white.opacity(isSelected ? 0.12 : (hovering ? 0.08 : 0)), in: RoundedRectangle(cornerRadius: 5))
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
    }
}

/// Öffnet die AirPlay-Auswahl von macOS; die ganze Zeile ist anklickbar. Das Symbol wird rosa, solange AirPlay läuft.
private struct AirPlayRow: View {
    let player: AVPlayer
    let isSelected: Bool
    @State private var picker = AVRoutePickerView()

    var body: some View {
        Button {
            picker.subviews.lazy.compactMap { $0 as? NSButton }.first?.performClick(nil)
        } label: {
            SpeakerLabel(name: "HomePod, Sonos …", isSelected: isSelected) {
                AirPlayButton(view: picker, player: player).frame(width: 16, height: 16)
            }
        }
        .buttonStyle(.plain)
        .help("AirPlay-Lautsprecher auswählen")
    }
}

/// AirPlay-Auswahl von macOS (Sonos, HomePod, Apple TV …), nur für das Radio.
/// Welcher Lautsprecher gewählt ist, verrät macOS der App nicht; das Fenster selbst zeigt es an.
private struct AirPlayButton: NSViewRepresentable {
    let view: AVRoutePickerView
    let player: AVPlayer
    @EnvironmentObject private var notch: NotchViewModel

    func makeCoordinator() -> Coordinator { Coordinator(notch: notch) }

    func makeNSView(context: Context) -> AVRoutePickerView {
        view.isRoutePickerButtonBordered = false
        view.setRoutePickerButtonColor(.white.withAlphaComponent(0.7), for: .normal)
        view.setRoutePickerButtonColor(.systemPink, for: .active)
        view.player = player
        view.delegate = context.coordinator
        return view
    }

    func updateNSView(_ view: AVRoutePickerView, context: Context) {
        if view.player !== player { view.player = player }
    }

    static func dismantleNSView(_ view: AVRoutePickerView, coordinator: Coordinator) {
        MainActor.assumeIsolated { coordinator.notch.isHeldOpen = false }
    }

    final class Coordinator: NSObject, AVRoutePickerViewDelegate {
        let notch: NotchViewModel

        init(notch: NotchViewModel) { self.notch = notch }

        func routePickerViewWillBeginPresentingRoutes(_ view: AVRoutePickerView) {
            MainActor.assumeIsolated {
                // Das Fenster ragt über den Notch hinaus; der soll dabei nicht zuklappen
                notch.isHeldOpen = true
                RadioPlayer.shared.willChooseAirPlay()
            }
        }

        func routePickerViewDidEndPresentingRoutes(_ view: AVRoutePickerView) {
            MainActor.assumeIsolated { notch.isHeldOpen = false }
        }
    }
}
