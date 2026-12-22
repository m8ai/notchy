import AppKit
import EventKit
import SwiftUI

struct ReminderList: Identifiable, Equatable {
    let id: String
    let title: String
    let color: Color
}

struct ReminderItem: Identifiable, Equatable {
    let id: String // calendarItemIdentifier
    var title: String
    var due: Date?
    var dueHasTime: Bool
    var listTitle: String
    var listColor: Color
    /// EventKit: 0 = keine, 1 = hoch … 9 = niedrig
    var priority: Int
    var created: Date?
    var isCompleted = false

    var isOverdue: Bool {
        guard let due, !isCompleted else { return false }
        return dueHasTime ? due < Date() : due < Calendar.current.startOfDay(for: Date())
    }

    var dueText: String? {
        guard let due else { return nil }
        let cal = Calendar.current
        var text: String
        if cal.isDateInToday(due) {
            text = "Heute"
        } else if cal.isDateInTomorrow(due) {
            text = "Morgen"
        } else if cal.isDateInYesterday(due) {
            text = "Gestern"
        } else {
            text = due.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated))
        }
        if dueHasTime {
            text += ", " + due.formatted(date: .omitted, time: .shortened)
        }
        return text
    }

    /// "!!!" für hoch, "!!" für mittel, "!" für niedrig
    var priorityMarks: String? {
        switch priority {
        case 1...4: "!!!"
        case 5: "!!"
        case 6...9: "!"
        default: nil
        }
    }
}

/// Zugriff auf Apple Erinnerungen über EventKit.
@MainActor
final class RemindersStore: ObservableObject {
    static let shared = RemindersStore()
    static let selectedListKey = "remindersSelectedList" // "" = alle Listen
    static let privacySettingsURL = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Reminders")!

    enum Access { case notDetermined, granted, denied }

    enum DueOption: String, CaseIterable, Identifiable {
        case none, today, tomorrow, nextWeek
        var id: String { rawValue }

        var title: String {
            switch self {
            case .none: "Kein Datum"
            case .today: "Heute"
            case .tomorrow: "Morgen"
            case .nextWeek: "Nächste Woche"
            }
        }

        var date: Date? {
            let cal = Calendar.current
            let today = cal.startOfDay(for: Date())
            switch self {
            case .none: return nil
            case .today: return today
            case .tomorrow: return cal.date(byAdding: .day, value: 1, to: today)
            case .nextWeek:
                // nächster Montag
                return cal.nextDate(after: today, matching: DateComponents(weekday: 2), matchingPolicy: .nextTime)
            }
        }
    }

    @Published private(set) var access: Access = RemindersStore.currentAccess()
    @Published private(set) var lists: [ReminderList] = []
    @Published private(set) var items: [ReminderItem] = []
    /// Gerade abgehakte Einträge bleiben kurz sichtbar (und lassen sich zurücknehmen).
    @Published private(set) var recentlyCompleted: [String: ReminderItem] = [:]
    @Published var errorMessage: String?

    private let store = EKEventStore()
    private var observer: NSObjectProtocol?
    private lazy var changeThrottle = ReloadThrottle { [weak self] in self?.reload() }
    private var fetchGeneration = 0

    private init() {
        observer = NotificationCenter.default.addObserver(forName: .EKEventStoreChanged, object: store, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.changeThrottle.trigger() }
        }
        reload()
    }

    var selectedListID: String {
        UserDefaults.standard.string(forKey: Self.selectedListKey) ?? ""
    }

    /// Offene + gerade erledigte Einträge, sortiert
    var visibleItems: [ReminderItem] {
        let open = items.filter { recentlyCompleted[$0.id] == nil }
        return (open + recentlyCompleted.values).sorted(by: Self.order)
    }

    // MARK: Berechtigung

    private static func currentAccess() -> Access {
        switch EKEventStore.authorizationStatus(for: .reminder) {
        case .fullAccess: .granted
        case .notDetermined: .notDetermined
        default: .denied
        }
    }

    func refreshAccess() {
        let new = Self.currentAccess()
        if new != access {
            access = new
            reload()
        }
    }

    func requestAccess() {
        NSApp.activate(ignoringOtherApps: true)
        store.requestFullAccessToReminders { [weak self] _, error in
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

    // MARK: Laden

    func reload() {
        guard access == .granted else { return }
        let calendars = store.calendars(for: .reminder)
        lists = calendars
            .map { ReminderList(id: $0.calendarIdentifier, title: $0.title, color: Color(cgColor: $0.cgColor)) }
            .sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }

        var selected = calendars.filter { $0.calendarIdentifier == selectedListID }
        if selected.isEmpty {
            if !selectedListID.isEmpty {
                UserDefaults.standard.set("", forKey: Self.selectedListKey) // Liste gibt es nicht mehr
            }
            selected = calendars
        }
        guard !selected.isEmpty else {
            items = []
            return
        }

        fetchGeneration += 1
        let generation = fetchGeneration
        let predicate = store.predicateForIncompleteReminders(withDueDateStarting: nil, ending: nil, calendars: selected)
        store.fetchReminders(matching: predicate) { reminders in
            let mapped = (reminders ?? []).map(Self.makeItem)
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard generation == self.fetchGeneration else { return }
                    self.items = mapped.sorted(by: Self.order)
                }
            }
        }
    }

    nonisolated private static func makeItem(_ r: EKReminder) -> ReminderItem {
        let components = r.dueDateComponents
        let due = components.flatMap { Calendar.current.date(from: $0) }
        return ReminderItem(id: r.calendarItemIdentifier,
                            title: r.title ?? "",
                            due: due,
                            dueHasTime: components?.hour != nil,
                            listTitle: r.calendar?.title ?? "",
                            listColor: r.calendar.map { Color(cgColor: $0.cgColor) } ?? .gray,
                            priority: r.priority,
                            created: r.creationDate)
    }

    /// Fällige zuerst (nach Datum), dann nach Priorität, dann in Anlage-Reihenfolge.
    nonisolated private static func order(_ a: ReminderItem, _ b: ReminderItem) -> Bool {
        switch (a.due, b.due) {
        case let (x?, y?) where x != y: return x < y
        case (_?, nil): return true
        case (nil, _?): return false
        default: break
        }
        let pa = a.priority == 0 ? 10 : a.priority
        let pb = b.priority == 0 ? 10 : b.priority
        if pa != pb { return pa < pb }
        return (a.created ?? .distantPast) < (b.created ?? .distantPast)
    }

    // MARK: Ändern

    func toggle(_ item: ReminderItem) {
        guard let reminder = store.calendarItem(withIdentifier: item.id) as? EKReminder else { return }
        let completing = !item.isCompleted
        reminder.isCompleted = completing
        do {
            try store.save(reminder, commit: true)
        } catch {
            errorMessage = error.localizedDescription
            return
        }
        if completing {
            var done = item
            done.isCompleted = true
            recentlyCompleted[item.id] = done
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { [weak self] in
                MainActor.assumeIsolated {
                    guard let self, self.recentlyCompleted[item.id]?.isCompleted == true else { return }
                    withAnimation(.easeOut(duration: 0.2)) {
                        _ = self.recentlyCompleted.removeValue(forKey: item.id)
                    }
                }
            }
        } else {
            recentlyCompleted.removeValue(forKey: item.id)
        }
    }

    func add(title: String, due: DueOption) {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let reminder = EKReminder(eventStore: store)
        reminder.title = trimmed
        let selected = store.calendars(for: .reminder).first { $0.calendarIdentifier == selectedListID }
        guard let calendar = selected ?? store.defaultCalendarForNewReminders() else {
            errorMessage = "Keine Erinnerungsliste gefunden"
            return
        }
        reminder.calendar = calendar
        if let date = due.date {
            reminder.dueDateComponents = Calendar.current.dateComponents([.year, .month, .day], from: date)
        }
        do {
            try store.save(reminder, commit: true)
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func delete(_ item: ReminderItem) {
        guard let reminder = store.calendarItem(withIdentifier: item.id) as? EKReminder else { return }
        do {
            try store.remove(reminder, commit: true)
            recentlyCompleted.removeValue(forKey: item.id)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func openRemindersApp() {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.reminders") else { return }
        NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
    }
}
