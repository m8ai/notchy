import SwiftUI

/// Kabel-Tab: Was steckt in welchem Anschluss, was kann das Kabel, wie wird geladen.
/// Idee nach „WhatCable“ (github.com/darrylmorley/whatcable, MIT).
struct CableTabView: View {
    @ObservedObject private var store = CableStore.shared
    @State private var selectedID: String?

    private var selected: CablePort? {
        store.ports.first { $0.id == selectedID }
            ?? store.ports.first(where: \.connected)
            ?? store.ports.first
    }

    var body: some View {
        Group {
            if store.ports.isEmpty {
                Text("Keine USB-C-Anschlüsse gefunden.\nDie Angaben gibt es nur auf Macs mit Apple-Chip.")
                    .font(.system(size: 12))
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.white.opacity(0.6))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                HStack(alignment: .top, spacing: 12) {
                    portList
                        .frame(width: 150)
                    if let port = selected {
                        PortDetail(port: port, battery: store.battery)
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    }
                }
            }
        }
        .onAppear { store.startPolling() }
        .onDisappear { store.stopPolling() }
    }

    private var portList: some View {
        VStack(spacing: 6) {
            ForEach(store.ports) { port in
                Button {
                    selectedID = port.id
                } label: {
                    PortRow(port: port, isSelected: port.id == selected?.id)
                }
                .buttonStyle(.plain)
            }
            Spacer(minLength: 0)
        }
    }
}

private struct PortRow: View {
    let port: CablePort
    let isSelected: Bool

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: port.kind == .magSafe ? "powerplug" : "cable.connector")
                .font(.system(size: 13))
                .frame(width: 18)
                .foregroundStyle(port.connected ? Color.green : .white.opacity(0.4))
            VStack(alignment: .leading, spacing: 1) {
                Text(port.name)
                    .font(.system(size: 12, weight: .semibold))
                Text(port.connected ? port.headline.title : "frei")
                    .font(.system(size: 10))
                    .foregroundStyle(.white.opacity(0.55))
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
            if port.hints.contains(where: { $0.level == .warning }) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 10))
                    .foregroundStyle(.orange)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color.white.opacity(isSelected ? 0.14 : 0.05)))
        .contentShape(Rectangle())
    }
}

private struct PortDetail: View {
    let port: CablePort
    let battery: BatteryState

    var body: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 10) {
                Label(port.headline.title, systemImage: port.headline.symbol)
                    .font(.system(size: 14, weight: .semibold))

                ForEach(port.hints) { hint in
                    HStack(alignment: .top, spacing: 6) {
                        Image(systemName: hint.level == .warning ? "exclamationmark.triangle.fill" : "info.circle.fill")
                            .foregroundStyle(hint.level == .warning ? Color.orange : .blue)
                        Text(hint.text)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .font(.system(size: 11))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 6)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: 7)
                        .fill((hint.level == .warning ? Color.orange : .blue).opacity(0.14)))
                }

                if port.connected {
                    HStack(alignment: .top, spacing: 16) {
                        VStack(alignment: .leading, spacing: 10) {
                            cableSection
                            devicesSection
                            connectionSection
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        VStack(alignment: .leading, spacing: 10) {
                            powerSection
                            partnerSection
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                } else {
                    Text("Steck ein Kabel ein – hier steht dann, was es kann und wie schnell geladen wird.")
                        .font(.system(size: 11))
                        .foregroundStyle(.white.opacity(0.5))
                }
            }
        }
    }

    // MARK: Abschnitte

    @ViewBuilder private var cableSection: some View {
        Section(title: "Kabel") {
            if let cable = port.cable, cable.isCable {
                if let speed = cable.speedLabel { Row("Daten", speed) }
                if let watts = cable.maxWatts, let amps = cable.maxAmps {
                    Row("Strom", "\(watts) W (\(Int(amps)) A\(cable.supportsEPR ? ", EPR" : ""))")
                }
                let kind = cable.isActiveCable || port.activeCable
                    ? (port.opticalCable ? "aktiv, optisch" : "aktiv") : "passiv"
                Row("Art", [kind, cable.lengthLabel].compactMap { $0 }.joined(separator: " · "))
                Row("E-Marker", cable.vendorLabel)
                if cable.xid != 0 { Row("USB-IF", "zertifiziert (XID \(cable.xid))") }
            } else if port.kind == .magSafe {
                Row("Art", "MagSafe-Kabel")
            } else {
                Text("Kein E-Marker – meist ein einfaches Kabel (USB 2.0, bis 60 W)")
                    .font(.system(size: 11))
                    .foregroundStyle(.white.opacity(0.6))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    @ViewBuilder private var connectionSection: some View {
        let labels = port.transportLabels
        if !labels.isEmpty {
            Section(title: "Verbindung") {
                Text(labels.joined(separator: " · "))
                    .font(.system(size: 11))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    @ViewBuilder private var devicesSection: some View {
        let devices = port.endDevices
        if !devices.isEmpty {
            Section(title: "USB-Geräte") {
                ForEach(devices) { device in
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        VStack(alignment: .leading, spacing: 0) {
                            Text(device.name)
                                .lineLimit(1)
                            if let vendor = device.vendor, !vendor.isEmpty {
                                Text(vendor)
                                    .font(.system(size: 9))
                                    .foregroundStyle(.white.opacity(0.45))
                                    .lineLimit(1)
                            }
                        }
                        Spacer(minLength: 4)
                        if device.couldBeFaster {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .font(.system(size: 9))
                                .foregroundStyle(.orange)
                                .help("Kann USB 3, läuft aber nur mit USB 2.0")
                        }
                        Text(device.speedLabel)
                            .monospacedDigit()
                            .foregroundStyle(device.couldBeFaster ? Color.orange : .white.opacity(0.8))
                    }
                    .font(.system(size: 11))
                }
                if let hub = port.devices.first(where: \.isHub) {
                    Text("über \(hub.name)")
                        .font(.system(size: 9))
                        .foregroundStyle(.white.opacity(0.45))
                }
            }
        }
    }

    @ViewBuilder private var powerSection: some View {
        if let power = port.power {
            Section(title: "Netzteil") {
                if power.maxWatts > 0 { Row("Maximal", "\(Int(power.maxWatts.rounded())) W") }
                if let winning = power.winning {
                    Row("Aktuell", "\(Int(winning.watts.rounded())) W · \(winning.label)")
                }
                if battery.external {
                    Row("Akku", battery.full ? "voll" : (battery.charging ? "lädt" : "lädt nicht"))
                }
                if !power.options.isEmpty {
                    FlowChips(options: power.options, winning: power.winning)
                        .padding(.top, 2)
                }
            }
        }
    }

    @ViewBuilder private var partnerSection: some View {
        if let partner = port.partner {
            Section(title: "Gerät") {
                if let kind = partner.partnerKind { Row("Art", kind) }
                Row("Hersteller", partner.vendorLabel)
                if partner.productID != 0 { Row("Produkt", String(format: "0x%04X", partner.productID)) }
            }
        }
    }
}

private struct Section<Content: View>: View {
    let title: String
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title.uppercased())
                .font(.system(size: 9, weight: .semibold))
                .foregroundStyle(.white.opacity(0.45))
            content
        }
    }
}

private struct Row: View {
    let label: String
    let value: String
    init(_ label: String, _ value: String) {
        self.label = label
        self.value = value
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(label)
                .foregroundStyle(.white.opacity(0.5))
                .frame(width: 62, alignment: .leading)
            Text(value)
                .fixedSize(horizontal: false, vertical: true)
        }
        .font(.system(size: 11))
    }
}

/// Spannungsstufen des Netzteils, die ausgehandelte hervorgehoben
private struct FlowChips: View {
    let options: [PowerSource.Option]
    let winning: PowerSource.Option?

    var body: some View {
        let columns = [GridItem(.adaptive(minimum: 72), spacing: 4)]
        LazyVGrid(columns: columns, alignment: .leading, spacing: 4) {
            ForEach(options, id: \.self) { option in
                let active = option.millivolts == winning?.millivolts
                Text(option.label)
                    .font(.system(size: 9, weight: active ? .semibold : .regular).monospacedDigit())
                    .padding(.horizontal, 6)
                    .padding(.vertical, 3)
                    .frame(maxWidth: .infinity)
                    .background(Capsule().fill(active ? Color.green.opacity(0.35) : Color.white.opacity(0.08)))
            }
        }
    }
}
