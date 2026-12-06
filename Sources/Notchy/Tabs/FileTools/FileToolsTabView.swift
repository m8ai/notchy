import AppKit
import ImageIO
import SwiftUI
import UniformTypeIdentifiers

struct FileToolsTabView: View {
    @ObservedObject private var model = FileToolsModel.shared
    @State private var isTargeted = false

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 12)
                .fill(Color.white.opacity(isTargeted ? 0.12 : (isEmpty ? 0.04 : 0)))
            RoundedRectangle(cornerRadius: 12)
                .strokeBorder(Color.white.opacity(isTargeted ? 0.7 : (isEmpty ? 0.18 : 0)),
                              style: StrokeStyle(lineWidth: 1.5, dash: [6, 4]))

            if let text = model.text {
                VStack(spacing: 10) {
                    TextStrip(text: text, isLink: model.textLink != nil) { model.reset() }
                    Group {
                        if model.hasResult {
                            ResultView(model: model)
                        } else {
                            textActionGrid
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                }
            } else if model.files.isEmpty {
                emptyState
            } else {
                VStack(spacing: 10) {
                    FileStrip(files: model.files) { model.reset() }
                    Group {
                        if model.isRunning {
                            running
                        } else if model.hasResult {
                            ResultView(model: model)
                        } else if let action = model.pendingAction {
                            OptionsView(action: action, model: model)
                        } else {
                            actionGrid
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                }
            }
        }
        .onDrop(of: [.fileURL, .url, .plainText], isTargeted: $isTargeted, perform: handleDrop)
        .animation(.easeOut(duration: 0.15), value: model.pendingAction)
        .animation(.easeOut(duration: 0.15), value: model.hasResult)
    }

    private var isEmpty: Bool { model.files.isEmpty && model.text == nil }

    private var emptyState: some View {
        VStack(spacing: 6) {
            Image(systemName: "arrow.down.doc")
                .font(.system(size: 24))
            Text("Dateien, Text oder Links hierher ziehen")
                .font(.system(size: 13, weight: .semibold))
            Text("Dateien: Konvertieren, Resize, Komprimieren, Text kopieren, PDF, AirDrop, ZIP\nText und Links: In Later speichern, Kopieren, Öffnen, AirDrop")
                .font(.system(size: 11))
                .foregroundStyle(.white.opacity(0.45))
                .multilineTextAlignment(.center)
            Button("Dateien auswählen …") { chooseFiles() }
                .buttonStyle(.plain)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.white.opacity(0.75))
                .padding(.top, 2)
        }
        .foregroundStyle(.white.opacity(0.8))
        .padding(.horizontal, 20)
    }

    private var actionGrid: some View {
        let columns = Array(repeating: GridItem(.flexible(), spacing: 8), count: 4)
        return LazyVGrid(columns: columns, spacing: 8) {
            ForEach(FileAction.allCases) { action in
                ActionTile(title: action.title, systemImage: action.systemImage,
                           isAvailable: model.isAvailable(action),
                           unavailableHint: "„\(action.title)“ ist nur für \(action.accepts)") {
                    model.choose(action)
                }
            }
        }
    }

    private var textActionGrid: some View {
        let columns = Array(repeating: GridItem(.flexible(), spacing: 8), count: 4)
        return LazyVGrid(columns: columns, spacing: 8) {
            ForEach(TextAction.allCases) { action in
                ActionTile(title: action.title, systemImage: action.systemImage,
                           isAvailable: model.isAvailable(action),
                           unavailableHint: "„\(action.title)“ geht nur mit einem Link") {
                    withAnimation(.easeOut(duration: 0.15)) { model.run(action) }
                }
            }
        }
    }

    // MARK: Ablegen

    /// Dateien → Datei-Aktionen; sonst Link oder Text → Text-Aktionen
    private func handleDrop(_ providers: [NSItemProvider]) -> Bool {
        let fileProviders = providers.filter { $0.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) }
        if !fileProviders.isEmpty {
            Task { @MainActor in
                var urls: [URL] = []
                for provider in fileProviders {
                    if let url = await Self.loadURL(provider), url.isFileURL { urls.append(url) }
                }
                guard !urls.isEmpty else { return }
                withAnimation(.easeOut(duration: 0.15)) { model.add(urls) }
            }
            return true
        }
        if let provider = providers.first(where: { $0.canLoadObject(ofClass: URL.self) }) {
            Task { @MainActor in
                if let url = await Self.loadURL(provider) {
                    withAnimation(.easeOut(duration: 0.15)) { model.addText(url.absoluteString) }
                }
            }
            return true
        }
        if let provider = providers.first(where: { $0.canLoadObject(ofClass: String.self) }) {
            Task { @MainActor in
                if let text = await Self.loadString(provider) {
                    withAnimation(.easeOut(duration: 0.15)) { model.addText(text) }
                }
            }
            return true
        }
        return false
    }

    private static func loadURL(_ provider: NSItemProvider) async -> URL? {
        await withCheckedContinuation { continuation in
            _ = provider.loadObject(ofClass: URL.self) { url, _ in continuation.resume(returning: url) }
        }
    }

    private static func loadString(_ provider: NSItemProvider) async -> String? {
        await withCheckedContinuation { continuation in
            _ = provider.loadObject(ofClass: String.self) { text, _ in continuation.resume(returning: text) }
        }
    }

    private var running: some View {
        VStack(spacing: 8) {
            ProgressView().controlSize(.small)
            Text(model.progressText ?? "Wird bearbeitet …")
                .font(.system(size: 11))
                .foregroundStyle(.white.opacity(0.6))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func chooseFiles() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = true
        NSApp.activate(ignoringOtherApps: true)
        if panel.runModal() == .OK {
            model.add(panel.urls)
        }
    }
}

// MARK: Dateileiste

private struct FileStrip: View {
    let files: [URL]
    let onClear: () -> Void

    var body: some View {
        HStack(spacing: 6) {
            ForEach(files.prefix(6), id: \.self) { url in
                FileThumbnail(url: url, size: 26)
                    .help(url.lastPathComponent)
            }
            if files.count > 6 {
                Text("+\(files.count - 6)")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.white.opacity(0.5))
            }
            Text(files.count == 1 ? files[0].lastPathComponent : "\(files.count) Dateien")
                .font(.system(size: 12, weight: .semibold))
                .lineLimit(1)
                .truncationMode(.middle)
                .padding(.leading, 2)
            Spacer(minLength: 4)
            Button(action: onClear) {
                Image(systemName: "xmark.circle.fill")
                    .font(.system(size: 13))
            }
            .buttonStyle(.plain)
            .foregroundStyle(.white.opacity(0.45))
            .help("Dateien entfernen")
        }
    }
}

// MARK: Textleiste

private struct TextStrip: View {
    let text: String
    let isLink: Bool
    let onClear: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: isLink ? "link" : "text.alignleft")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(isLink ? .blue : .white.opacity(0.7))
                .frame(width: 26, height: 26)
                .background(RoundedRectangle(cornerRadius: 6).fill(Color.white.opacity(0.08)))
            Text(text)
                .font(.system(size: 12))
                .lineLimit(2)
                .truncationMode(.middle)
                .foregroundStyle(.white.opacity(0.9))
                .frame(maxWidth: .infinity, alignment: .leading)
            Button(action: onClear) {
                Image(systemName: "xmark.circle.fill")
                    .font(.system(size: 13))
            }
            .buttonStyle(.plain)
            .foregroundStyle(.white.opacity(0.45))
            .help("Text entfernen")
        }
    }
}

private struct FileThumbnail: View {
    let url: URL
    let size: CGFloat

    var body: some View {
        Image(nsImage: Self.thumbnail(for: url))
            .resizable()
            .aspectRatio(contentMode: .fill)
            .frame(width: size, height: size)
            .clipShape(RoundedRectangle(cornerRadius: 4))
    }

    private static let cache = NSCache<NSURL, NSImage>()

    static func thumbnail(for url: URL) -> NSImage {
        if let cached = cache.object(forKey: url as NSURL) { return cached }
        var image = NSWorkspace.shared.icon(forFile: url.path)
        if FileKind.of(url) == .image,
           let source = CGImageSourceCreateWithURL(url as CFURL, nil),
           let cg = ImageTools.orientedImage(source, maxPixelSize: 96) {
            image = NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
        }
        cache.setObject(image, forKey: url as NSURL)
        return image
    }
}

// MARK: Aktionen

private struct ActionTile: View {
    let title: String
    let systemImage: String
    let isAvailable: Bool
    let unavailableHint: String
    let onTap: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: onTap) {
            VStack(spacing: 5) {
                Image(systemName: systemImage)
                    .font(.system(size: 17))
                    .frame(height: 20)
                Text(title)
                    .font(.system(size: 11, weight: .medium))
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 12)
            .background(RoundedRectangle(cornerRadius: 10)
                .fill(Color.white.opacity(hovering && isAvailable ? 0.15 : 0.07)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!isAvailable)
        .opacity(isAvailable ? 1 : 0.3)
        .onHover { hovering = $0 }
        .help(isAvailable ? title : unavailableHint)
    }
}

private struct OptionsView: View {
    let action: FileAction
    @ObservedObject var model: FileToolsModel
    @AppStorage(FileToolsModel.convertFormatKey) private var format: ImageFormat = .jpeg
    @AppStorage(FileToolsModel.resizePresetKey) private var preset: ResizePreset = .px1920
    @AppStorage(FileToolsModel.compressLevelKey) private var level: CompressLevel = .medium

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 6) {
                Image(systemName: action.systemImage)
                Text(action.title)
                    .font(.system(size: 13, weight: .semibold))
                let count = model.applicableFiles(for: action).count
                Text("· \(count) \(count == 1 ? "Datei" : "Dateien")")
                    .font(.system(size: 11))
                    .foregroundStyle(.white.opacity(0.5))
            }

            Group {
                switch action {
                case .convert:
                    labeledPicker("Zielformat", selection: $format, options: ImageFormat.allCases) { $0.title }
                case .resize:
                    labeledPicker("Längere Seite", selection: $preset, options: ResizePreset.allCases) { $0.title }
                case .compress:
                    labeledPicker("Stärke", selection: $level, options: CompressLevel.allCases) { $0.title }
                default:
                    EmptyView()
                }
            }

            Text(hint)
                .font(.system(size: 10))
                .foregroundStyle(.white.opacity(0.4))

            HStack {
                Spacer()
                Button("Zurück") { model.pendingAction = nil }
                    .keyboardShortcut(.cancelAction)
                Button(action.title) { model.run(action) }
                    .keyboardShortcut(.defaultAction)
            }
            .controlSize(.small)
        }
        .padding(.horizontal, 4)
    }

    private var hint: String {
        switch action {
        case .convert: "Ergebnis landet neben dem Original. Transparenz wird bei JPG weiß."
        case .resize: "Verkleinert nur, nie größer als das Original. Seitenverhältnis bleibt."
        case .compress: "JPG/HEIC bleiben im Format, andere Bilder werden JPG (mit Transparenz HEIC). PDFs: Bilder werden verkleinert."
        default: ""
        }
    }

    private func labeledPicker<T: Hashable & Identifiable>(_ label: String, selection: Binding<T>, options: [T],
                                                          title: @escaping (T) -> String) -> some View {
        HStack(spacing: 10) {
            Text(label)
                .font(.system(size: 11))
                .foregroundStyle(.white.opacity(0.6))
            Picker(label, selection: selection) {
                ForEach(options) { option in
                    Text(title(option)).tag(option)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .fixedSize()
        }
    }
}

// MARK: Ergebnis

private struct ResultView: View {
    @ObservedObject var model: FileToolsModel
    @EnvironmentObject private var notch: NotchViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let message = model.message {
                Label(message, systemImage: "checkmark.circle.fill")
                    .foregroundStyle(.green)
                    .font(.system(size: 12, weight: .medium))
            } else if !model.results.isEmpty, model.problems.isEmpty {
                Label("Fertig", systemImage: "checkmark.circle.fill")
                    .foregroundStyle(.green)
                    .font(.system(size: 12, weight: .medium))
            }
            ForEach(model.problems, id: \.self) { problem in
                Label(problem, systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
                    .font(.system(size: 11))
                    .lineLimit(2)
            }

            if !model.results.isEmpty {
                ScrollView {
                    LazyVStack(spacing: 3) {
                        ForEach(model.results, id: \.self) { url in
                            ResultRow(url: url)
                        }
                    }
                }
                .scrollIndicators(.never)
            }

            Spacer(minLength: 0)
            HStack {
                Button("Weitere Aktion") { model.backToActions() }
                if model.lastTextAction == .later {
                    Button("Later öffnen") { notch.requestExpand(tabID: LaterStore.tabID) }
                }
                Spacer()
                Button(model.text == nil ? "Neue Dateien" : "Fertig") { model.reset() }
            }
            .controlSize(.small)
        }
    }
}

private struct ResultRow: View {
    let url: URL
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 8) {
            FileThumbnail(url: url, size: 20)
            Text(url.lastPathComponent)
                .lineLimit(1)
                .truncationMode(.middle)
            Spacer(minLength: 6)
            Text(FileOutput.formatSize(FileOutput.size(of: url)))
                .foregroundStyle(.white.opacity(0.45))
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.white.opacity(hovering ? 0.8 : 0.35))
        }
        .font(.system(size: 11))
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(RoundedRectangle(cornerRadius: 6).fill(Color.white.opacity(hovering ? 0.1 : 0.05)))
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .onTapGesture { NSWorkspace.shared.activateFileViewerSelecting([url]) }
        .onDrag { NSItemProvider(contentsOf: url) ?? NSItemProvider() }
        .help("Klicken zeigt die Datei im Finder, ziehen nimmt sie mit")
    }
}
