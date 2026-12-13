import AppKit
import ApplicationServices

/// Scrollrichtung getrennt für Trackpad und Mausrad (Idee nach „Scroll Reverser“,
/// github.com/pilotmoon/Scroll-Reverser, Apache 2.0).
///
/// macOS kennt nur eine gemeinsame Einstellung „Natürliches Scrollen“. Ein Event-Tap dreht die
/// Scroll-Ereignisse der Geräteart um, die anders laufen soll. Trackpad und Magic Mouse liefern
/// stufenlose Ereignisse (`isContinuous`), ein Mausrad liefert Raster-Schritte – daran wird
/// unterschieden. Der Tap braucht „Bedienungshilfen“ und läuft auf einem eigenen Thread, damit
/// Scrollen nie auf den Haupt-Thread von Notchy warten muss.
@MainActor
final class ScrollReverser: ObservableObject {
    static let shared = ScrollReverser()
    static let tabID = "scroll"

    enum Direction: String, CaseIterable, Identifiable {
        case natural, classic
        var id: String { rawValue }
        var title: String { self == .natural ? "Natürlich" : "Klassisch" }
    }

    static let enabledKey = "scrollReverseEnabled"
    static let trackpadKey = "scrollTrackpadDirection"
    static let mouseKey = "scrollMouseDirection"
    static let horizontalKey = "scrollReverseHorizontal"

    @Published var isEnabled: Bool {
        didSet {
            defaults.set(isEnabled, forKey: Self.enabledKey)
            if isEnabled && !AXIsProcessTrusted() { requestAccessibility() }
            update()
        }
    }
    @Published var trackpad: Direction {
        didSet { defaults.set(trackpad.rawValue, forKey: Self.trackpadKey); update() }
    }
    @Published var mouse: Direction {
        didSet { defaults.set(mouse.rawValue, forKey: Self.mouseKey); update() }
    }
    /// Waagerecht genauso umkehren wie senkrecht
    @Published var horizontal: Bool {
        didSet { defaults.set(horizontal, forKey: Self.horizontalKey); update() }
    }

    @Published private(set) var isTrusted = AXIsProcessTrusted()
    @Published private(set) var isRunning = false
    /// Systemeinstellung „Natürliches Scrollen“ (gilt in macOS für alle Geräte gemeinsam)
    @Published private(set) var systemNatural = ScrollReverser.readSystemNatural()

    private let defaults = UserDefaults.standard
    private let state = ScrollTapState()
    private var tapThread: Thread?
    private var pollTimer: Timer?

    private init() {
        defaults.register(defaults: [
            Self.enabledKey: false,
            Self.trackpadKey: Direction.natural.rawValue,
            Self.mouseKey: Direction.classic.rawValue,
            Self.horizontalKey: true,
        ])
        isEnabled = defaults.bool(forKey: Self.enabledKey)
        trackpad = Direction(rawValue: defaults.string(forKey: Self.trackpadKey) ?? "") ?? .natural
        mouse = Direction(rawValue: defaults.string(forKey: Self.mouseKey) ?? "") ?? .classic
        horizontal = defaults.bool(forKey: Self.horizontalKey)
    }

    /// Beim App-Start: Tap einschalten, falls gewünscht. Beobachtet danach die Systemeinstellung
    /// und ob der Tab in den Einstellungen ausgeschaltet wird.
    func start() {
        DistributedNotificationCenter.default().addObserver(
            forName: Notification.Name("SwipeScrollDirectionDidChangeNotification"), object: nil, queue: .main
        ) { _ in
            MainActor.assumeIsolated { ScrollReverser.shared.refresh() }
        }
        NotificationCenter.default.addObserver(forName: UserDefaults.didChangeNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { ScrollReverser.shared.update() }
        }
        update()
    }

    /// Solange der Tab offen ist: Berechtigung und Systemeinstellung nachsehen (nach „Erlauben“
    /// kommt man aus den Systemeinstellungen meist über den Notch zurück).
    func startPolling() {
        refresh()
        guard pollTimer == nil else { return }
        let t = Timer(timeInterval: 1, repeats: true) { _ in
            MainActor.assumeIsolated { ScrollReverser.shared.refresh() }
        }
        t.tolerance = 0.3
        RunLoop.main.add(t, forMode: .common)
        pollTimer = t
    }

    func stopPolling() {
        pollTimer?.invalidate()
        pollTimer = nil
    }

    func refresh() {
        let natural = Self.readSystemNatural()
        if natural != systemNatural { systemNatural = natural }
        update()
    }

    func requestAccessibility() {
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        isTrusted = AXIsProcessTrustedWithOptions(options)
    }

    func openAccessibilitySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    /// Soll die Geräteart umgedreht werden? Nur wenn die Wunschrichtung von der Systemeinstellung abweicht.
    func reverses(_ direction: Direction) -> Bool {
        (direction == .natural) != systemNatural
    }

    // MARK: Tap

    func update() {
        let trusted = AXIsProcessTrusted()
        if trusted != isTrusted { isTrusted = trusted }
        state.config = ScrollTapState.Config(reverseContinuous: reverses(trackpad),
                                             reverseDiscrete: reverses(mouse),
                                             horizontal: horizontal)
        let wanted = isEnabled && trusted && TabRegistry.isEnabled(Self.tabID)
            && (state.config.reverseContinuous || state.config.reverseDiscrete)
        if wanted && tapThread == nil { installTap() }
        if !wanted && tapThread != nil { removeTap() }
        let running = tapThread != nil
        if running != isRunning { isRunning = running }
    }

    private func installTap() {
        let mask = CGEventMask(1 << CGEventType.scrollWheel.rawValue)
        guard let port = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .tailAppendEventTap,
                                           options: .defaultTap, eventsOfInterest: mask,
                                           callback: scrollTapCallback,
                                           userInfo: Unmanaged.passUnretained(state).toOpaque()) else {
            NSLog("Notchy: Scroll-Tap ließ sich nicht anlegen")
            return
        }
        state.port = port
        let state = self.state
        let thread = Thread {
            guard let port = state.port else { return }
            let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, port, 0)
            CFRunLoopAddSource(CFRunLoopGetCurrent(), source, .commonModes)
            state.runLoop = CFRunLoopGetCurrent()
            CGEvent.tapEnable(tap: port, enable: true)
            CFRunLoopRun()
        }
        thread.name = "Notchy Scroll-Tap"
        thread.qualityOfService = .userInteractive
        thread.start()
        tapThread = thread
    }

    private func removeTap() {
        if let port = state.port {
            CGEvent.tapEnable(tap: port, enable: false)
            CFMachPortInvalidate(port)
        }
        if let loop = state.runLoop { CFRunLoopStop(loop) }
        state.port = nil
        state.runLoop = nil
        tapThread = nil
    }

    nonisolated static func readSystemNatural() -> Bool {
        let key = "com.apple.swipescrolldirection" as CFString
        CFPreferencesAppSynchronize(kCFPreferencesAnyApplication)
        return (CFPreferencesCopyAppValue(key, kCFPreferencesAnyApplication) as? Bool) ?? true
    }

    /// Dreht die Bewegung eines Scroll-Ereignisses um. Erst alle Werte lesen: Setzt man
    /// `DeltaAxis`, rechnet macOS die Punkt- und Festkomma-Werte neu aus.
    nonisolated static func invert(_ event: CGEvent, vertical: Bool, horizontal: Bool) {
        let axes: [(CGEventField, CGEventField, CGEventField)] =
            (vertical ? [(.scrollWheelEventDeltaAxis1, .scrollWheelEventPointDeltaAxis1, .scrollWheelEventFixedPtDeltaAxis1)] : [])
            + (horizontal ? [(.scrollWheelEventDeltaAxis2, .scrollWheelEventPointDeltaAxis2, .scrollWheelEventFixedPtDeltaAxis2)] : [])
        for (delta, point, fixed) in axes {
            let d = event.getIntegerValueField(delta)
            let p = event.getIntegerValueField(point)
            let f = event.getDoubleValueField(fixed)
            event.setIntegerValueField(delta, value: -d)
            event.setIntegerValueField(point, value: -p)
            event.setDoubleValueField(fixed, value: -f)
        }
    }
}

/// Zustand, den der Tap-Thread liest – durch ein Lock geschützt
final class ScrollTapState: @unchecked Sendable {
    struct Config {
        var reverseContinuous = false
        var reverseDiscrete = false
        var horizontal = true
    }

    private let lock = NSLock()
    private var _config = Config()
    private var _port: CFMachPort?
    private var _runLoop: CFRunLoop?

    var config: Config {
        get { lock.withLock { _config } }
        set { lock.withLock { _config = newValue } }
    }
    var port: CFMachPort? {
        get { lock.withLock { _port } }
        set { lock.withLock { _port = newValue } }
    }
    var runLoop: CFRunLoop? {
        get { lock.withLock { _runLoop } }
        set { lock.withLock { _runLoop = newValue } }
    }
}

/// Läuft auf dem Tap-Thread, für jedes Scroll-Ereignis im System
private let scrollTapCallback: CGEventTapCallBack = { _, type, event, userInfo in
    guard let userInfo else { return Unmanaged.passUnretained(event) }
    let state = Unmanaged<ScrollTapState>.fromOpaque(userInfo).takeUnretainedValue()
    if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
        if let port = state.port { CGEvent.tapEnable(tap: port, enable: true) }
        return Unmanaged.passUnretained(event)
    }
    guard type == .scrollWheel else { return Unmanaged.passUnretained(event) }
    let config = state.config
    let continuous = event.getIntegerValueField(.scrollWheelEventIsContinuous) != 0
    if continuous ? config.reverseContinuous : config.reverseDiscrete {
        ScrollReverser.invert(event, vertical: true, horizontal: config.horizontal)
    }
    return Unmanaged.passUnretained(event)
}
