import Foundation
import IOKit

/// Liest die USB-C- und MagSafe-Anschlüsse aus der IORegistry (wie das Tool „WhatCable“):
/// Verbindungsart, E-Marker des Kabels, Netzteil-Angebot. Braucht keine Berechtigung.
///
/// Gelesen wird nur, solange der Tab sichtbar ist (alle 1,5 s).
@MainActor
final class CableStore: ObservableObject {
    static let shared = CableStore()
    static let tabID = "cable"

    /// `--cable-demo`: Beispielanschlüsse statt der echten
    let isDemo = CommandLine.arguments.contains("--cable-demo")

    @Published private(set) var ports: [CablePort] = []
    @Published private(set) var battery = BatteryState()

    private var timer: Timer?

    func startPolling() {
        refresh()
        guard timer == nil else { return }
        let t = Timer(timeInterval: 1.5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
        t.tolerance = 0.5
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    func stopPolling() {
        timer?.invalidate()
        timer = nil
    }

    func refresh() {
        let newPorts = isDemo ? Self.demoPorts : CableReader.ports()
        let newBattery = isDemo ? BatteryState(external: true, charging: true, full: false) : CableReader.battery()
        if newPorts != ports { ports = newPorts }
        if newBattery != battery { battery = newBattery }
    }
}

struct BatteryState: Equatable {
    var external = false
    var charging = false
    var full = false
}

// MARK: - IORegistry

enum CableReader {
    /// Klassen der Anschluss-Controller (M1/M2: AppleTC…, ab M3: AppleHPM…)
    private static let portClasses = [
        "AppleHPMInterfaceType10", "AppleHPMInterfaceType11", "AppleHPMInterfaceType12",
        "AppleHPMInterfaceType18", "AppleTCControllerType10", "AppleTCControllerType11",
    ]

    static func ports() -> [CablePort] {
        var ports: [String: CablePort] = [:]
        for cls in portClasses {
            forEach(cls) { entry in
                guard let port = readPort(entry) else { return }
                ports[port.id] = port
            }
        }
        guard !ports.isEmpty else { return [] }

        // Kabel (SOP′) und Gegenüber (SOP)
        for (cls, isCable) in [("IOPortTransportComponentCCUSBPDSOPp", true),
                               ("IOPortTransportComponentCCUSBPDSOP", false)] {
            forEach(cls) { entry in
                guard let key = parentKey(entry), ports[key] != nil, let identity = readIdentity(entry) else { return }
                if isCable { ports[key]?.cable = identity } else { ports[key]?.partner = identity }
            }
        }

        // Netzteil: Es kann mehrere Quellen geben (USB-PD, Type-C-Strom …) – die ausgehandelte zählt
        var sources: [String: [PowerSource]] = [:]
        forEach("IOPortFeaturePowerSource") { entry in
            guard let key = parentKey(entry), ports[key] != nil, let source = readPowerSource(entry) else { return }
            sources[key, default: []].append(source)
        }
        for (key, list) in sources {
            let options = list.max { $0.options.count < $1.options.count }?.options ?? []
            let winning = list.compactMap(\.winning).max { $0.milliwatts < $1.milliwatts }
            ports[key]?.power = PowerSource(options: options.sorted { $0.millivolts < $1.millivolts }, winning: winning)
        }

        return ports.values.sorted { a, b in
            a.kind == b.kind ? a.number < b.number : a.kind == .usbC
        }
    }

    static func battery() -> BatteryState {
        var state = BatteryState()
        forEach("AppleSmartBattery") { entry in
            state.external = bool(entry, "ExternalConnected")
            state.charging = bool(entry, "IsCharging")
            state.full = bool(entry, "FullyCharged")
        }
        return state
    }

    // MARK: Einzelne Knoten

    private static func readPort(_ entry: io_registry_entry_t) -> CablePort? {
        guard let description = value(entry, "PortTypeDescription") as? String,
              let type = int(entry, "PortType"), let number = int(entry, "PortNumber") else { return nil }
        let kind: CablePort.Kind
        if description == "USB-C" { kind = .usbC } else if description.hasPrefix("MagSafe") { kind = .magSafe } else { return nil }
        var port = CablePort(id: "\(type)/\(number)", kind: kind, number: number)
        port.connected = bool(entry, "ConnectionActive")
        port.transports = (value(entry, "TransportsActive") as? [String]) ?? []
        port.activeCable = bool(entry, "ActiveCable")
        port.opticalCable = bool(entry, "OpticalCable")
        port.overcurrentCount = int(entry, "Overcurrent Count") ?? 0
        return port
    }

    private static func parentKey(_ entry: io_registry_entry_t) -> String? {
        guard let type = int(entry, "ParentBuiltInPortType") ?? int(entry, "ParentPortType"),
              let number = int(entry, "ParentBuiltInPortNumber") ?? int(entry, "ParentPortNumber") else { return nil }
        return "\(type)/\(number)"
    }

    private static func readIdentity(_ entry: io_registry_entry_t) -> PDIdentity? {
        let metadata = value(entry, "Metadata") as? [String: Any] ?? [:]
        let vdos = (metadata["VDOs"] as? [Any] ?? []).compactMap(vdo)
        let vendor = (metadata["Vendor ID"] ?? metadata["Vendor ID (SOP1)"] ?? value(entry, "Vendor ID")) as? NSNumber
        let product = (metadata["Product ID"] ?? metadata["Product ID (SOP1)"] ?? value(entry, "Product ID")) as? NSNumber
        guard !vdos.isEmpty || vendor != nil else { return nil }
        return PDIdentity(vdos: vdos, vendorID: vendor?.intValue, productID: product?.intValue)
    }

    /// VDOs liegen als 4-Byte-Daten (Little Endian) vor, manchmal als Zahl
    private static func vdo(_ raw: Any) -> UInt32? {
        if let data = raw as? Data, data.count >= 4 {
            return data.prefix(4).enumerated().reduce(UInt32(0)) { $0 | UInt32($1.element) << (8 * UInt32($1.offset)) }
        }
        return (raw as? NSNumber)?.uint32Value
    }

    private static func readPowerSource(_ entry: io_registry_entry_t) -> PowerSource? {
        var items: [Any] = []
        if let set = value(entry, "PowerSourceOptions") as? NSSet { items = set.allObjects }
        else if let array = value(entry, "PowerSourceOptions") as? [Any] { items = array }
        let options = items.compactMap(option)
        let winning = value(entry, "WinningPowerSourceOption").flatMap(option)
        guard !options.isEmpty || winning != nil else { return nil }
        return PowerSource(options: options, winning: winning)
    }

    private static func option(_ raw: Any) -> PowerSource.Option? {
        guard let dict = raw as? [String: Any],
              let mv = (dict["Voltage (mV)"] as? NSNumber)?.intValue, mv > 0 else { return nil }
        let ma = (dict["Max Current (mA)"] as? NSNumber)?.intValue ?? 0
        let mw = (dict["Max Power (mW)"] as? NSNumber)?.intValue ?? mv * ma / 1000
        let cls = dict["Class"] as? String
        return PowerSource.Option(millivolts: mv, milliamps: ma, milliwatts: mw,
                                  isFixed: cls == nil || cls == "IOPortFeaturePowerSourceOptionFixed")
    }

    // MARK: Helfer

    private static func forEach(_ cls: String, _ body: (io_registry_entry_t) -> Void) {
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching(cls), &iterator) == KERN_SUCCESS else { return }
        defer { IOObjectRelease(iterator) }
        while case let entry = IOIteratorNext(iterator), entry != 0 {
            body(entry)
            IOObjectRelease(entry)
        }
    }

    /// Einzeln lesen statt alle Eigenschaften auf einmal (das ist bei manchen Knoten langsam/instabil)
    private static func value(_ entry: io_registry_entry_t, _ key: String) -> Any? {
        IORegistryEntryCreateCFProperty(entry, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue()
    }

    private static func int(_ entry: io_registry_entry_t, _ key: String) -> Int? {
        (value(entry, key) as? NSNumber)?.intValue
    }

    private static func bool(_ entry: io_registry_entry_t, _ key: String) -> Bool {
        (value(entry, key) as? NSNumber)?.boolValue ?? false
    }
}

// MARK: - Beispieldaten

extension CableStore {
    /// Thunderbolt-Dock mit 40-Gbit/s-Kabel, Netzteil mit zu schwachem Kabel, MagSafe leer
    static var demoPorts: [CablePort] {
        let fixed = { (v: Int, a: Int) in PowerSource.Option(millivolts: v * 1000, milliamps: a, milliwatts: v * a) }
        let charger96 = [fixed(5, 3000), fixed(9, 3000), fixed(15, 3000), fixed(20, 4800)]

        var dock = CablePort(id: "2/1", kind: .usbC, number: 1)
        dock.connected = true
        dock.transports = ["CC", "USB2", "USB3", "CIO", "DisplayPort"]
        // Passives Kabel, 40 Gbit/s, 5 A, 20 V, Hersteller Intel
        dock.cable = PDIdentity(vdos: [0x1800_8087, 0, 0x1234_0100, 0x0008_2043])
        // Dock: Hub, gibt Strom ab
        dock.partner = PDIdentity(vdos: [0x8800_2D01, 0, 0x0001_0000])
        dock.power = PowerSource(options: charger96, winning: fixed(20, 3000))

        var charger = CablePort(id: "2/2", kind: .usbC, number: 2)
        charger.connected = true
        charger.transports = ["CC"]
        // Passives Kabel, nur USB 2.0, 3 A → 60 W
        charger.cable = PDIdentity(vdos: [0x1800_291A, 0, 0x0042_0100, 0x0008_2020])
        charger.partner = PDIdentity(vdos: [0x0180_05AC, 0, 0x7020_0000])
        charger.power = PowerSource(options: charger96, winning: fixed(20, 3000))

        let magSafe = CablePort(id: "17/1", kind: .magSafe, number: 1)
        return [dock, charger, magSafe]
    }
}
