import AppKit
import EventKit
import SwiftUI

struct CalendarInfo: Identifiable, Equatable {
    let id: String
    let title: String
    let source: String
    let color: Color
}

struct CalendarEvent: Identifiable, Equatable {
    /// eventIdentifier + Beginn (Serientermine haben dieselbe eventIdentifier)
    let id: String
    let eventIdentifier: String?
    let title: String
    let start: Date
    let end: Date
    let isAllDay: Bool
    let calendarTitle: String
    let color: Color
    let location: String?
    /// Link zum Videocall (Zoom, Teams, Meet, Webex, FaceTime), falls gefunden
    let joinURL: URL?

    func isOngoing(at now: Date) -> Bool { start <= now && end > now }

    /// Zeitangabe in der Liste
    var timeText: String {
        if isAllDay { return "ganztägig" }
        return start.formatted(date: .omitted, time: .shortened)
    }

    var durationText: String {
        if isAllDay { return "" }
        return start.formatted(date: .omitted, time: .shortened) + " – " + end.formatted(date: .omitted, time: .shortened)
    }
}

/// Termine aus Apple Kalender über EventKit, plus Ankündigung im zugeklappten Notch.
@MainActor
final class CalendarStore: ObservableObject {
    static let shared = CalendarStore()
    static let tabID = "calendar"
    /// Ausgeblendete Kalender (kommagetrennte IDs)
    static let hiddenCalendarsKey = "calendarHidden"
    /// Bevorstehende Termine im zugeklappten Notch ankündigen
    static let liveActivityKey = "calendarLiveActivity"
    /// So viele Minuten vor Beginn erscheint die Ankündigung
    static let announceMinutes: Double = 15
    static let daysAhead = 7
    static let privacySettingsURL = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars")!

    enum Access { case notDetermined, granted, denied }

    @Published private(set) var access: Access
    @Published private(set) var calendars: [CalendarInfo] = []
    /// Termine der nächsten Tage, die noch nicht vorbei sind, nach Beginn sortiert
    @Published private(set) var events: [CalendarEvent] = []
    @Published var errorMessage: String?
    /// Zählt bei jedem Laden hoch, damit die Monatsübersicht neu abfragt
    @Published private(set) var revision = 0
    private var demoEvents: [CalendarEvent] = []

    weak var notch: NotchViewModel?
    /// `--calendar-demo`: Beispieltermine, kein Zugriff auf den echten Kalender
    let isDemo = CommandLine.arguments.contains("--calendar-demo")

    private let store = EKEventStore()
    private var observer: NSObjectProtocol?
    private lazy var changeThrottle = ReloadThrottle { [weak self] in self?.reload() }
    private var tick: Timer?

    private init() {
        access = isDemo ? .granted : Self.currentAccess()
        observer = NotificationCenter.default.addObserver(forName: .EKEventStoreChanged, object: store, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.changeThrottle.trigger() }
        }
        UserDefaults.standard.register(defaults: [Self.liveActivityKey: true])
    }

    /// Beim App-Start: laden (ohne nach Erlaubnis zu fragen) und die Ankündigung prüfen.
    func start() {
        reload()
        guard tick == nil else { return }
        let timer = Timer(timeInterval: 20, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.periodic() }
        }
        timer.tolerance = 5
        RunLoop.main.add(timer, forMode: .common)
        tick = timer
        updateActivity()
    }

    private var lastReloadDay = Calendar.current.startOfDay(for: Date())

    private func periodic() {
        let today = Calendar.current.startOfDay(for: Date())
        if today != lastReloadDay {
            lastReloadDay = today
            reload()
        } else {
            // Vorbei sind vorbei
            let now = Date()
            if events.contains(where: { $0.end <= now }) {
                events.removeAll { $0.end <= now }
            }
        }
        updateActivity()
    }

    // MARK: Berechtigung

    private static func currentAccess() -> Access {
        switch EKEventStore.authorizationStatus(for: .event) {
        case .fullAccess: .granted
        case .notDetermined: .notDetermined
        default: .denied
        }
    }

    func refreshAccess() {
        guard !isDemo else { return }
        let new = Self.currentAccess()
        if new != access {
            access = new
            reload()
        }
    }

    func requestAccess() {
        NSApp.activate(ignoringOtherApps: true)
        store.requestFullAccessToEvents { [weak self] _, error in
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard let self else { return }
                    if let error { self.errorMessage = error.localizedDescription }
                    self.access = Self.currentAccess()
                    self.reload()
                }
            }
        }
    }

    // MARK: Kalender ein-/ausblenden

    var hiddenCalendarIDs: Set<String> {
        Set((UserDefaults.standard.string(forKey: Self.hiddenCalendarsKey) ?? "").split(separator: ",").map(String.init))
    }

    func setCalendar(_ id: String, visible: Bool) {
        var hidden = hiddenCalendarIDs
        if visible { hidden.remove(id) } else { hidden.insert(id) }
        UserDefaults.standard.set(hidden.sorted().joined(separator: ","), forKey: Self.hiddenCalendarsKey)
        reload()
    }

    // MARK: Laden

    func reload() {
        revision += 1
        rangeCache.removeAll()
        if isDemo {
            loadDemo()
            return
        }
        guard access == .granted else {
            events = []
            updateActivity()
            return
        }
        let all = store.calendars(for: .event)
        calendars = all
            .map { CalendarInfo(id: $0.calendarIdentifier, title: $0.title, source: $0.source.title,
                                color: Color(cgColor: $0.cgColor)) }
            .sorted { ($0.source, $0.title) < ($1.source, $1.title) }
        let hidden = hiddenCalendarIDs
        let visible = all.filter { !hidden.contains($0.calendarIdentifier) }
        guard !visible.isEmpty else {
            events = []
            updateActivity()
            return
        }
        let now = Date()
        let startOfToday = Calendar.current.startOfDay(for: now)
        let end = Calendar.current.date(byAdding: .day, value: Self.daysAhead, to: startOfToday)!
        let predicate = store.predicateForEvents(withStart: startOfToday, end: end, calendars: visible)
        events = store.events(matching: predicate)
            .filter { $0.endDate > now && !Self.isDeclined($0) }
            .map(Self.makeEvent)
            .sorted(by: Self.order)
        updateActivity()
    }

    /// Nach Tag, dann ganztägige zuerst, dann nach Beginn
    static func order(_ a: CalendarEvent, _ b: CalendarEvent) -> Bool {
        let cal = Calendar.current
        // Ganztägige, die schon gestern begonnen haben, zählen zu heute
        let dayA = max(cal.startOfDay(for: a.start), cal.startOfDay(for: Date()))
        let dayB = max(cal.startOfDay(for: b.start), cal.startOfDay(for: Date()))
        if dayA != dayB { return dayA < dayB }
        if a.isAllDay != b.isAllDay { return a.isAllDay }
        return a.start < b.start
    }

    /// Alle Termine (auch vergangene) der sichtbaren Kalender in einem Zeitraum,
    /// z. B. für die Monatsübersicht oder einen gewählten Tag.
    /// Ergebnisse von `events(in:)` bis zum nächsten Laden. Die Monatsübersicht fragt bei jedem
    /// Neuzeichnen (Hover, Auswahl) dieselben 6 Wochen ab; ohne Cache liefe jedes Mal EventKit
    /// samt Link-Suche in den Notizen.
    private var rangeCache: [DateInterval: [CalendarEvent]] = [:]

    func events(in interval: DateInterval) -> [CalendarEvent] {
        if let cached = rangeCache[interval] { return cached }
        let result = loadEvents(in: interval)
        if rangeCache.count > 12 { rangeCache.removeAll() }
        rangeCache[interval] = result
        return result
    }

    private func loadEvents(in interval: DateInterval) -> [CalendarEvent] {
        if isDemo {
            return demoEvents.filter { $0.start < interval.end && $0.end > interval.start }.sorted(by: Self.order)
        }
        guard access == .granted else { return [] }
        let hidden = hiddenCalendarIDs
        let visible = store.calendars(for: .event).filter { !hidden.contains($0.calendarIdentifier) }
        guard !visible.isEmpty else { return [] }
        let predicate = store.predicateForEvents(withStart: interval.start, end: interval.end, calendars: visible)
        return store.events(matching: predicate)
            .filter { !Self.isDeclined($0) }
            .map(Self.makeEvent)
            .sorted(by: Self.order)
    }

    private static func isDeclined(_ event: EKEvent) -> Bool {
        event.attendees?.contains { $0.isCurrentUser && $0.participantStatus == .declined } ?? false
    }

    private static func makeEvent(_ e: EKEvent) -> CalendarEvent {
        CalendarEvent(id: (e.eventIdentifier ?? UUID().uuidString) + "@\(e.startDate.timeIntervalSince1970)",
                      eventIdentifier: e.eventIdentifier,
                      title: e.title?.isEmpty == false ? e.title! : "Ohne Titel",
                      start: e.startDate, end: e.endDate, isAllDay: e.isAllDay,
                      calendarTitle: e.calendar.title, color: Color(cgColor: e.calendar.cgColor),
                      location: e.location?.isEmpty == false ? e.location : nil,
                      joinURL: joinURL(in: [e.url?.absoluteString, e.location, e.notes]))
    }

    private static let meetingHosts = ["zoom.us", "teams.microsoft.com", "teams.live.com", "meet.google.com",
                                       "webex.com", "facetime.apple.com", "whereby.com", "meet.jit.si"]
    private static let linkDetector = try! NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue)

    /// Erster Link zu einem bekannten Videocall-Dienst
    static func joinURL(in texts: [String?]) -> URL? {
        for text in texts.compactMap({ $0 }) {
            let range = NSRange(text.startIndex..., in: text)
            for match in linkDetector.matches(in: text, range: range) {
                guard let url = match.url, let host = url.host()?.lowercased() else { continue }
                if meetingHosts.contains(where: { host == $0 || host.hasSuffix("." + $0) }) {
                    return url
                }
            }
        }
        return nil
    }

    // MARK: Aktionen

    func open(_ event: CalendarEvent) {
        if let id = event.eventIdentifier,
           let encoded = id.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed),
           let url = URL(string: "ical://ekevent/\(encoded)?method=show&options=more"),
           NSWorkspace.shared.open(url) {
            return
        }
        openCalendarApp()
    }

    func openCalendarApp() {
        if let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.iCal") {
            NSWorkspace.shared.openApplication(at: app, configuration: NSWorkspace.OpenConfiguration())
        }
    }

    func join(_ event: CalendarEvent) {
        guard let url = event.joinURL else { return }
        NSWorkspace.shared.open(url)
    }

    // MARK: Ankündigung im Notch

    /// Nächster Termin mit Uhrzeit, der in Kürze beginnt oder gerade begonnen hat
    var upcoming: CalendarEvent? {
        let now = Date()
        return events.first { event in
            guard !event.isAllDay else { return false }
            let untilStart = event.start.timeIntervalSince(now)
            return untilStart <= Self.announceMinutes * 60 && untilStart > -5 * 60 && event.end > now
        }
    }

    func updateActivity() {
        guard let notch else { return }
        var activity: NotchActivity?
        if UserDefaults.standard.bool(forKey: Self.liveActivityKey), TabRegistry.isEnabled(Self.tabID),
           let event = upcoming {
            let minutes = Int(ceil(event.start.timeIntervalSinceNow / 60))
            activity = NotchActivity(systemImage: event.joinURL != nil ? "video.fill" : "calendar",
                                     text: minutes > 0 ? "in \(minutes) Min" : "jetzt",
                                     tint: event.color)
        }
        notch.setActivity(activity, source: "calendar", priority: 5)
    }

    // MARK: Beispieldaten

    private func loadDemo() {
        let cal = Calendar.current
        let now = Date()
        let today = cal.startOfDay(for: now)
        func at(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
            cal.date(byAdding: DateComponents(day: day, hour: hour, minute: minute), to: today)!
        }
        let work = CalendarInfo(id: "work", title: "Arbeit", source: "iCloud", color: Color(hex: "#3B82F6"))
        let home = CalendarInfo(id: "home", title: "Privat", source: "iCloud", color: Color(hex: "#34C759"))
        let family = CalendarInfo(id: "family", title: "Familie", source: "iCloud", color: Color(hex: "#FF9500"))
        calendars = [work, home, family]
        let hidden = hiddenCalendarIDs
        func event(_ title: String, _ c: CalendarInfo, _ start: Date, minutes: Double, allDay: Bool = false,
                   location: String? = nil, join: String? = nil) -> CalendarEvent? {
            guard !hidden.contains(c.id) else { return nil }
            let end = allDay ? cal.date(byAdding: .day, value: 1, to: start)! : start.addingTimeInterval(minutes * 60)
            return CalendarEvent(id: title + "\(start)", eventIdentifier: nil, title: title, start: start, end: end,
                                 isAllDay: allDay, calendarTitle: c.title, color: c.color, location: location,
                                 joinURL: join.flatMap(URL.init(string:)))
        }
        let soon = now.addingTimeInterval(8 * 60)
        demoEvents = [
            event("Geburtstag Oma", family, today, minutes: 0, allDay: true),
            event("Design-Review", work, now.addingTimeInterval(-20 * 60), minutes: 50, location: "Raum 2"),
            event("Wochenplanung", work, soon, minutes: 30, join: "https://meet.google.com/abc-defg-hij"),
            event("Zahnarzt", home, at(0, 17, 30), minutes: 45, location: "Praxis Dr. Weber, Hauptstraße 12"),
            event("Laufen mit Tim", home, at(1, 7), minutes: 60),
            event("Kunden-Call", work, at(1, 14), minutes: 60, join: "https://zoom.us/j/123456789"),
            event("Elternabend", family, at(3, 19), minutes: 90, location: "Grundschule"),
            event("Team-Frühstück", work, at(-2, 9), minutes: 60),
            event("Steuerberater", home, at(-5, 11), minutes: 60),
            event("Urlaub", family, at(12, 0), minutes: 0, allDay: true),
            event("Jahresgespräch", work, at(15, 10), minutes: 60, join: "https://teams.microsoft.com/l/meetup-join/x"),
            event("Konzert", home, at(20, 20), minutes: 120, location: "Stadthalle"),
        ]
        .compactMap { $0 }
        .sorted(by: Self.order)
        let endOfWeek = cal.date(byAdding: .day, value: Self.daysAhead, to: today)!
        events = demoEvents.filter { $0.end > now && $0.start < endOfWeek }
        updateActivity()
    }
}
