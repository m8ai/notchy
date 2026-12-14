import SwiftUI

struct CalendarTabView: View {
    @ObservedObject private var store = CalendarStore.shared

    var body: some View {
        Group {
            switch store.access {
            case .granted: content
            case .notDetermined: permissionRequest
            case .denied: permissionDenied
            }
        }
        .onAppear {
            store.refreshAccess()
            store.reload()
        }
    }

    // MARK: Inhalt

    @State private var displayedMonth = Date()
    /// Gewählter Tag in der Monatsübersicht (nil = nächste 7 Tage)
    @State private var selectedDay: Date?

    private var content: some View {
        HStack(alignment: .top, spacing: 14) {
            MonthGrid(month: $displayedMonth, selectedDay: $selectedDay, revision: store.revision)
                .frame(width: 236)

            Rectangle()
                .fill(Color.white.opacity(0.08))
                .frame(width: 1)

            VStack(spacing: 6) {
                listHeader
                TimelineView(.periodic(from: .now, by: 30)) { context in
                    if let day = selectedDay {
                        dayList(day, now: context.date)
                    } else {
                        eventList(now: context.date)
                    }
                }
            }
        }
        // Etwas Abstand zur Tab-Leiste, wirkt ruhiger
        .padding(.top, 6)
    }

    private var listHeader: some View {
        HStack(spacing: 8) {
            if let day = selectedDay {
                Text(day.formatted(.dateTime.weekday(.wide).day().month(.wide)))
                    .font(.system(size: 12, weight: .semibold))
                Button {
                    withAnimation(.easeOut(duration: 0.15)) { selectedDay = nil }
                } label: {
                    Image(systemName: "xmark.circle.fill")
                }
                .buttonStyle(.plain)
                .foregroundStyle(.white.opacity(0.45))
                .help("Zurück zu den nächsten \(CalendarStore.daysAhead) Tagen")
            } else {
                Text("Nächste \(CalendarStore.daysAhead) Tage")
                    .font(.system(size: 12, weight: .semibold))
            }
            Spacer(minLength: 4)
            if let error = store.errorMessage {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
                    .help(error)
            }
            Button {
                store.openCalendarApp()
            } label: {
                Image(systemName: "arrow.up.forward.app")
            }
            .buttonStyle(.plain)
            .foregroundStyle(.white.opacity(0.55))
            .help("Kalender-App öffnen")
        }
        .font(.system(size: 11))
        .frame(height: 20)
    }

    @ViewBuilder
    private func dayList(_ day: Date, now: Date) -> some View {
        let start = Calendar.current.startOfDay(for: day)
        let end = Calendar.current.date(byAdding: .day, value: 1, to: start)!
        let events = store.events(in: DateInterval(start: start, end: end))
        if events.isEmpty {
            emptyState("Keine Termine an diesem Tag")
        } else {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 2) {
                    ForEach(events) { event in
                        EventRow(event: event, now: now)
                            .opacity(event.end <= now ? 0.45 : 1)
                    }
                }
            }
            .scrollIndicators(.never)
        }
    }

    @ViewBuilder
    private func eventList(now: Date) -> some View {
        let days = groupedByDay(store.events.filter { $0.end > now }, now: now)
        if days.isEmpty {
            emptyState("Keine Termine in den nächsten \(CalendarStore.daysAhead) Tagen")
        } else {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 2) {
                    ForEach(days, id: \.day) { group in
                        DayHeader(day: group.day)
                        ForEach(group.events) { event in
                            EventRow(event: event, now: now)
                        }
                    }
                }
            }
            .scrollIndicators(.never)
        }
    }

    private func emptyState(_ text: String) -> some View {
        VStack(spacing: 6) {
            Image(systemName: "calendar")
                .font(.system(size: 20))
            Text(text)
                .font(.system(size: 12))
        }
        .foregroundStyle(.white.opacity(0.4))
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func groupedByDay(_ events: [CalendarEvent], now: Date) -> [(day: Date, events: [CalendarEvent])] {
        let cal = Calendar.current
        let today = cal.startOfDay(for: now)
        var result: [(day: Date, events: [CalendarEvent])] = []
        for event in events {
            let day = max(cal.startOfDay(for: event.start), today)
            if let last = result.indices.last, result[last].day == day {
                result[last].events.append(event)
            } else {
                result.append((day, [event]))
            }
        }
        return result
    }

    // MARK: Berechtigung

    private var permissionRequest: some View {
        VStack(spacing: 8) {
            Image(systemName: "calendar")
                .font(.system(size: 24))
            Text("Notchy braucht Zugriff auf deinen Kalender.")
                .font(.system(size: 12, weight: .semibold))
            Text("Nur zum Anzeigen – Notchy ändert keine Termine.")
                .font(.system(size: 11))
                .foregroundStyle(.white.opacity(0.5))
            Button("Zugriff erlauben") { store.requestAccess() }
                .controlSize(.small)
        }
        .foregroundStyle(.white.opacity(0.85))
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var permissionDenied: some View {
        VStack(spacing: 8) {
            Image(systemName: "lock")
                .font(.system(size: 22))
            Text("Kein Zugriff auf den Kalender")
                .font(.system(size: 12, weight: .semibold))
            Text("Systemeinstellungen → Datenschutz & Sicherheit → Kalender → Notchy: „Vollzugriff“")
                .font(.system(size: 11))
                .foregroundStyle(.white.opacity(0.5))
                .multilineTextAlignment(.center)
            Button("Systemeinstellungen öffnen") {
                NSWorkspace.shared.open(CalendarStore.privacySettingsURL)
            }
            .controlSize(.small)
        }
        .foregroundStyle(.white.opacity(0.85))
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: Monatsübersicht

/// Monat mit Kalenderwochen (ISO 8601, Woche beginnt Montag), Punkten für Termine,
/// heute markiert. Klick auf einen Tag zeigt dessen Termine.
private struct MonthGrid: View {
    @Binding var month: Date
    @Binding var selectedDay: Date?
    /// Ändert sich, wenn Termine neu geladen wurden
    let revision: Int

    static let calendar: Calendar = {
        var cal = Calendar(identifier: .gregorian)
        cal.firstWeekday = 2
        cal.minimumDaysInFirstWeek = 4
        cal.locale = Locale(identifier: "de_DE")
        cal.timeZone = .current
        return cal
    }()

    private let weekColumn: CGFloat = 24
    private let cellHeight: CGFloat = 25

    var body: some View {
        let cal = Self.calendar
        let monthStart = cal.dateInterval(of: .month, for: month)!.start
        let gridStart = cal.dateInterval(of: .weekOfYear, for: monthStart)!.start
        let days = (0..<42).map { cal.date(byAdding: .day, value: $0, to: gridStart)! }
        let dots = dotColors(from: gridStart, to: cal.date(byAdding: .day, value: 42, to: gridStart)!)

        VStack(spacing: 2) {
            header(monthStart)

            HStack(spacing: 0) {
                Text("KW")
                    .frame(width: weekColumn)
                ForEach(weekdaySymbols, id: \.self) { symbol in
                    Text(symbol).frame(maxWidth: .infinity)
                }
            }
            .font(.system(size: 9, weight: .semibold))
            .foregroundStyle(.white.opacity(0.35))
            .frame(height: 14)

            ForEach(0..<6, id: \.self) { week in
                HStack(spacing: 0) {
                    Text("\(cal.component(.weekOfYear, from: days[week * 7]))")
                        .font(.system(size: 9, weight: .medium).monospacedDigit())
                        .foregroundStyle(.white.opacity(0.3))
                        .frame(width: weekColumn)
                    ForEach(0..<7, id: \.self) { weekday in
                        let day = days[week * 7 + weekday]
                        DayCell(day: day,
                                inMonth: cal.isDate(day, equalTo: monthStart, toGranularity: .month),
                                isToday: cal.isDateInToday(day),
                                isSelected: selectedDay.map { cal.isDate($0, inSameDayAs: day) } ?? false,
                                isWeekend: weekday >= 5,
                                dots: dots[day] ?? []) {
                            withAnimation(.easeOut(duration: 0.15)) {
                                if let selected = selectedDay, cal.isDate(selected, inSameDayAs: day) {
                                    selectedDay = nil
                                } else {
                                    selectedDay = day
                                    if !cal.isDate(day, equalTo: monthStart, toGranularity: .month) { month = day }
                                }
                            }
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
                .frame(height: cellHeight)
            }
        }
    }

    private func header(_ monthStart: Date) -> some View {
        HStack(spacing: 6) {
            Text(monthStart.formatted(.dateTime.month(.wide).year()))
                .font(.system(size: 12, weight: .semibold))
            Spacer(minLength: 4)
            Button { shiftMonth(-1) } label: { Image(systemName: "chevron.left") }
                .help("Voriger Monat")
            Button("Heute") {
                withAnimation(.easeOut(duration: 0.15)) {
                    month = Date()
                    selectedDay = nil
                }
            }
            .font(.system(size: 10, weight: .semibold))
            .help("Zum aktuellen Monat")
            Button { shiftMonth(1) } label: { Image(systemName: "chevron.right") }
                .help("Nächster Monat")
        }
        .buttonStyle(.plain)
        .font(.system(size: 11, weight: .semibold))
        .foregroundStyle(.white.opacity(0.85))
        .frame(height: 20)
    }

    private var weekdaySymbols: [String] {
        // Mo … So
        ["Mo", "Di", "Mi", "Do", "Fr", "Sa", "So"]
    }

    private func shiftMonth(_ delta: Int) {
        if let next = Self.calendar.date(byAdding: .month, value: delta, to: month) {
            withAnimation(.easeOut(duration: 0.15)) { month = next }
        }
    }

    /// Farben der Kalender mit Terminen je Tag (höchstens 3)
    private func dotColors(from start: Date, to end: Date) -> [Date: [Color]] {
        _ = revision
        let cal = Self.calendar
        var result: [Date: [Color]] = [:]
        var calendarsPerDay: [Date: [String]] = [:]
        for event in CalendarStore.shared.events(in: DateInterval(start: start, end: end)) {
            var day = max(cal.startOfDay(for: event.start), start)
            // Mehrtägige Termine auf jeden Tag verteilen (Ende ist exklusiv)
            while day < event.end && day < end {
                if !(calendarsPerDay[day] ?? []).contains(event.calendarTitle), (result[day]?.count ?? 0) < 3 {
                    calendarsPerDay[day, default: []].append(event.calendarTitle)
                    result[day, default: []].append(event.color)
                }
                day = cal.date(byAdding: .day, value: 1, to: day)!
            }
        }
        return result
    }
}

private struct DayCell: View {
    let day: Date
    let inMonth: Bool
    let isToday: Bool
    let isSelected: Bool
    let isWeekend: Bool
    let dots: [Color]
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            VStack(spacing: 1) {
                Text("\(MonthGrid.calendar.component(.day, from: day))")
                    .font(.system(size: 11, weight: isToday ? .bold : .medium).monospacedDigit())
                    .foregroundStyle(textColor)
                    .frame(width: 20, height: 18)
                    .background {
                        if isToday {
                            Circle().fill(Color.red)
                        } else if isSelected {
                            Circle().fill(Color.white.opacity(0.22))
                        } else if hovering {
                            Circle().fill(Color.white.opacity(0.1))
                        }
                    }
                    .overlay {
                        if isToday && isSelected {
                            Circle().strokeBorder(Color.white.opacity(0.9), lineWidth: 1.5)
                        }
                    }
                HStack(spacing: 2) {
                    ForEach(Array(dots.enumerated()), id: \.offset) { _, color in
                        Circle().fill(color).frame(width: 3.5, height: 3.5)
                    }
                }
                .frame(height: 4)
                .opacity(inMonth ? 1 : 0.4)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }

    private var textColor: Color {
        if isToday { return .white }
        if !inMonth { return .white.opacity(0.25) }
        return isWeekend ? .white.opacity(0.55) : .white.opacity(0.9)
    }
}

// MARK: Tageskopf

private struct DayHeader: View {
    let day: Date

    var body: some View {
        HStack(spacing: 6) {
            Text(title)
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(.white.opacity(0.85))
            Text(day.formatted(.dateTime.weekday(.wide).day().month(.wide)))
                .font(.system(size: 11))
                .foregroundStyle(.white.opacity(0.4))
        }
        .padding(.top, 6)
        .padding(.bottom, 2)
        .padding(.leading, 4)
    }

    private var title: String {
        let cal = Calendar.current
        if cal.isDateInToday(day) { return "Heute" }
        if cal.isDateInTomorrow(day) { return "Morgen" }
        return day.formatted(.dateTime.weekday(.abbreviated))
    }
}

// MARK: Termin

private struct EventRow: View {
    let event: CalendarEvent
    let now: Date
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 10) {
            Capsule()
                .fill(event.color)
                .frame(width: 3, height: 26)

            Text(timeLabel)
                .font(.system(size: 11, weight: isSoon || ongoing ? .semibold : .regular).monospacedDigit())
                .foregroundStyle(ongoing || isSoon ? event.color : .white.opacity(0.6))
                .frame(width: 54, alignment: .leading)

            VStack(alignment: .leading, spacing: 1) {
                Text(event.title)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.white.opacity(0.92))
                    .lineLimit(1)
                if let detail {
                    Text(detail)
                        .font(.system(size: 10))
                        .foregroundStyle(.white.opacity(0.45))
                        .lineLimit(1)
                }
            }

            Spacer(minLength: 4)

            if event.joinURL != nil {
                Button {
                    CalendarStore.shared.join(event)
                } label: {
                    Image(systemName: "video.fill")
                        .font(.system(size: 11, weight: .semibold))
                        .frame(width: 34, height: 22)
                        .background(Capsule().fill(isSoon || ongoing ? Color.green.opacity(0.85) : Color.white.opacity(0.12)))
                }
                .buttonStyle(.plain)
                .help("Beitreten (\(event.joinURL?.host() ?? "Videocall"))")
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .background(RoundedRectangle(cornerRadius: 7)
            .fill(Color.white.opacity(hovering ? 0.1 : (ongoing ? 0.06 : 0))))
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .onTapGesture { CalendarStore.shared.open(event) }
        .help("Klicken öffnet den Termin im Kalender")
    }

    private var ongoing: Bool { !event.isAllDay && event.isOngoing(at: now) }

    private var minutesUntilStart: Int { Int(ceil(event.start.timeIntervalSince(now) / 60)) }

    private var isSoon: Bool {
        !event.isAllDay && minutesUntilStart > 0 && Double(minutesUntilStart) <= CalendarStore.announceMinutes
    }

    private var timeLabel: String {
        if ongoing { return "jetzt" }
        if isSoon { return "in \(minutesUntilStart) Min" }
        return event.timeText
    }

    private var detail: String? {
        var parts: [String] = []
        if ongoing {
            let left = Int(ceil(event.end.timeIntervalSince(now) / 60))
            parts.append(left >= 60 ? "läuft · noch \(left / 60) Std \(left % 60) Min" : "läuft · noch \(left) Min")
        } else if !event.isAllDay {
            parts.append(event.durationText)
        }
        if let location = event.location { parts.append(location) }
        if parts.isEmpty { parts.append(event.calendarTitle) }
        return parts.joined(separator: " · ")
    }
}
