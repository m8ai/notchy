import Foundation

/// Zustand eines USB-C- oder MagSafe-Anschlusses, wie ihn der Kabel-Tab zeigt.
struct CablePort: Identifiable, Equatable {
    enum Kind: Equatable { case usbC, magSafe }

    /// „PortType/PortNumber“ – so verweisen auch die Unterknoten (Kabel, Netzteil) auf den Anschluss
    let id: String
    let kind: Kind
    let number: Int
    var connected = false
    /// Aktive Verbindungsarten: „USB2“, „USB3“, „CIO“ (Thunderbolt/USB4), „DisplayPort“
    var transports: [String] = []
    var activeCable = false
    var opticalCable = false
    var overcurrentCount = 0
    /// E-Marker des Kabels (SOP′), nil = Kabel meldet sich nicht
    var cable: PDIdentity?
    /// Angeschlossenes Gerät/Netzteil (SOP)
    var partner: PDIdentity?
    var power: PowerSource?
    /// Registry-Name, z. B. „Port-USB-C@1“ – darüber hängen die USB-Controller-Ports am Anschluss
    var registryName = ""
    /// USB-Geräte an diesem Anschluss (auch hinter Hubs)
    var devices: [USBDevice] = []

    /// Geräte ohne Hubs
    var endDevices: [USBDevice] { devices.filter { !$0.isHub } }

    var name: String {
        switch kind {
        case .usbC: return "USB-C \(number)"
        case .magSafe: return "MagSafe"
        }
    }

    var hasThunderbolt: Bool { transports.contains("CIO") }
    var hasDisplay: Bool { transports.contains("DisplayPort") }
    var hasUSB3: Bool { transports.contains("USB3") }
    var hasUSB2: Bool { transports.contains("USB2") }
    var hasData: Bool { hasThunderbolt || hasDisplay || hasUSB3 || hasUSB2 }

    /// Verbindungsarten in lesbarer Form
    var transportLabels: [String] {
        transports.compactMap { t in
            switch t {
            case "USB2": return "USB 2"
            case "USB3": return "USB 3"
            case "CIO": return "Thunderbolt"
            case "DisplayPort": return "DisplayPort"
            default: return nil
            }
        }
    }
}

/// Netzteil-Angebot (Power Delivery): alle Spannungsstufen und die ausgehandelte
struct PowerSource: Equatable {
    struct Option: Equatable, Hashable {
        let millivolts: Int
        let milliamps: Int
        let milliwatts: Int
        var isFixed = true

        var watts: Double { Double(milliwatts) / 1000 }
        var label: String {
            let v = Double(millivolts) / 1000
            let a = Double(milliamps) / 1000
            return "\(Self.number(v)) V · \(Self.number(a)) A"
        }

        static func number(_ value: Double) -> String {
            value.formatted(.number.precision(.fractionLength(0...2)).locale(Locale(identifier: "de_DE")))
        }
    }

    var options: [Option]
    var winning: Option?

    var maxWatts: Double { options.map(\.watts).max() ?? winning?.watts ?? 0 }
}

/// Inhalt einer USB-PD-„Discover Identity“-Antwort (VDOs), entschlüsselt nach USB PD 3.x.
struct PDIdentity: Equatable {
    let vdos: [UInt32]
    var vendorID: Int
    var productID: Int

    init(vdos: [UInt32], vendorID: Int? = nil, productID: Int? = nil) {
        self.vdos = vdos
        let header = vdos.first ?? 0
        self.vendorID = vendorID ?? Int(header & 0xFFFF)
        self.productID = productID ?? (vdos.count > 2 ? Int(vdos[2] >> 16) : 0)
    }

    private var header: UInt32 { vdos.first ?? 0 }
    /// Produkttyp als UFP (Bits 29…27): 1 Hub, 2 Peripherie, 3 passives Kabel, 4 aktives Kabel, 6 VPD
    var ufpType: Int { Int((header >> 27) & 0b111) }
    /// Produkttyp als DFP (Bits 25…23): 1 Hub, 2 Host, 3 Netzteil
    var dfpType: Int { Int((header >> 23) & 0b111) }
    var isCable: Bool { (ufpType == 3 || ufpType == 4) && vdos.count > 3 }
    var isActiveCable: Bool { ufpType == 4 }
    /// XID aus dem Cert-Stat-VDO (USB-IF-Zertifizierung), 0 = keine
    var xid: UInt32 { vdos.count > 1 ? vdos[1] : 0 }

    private var cableVDO: UInt32? { isCable ? vdos[3] : nil }

    /// Höchste Datenrate (Bits 2…0)
    var speedCode: Int? { cableVDO.map { Int($0 & 0b111) } }
    var speedLabel: String? {
        switch speedCode {
        case 0: return "480 Mbit/s · USB 2.0"
        case 1: return "5 Gbit/s · USB 3"
        case 2: return "10 Gbit/s (USB4: 20)"
        case 3: return "40 Gbit/s · USB4/TB 4"
        case 4: return "80 Gbit/s · USB4/TB 5"
        case nil: return nil
        default: return "unbekannt"
        }
    }

    /// Strombelastbarkeit (Bits 6…5): 1 = 3 A, 2 = 5 A, 0 = USB-Standard (3 A)
    var maxAmps: Double? {
        guard let vdo = cableVDO else { return nil }
        return (vdo >> 5) & 0b11 == 2 ? 5 : 3
    }

    /// Höchste Spannung (Bits 10…9): 3 = 50 V (EPR), sonst 20 V
    var maxVolts: Int? {
        guard let vdo = cableVDO else { return nil }
        return (vdo >> 9) & 0b11 == 3 ? 50 : 20
    }

    /// Ungefähre Länge eines passiven Kabels aus der Signallaufzeit (Bits 16…13: 1 = < 10 ns ≈ 1 m … 8 = > 70 ns)
    var lengthLabel: String? {
        guard let vdo = cableVDO, !isActiveCable else { return nil }
        let latency = Int((vdo >> 13) & 0b1111)
        switch latency {
        case 1...7: return "ca. \(latency) m"
        case 8: return "über 7 m"
        default: return nil
        }
    }

    var supportsEPR: Bool { cableVDO.map { ($0 >> 17) & 1 == 1 } ?? false }

    /// Höchste Ladeleistung des Kabels. EPR endet bei 48 V × 5 A = 240 W.
    var maxWatts: Int? {
        guard let amps = maxAmps, let volts = maxVolts else { return nil }
        return Int((Double(min(volts, 48)) * amps).rounded())
    }

    /// Hersteller aus der Vendor-ID (nur bekannte, sonst die Nummer)
    var vendorLabel: String {
        if let name = Self.vendors[vendorID] { return name }
        return vendorID == 0 ? "unbekannt" : String(format: "VID 0x%04X", vendorID)
    }

    /// Art des Gegenübers (SOP)
    var partnerKind: String? {
        switch (ufpType, dfpType) {
        case (_, 3): return "Netzteil"
        case (1, _), (_, 1): return "Hub / Dock"
        case (2, _): return "USB-Gerät"
        case (_, 2): return "Computer"
        case (5, _): return "Adapter"
        default: return nil
        }
    }

    private static let vendors: [Int: String] = [
        0x05AC: "Apple", 0x8087: "Intel", 0x050D: "Belkin", 0x18D1: "Google", 0x04E8: "Samsung",
        0x17EF: "Lenovo", 0x413C: "Dell", 0x291A: "Anker", 0x046D: "Logitech", 0x045E: "Microsoft",
        0x054C: "Sony", 0x1004: "LG", 0x03F0: "HP", 0x0B05: "ASUS", 0x0BDA: "Realtek",
        0x2109: "VIA Labs", 0x04B4: "Cypress/Infineon", 0x0451: "Texas Instruments", 0x05E3: "Genesys Logic",
        0x0B95: "ASIX", 0x174C: "ASMedia", 0x1D5C: "Fresco Logic", 0x2D01: "CalDigit",
    ]
}

/// Was der Tab zu einem Anschluss sagt: Überschrift und Hinweise
extension CablePort {
    struct Hint: Equatable, Identifiable {
        enum Level { case warning, info }
        let level: Level
        let text: String
        var id: String { text }
    }

    var headline: (title: String, symbol: String) {
        guard connected else { return ("Nichts angeschlossen", "circle.dashed") }
        if hasThunderbolt { return ("Thunderbolt", "bolt.horizontal.fill") }
        if hasDisplay { return ("Display angeschlossen", "display") }
        if hasUSB3 { return ("USB-Gerät (USB 3)", "externaldrive.connected.to.line.below") }
        if hasUSB2 {
            return power != nil ? ("USB-Gerät (USB 2), lädt", "cable.connector") : ("USB-Gerät (USB 2)", "cable.connector")
        }
        if power != nil { return (kind == .magSafe ? "Lädt über MagSafe" : "Nur Laden", "bolt.fill") }
        return ("Verbunden", "cable.connector")
    }

    var hints: [Hint] {
        guard connected else { return [] }
        var result: [Hint] = []
        if overcurrentCount > 0 {
            result.append(Hint(level: .warning,
                               text: "Überstrom erkannt (\(overcurrentCount)×) – Kabel oder Gerät prüfen"))
        }
        if let power, power.maxWatts > 0, kind == .usbC {
            let charger = Int(power.maxWatts.rounded())
            // Kabelgrenze: aus dem E-Marker, ohne E-Marker höchstens 3 A (60 W)
            let cableWatts = cable?.isCable == true ? cable?.maxWatts : 60
            // Nur warnen, wenn das Kabel wirklich bremst: Netzteil kann mehr und die ausgehandelte
            // Leistung liegt an der Kabelgrenze (zieht der Mac ohnehin weniger, bremst nichts)
            if let cableWatts, Double(cableWatts) < power.maxWatts,
               power.winning.map({ $0.watts >= Double(cableWatts) - 2 }) ?? true {
                result.append(Hint(level: .warning, text: cable?.isCable == true
                    ? "Kabel bremst das Laden: Kabel bis \(cableWatts) W, Netzteil bis \(charger) W"
                    : "Kabel ohne E-Marker bremst das Laden: höchstens 60 W, Netzteil bis \(charger) W"))
            }
        }
        if let slow = endDevices.first(where: \.couldBeFaster) {
            // Gerät kann USB 3, läuft aber mit USB 2
            let text: String
            if cable?.speedCode == 0 {
                text = "Kabel kann nur USB 2.0 – \(slow.name) könnte schneller"
            } else if cable?.isCable != true {
                text = "\(slow.name) läuft nur mit USB 2.0 – vermutlich ein einfaches Ladekabel"
            } else {
                text = "\(slow.name) läuft nur mit USB 2.0 – Stecker, Hub oder Gerät prüfen"
            }
            result.append(Hint(level: .warning, text: text))
        } else if devices.isEmpty, hasUSB2, !hasUSB3, !hasThunderbolt, let speed = cable?.speedCode, speed >= 1 {
            result.append(Hint(level: .info, text: "Gerät läuft nur mit USB 2.0 – das Kabel könnte mehr"))
        }
        if !hasData, power == nil, kind == .usbC {
            result.append(Hint(level: .info, text: "Verbunden, aber weder Daten noch Strom"))
        }
        return result
    }
}

/// USB-Gerät an einem Anschluss (IOUSBHostDevice)
struct USBDevice: Identifiable, Equatable {
    let id: UInt64
    let name: String
    let vendor: String?
    /// Tatsächliche Verbindung in Bit/s (bei Geräten hinter Hubs höchstens so schnell wie der Hub)
    let linkSpeed: Int64
    /// USB-Version, die das Gerät kann (bcdUSB, z. B. 0x0320)
    let usbVersion: Int
    let isHub: Bool
    let viaHub: Bool

    /// Gerät kann USB 3, ist aber nur mit USB 2 (≤ 480 Mbit/s) verbunden
    var couldBeFaster: Bool { usbVersion >= 0x0300 && linkSpeed > 0 && linkSpeed <= 480_000_000 }

    var speedLabel: String {
        switch linkSpeed {
        case 0: return "–"
        case ..<1_000_000_000:
            let mbit = Double(linkSpeed) / 1_000_000
            return "\(PowerSource.Option.number(mbit)) Mbit/s"
        default:
            return "\(PowerSource.Option.number(Double(linkSpeed) / 1_000_000_000)) Gbit/s"
        }
    }
}
