import AppKit
import SwiftUI
import UserNotifications

/// Countdown-Timer. Rechnet mit dem Endzeitpunkt (übersteht Ruhezustand und Neustart der App),
/// zeigt die Restzeit im zugeklappten Notch und meldet sich mit Ton, Mitteilung und
/// aufgeklapptem Notch, wenn er abgelaufen ist.
@MainActor
final class TimerStore: NSObject, ObservableObject {
    static let shared = TimerStore()
    static let tabID = "timer"

    enum Phase: Equatable {
        case idle
        case running(end: Date)
        case paused(remaining: TimeInterval)
        case finished
    }

    @Published private(set) var phase: Phase = .idle
    /// Eingestellte Dauer in Sekunden
    @Published var duration: TimeInterval {
        didSet { UserDefaults.standard.set(duration, forKey: Keys.duration) }
    }
    /// Optionale Bezeichnung, z. B. „Pizza“
    @Published var label: String {
        didSet { UserDefaults.standard.set(label, forKey: Keys.label) }
    }
    /// Gesamtdauer des laufenden Timers (inkl. „+1 Min“) für den Fortschritt
    @Published private(set) var total: TimeInterval = 0
    @Published private(set) var now = Date()

    weak var notch: NotchViewModel? {
        didSet { updateActivity() }
    }

    private var ticker: Timer?
    private var alarmTimer: Timer?
    private var alarmCount = 0
    private let notificationID = "notchy.timer"

    private enum Keys {
        static let duration = "timerDuration"
        static let label = "timerLabel"
        static let end = "timerEnd"
        static let pausedRemaining = "timerPausedRemaining"
        static let total = "timerTotal"
    }

    static let presets: [TimeInterval] = [1, 3, 5, 10, 15, 25, 30, 45, 60].map { $0 * 60 }

    private override init() {
        let defaults = UserDefaults.standard
        duration = defaults.object(forKey: Keys.duration) as? TimeInterval ?? 300
        label = defaults.string(forKey: Keys.label) ?? ""
        super.init()
        UNUserNotificationCenter.current().delegate = self
        restore()
    }

    // MARK: Werte

    var remaining: TimeInterval {
        switch phase {
        case .idle: duration
        case let .running(end): max(0, end.timeIntervalSince(now))
        case let .paused(remaining): remaining
        case .finished: 0
        }
    }

    var progress: Double {
        switch phase {
        case .idle: 0
        case .finished: 1
        default: total > 0 ? min(1, max(0, 1 - remaining / total)) : 0
        }
    }

    var endDate: Date? {
        if case let .running(end) = phase { return end }
        return nil
    }

    static func format(_ seconds: TimeInterval) -> String {
        let s = Int(seconds.rounded(.up))
        let h = s / 3600, m = (s % 3600) / 60, sec = s % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, sec) : String(format: "%02d:%02d", m, sec)
    }

    /// „7“ = 7 min, „7:30“ = 7 min 30 s, „1:30:00“ = 1 h 30 min, „90s“ = 90 s, „1h“ = 1 h
    static func parse(_ text: String) -> TimeInterval? {
        let t = text.trimmingCharacters(in: .whitespaces).lowercased().replacingOccurrences(of: ",", with: ".")
        guard !t.isEmpty else { return nil }
        if t.hasSuffix("s"), let v = Double(t.dropLast().trimmingCharacters(in: .whitespaces)) { return v }
        if t.hasSuffix("h"), let v = Double(t.dropLast().trimmingCharacters(in: .whitespaces)) { return v * 3600 }
        if t.hasSuffix("min"), let v = Double(t.dropLast(3).trimmingCharacters(in: .whitespaces)) { return v * 60 }
        let parts = t.split(separator: ":").map { Double($0) }
        guard !parts.isEmpty, parts.allSatisfy({ $0 != nil }) else { return nil }
        let n = parts.map { $0! }
        switch n.count {
        case 1: return n[0] * 60
        case 2: return n[0] * 60 + n[1]
        case 3: return n[0] * 3600 + n[1] * 60 + n[2]
        default: return nil
        }
    }

    // MARK: Steuerung

    func start() {
        guard duration >= 1 else { return }
        stopAlarm()
        total = duration
        phase = .running(end: Date().addingTimeInterval(duration))
        requestNotificationPermission()
        scheduleNotification()
        startTicker()
        persist()
    }

    func pause() {
        guard case let .running(end) = phase else { return }
        phase = .paused(remaining: max(0, end.timeIntervalSinceNow))
        stopTicker()
        cancelNotification()
        persist()
        updateActivity()
    }

    func resume() {
        guard case let .paused(remaining) = phase else { return }
        phase = .running(end: Date().addingTimeInterval(remaining))
        scheduleNotification()
        startTicker()
        persist()
    }

    func addMinute() {
        switch phase {
        case let .running(end):
            phase = .running(end: end.addingTimeInterval(60))
            total += 60
            scheduleNotification()
        case let .paused(remaining):
            phase = .paused(remaining: remaining + 60)
            total += 60
        case .finished:
            stopAlarm()
            total = 60
            phase = .running(end: Date().addingTimeInterval(60))
            scheduleNotification()
            startTicker()
        case .idle:
            duration += 60
        }
        persist()
        updateActivity()
    }

    func cancel() {
        let wasFinished = phase == .finished
        phase = .idle
        stopAlarm()
        cancelNotification()
        stopTicker()
        persist()
        updateActivity()
        if wasFinished { notch?.requestCollapse() }
    }

    /// Alarm beenden (abgelaufener Timer)
    func dismiss() {
        cancel()
    }

    // MARK: Ablauf

    private func startTicker() {
        now = Date()
        updateActivity()
        scheduleTick()
    }

    /// Weckt genau dann, wenn die angezeigte Sekunde umspringt (einmal pro Sekunde statt viermal).
    /// Jeder Schritt wird neu berechnet, damit es auch nach dem Ruhezustand wieder passt.
    private func scheduleTick() {
        stopTicker()
        guard case let .running(end) = phase else { return }
        let left = max(0, end.timeIntervalSinceNow)
        let untilNextSecond = left - (left.rounded(.up) - 1)
        // 5 ms später, damit die neue Sekunde sicher erreicht ist
        let t = Timer(timeInterval: max(0, untilNextSecond) + 0.005, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        t.tolerance = 0.02
        RunLoop.main.add(t, forMode: .common)
        ticker = t
    }

    private func stopTicker() {
        ticker?.invalidate()
        ticker = nil
    }

    private func tick() {
        now = Date()
        switch phase {
        case let .running(end) where end <= now:
            finish()
        case .running:
            updateActivity()
            scheduleTick()
        default:
            stopTicker()
        }
    }

    private func finish() {
        phase = .finished
        stopTicker()
        persist()
        updateActivity()
        startAlarm()
        notch?.requestExpand(tabID: Self.tabID)
    }

    private func startAlarm() {
        alarmCount = 0
        playAlarm()
        let t = Timer(timeInterval: 2.0, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.playAlarm() }
        }
        RunLoop.main.add(t, forMode: .common)
        alarmTimer = t
    }

    /// Spielt den Ton bis zu 15-mal (ca. 30 Sekunden)
    private func playAlarm() {
        guard phase == .finished, alarmCount < 15 else {
            alarmTimer?.invalidate()
            alarmTimer = nil
            return
        }
        alarmCount += 1
        NSSound(named: NSSound.Name("Glass"))?.play()
    }

    private func stopAlarm() {
        alarmTimer?.invalidate()
        alarmTimer = nil
    }

    // MARK: Live-Anzeige im Notch

    private func updateActivity() {
        guard let notch else { return }
        let activity: NotchActivity? = switch phase {
        case .idle:
            nil
        case .running:
            NotchActivity(systemImage: "timer", text: Self.format(remaining), tint: .orange)
        case .paused:
            NotchActivity(systemImage: "pause.fill", text: Self.format(remaining), tint: .white.opacity(0.6))
        case .finished:
            NotchActivity(systemImage: "bell.fill", text: "Fertig", tint: .red, isAlert: true)
        }
        notch.setActivity(activity, source: "timer", priority: 10)
    }

    // MARK: Speichern (läuft nach Neustart weiter)

    private func persist() {
        let d = UserDefaults.standard
        d.removeObject(forKey: Keys.end)
        d.removeObject(forKey: Keys.pausedRemaining)
        d.set(total, forKey: Keys.total)
        switch phase {
        case let .running(end): d.set(end.timeIntervalSince1970, forKey: Keys.end)
        case let .paused(remaining): d.set(remaining, forKey: Keys.pausedRemaining)
        default: break
        }
    }

    private func restore() {
        let d = UserDefaults.standard
        total = d.double(forKey: Keys.total)
        if let end = d.object(forKey: Keys.end) as? TimeInterval {
            let endDate = Date(timeIntervalSince1970: end)
            if endDate > Date() {
                phase = .running(end: endDate)
                startTicker()
            } else {
                phase = .idle // während Notchy aus war abgelaufen
                persist()
            }
        } else if let remaining = d.object(forKey: Keys.pausedRemaining) as? TimeInterval {
            phase = .paused(remaining: remaining)
        }
    }

    // MARK: Mitteilungen

    private func requestNotificationPermission() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    private func scheduleNotification() {
        guard case let .running(end) = phase else { return }
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [notificationID])
        let content = UNMutableNotificationContent()
        content.title = label.isEmpty ? "Timer abgelaufen" : label
        content.body = label.isEmpty ? "\(Self.format(total)) sind um." : "Timer abgelaufen (\(Self.format(total)))"
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: max(1, end.timeIntervalSinceNow), repeats: false)
        center.add(UNNotificationRequest(identifier: notificationID, content: content, trigger: trigger))
    }

    private func cancelNotification() {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [notificationID])
        center.removeDeliveredNotifications(withIdentifiers: [notificationID])
    }
}

extension TimerStore: UNUserNotificationCenterDelegate {
    /// Mitteilung auch zeigen, wenn Notchy gerade „vorne“ ist (Ton spielt Notchy selbst)
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
                                            willPresent notification: UNNotification,
                                            withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .list])
    }
}
