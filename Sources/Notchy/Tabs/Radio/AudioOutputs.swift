import CoreAudio
import Foundation

/// Ein Ausgabegerät des Macs (eingebaut, Kopfhörer, Bluetooth, USB, HDMI …).
struct AudioOutput: Identifiable, Equatable {
    /// Dauerhafte Kennung von Core Audio; passt zu `AVPlayer.audioOutputDeviceUniqueID`
    let id: String
    let name: String
    /// SF-Symbol passend zur Anschlussart
    var systemImage = "hifispeaker"
}

/// Liste der Ausgabegeräte und das aktuelle Standardgerät, über Core Audio aktuell gehalten.
/// AirPlay-Lautsprecher stehen hier nicht: Die findet nur die Auswahl von macOS (`AVRoutePickerView`).
@MainActor
final class AudioOutputs: ObservableObject {
    static let shared = AudioOutputs()

    @Published private(set) var devices: [AudioOutput] = []
    @Published private(set) var defaultID: String?
    /// Name des Standardgeräts, auch wenn es virtuell ist und nicht in der Liste steht
    @Published private(set) var defaultName: String?
    /// Kennungen aller Ausgabegeräte, auch der ausgeblendeten
    private(set) var allIDs: Set<String> = []
    var onChange: (() -> Void)?
    private var started = false

    /// Erst beim Öffnen des Radio-Tabs bzw. beim Abspielen, damit Notchy sonst nichts davon lädt
    func start() {
        guard !started else { return }
        started = true
        refresh()
        for selector in [kAudioHardwarePropertyDevices, kAudioHardwarePropertyDefaultOutputDevice] {
            var address = Self.address(selector)
            AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &address, .main) { _, _ in
                MainActor.assumeIsolated {
                    AudioOutputs.shared.refresh()
                    AudioOutputs.shared.onChange?()
                }
            }
        }
    }

    private func refresh() {
        let system = AudioObjectID(kAudioObjectSystemObject)
        var address = Self.address(kAudioHardwarePropertyDevices)
        var size: UInt32 = 0
        AudioObjectGetPropertyDataSize(system, &address, 0, nil, &size)
        var ids = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        if !ids.isEmpty { AudioObjectGetPropertyData(system, &address, 0, nil, &size, &ids) }

        var list: [AudioOutput] = []
        var all: Set<String> = []
        for id in ids where Self.hasOutput(id) {
            guard let uid = Self.string(id, kAudioDevicePropertyDeviceUID) else { continue }
            all.insert(uid)
            // Virtuelle Geräte (z. B. „Microsoft Teams Audio“) sind keine Lautsprecher, ebenso das
            // Hilfsgerät, das AVAudioEngine für die Hintergrundgeräusche anlegt
            guard !uid.hasPrefix("CADefaultDeviceAggregate"),
                  Self.number(id, kAudioDevicePropertyTransportType) != kAudioDeviceTransportTypeVirtual,
                  Self.number(id, kAudioDevicePropertyIsHidden) != 1 else { continue }
            // „MacBook Air-Lautsprecher“ passt nicht in die Zeile
            let name = uid == "BuiltInSpeakerDevice" ? "Mac-Lautsprecher" : Self.string(id, kAudioObjectPropertyName)
            list.append(AudioOutput(id: uid, name: name ?? uid,
                                    systemImage: Self.symbol(uid, Self.number(id, kAudioDevicePropertyTransportType))))
        }
        if CommandLine.arguments.contains("--radio-demo") { // nur für die Ansicht, nicht abspielbar
            list += [AudioOutput(id: "demo1", name: "AirPods Pro", systemImage: "headphones"),
                     AudioOutput(id: "demo2", name: "LG HDR 4K mit langem Namen", systemImage: "display"),
                     AudioOutput(id: "demo3", name: "USB-Lautsprecher")]
        }
        allIDs = all
        if devices != list { devices = list }

        let current = Self.number(system, kAudioHardwarePropertyDefaultOutputDevice) ?? 0
        let uid = current == 0 ? nil : Self.string(current, kAudioDevicePropertyDeviceUID)
        if defaultID != uid {
            defaultID = uid
            defaultName = current == 0 ? nil : Self.string(current, kAudioObjectPropertyName)
        }
    }

    /// Gibt Notchy gerade Ton auf einem Gerät am Mac aus? Bei AirPlay läuft der Ton nicht darüber.
    /// nil, wenn macOS dazu nichts sagt.
    static func isPlayingLocally() -> Bool? {
        var address = address(kAudioHardwarePropertyTranslatePIDToProcessObject)
        var pid = ProcessInfo.processInfo.processIdentifier
        var process = AudioObjectID(0)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address,
                                         UInt32(MemoryLayout<pid_t>.size), &pid, &size, &process) == noErr,
              process != 0, let running = number(process, kAudioProcessPropertyIsRunningOutput) else { return nil }
        guard running == 1 else { return false }
        var list = Self.address(kAudioProcessPropertyDevices, kAudioObjectPropertyScopeOutput)
        size = 0
        guard AudioObjectGetPropertyDataSize(process, &list, 0, nil, &size) == noErr else { return nil }
        var ids = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        if !ids.isEmpty { AudioObjectGetPropertyData(process, &list, 0, nil, &size, &ids) }
        return ids.contains { number($0, kAudioDevicePropertyTransportType) != kAudioDeviceTransportTypeAirPlay }
    }

    private static func symbol(_ uid: String, _ transport: UInt32?) -> String {
        switch transport {
        case kAudioDeviceTransportTypeBuiltIn: return uid.contains("Headphone") ? "headphones" : "laptopcomputer"
        case kAudioDeviceTransportTypeBluetooth, kAudioDeviceTransportTypeBluetoothLE: return "headphones"
        case kAudioDeviceTransportTypeHDMI, kAudioDeviceTransportTypeDisplayPort: return "display"
        case kAudioDeviceTransportTypeAirPlay: return "airplayaudio"
        default: return "hifispeaker"
        }
    }

    // MARK: Core Audio

    private static func address(_ selector: AudioObjectPropertySelector,
                                _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }

    private static func hasOutput(_ id: AudioObjectID) -> Bool {
        var a = address(kAudioDevicePropertyStreams, kAudioObjectPropertyScopeOutput)
        var size: UInt32 = 0
        return AudioObjectGetPropertyDataSize(id, &a, 0, nil, &size) == noErr && size > 0
    }

    private static func string(_ id: AudioObjectID, _ selector: AudioObjectPropertySelector) -> String? {
        var a = address(selector)
        var value: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(id, &a, 0, nil, &size, &value) == noErr else { return nil }
        return value?.takeRetainedValue() as String?
    }

    private static func number(_ id: AudioObjectID, _ selector: AudioObjectPropertySelector) -> UInt32? {
        var a = address(selector)
        var value: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        return AudioObjectGetPropertyData(id, &a, 0, nil, &size, &value) == noErr ? value : nil
    }
}
