import SwiftUI

/// Scroll-Tab: Richtung für Trackpad und Mausrad getrennt einstellen.
struct ScrollTabView: View {
    @ObservedObject private var scroll = ScrollReverser.shared

    var body: some View {
        HStack(alignment: .top, spacing: 16) {
            VStack(alignment: .leading, spacing: 10) {
                Toggle(isOn: $scroll.isEnabled) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Scrollrichtung anpassen")
                            .font(.system(size: 13, weight: .semibold))
                        Text(statusText)
                            .font(.system(size: 11))
                            .foregroundStyle(statusColor)
                    }
                }
                .toggleStyle(.switch)
                .controlSize(.small)

                if scroll.isEnabled && !scroll.isTrusted {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Zum Umkehren braucht Notchy „Bedienungshilfen“.")
                            .font(.system(size: 11))
                            .fixedSize(horizontal: false, vertical: true)
                        HStack(spacing: 6) {
                            smallButton("Erlauben") { scroll.requestAccessibility() }
                            smallButton("Einstellungen") { scroll.openAccessibilitySettings() }
                        }
                    }
                    .padding(8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: 8).fill(Color.orange.opacity(0.15)))
                }

                Text("macOS: „Natürliches Scrollen“ ist \(scroll.systemNatural ? "an" : "aus") – für Trackpad und Maus gemeinsam. Hier lässt sich beides getrennt wählen.")
                    .font(.system(size: 11))
                    .foregroundStyle(.white.opacity(0.5))
                    .fixedSize(horizontal: false, vertical: true)

                Spacer(minLength: 0)

                Text("Idee nach Scroll Reverser (pilotmoon)")
                    .font(.system(size: 9))
                    .foregroundStyle(.white.opacity(0.3))
            }
            .frame(width: 190, alignment: .leading)

            VStack(alignment: .leading, spacing: 12) {
                deviceRow(title: "Trackpad", detail: "auch Magic Mouse", symbol: "rectangle.and.hand.point.up.left",
                          selection: $scroll.trackpad)
                deviceRow(title: "Mausrad", detail: "Maus mit Raster", symbol: "computermouse",
                          selection: $scroll.mouse)

                Toggle("Waagerecht genauso umkehren", isOn: $scroll.horizontal)
                    .toggleStyle(.checkbox)
                    .font(.system(size: 11))

                VStack(alignment: .leading, spacing: 3) {
                    legend("Natürlich", "Inhalt folgt den Fingern, wie am iPhone")
                    legend("Klassisch", "Rad nach unten = Seite nach unten")
                }
            }
            .disabled(!scroll.isEnabled)
            .opacity(scroll.isEnabled ? 1 : 0.45)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 6)
        .padding(.top, 2)
        .onAppear { scroll.startPolling() }
        .onDisappear { scroll.stopPolling() }
    }

    private var statusText: String {
        if !scroll.isEnabled { return "Aus – es gilt die Systemeinstellung" }
        if !scroll.isTrusted { return "Wartet auf Berechtigung" }
        if scroll.isRunning { return "Aktiv" }
        return "Nichts umzukehren – beides wie im System"
    }

    private var statusColor: Color {
        if scroll.isEnabled && !scroll.isTrusted { return .orange }
        return scroll.isRunning ? .green : .white.opacity(0.5)
    }

    private func deviceRow(title: String, detail: String, symbol: String,
                           selection: Binding<ScrollReverser.Direction>) -> some View {
        HStack(spacing: 10) {
            Image(systemName: symbol)
                .font(.system(size: 16))
                .frame(width: 24)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.system(size: 12, weight: .semibold))
                Text(scroll.isEnabled && scroll.reverses(selection.wrappedValue) ? "wird umgekehrt" : detail)
                    .font(.system(size: 10))
                    .foregroundStyle(.white.opacity(0.5))
                    .lineLimit(1)
            }
            .fixedSize()
            Spacer(minLength: 8)
            Picker("", selection: selection) {
                ForEach(ScrollReverser.Direction.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(width: 150)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(RoundedRectangle(cornerRadius: 9).fill(Color.white.opacity(0.06)))
    }

    private func legend(_ title: String, _ text: String) -> some View {
        (Text(title + ": ").fontWeight(.semibold) + Text(text))
            .font(.system(size: 10))
            .foregroundStyle(.white.opacity(0.5))
    }

    private func smallButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 11, weight: .medium))
                .padding(.horizontal, 10)
                .padding(.vertical, 3)
                .background(Capsule().fill(Color.white.opacity(0.15)))
        }
        .buttonStyle(.plain)
    }
}
