import SwiftUI

struct RemindersTabView: View {
    @ObservedObject private var store = RemindersStore.shared
    @AppStorage(RemindersStore.selectedListKey) private var selectedListID = ""
    @State private var newTitle = ""
    @State private var newDue: RemindersStore.DueOption = .none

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
        .onChange(of: selectedListID) { _, _ in store.reload() }
    }

    // MARK: Inhalt

    private var content: some View {
        let visible = store.visibleItems
        return VStack(spacing: 8) {
            HStack(spacing: 10) {
                listMenu
                Spacer(minLength: 4)
                if let error = store.errorMessage {
                    Label(error, systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                        .lineLimit(1)
                } else {
                    Text("\(store.items.count) offen")
                        .foregroundStyle(.white.opacity(0.45))
                }
                Button {
                    store.openRemindersApp()
                } label: {
                    Image(systemName: "arrow.up.forward.app")
                }
                .buttonStyle(.plain)
                .foregroundStyle(.white.opacity(0.55))
                .help("Erinnerungen-App öffnen")
            }
            .font(.system(size: 11))

            inputRow

            if visible.isEmpty {
                VStack(spacing: 6) {
                    Image(systemName: "checkmark.circle")
                        .font(.system(size: 22))
                    Text("Alles erledigt")
                        .font(.system(size: 12))
                }
                .foregroundStyle(.white.opacity(0.4))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: 2) {
                        ForEach(visible) { item in
                            ReminderRow(item: item, showList: selectedListID.isEmpty && store.lists.count > 1)
                        }
                    }
                }
                .scrollIndicators(.never)
            }
        }
    }

    private var listMenu: some View {
        let current = store.lists.first { $0.id == selectedListID }
        return Menu {
            Button {
                selectedListID = ""
            } label: {
                if selectedListID.isEmpty { Label("Alle Listen", systemImage: "checkmark") } else { Text("Alle Listen") }
            }
            Divider()
            ForEach(store.lists) { list in
                Button {
                    selectedListID = list.id
                } label: {
                    if list.id == selectedListID { Label(list.title, systemImage: "checkmark") } else { Text(list.title) }
                }
            }
        } label: {
            HStack(spacing: 5) {
                Circle()
                    .fill(current?.color ?? .white.opacity(0.6))
                    .frame(width: 8, height: 8)
                Text(current?.title ?? "Alle Listen")
                    .font(.system(size: 12, weight: .semibold))
            }
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.visible)
        .fixedSize()
        .help("Liste wählen – neue Erinnerungen landen in der gewählten Liste")
    }

    private var inputRow: some View {
        HStack(spacing: 6) {
            Image(systemName: "plus.circle.fill")
                .foregroundStyle(.white.opacity(0.5))
            TextField("Neue Erinnerung – Enter zum Anlegen", text: $newTitle)
                .textFieldStyle(.plain)
                .onSubmit(addReminder)
            Menu {
                ForEach(RemindersStore.DueOption.allCases) { option in
                    Button {
                        newDue = option
                    } label: {
                        if option == newDue { Label(option.title, systemImage: "checkmark") } else { Text(option.title) }
                    }
                }
            } label: {
                HStack(spacing: 3) {
                    Image(systemName: "calendar")
                    if newDue != .none { Text(newDue.title) }
                }
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .help("Fälligkeitsdatum")
        }
        .font(.system(size: 12))
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 7))
    }

    private func addReminder() {
        store.add(title: newTitle, due: newDue)
        newTitle = ""
        newDue = .none
    }

    // MARK: Berechtigung

    private var permissionRequest: some View {
        VStack(spacing: 8) {
            Image(systemName: "checklist")
                .font(.system(size: 24))
            Text("Notchy braucht Zugriff auf deine Erinnerungen.")
                .font(.system(size: 12, weight: .semibold))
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
            Text("Kein Zugriff auf Erinnerungen")
                .font(.system(size: 12, weight: .semibold))
            Text("Systemeinstellungen → Datenschutz & Sicherheit → Erinnerungen → Notchy: „Vollzugriff“")
                .font(.system(size: 11))
                .foregroundStyle(.white.opacity(0.5))
                .multilineTextAlignment(.center)
            Button("Systemeinstellungen öffnen") {
                NSWorkspace.shared.open(RemindersStore.privacySettingsURL)
            }
            .controlSize(.small)
        }
        .foregroundStyle(.white.opacity(0.85))
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct ReminderRow: View {
    let item: ReminderItem
    let showList: Bool
    @State private var hovering = false

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Button {
                withAnimation(.easeOut(duration: 0.15)) { RemindersStore.shared.toggle(item) }
            } label: {
                Image(systemName: item.isCompleted ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 15))
                    .foregroundStyle(item.listColor)
            }
            .buttonStyle(.plain)
            .help(item.isCompleted ? "Wieder öffnen" : "Erledigt")

            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 4) {
                    if let marks = item.priorityMarks {
                        Text(marks)
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(.orange)
                    }
                    Text(item.title)
                        .font(.system(size: 12))
                        .strikethrough(item.isCompleted)
                        .lineLimit(2)
                }
                if item.dueText != nil || showList {
                    HStack(spacing: 6) {
                        if let due = item.dueText {
                            Text(due)
                                .foregroundStyle(item.isOverdue ? .red : .white.opacity(0.5))
                        }
                        if showList {
                            Text(item.listTitle)
                                .foregroundStyle(item.listColor.opacity(0.85))
                        }
                    }
                    .font(.system(size: 10))
                }
            }
            .opacity(item.isCompleted ? 0.45 : 1)

            Spacer(minLength: 4)

            if hovering && !item.isCompleted {
                Button {
                    withAnimation { RemindersStore.shared.delete(item) }
                } label: {
                    Image(systemName: "trash")
                        .font(.system(size: 11))
                }
                .buttonStyle(.plain)
                .foregroundStyle(.white.opacity(0.55))
                .help("Erinnerung löschen")
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .background(RoundedRectangle(cornerRadius: 7).fill(Color.white.opacity(hovering ? 0.08 : 0)))
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .contextMenu {
            Button(item.isCompleted ? "Wieder öffnen" : "Erledigt") { RemindersStore.shared.toggle(item) }
            Button("In Erinnerungen-App öffnen") { RemindersStore.shared.openRemindersApp() }
            Divider()
            Button("Löschen") { RemindersStore.shared.delete(item) }
        }
    }
}
