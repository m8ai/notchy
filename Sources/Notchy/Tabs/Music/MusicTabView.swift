import SwiftUI

struct MusicTabView: View {
    @ObservedObject private var music = MusicController.shared

    var body: some View {
        Group {
            if music.runningPlayers.isEmpty {
                launcher
            } else {
                player
            }
        }
        .onAppear { music.startPolling() }
        .onDisappear { music.stopPolling() }
    }

    // MARK: Kein Player offen

    private var launcher: some View {
        VStack(spacing: 10) {
            Text("Kein Musik-Player geöffnet")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.white.opacity(0.6))
            HStack(spacing: 12) {
                ForEach(MusicPlayer.allCases.filter(\.isInstalled)) { player in
                    Button {
                        music.launch(player)
                    } label: {
                        VStack(spacing: 4) {
                            if let icon = player.icon {
                                Image(nsImage: icon).resizable().frame(width: 40, height: 40)
                            }
                            Text(player.displayName).font(.system(size: 11))
                        }
                        .frame(width: 96, height: 76)
                        .background(RoundedRectangle(cornerRadius: 10).fill(Color.white.opacity(0.07)))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: Player

    private var player: some View {
        let np = music.nowPlaying
        return HStack(alignment: .top, spacing: 16) {
            artwork(np)
                .frame(width: 150, height: 150)
                .clipShape(RoundedRectangle(cornerRadius: 10))
                .shadow(color: .black.opacity(0.5), radius: 8, y: 3)

            VStack(alignment: .leading, spacing: 6) {
                playerPicker
                banners
                Spacer(minLength: 0)

                if let np, !np.title.isEmpty {
                    Text(np.title)
                        .font(.system(size: 16, weight: .bold))
                        .lineLimit(2)
                    if !np.artist.isEmpty {
                        Text(np.artist)
                            .font(.system(size: 13))
                            .foregroundStyle(.white.opacity(0.7))
                            .lineLimit(1)
                    }
                    if !np.album.isEmpty {
                        Text(np.album)
                            .font(.system(size: 11))
                            .foregroundStyle(.white.opacity(0.45))
                            .lineLimit(1)
                    }
                } else {
                    Text(music.activePlayer == .tidal ? "Nichts erkannt – läuft gerade ein Titel?" : "Nichts wird abgespielt")
                        .font(.system(size: 13))
                        .foregroundStyle(.white.opacity(0.5))
                }

                if let np, let duration = np.duration, duration > 0 {
                    ProgressLine(nowPlaying: np, duration: duration)
                        .padding(.top, 2)
                }

                Spacer(minLength: 0)
                controls(np)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.top, 4)
    }

    @ViewBuilder
    private func artwork(_ np: NowPlaying?) -> some View {
        if let image = music.artwork {
            Image(nsImage: image).resizable().aspectRatio(contentMode: .fill)
        } else {
            ZStack {
                RoundedRectangle(cornerRadius: 10).fill(Color.white.opacity(0.08))
                if let icon = (np?.player ?? music.activePlayer)?.icon {
                    Image(nsImage: icon).resizable().frame(width: 64, height: 64).opacity(0.8)
                } else {
                    Image(systemName: "music.note").font(.system(size: 40)).foregroundStyle(.white.opacity(0.3))
                }
            }
        }
    }

    @ViewBuilder
    private var playerPicker: some View {
        let active = music.activePlayer
        if music.runningPlayers.count > 1 {
            Menu {
                Button {
                    music.selectedPlayer = nil
                } label: {
                    if music.selectedPlayer == nil { Label("Automatisch", systemImage: "checkmark") } else { Text("Automatisch") }
                }
                Divider()
                ForEach(music.runningPlayers) { player in
                    Button {
                        music.selectedPlayer = player
                    } label: {
                        if music.selectedPlayer == player { Label(player.displayName, systemImage: "checkmark") } else { Text(player.displayName) }
                    }
                }
            } label: {
                playerLabel(active)
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.visible)
            .fixedSize()
            .help("Player wählen (automatisch = der gerade spielt)")
        } else {
            playerLabel(active)
        }
    }

    private func playerLabel(_ player: MusicPlayer?) -> some View {
        HStack(spacing: 5) {
            if let icon = player?.icon {
                Image(nsImage: icon).resizable().frame(width: 14, height: 14)
            }
            Text(player?.displayName ?? "")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.white.opacity(0.6))
        }
    }

    @ViewBuilder
    private var banners: some View {
        if let player = music.activePlayer, music.automationDenied.contains(player) {
            Banner(text: "Notchy darf \(player.displayName) nicht steuern (Automation).",
                   button: "Einstellungen") { music.retryAutomation() }
        } else if music.activePlayer == .tidal && !music.accessibilityGranted {
            Banner(text: "Für Tidal braucht Notchy „Bedienungshilfen“ (Medientasten).",
                   button: "Erlauben") { music.requestAccessibility() }
        }
    }

    private func controls(_ np: NowPlaying?) -> some View {
        HStack(spacing: 22) {
            ControlButton(systemImage: "backward.fill", size: 16, help: "Zurück") { music.send(.previous) }
            ControlButton(systemImage: playPauseIcon(np), size: 24, help: "Wiedergabe/Pause") { music.send(.playPause) }
            ControlButton(systemImage: "forward.fill", size: 16, help: "Weiter") { music.send(.next) }
        }
        .padding(.bottom, 4)
    }

    private func playPauseIcon(_ np: NowPlaying?) -> String {
        switch np?.isPlaying {
        case true?: "pause.fill"
        case false?: "play.fill"
        case nil: "playpause.fill"
        }
    }
}

private struct ProgressLine: View {
    let nowPlaying: NowPlaying
    let duration: Double

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let position = nowPlaying.currentPosition(at: context.date) ?? 0
            VStack(spacing: 3) {
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.white.opacity(0.15))
                        Capsule().fill(Color.white.opacity(0.75))
                            .frame(width: geo.size.width * min(max(position / duration, 0), 1))
                    }
                }
                .frame(height: 4)
                HStack {
                    Text(Self.format(position))
                    Spacer()
                    Text("-" + Self.format(max(duration - position, 0)))
                }
                .font(.system(size: 10).monospacedDigit())
                .foregroundStyle(.white.opacity(0.45))
            }
        }
    }

    static func format(_ seconds: Double) -> String {
        let s = Int(seconds.rounded(.down))
        return String(format: "%d:%02d", s / 60, s % 60)
    }
}

private struct ControlButton: View {
    let systemImage: String
    let size: CGFloat
    let help: String
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: size))
                .frame(width: size + 18, height: size + 14)
                .background(Circle().fill(Color.white.opacity(hovering ? 0.12 : 0)))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .help(help)
        .onHover { hovering = $0 }
    }
}

private struct Banner: View {
    let text: String
    let button: String
    let action: () -> Void

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.yellow)
            Text(text).font(.system(size: 10)).lineLimit(2)
            Spacer(minLength: 2)
            Button(button, action: action).controlSize(.mini)
        }
        .padding(6)
        .background(Color.yellow.opacity(0.12), in: RoundedRectangle(cornerRadius: 7))
    }
}
