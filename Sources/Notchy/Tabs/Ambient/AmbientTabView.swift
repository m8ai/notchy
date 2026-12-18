import SwiftUI

/// Hintergrundgeräusche: Klang wählen, abspielen, Lautstärke, Timer.
struct AmbientTabView: View {
    @ObservedObject private var player = AmbientPlayer.shared

    var body: some View {
        if AmbientSound.available.isEmpty {
            Text("Auf diesem Mac sind keine Hintergrundgeräusche von macOS vorhanden.")
                .font(.system(size: 12))
                .foregroundStyle(.white.opacity(0.6))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            HStack(alignment: .top, spacing: 14) {
                controls
                    .frame(width: 168)
                grid
            }
        }
    }

    // MARK: Bedienung links

    private var controls: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Button {
                    player.toggle()
                } label: {
                    Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: 18, weight: .semibold))
                        .frame(width: 44, height: 44)
                        .background(Circle().fill(player.isPlaying ? Color.teal : Color.white.opacity(0.15)))
                        .foregroundStyle(player.isPlaying ? Color.black : .white)
                }
                .buttonStyle(.plain)
                .help(player.isPlaying ? "Anhalten" : "Abspielen")

                VStack(alignment: .leading, spacing: 2) {
                    Text(player.current.title)
                        .font(.system(size: 12, weight: .semibold))
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(statusText)
                        .font(.system(size: 10))
                        .foregroundStyle(player.isPlaying ? Color.teal : .white.opacity(0.5))
                }
            }

            HStack(spacing: 6) {
                Image(systemName: "speaker.fill")
                    .font(.system(size: 9))
                    .foregroundStyle(.white.opacity(0.5))
                Slider(value: $player.volume, in: 0...1)
                    .controlSize(.small)
                Image(systemName: "speaker.wave.3.fill")
                    .font(.system(size: 9))
                    .foregroundStyle(.white.opacity(0.5))
            }

            VStack(alignment: .leading, spacing: 4) {
                Text("STOPPEN NACH")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.45))
                Picker("", selection: $player.stopAfter) {
                    ForEach(AmbientPlayer.stopOptions, id: \.self) { minutes in
                        Text(Self.stopLabel(minutes)).tag(minutes)
                    }
                }
                .labelsHidden()
                .controlSize(.small)
                .frame(width: 120)
            }

            if let error = player.errorMessage {
                Text(error)
                    .font(.system(size: 10))
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(.top, 4)
    }

    private var statusText: String {
        guard player.isPlaying else { return "aus" }
        if let end = player.stopDate {
            return "läuft bis \(end.formatted(date: .omitted, time: .shortened))"
        }
        return "läuft"
    }

    static func stopLabel(_ minutes: Int) -> String {
        switch minutes {
        case 0: return "Nie"
        case ..<60: return "\(minutes) Minuten"
        case 60: return "1 Stunde"
        default:
            let hours = Double(minutes) / 60
            return "\(PowerSource.Option.number(hours)) Stunden"
        }
    }

    // MARK: Klänge rechts

    private var grid: some View {
        let columns = Array(repeating: GridItem(.flexible(), spacing: 6), count: 4)
        return LazyVGrid(columns: columns, spacing: 6) {
            ForEach(AmbientSound.available) { sound in
                SoundTile(sound: sound,
                          isSelected: sound == player.current,
                          isPlaying: sound == player.current && player.isPlaying) {
                    player.select(sound)
                }
            }
        }
    }
}

private struct SoundTile: View {
    let sound: AmbientSound
    let isSelected: Bool
    let isPlaying: Bool
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Image(systemName: sound.systemImage)
                    .font(.system(size: 15))
                    .frame(height: 18)
                Text(sound.title)
                    .font(.system(size: 9.5, weight: isSelected ? .semibold : .regular))
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .minimumScaleFactor(0.85)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .foregroundStyle(isPlaying ? Color.teal : .white.opacity(isSelected ? 1 : 0.8))
            .padding(.horizontal, 4)
            // Symbol und Name mittig in der Kachel, alle Kacheln gleich hoch
            .frame(maxWidth: .infinity, minHeight: 58, maxHeight: 58)
            .background(
                RoundedRectangle(cornerRadius: 8)
                    .fill(Color.white.opacity(isSelected ? 0.14 : (hovering ? 0.09 : 0.05)))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8)
                    .strokeBorder(Color.teal.opacity(isPlaying ? 0.6 : 0), lineWidth: 1)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(isPlaying ? "Anhalten" : "\(sound.title) abspielen")
    }
}
