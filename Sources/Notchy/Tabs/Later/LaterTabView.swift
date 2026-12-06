import SwiftUI
import UniformTypeIdentifiers

struct LaterTabView: View {
    @ObservedObject private var store = LaterStore.shared
    @EnvironmentObject private var notch: NotchViewModel

    @State private var input = ""
    /// nil = automatisch (Link, sobald eine Adresse drinsteht, sonst Notiz)
    @State private var manualKind: LaterItem.Kind?
    @State private var query = ""
    @State private var selectedTag: String?
    @State private var kindFilter: LaterItem.Kind?
    @State private var editing: LaterItem?
    @State private var dropTargeted = false
    @FocusState private var inputFocused: Bool

    private var effectiveKind: LaterItem.Kind {
        manualKind ?? (LaterInput(input).url != nil ? .link : .note)
    }

    private var filtered: [LaterItem] {
        store.items.filter { item in
            (kindFilter == nil || item.kind == kindFilter)
                && (selectedTag == nil || item.tags.contains(selectedTag!))
                && item.matches(query)
        }
    }

    var body: some View {
        Group {
            if let item = editing {
                LaterEditor(original: item,
                            onSave: { store.update($0); editing = nil },
                            onCancel: { editing = nil },
                            onDelete: { store.delete($0); editing = nil })
            } else {
                VStack(spacing: 8) {
                    inputRow
                    filterRow
                    list
                    if let deleted = store.recentlyDeleted {
                        undoBar(deleted)
                    }
                }
            }
        }
        .overlay {
            if dropTargeted {
                RoundedRectangle(cornerRadius: 10)
                    .strokeBorder(Color.accentColor, style: StrokeStyle(lineWidth: 2, dash: [6, 4]))
                    .background(Color.accentColor.opacity(0.12), in: RoundedRectangle(cornerRadius: 10))
                    .overlay(Label("Zum Merken loslassen", systemImage: "bookmark").font(.system(size: 13, weight: .medium)))
                    .allowsHitTesting(false)
            }
        }
        .onDrop(of: [.url, .plainText], isTargeted: $dropTargeted, perform: handleDrop)
        .animation(.easeOut(duration: 0.15), value: store.recentlyDeleted?.id)
    }

    // MARK: Eingabe

    private var inputRow: some View {
        HStack(spacing: 8) {
            HStack(spacing: 1) {
                ForEach(LaterItem.Kind.allCases) { kind in
                    Button {
                        manualKind = manualKind == kind ? nil : kind
                    } label: {
                        Image(systemName: kind.systemImage)
                            .font(.system(size: 11, weight: .medium))
                            .frame(width: 24, height: 22)
                            .foregroundStyle(effectiveKind == kind ? .white : .white.opacity(0.45))
                            .background(RoundedRectangle(cornerRadius: 5)
                                .fill(Color.white.opacity(effectiveKind == kind ? 0.16 : 0)))
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help(manualKind == kind ? "\(kind.title) (fest gewählt, nochmal klicken für automatisch)"
                                             : "Als \(kind.title) speichern")
                }
            }
            .padding(2)
            .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 7))

            HStack(spacing: 6) {
                TextField("Link, Notiz oder Idee merken … #tags", text: $input)
                    .textFieldStyle(.plain)
                    .focused($inputFocused)
                    .onSubmit(submit)
                if !input.isEmpty {
                    Button(action: submit) {
                        Image(systemName: "return")
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.white.opacity(0.6))
                    .help("Merken (↩)")
                }
            }
            .font(.system(size: 12))
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 7))
        }
    }

    private func submit() {
        guard !input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        withAnimation(.easeOut(duration: 0.15)) {
            if store.add(input, kind: manualKind) != nil {
                input = ""
                manualKind = nil
            }
        }
    }

    // MARK: Suche und Filter

    private var filterRow: some View {
        HStack(spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.white.opacity(0.5))
                TextField("Suchen", text: $query)
                    .textFieldStyle(.plain)
                if !query.isEmpty {
                    Button { query = "" } label: { Image(systemName: "xmark.circle.fill") }
                        .buttonStyle(.plain)
                        .foregroundStyle(.white.opacity(0.5))
                }
            }
            .font(.system(size: 12))
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .frame(width: 150)
            .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 7))

            ScrollView(.horizontal) {
                HStack(spacing: 4) {
                    ForEach(store.tagCounts, id: \.tag) { entry in
                        TagChip(tag: entry.tag, count: entry.count, isSelected: selectedTag == entry.tag) {
                            selectedTag = selectedTag == entry.tag ? nil : entry.tag
                        }
                    }
                }
            }
            .scrollIndicators(.never)
            .frame(maxWidth: .infinity)

            kindMenu
        }
    }

    private var kindMenu: some View {
        Menu {
            Button {
                kindFilter = nil
            } label: {
                Label("Alle (\(store.items.count))", systemImage: kindFilter == nil ? "checkmark" : "tray.full")
            }
            Divider()
            ForEach(LaterItem.Kind.allCases) { kind in
                let count = store.items.filter { $0.kind == kind }.count
                Button {
                    kindFilter = kind
                } label: {
                    Label("\(kind.pluralTitle) (\(count))", systemImage: kindFilter == kind ? "checkmark" : kind.systemImage)
                }
            }
        } label: {
            HStack(spacing: 4) {
                Image(systemName: kindFilter?.systemImage ?? "line.3.horizontal.decrease")
                Text(kindFilter?.pluralTitle ?? "Alle")
            }
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(kindFilter == nil ? .white.opacity(0.6) : .white)
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("Nach Art filtern")
    }

    // MARK: Liste

    @ViewBuilder
    private var list: some View {
        let items = filtered
        if items.isEmpty {
            VStack(spacing: 6) {
                Image(systemName: store.items.isEmpty ? "bookmark" : "magnifyingglass")
                    .font(.system(size: 22))
                Text(store.items.isEmpty ? "Noch nichts gemerkt" : "Keine Treffer")
                    .font(.system(size: 12))
                if store.items.isEmpty {
                    Text("Link einfügen oder Gedanken notieren, mit #tags sortieren")
                        .font(.system(size: 11))
                        .foregroundStyle(.white.opacity(0.3))
                }
            }
            .foregroundStyle(.white.opacity(0.4))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollView {
                LazyVStack(spacing: 4) {
                    ForEach(items) { item in
                        LaterRow(item: item,
                                 isLoadingTitle: store.loadingTitles.contains(item.id),
                                 selectedTag: selectedTag,
                                 onPrimary: { primaryAction(item) },
                                 onOpen: { open(item) },
                                 onCopy: { store.copy(item) },
                                 onEdit: { editing = item },
                                 onDelete: { withAnimation(.easeOut(duration: 0.15)) { store.delete(item) } },
                                 onTag: { tag in selectedTag = selectedTag == tag ? nil : tag })
                    }
                }
            }
            .scrollIndicators(.never)
        }
    }

    private func primaryAction(_ item: LaterItem) {
        if item.kind == .link {
            open(item)
        } else {
            editing = item
        }
    }

    private func open(_ item: LaterItem) {
        store.open(item)
        notch.requestCollapse()
    }

    private func undoBar(_ item: LaterItem) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "trash")
            Text("„\(item.headline)“ gelöscht")
                .lineLimit(1)
            Spacer(minLength: 4)
            Button("Rückgängig") { withAnimation { store.undoDelete() } }
                .buttonStyle(.plain)
                .foregroundStyle(Color.accentColor)
        }
        .font(.system(size: 11, weight: .medium))
        .foregroundStyle(.white.opacity(0.7))
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 7))
        .transition(.move(edge: .bottom).combined(with: .opacity))
    }

    // MARK: Ablegen

    private func handleDrop(_ providers: [NSItemProvider]) -> Bool {
        var handled = false
        for provider in providers {
            if provider.canLoadObject(ofClass: URL.self) {
                handled = true
                _ = provider.loadObject(ofClass: URL.self) { url, _ in
                    guard let url, !url.isFileURL else { return }
                    let text = url.absoluteString
                    DispatchQueue.main.async { LaterStore.shared.add(text, kind: nil) }
                }
            } else if provider.canLoadObject(ofClass: String.self) {
                handled = true
                _ = provider.loadObject(ofClass: String.self) { text, _ in
                    guard let text else { return }
                    DispatchQueue.main.async { LaterStore.shared.add(text, kind: nil) }
                }
            }
        }
        return handled
    }
}

// MARK: Zeile

private struct LaterRow: View {
    let item: LaterItem
    let isLoadingTitle: Bool
    let selectedTag: String?
    let onPrimary: () -> Void
    let onOpen: () -> Void
    let onCopy: () -> Void
    let onEdit: () -> Void
    let onDelete: () -> Void
    let onTag: (String) -> Void
    @State private var hovering = false
    @State private var copied = false

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: item.kind.systemImage)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(iconColor)
                .frame(width: 18)

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 5) {
                    Text(item.headline)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.white.opacity(0.92))
                        .lineLimit(1)
                    if isLoadingTitle {
                        ProgressView().controlSize(.mini)
                    }
                }
                HStack(spacing: 6) {
                    if !item.detail.isEmpty {
                        Text(item.detail)
                            .lineLimit(1)
                            .truncationMode(.middle)
                            .foregroundStyle(.white.opacity(0.45))
                    }
                    ForEach(item.tags, id: \.self) { tag in
                        Button("#\(tag)") { onTag(tag) }
                            .buttonStyle(.plain)
                            .foregroundStyle(tag == selectedTag ? Color.accentColor : .white.opacity(0.6))
                            .fixedSize()
                    }
                }
                .font(.system(size: 11))
            }

            Spacer(minLength: 4)
            trailing
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color.white.opacity(hovering ? 0.12 : 0.05)))
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .onTapGesture(perform: onPrimary)
        .help(item.kind == .link ? "Klicken zum Öffnen" : "Klicken zum Bearbeiten")
    }

    private var iconColor: Color {
        switch item.kind {
        case .link: .blue
        case .note: .white.opacity(0.6)
        case .idea: .yellow
        }
    }

    @ViewBuilder
    private var trailing: some View {
        if copied {
            Label("Kopiert", systemImage: "checkmark")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.green)
        } else if hovering {
            HStack(spacing: 10) {
                if item.kind == .link {
                    rowButton("arrow.up.forward.square", "Im Browser öffnen", onOpen)
                }
                rowButton("doc.on.doc", item.kind == .link ? "Adresse kopieren" : "Text kopieren") {
                    onCopy()
                    withAnimation { copied = true }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { withAnimation { copied = false } }
                }
                rowButton("pencil", "Bearbeiten", onEdit)
                rowButton("trash", "Löschen", onDelete)
            }
        } else {
            Text(item.created.formatted(.relative(presentation: .named, unitsStyle: .abbreviated)))
                .font(.system(size: 10))
                .foregroundStyle(.white.opacity(0.35))
                .lineLimit(1)
        }
    }

    private func rowButton(_ systemImage: String, _ help: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemImage).font(.system(size: 11))
        }
        .buttonStyle(.plain)
        .foregroundStyle(.white.opacity(0.6))
        .help(help)
    }
}

private struct TagChip: View {
    let tag: String
    let count: Int
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 3) {
                Text("#\(tag)")
                Text("\(count)").foregroundStyle(.white.opacity(isSelected ? 0.8 : 0.4))
            }
            .font(.system(size: 11, weight: .medium))
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .foregroundStyle(isSelected ? .white : .white.opacity(0.7))
            .background(Capsule().fill(isSelected ? Color.accentColor.opacity(0.7) : Color.white.opacity(0.08)))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}

// MARK: Bearbeiten

private struct LaterEditor: View {
    let original: LaterItem
    let onSave: (LaterItem) -> Void
    let onCancel: () -> Void
    let onDelete: (LaterItem) -> Void

    @State private var kind: LaterItem.Kind
    @State private var text: String
    @State private var title: String
    @State private var tags: String

    init(original: LaterItem, onSave: @escaping (LaterItem) -> Void, onCancel: @escaping () -> Void,
         onDelete: @escaping (LaterItem) -> Void) {
        self.original = original
        self.onSave = onSave
        self.onCancel = onCancel
        self.onDelete = onDelete
        _kind = State(initialValue: original.kind)
        _text = State(initialValue: original.text)
        _title = State(initialValue: original.title ?? "")
        _tags = State(initialValue: original.tags.map { "#\($0)" }.joined(separator: " "))
    }

    /// Bei Links die bereinigte Adresse, sonst nil (ungültig)
    private var linkURL: URL? {
        LaterInput(text.trimmingCharacters(in: .whitespacesAndNewlines)).url
    }

    private var canSave: Bool {
        kind == .link ? linkURL != nil : !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Picker("", selection: $kind) {
                    ForEach(LaterItem.Kind.allCases) { kind in
                        Label(kind.title, systemImage: kind.systemImage).tag(kind)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
                Spacer()
                Text("Gemerkt \(original.created.formatted(date: .abbreviated, time: .shortened))")
                    .font(.system(size: 10))
                    .foregroundStyle(.white.opacity(0.4))
            }

            if kind == .link {
                field("Adresse", text: $text, prompt: "https://…")
                field("Titel", text: $title, prompt: "Wird automatisch geladen")
                if !text.isEmpty, linkURL == nil {
                    Label("Keine gültige Adresse", systemImage: "exclamationmark.triangle.fill")
                        .font(.system(size: 11))
                        .foregroundStyle(.orange)
                }
                Spacer(minLength: 0)
            } else {
                TextEditor(text: $text)
                    .font(.system(size: 12))
                    .scrollContentBackground(.hidden)
                    .padding(4)
                    .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 7))
            }

            field("Tags", text: $tags, prompt: "#lesen #arbeit")

            HStack {
                Button(role: .destructive) { onDelete(original) } label: {
                    Label("Löschen", systemImage: "trash")
                }
                .buttonStyle(.plain)
                .foregroundStyle(.red.opacity(0.85))
                Spacer()
                Button("Abbrechen", action: onCancel)
                    .keyboardShortcut(.cancelAction)
                Button("Sichern", action: save)
                    .keyboardShortcut(.return, modifiers: .command)
                    .buttonStyle(.borderedProminent)
                    .disabled(!canSave)
            }
            .font(.system(size: 12))
        }
    }

    private func field(_ label: String, text: Binding<String>, prompt: String) -> some View {
        HStack(spacing: 8) {
            Text(label)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.white.opacity(0.5))
                .frame(width: 52, alignment: .leading)
            TextField(prompt, text: text)
                .textFieldStyle(.plain)
                .font(.system(size: 12))
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 7))
                .onSubmit { if canSave { save() } }
        }
    }

    private func save() {
        guard canSave else { return }
        var item = original
        item.kind = kind
        if kind == .link, let url = linkURL {
            item.text = url.absoluteString
            let t = title.trimmingCharacters(in: .whitespacesAndNewlines)
            item.title = t.isEmpty ? nil : t
        } else {
            item.text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        item.tags = LaterInput.tags(fromField: tags)
        onSave(item)
    }
}
