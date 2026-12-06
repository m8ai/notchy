import SwiftUI

struct ClipboardTabView: View {
    @ObservedObject private var store = ClipboardStore.shared
    @State private var query = ""
    @State private var copiedID: UUID?
    @State private var confirmClear = false

    private var filtered: [ClipboardEntry] {
        let q = query.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return store.entries }
        return store.entries.filter { entry in
            switch entry.kind {
            case .text:
                return entry.text?.localizedCaseInsensitiveContains(q) ?? false
            case .image:
                return "bild".localizedCaseInsensitiveContains(q) || "image".localizedCaseInsensitiveContains(q)
            }
        }
    }

    var body: some View {
        VStack(spacing: 8) {
            toolbar
            if filtered.isEmpty {
                emptyState
            } else {
                ScrollView {
                    LazyVStack(spacing: 4) {
                        ForEach(filtered) { entry in
                            ClipboardRow(entry: entry,
                                         isCopied: copiedID == entry.id,
                                         onCopy: { copy(entry) },
                                         onDelete: { withAnimation(.easeOut(duration: 0.15)) { store.delete(entry) } })
                        }
                    }
                }
                .scrollIndicators(.never)
            }
        }
    }

    private var toolbar: some View {
        HStack(spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.white.opacity(0.5))
                TextField("Verlauf durchsuchen", text: $query)
                    .textFieldStyle(.plain)
                if !query.isEmpty {
                    Button { query = "" } label: {
                        Image(systemName: "xmark.circle.fill")
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.white.opacity(0.5))
                }
            }
            .font(.system(size: 12))
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 7))

            Text("\(store.entries.count)/\(ClipboardStore.maxEntries)")
                .font(.system(size: 11))
                .monospacedDigit()
                .foregroundStyle(.white.opacity(0.45))

            Button(confirmClear ? "Wirklich?" : "Leeren") {
                if confirmClear {
                    withAnimation { store.clearAll() }
                    confirmClear = false
                } else {
                    confirmClear = true
                    DispatchQueue.main.asyncAfter(deadline: .now() + 3) { confirmClear = false }
                }
            }
            .buttonStyle(.plain)
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(confirmClear ? .red : .white.opacity(0.6))
            .disabled(store.entries.isEmpty)
        }
    }

    private var emptyState: some View {
        VStack(spacing: 6) {
            Image(systemName: query.isEmpty ? "doc.on.clipboard" : "magnifyingglass")
                .font(.system(size: 22))
            Text(query.isEmpty ? "Noch nichts kopiert" : "Keine Treffer")
                .font(.system(size: 12))
        }
        .foregroundStyle(.white.opacity(0.4))
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func copy(_ entry: ClipboardEntry) {
        withAnimation(.easeOut(duration: 0.2)) {
            store.copy(entry)
            copiedID = entry.id
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
            if copiedID == entry.id {
                withAnimation { copiedID = nil }
            }
        }
    }
}

private struct ClipboardRow: View {
    let entry: ClipboardEntry
    let isCopied: Bool
    let onCopy: () -> Void
    let onDelete: () -> Void
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 10) {
            preview
            Spacer(minLength: 4)
            trailing
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 8)
                .fill(Color.white.opacity(hovering ? 0.12 : 0.05))
        )
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .onTapGesture(perform: onCopy)
        .help("Klicken zum Kopieren")
    }

    @ViewBuilder
    private var preview: some View {
        switch entry.kind {
        case .text:
            Text(Self.previewText(entry.text ?? ""))
                .font(.system(size: 12))
                .lineLimit(2)
                .foregroundStyle(.white.opacity(0.9))
        case .image:
            HStack(spacing: 10) {
                if let image = ClipboardStore.shared.thumbnail(for: entry) {
                    Image(nsImage: image)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(maxWidth: 120, maxHeight: 44, alignment: .leading)
                        .clipShape(RoundedRectangle(cornerRadius: 4))
                } else {
                    Image(systemName: "photo")
                }
                Text(imageLabel)
                    .font(.system(size: 11))
                    .foregroundStyle(.white.opacity(0.55))
            }
        }
    }

    @ViewBuilder
    private var trailing: some View {
        if isCopied {
            Label("Kopiert", systemImage: "checkmark")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.green)
        } else if hovering {
            Button(action: onDelete) {
                Image(systemName: "trash")
                    .font(.system(size: 11))
            }
            .buttonStyle(.plain)
            .foregroundStyle(.white.opacity(0.6))
            .help("Eintrag entfernen")
        } else {
            Text(entry.date.formatted(.relative(presentation: .named, unitsStyle: .abbreviated)))
                .font(.system(size: 10))
                .foregroundStyle(.white.opacity(0.35))
                .lineLimit(1)
        }
    }

    private var imageLabel: String {
        if let w = entry.imagePixelWidth, let h = entry.imagePixelHeight {
            return "Bild · \(w)×\(h)"
        }
        return "Bild"
    }

    private static func previewText(_ text: String) -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return String(trimmed.prefix(400))
    }
}
