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

    private var content: some View {
        VStack(spacing: 8) {
            HStack(spacing: 10) {
                calendarMenu
                Spacer(minLength: 4)
                if let error = store.errorMessage {
                    Label(error, systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                        .lineLimit(1)
                } else {
                    Text("Nächste \(CalendarStore.daysAhead) Tage")
                        .foregroundStyle(.white.opacity(0.45))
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

            TimelineView(.periodic(from: .now, by: 30)) { context in
                eventList(now: context.date)
            }
        }
    }

    @ViewBuilder
    private func eventList(now: Date) -> some View {
        let days = groupedByDay(store.events.filter { $0.end > now }, now: now)
        if days.isEmpty {
            VStack(spacing: 6) {
                Image(systemName: "calendar")
                    .font(.system(size: 22))
                Text("Keine Termine in den nächsten \(CalendarStore.daysAhead) Tagen")
                    .font(.system(size: 12))
            }
            .foregroundStyle(.white.opacity(0.4))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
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

    private var calendarMenu: some View {
        let hidden = store.hiddenCalendarIDs
        let visibleCount = store.calendars.filter { !hidden.contains($0.id) }.count
        return Menu {
            ForEach(store.calendars) { calendar in
                Toggle(isOn: Binding(get: { !hidden.contains(calendar.id) },
                                     set: { store.setCalendar(calendar.id, visible: $0) })) {
                    Text("\(calendar.title) (\(calendar.source))")
                }
            }
            Divider()
            Toggle("Termine im Notch ankündigen", isOn: Binding(
                get: { UserDefaults.standard.bool(forKey: CalendarStore.liveActivityKey) },
                set: {
                    UserDefaults.standard.set($0, forKey: CalendarStore.liveActivityKey)
                    store.updateActivity()
                }))
        } label: {
            HStack(spacing: 5) {
                Image(systemName: "calendar")
                Text(visibleCount == store.calendars.count ? "Alle Kalender" : "\(visibleCount) von \(store.calendars.count) Kalendern")
                    .font(.system(size: 12, weight: .semibold))
            }
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.visible)
        .fixedSize()
        .help("Kalender ein- und ausblenden")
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
                .frame(width: 60, alignment: .leading)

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
                    Label("Beitreten", systemImage: "video.fill")
                        .font(.system(size: 11, weight: .semibold))
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(Capsule().fill(isSoon || ongoing ? Color.green.opacity(0.85) : Color.white.opacity(0.12)))
                }
                .buttonStyle(.plain)
                .help(event.joinURL?.host() ?? "Videocall beitreten")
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
