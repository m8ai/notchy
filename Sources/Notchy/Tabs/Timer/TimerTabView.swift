import SwiftUI

struct TimerTabView: View {
    @ObservedObject private var timer = TimerStore.shared
    @State private var customText = ""
    @FocusState private var customFocused: Bool

    var body: some View {
        HStack(alignment: .center, spacing: 20) {
            ring
                .frame(width: 150, height: 150)
            VStack(alignment: .leading, spacing: 10) {
                switch timer.phase {
                case .idle: setup
                case .running, .paused: runningControls
                case .finished: finishedControls
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 6)
        .frame(maxHeight: .infinity)
    }

    // MARK: Ring

    private var ring: some View {
        let finished = timer.phase == .finished
        let tint: Color = finished ? .red : (timer.phase == .idle ? .white.opacity(0.25) : .orange)
        return ZStack {
            Circle()
                .stroke(Color.white.opacity(0.1), lineWidth: 8)
            Circle()
                .trim(from: 0, to: timer.phase == .idle ? 1 : 1 - timer.progress + (finished ? 1 : 0))
                .stroke(tint, style: StrokeStyle(lineWidth: 8, lineCap: .round))
                .rotationEffect(.degrees(-90))
                // Nur bei kurzen Timern gleiten lassen: Bei langen ist ein Schritt kaum 1 pt groß,
                // und eine ständig laufende Animation kostete über 10 % CPU.
                .animation(timer.total <= 120 ? .linear(duration: 0.25) : nil, value: timer.progress)
            VStack(spacing: 2) {
                Text(finished ? "Fertig" : TimerStore.format(timer.remaining))
                    .font(.system(size: timer.remaining >= 3600 ? 26 : 32, weight: .semibold).monospacedDigit())
                    .foregroundStyle(finished ? .red : .white)
                if timer.phase == .idle {
                    HStack(spacing: 14) {
                        stepButton("minus", help: "1 Minute weniger") { timer.duration = max(60, timer.duration - 60) }
                        stepButton("plus", help: "1 Minute mehr") { timer.duration += 60 }
                    }
                    .padding(.top, 2)
                } else if let end = timer.endDate {
                    Text("bis \(end.formatted(date: .omitted, time: .shortened))")
                        .font(.system(size: 11))
                        .foregroundStyle(.white.opacity(0.5))
                } else if case .paused = timer.phase {
                    Text("pausiert")
                        .font(.system(size: 11))
                        .foregroundStyle(.white.opacity(0.5))
                }
            }
        }
    }

    private func stepButton(_ symbol: String, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 11, weight: .bold))
                .frame(width: 24, height: 20)
                .background(Capsule().fill(Color.white.opacity(0.1)))
        }
        .buttonStyle(.plain)
        .help(help)
    }

    // MARK: Einstellen

    private var setup: some View {
        VStack(alignment: .leading, spacing: 10) {
            TextField("Bezeichnung (optional), z. B. Pizza", text: $timer.label)
                .textFieldStyle(.plain)
                .font(.system(size: 12))
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 7))

            let columns = Array(repeating: GridItem(.flexible(), spacing: 6), count: 5)
            LazyVGrid(columns: columns, spacing: 6) {
                ForEach(TimerStore.presets, id: \.self) { preset in
                    Chip(title: "\(Int(preset / 60)) min", isSelected: timer.duration == preset) {
                        timer.duration = preset
                    }
                }
            }

            HStack(spacing: 8) {
                TextField("Eigene Zeit: 7:30, 90s, 1h …", text: $customText)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12))
                    .focused($customFocused)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 5)
                    .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 7))
                    .onSubmit { applyCustom(start: true) }
                    .onChange(of: customText) { _, _ in applyCustom(start: false) }
                Button {
                    applyCustom(start: true)
                } label: {
                    Label("Start", systemImage: "play.fill")
                        .font(.system(size: 12, weight: .semibold))
                        .padding(.horizontal, 14)
                        .padding(.vertical, 5)
                        .background(Capsule().fill(Color.orange))
                        .foregroundStyle(.black)
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func applyCustom(start: Bool) {
        if let seconds = TimerStore.parse(customText), seconds >= 1 {
            timer.duration = seconds
        }
        if start {
            customText = ""
            customFocused = false
            timer.start()
        }
    }

    // MARK: Läuft

    private var runningControls: some View {
        VStack(alignment: .leading, spacing: 12) {
            if !timer.label.isEmpty {
                Text(timer.label)
                    .font(.system(size: 18, weight: .bold))
                    .lineLimit(1)
            }
            Text("Gesamt \(TimerStore.format(timer.total))")
                .font(.system(size: 11))
                .foregroundStyle(.white.opacity(0.5))
            HStack(spacing: 8) {
                if case .paused = timer.phase {
                    BigButton(title: "Weiter", systemImage: "play.fill", tint: .orange) { timer.resume() }
                } else {
                    BigButton(title: "Pause", systemImage: "pause.fill", tint: .white.opacity(0.15)) { timer.pause() }
                }
                BigButton(title: "+1 Min", systemImage: "plus", tint: .white.opacity(0.15)) { timer.addMinute() }
                BigButton(title: "Abbrechen", systemImage: "xmark", tint: .white.opacity(0.15)) { timer.cancel() }
            }
        }
    }

    // MARK: Abgelaufen

    private var finishedControls: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(timer.label.isEmpty ? "Zeit ist um!" : "\(timer.label) – fertig!")
                .font(.system(size: 18, weight: .bold))
                .lineLimit(1)
            HStack(spacing: 8) {
                BigButton(title: "Stopp", systemImage: "stop.fill", tint: .red) { timer.dismiss() }
                BigButton(title: "+1 Min", systemImage: "plus", tint: .white.opacity(0.15)) { timer.addMinute() }
                BigButton(title: "Nochmal", systemImage: "arrow.clockwise", tint: .white.opacity(0.15)) { timer.start() }
            }
        }
    }
}

private struct Chip: View {
    let title: String
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 11, weight: .medium))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 5)
                .background(RoundedRectangle(cornerRadius: 6)
                    .fill(isSelected ? Color.orange.opacity(0.85) : Color.white.opacity(0.08)))
                .foregroundStyle(isSelected ? .black : .white)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

private struct BigButton: View {
    let title: String
    let systemImage: String
    let tint: Color
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Label(title, systemImage: systemImage)
                .font(.system(size: 12, weight: .semibold))
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .background(Capsule().fill(tint))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}
