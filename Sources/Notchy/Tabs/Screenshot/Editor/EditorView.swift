import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct EditorView: View {
    @ObservedObject var document: EditorDocument
    let onClose: () -> Void
    @State private var feedback: String?

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            HStack(spacing: 0) {
                VStack(spacing: 0) {
                    ToolStrip(document: document)
                        .padding(.top, 12)
                        .padding(.bottom, 8)
                    editingArea
                    bottomBar
                }
                .background(Color(white: 0.11))
                Divider()
                BeautifySidebar(document: document)
                    .frame(width: 272)
            }
        }
        .background(deleteShortcut)
        .ignoresSafeArea(.container, edges: .top) // Kopfzeile liegt in der Titelleiste, neben den Fensterknöpfen
        .onChange(of: document.color) { _, _ in applyStyleIfSelecting() }
        .onChange(of: document.strokeSize) { _, _ in applyStyleIfSelecting() }
    }

    // MARK: Kopfzeile

    private var header: some View {
        HStack(spacing: 12) {
            Color.clear.frame(width: 62) // Platz für die Fensterknöpfe
            HStack(spacing: 2) {
                HeaderButton(systemImage: "arrow.uturn.backward", help: "Widerrufen (⌘Z)") { document.undo() }
                    .keyboardShortcut("z", modifiers: .command)
                    .disabled(!document.canUndo)
                HeaderButton(systemImage: "arrow.uturn.forward", help: "Wiederholen (⇧⌘Z)") { document.redo() }
                    .keyboardShortcut("z", modifiers: [.command, .shift])
                    .disabled(!document.canRedo)
            }
            VStack(alignment: .leading, spacing: 1) {
                Text(document.suggestedBaseName)
                    .font(.system(size: 13, weight: .semibold))
                    .lineLimit(1)
                    .truncationMode(.middle)
                let size = document.exportPixelSize
                Text(verbatim: "\(Int(size.width)) × \(Int(size.height)) px · \(document.beautify.exportFormat.title)")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
            Spacer(minLength: 12)
            if let feedback {
                Label(feedback, systemImage: "checkmark.circle.fill")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.green)
                    .transition(.opacity)
            }
            ShareLink(item: ExportedImage(document: document),
                      preview: SharePreview(document.suggestedBaseName)) {
                Image(systemName: "square.and.arrow.up")
                    .font(.system(size: 15))
                    .frame(width: 30, height: 28)
            }
            .buttonStyle(.plain)
            .help("Teilen")
            HeaderButton(systemImage: "square.and.arrow.down", help: "Sichern … (⌘S)") { save() }
                .keyboardShortcut("s", modifiers: .command)
            HeaderButton(systemImage: "doc.on.doc", help: "Kopieren (⌘C)") { copy() }
                .keyboardShortcut("c", modifiers: .command)
            Button {
                if copy() { onClose() }
            } label: {
                Label("Kopieren & schließen", systemImage: "checkmark")
                    .font(.system(size: 13, weight: .semibold))
                    .padding(.horizontal, 4)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .keyboardShortcut(.return, modifiers: .command)
            .help("Kopieren und Fenster schließen (⌘↩)")
        }
        .padding(.horizontal, 14)
        .frame(height: 52)
    }

    // MARK: Arbeitsfläche

    private var editingArea: some View {
        GeometryReader { geo in
            let layout = document.layout
            let k = min((geo.size.width - 56) / max(layout.canvas.width, 1),
                        (geo.size.height - 40) / max(layout.canvas.height, 1),
                        1)
            CompositionView(settings: document.beautify, layout: layout, k: max(k, 0.02),
                            showsCheckerboard: true, darkTitleBar: document.darkTitleBar) {
                AnnotationCanvas(document: document)
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
    }

    private var bottomBar: some View {
        HStack(spacing: 12) {
            Text(document.tool.hint)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .lineLimit(1)
            Spacer()
            if document.cropRect != document.fullRect {
                Button("Zuschnitt zurücksetzen") { document.resetCrop() }
                    .controlSize(.small)
            }
            Label("Bild ziehen", systemImage: "hand.draw")
                .font(.system(size: 12, weight: .medium))
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(Capsule().fill(Color.white.opacity(0.1)))
                .contentShape(Capsule())
                .onDrag {
                    if let url = try? document.writeTemporaryFile(), let provider = NSItemProvider(contentsOf: url) {
                        return provider
                    }
                    return NSItemProvider()
                }
                .help("Fertiges Bild in eine andere App oder den Finder ziehen")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
    }

    /// ⌫ löscht die ausgewählte Markierung (nur aktiv, wenn etwas ausgewählt ist)
    private var deleteShortcut: some View {
        Button("") { document.deleteSelected() }
            .keyboardShortcut(.delete, modifiers: [])
            .disabled(document.selectedID == nil)
            .opacity(0)
            .allowsHitTesting(false)
    }

    private func applyStyleIfSelecting() {
        if document.tool == .select, document.selectedID != nil {
            document.applyStyleToSelection()
        }
    }

    // MARK: Aktionen

    @discardableResult
    private func copy() -> Bool {
        guard let png = document.exportData(format: .png) else { NSSound.beep(); return false }
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setData(png, forType: .png)
        showFeedback("Kopiert")
        return true
    }

    private func save() {
        let format = document.beautify.exportFormat
        guard let data = document.exportData() else { NSSound.beep(); return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [format == .png ? .png : .jpeg]
        panel.nameFieldStringValue = document.suggestedBaseName + "." + format.fileExtension
        panel.canCreateDirectories = true
        panel.directoryURL = UserDefaults.standard.url(forKey: Self.lastSaveDirectoryKey)
            ?? FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask).first
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try data.write(to: url, options: .atomic)
            UserDefaults.standard.set(url.deletingLastPathComponent(), forKey: Self.lastSaveDirectoryKey)
            showFeedback("Gesichert")
        } catch {
            NSAlert(error: error).runModal()
        }
    }

    private static let lastSaveDirectoryKey = "screenshotLastSaveDirectory"

    private func showFeedback(_ text: String) {
        withAnimation { feedback = text }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.8) {
            withAnimation { if feedback == text { feedback = nil } }
        }
    }
}

/// Fertiges Bild zum Teilen (wird erst beim Teilen erzeugt)
struct ExportedImage: Transferable, @unchecked Sendable {
    let document: EditorDocument

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .image) { item in
            let url = try await MainActor.run { try item.document.writeTemporaryFile() }
            return SentTransferredFile(url)
        }
    }
}

private struct HeaderButton: View {
    let systemImage: String
    let help: String
    let action: () -> Void
    @State private var hovering = false
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 15))
                .frame(width: 30, height: 28)
                .background(RoundedRectangle(cornerRadius: 6).fill(Color.white.opacity(hovering && isEnabled ? 0.1 : 0)))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .opacity(isEnabled ? 1 : 0.35)
        .onHover { hovering = $0 }
        .help(help)
    }
}

// MARK: Werkzeugleiste

private struct ToolStrip: View {
    @ObservedObject var document: EditorDocument

    var body: some View {
        HStack(spacing: 2) {
            ForEach(Array(EditorDocument.Tool.groups.enumerated()), id: \.offset) { index, group in
                if index > 0 { separator }
                ForEach(group) { tool in
                    Button {
                        document.tool = tool
                    } label: {
                        Image(systemName: tool.systemImage)
                            .font(.system(size: 14))
                            .frame(width: 30, height: 28)
                            .background(RoundedRectangle(cornerRadius: 7)
                                .fill(document.tool == tool ? Color.accentColor : .clear))
                            .foregroundStyle(document.tool == tool ? Color.white : Color.primary)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help(tool.title)
                }
            }
            separator
            ForEach(EditorDocument.palette, id: \.self) { color in
                Circle()
                    .fill(color)
                    .frame(width: 16, height: 16)
                    .overlay(Circle().strokeBorder(Color.white.opacity(0.25), lineWidth: 1))
                    .padding(3)
                    .overlay(Circle().strokeBorder(Color.accentColor, lineWidth: document.color == color ? 2 : 0))
                    .contentShape(Circle())
                    .onTapGesture { document.color = color }
            }
            separator
            Picker("Stärke", selection: $document.strokeSize) {
                ForEach(EditorDocument.StrokeSize.allCases) { size in
                    Text(size.rawValue).tag(size)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .fixedSize()
            .help("Linienstärke / Textgröße")
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .background(RoundedRectangle(cornerRadius: 12).fill(Color(white: 0.17)))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color.white.opacity(0.08)))
        .shadow(color: .black.opacity(0.3), radius: 8, y: 3)
    }

    private var separator: some View {
        Rectangle()
            .fill(Color.white.opacity(0.15))
            .frame(width: 1, height: 18)
            .padding(.horizontal, 5)
    }
}

// MARK: Zeichenfläche

private struct AnnotationCanvas: View {
    @ObservedObject var document: EditorDocument

    @State private var draft: Annotation?
    @State private var cropDraft: CGRect?
    @State private var textEntry: TextEntry?
    @State private var dragMode: DragMode = .idle
    @FocusState private var textFieldFocused: Bool

    private struct TextEntry {
        var position: CGPoint // Bildpixel
        var text: String
    }

    private enum DragMode {
        case idle, moving(Annotation), missed
    }

    var body: some View {
        GeometryReader { geo in
            let mapping = CanvasMapping(viewSize: geo.size, crop: document.cropRect)
            ZStack(alignment: .topLeading) {
                Canvas { ctx, _ in
                    ctx.scaleBy(x: mapping.zoom, y: mapping.zoom)
                    ctx.translateBy(x: -mapping.crop.minX, y: -mapping.crop.minY)
                    ctx.clip(to: Path(mapping.crop))

                    var all = document.annotations
                    if let draft { all.append(draft) }
                    AnnotationRenderer.drawScene(ctx, assets: document.assets(including: draft), annotations: all)

                    if document.tool == .select, let id = document.selectedID,
                       let selected = document.annotations.first(where: { $0.id == id }) {
                        let outline = Path(roundedRect: selected.bounds.insetBy(dx: -4 / mapping.zoom, dy: -4 / mapping.zoom),
                                           cornerRadius: 3 / mapping.zoom)
                        ctx.stroke(outline, with: .color(.accentColor),
                                   style: StrokeStyle(lineWidth: 1.5 / mapping.zoom, dash: [5 / mapping.zoom, 3 / mapping.zoom]))
                    }

                    if let cropDraft {
                        var dim = Path()
                        dim.addRect(mapping.crop)
                        dim.addRect(cropDraft)
                        ctx.fill(dim, with: .color(.black.opacity(0.55)), style: FillStyle(eoFill: true))
                        ctx.stroke(Path(cropDraft), with: .color(.white),
                                   style: StrokeStyle(lineWidth: 1.5 / mapping.zoom, dash: [6 / mapping.zoom, 4 / mapping.zoom]))
                    }
                }
                .contentShape(Rectangle())
                .gesture(drawGesture(mapping))
                .onHover { inside in
                    if inside {
                        (document.tool == .select ? NSCursor.arrow : NSCursor.crosshair).push()
                    } else {
                        NSCursor.pop()
                    }
                }

                if let entry = textEntry {
                    let p = mapping.toView(entry.position)
                    TextField("Text", text: Binding(
                        get: { textEntry?.text ?? "" },
                        set: { textEntry?.text = $0 }
                    ))
                    .textFieldStyle(.plain)
                    .font(.system(size: document.strokeSize.fontSize * document.scale * mapping.zoom, weight: .semibold))
                    .foregroundStyle(document.color)
                    .frame(minWidth: 120)
                    .fixedSize()
                    .padding(2)
                    .background(RoundedRectangle(cornerRadius: 3)
                        .strokeBorder(Color.white.opacity(0.7), style: StrokeStyle(lineWidth: 1, dash: [3, 2])))
                    .focused($textFieldFocused)
                    .onSubmit { commitText() }
                    .offset(x: p.x - 2, y: p.y - 2)
                }
            }
        }
        .onChange(of: document.tool) { _, _ in commitText() }
    }

    private func drawGesture(_ mapping: CanvasMapping) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                let rawStart = mapping.toImage(value.startLocation)
                let rawCurrent = mapping.toImage(value.location)
                let start = mapping.clamp(rawStart)
                let current = mapping.clamp(rawCurrent)
                switch document.tool {
                case .select:
                    if case .idle = dragMode {
                        if let hit = document.annotation(at: rawStart, tolerance: 6 / mapping.zoom) {
                            document.selectedID = hit.id
                            document.beginChange()
                            dragMode = .moving(hit)
                        } else {
                            document.selectedID = nil
                            dragMode = .missed
                        }
                    }
                    if case let .moving(original) = dragMode {
                        document.replace(original.translated(by: CGSize(width: rawCurrent.x - rawStart.x,
                                                                         height: rawCurrent.y - rawStart.y)))
                    }
                case .arrow:
                    draft = document.makeAnnotation(.arrow(from: start, to: current))
                case .line:
                    draft = document.makeAnnotation(.line(from: start, to: current))
                case .rectangle:
                    draft = document.makeAnnotation(.rectangle(CGRect(from: start, to: current)))
                case .ellipse:
                    draft = document.makeAnnotation(.ellipse(CGRect(from: start, to: current)))
                case .blur:
                    draft = document.makeAnnotation(.blur(CGRect(from: start, to: current)))
                case .pixelate:
                    draft = document.makeAnnotation(.pixelate(CGRect(from: start, to: current)))
                case .pen, .highlighter:
                    if var d = draft {
                        switch d.shape {
                        case var .pen(points): points.append(current); d.shape = .pen(points)
                        case var .highlighter(points): points.append(current); d.shape = .highlighter(points)
                        default: break
                        }
                        draft = d
                    } else {
                        draft = document.makeAnnotation(document.tool == .pen ? .pen([start, current]) : .highlighter([start, current]))
                    }
                case .crop:
                    cropDraft = CGRect(from: start, to: current)
                case .text, .counter:
                    break
                }
            }
            .onEnded { value in
                let point = mapping.clamp(mapping.toImage(value.location))
                switch document.tool {
                case .select:
                    dragMode = .idle
                case .text:
                    commitText()
                    textEntry = TextEntry(position: point, text: "")
                    DispatchQueue.main.async { textFieldFocused = true }
                case .counter:
                    document.add(document.makeAnnotation(.counter(center: point, number: document.nextCounterNumber)))
                case .crop:
                    if let cropDraft { document.crop(to: cropDraft) }
                    cropDraft = nil
                default:
                    if let draft { document.add(draft) }
                    draft = nil
                }
            }
    }

    private func commitText() {
        guard let entry = textEntry else { return }
        textEntry = nil
        document.add(document.makeAnnotation(.text(at: entry.position, entry.text)))
    }
}

/// Umrechnung zwischen Ansichts- und Bildpixel-Koordinaten (Ansicht hat das Seitenverhältnis des Zuschnitts).
struct CanvasMapping {
    let crop: CGRect
    let zoom: CGFloat

    init(viewSize: CGSize, crop: CGRect) {
        self.crop = crop
        zoom = max(0.0001, min(viewSize.width / crop.width, viewSize.height / crop.height))
    }

    func toImage(_ p: CGPoint) -> CGPoint {
        CGPoint(x: p.x / zoom + crop.minX, y: p.y / zoom + crop.minY)
    }

    func toView(_ p: CGPoint) -> CGPoint {
        CGPoint(x: (p.x - crop.minX) * zoom, y: (p.y - crop.minY) * zoom)
    }

    func clamp(_ p: CGPoint) -> CGPoint {
        CGPoint(x: min(max(p.x, crop.minX), crop.maxX), y: min(max(p.y, crop.minY), crop.maxY))
    }
}

// MARK: Seitenleiste „Verschönern“

private struct BeautifySidebar: View {
    @ObservedObject var document: EditorDocument

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                section("Format") {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 3), spacing: 6) {
                        ForEach(AspectPreset.allCases) { preset in
                            AspectTile(preset: preset, isSelected: document.beautify.aspect == preset) {
                                document.beautify.aspect = preset
                                if document.beautify.background == .none, preset != .fit {
                                    document.beautify.background = .sunset // Format braucht einen Hintergrund
                                }
                            }
                        }
                    }
                }

                section("Hintergrund") {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 5), spacing: 6) {
                        ForEach(BackgroundChoice.allCases.filter { $0 != .custom }) { choice in
                            BackgroundSwatch(choice: choice, customHex: document.beautify.customColorHex,
                                             isSelected: document.beautify.background == choice) {
                                document.beautify.background = choice
                            }
                        }
                        BackgroundSwatch(choice: .custom, customHex: document.beautify.customColorHex,
                                         isSelected: document.beautify.background == .custom) {
                            document.beautify.background = .custom
                        }
                    }
                    ColorPicker("Eigene Farbe", selection: Binding(
                        get: { Color(hex: document.beautify.customColorHex) },
                        set: {
                            document.beautify.customColorHex = $0.hexString
                            document.beautify.background = .custom
                        }
                    ), supportsOpacity: false)
                    .font(.system(size: 12))
                }

                section("Screenshot") {
                    VStack(spacing: 10) {
                        SliderRow(label: "Abstand", value: $document.beautify.padding, range: 0...0.3) {
                            "\(Int(($0 * 100).rounded())) %"
                        }
                        SliderRow(label: "Ecken", value: $document.beautify.corners, range: 0...60) {
                            "\(Int($0.rounded()))"
                        }
                        SliderRow(label: "Schatten", value: $document.beautify.shadow, range: 0...1) {
                            "\(Int(($0 * 100).rounded())) %"
                        }
                        SliderRow(label: "Neigung", value: $document.beautify.tilt, range: -20...20) {
                            "\(Int($0.rounded()))°"
                        }
                        Toggle("Fensterrahmen", isOn: $document.beautify.windowFrame)
                            .toggleStyle(.switch)
                            .controlSize(.small)
                            .font(.system(size: 12))
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .disabled(!document.beautify.isActive)
                    .opacity(document.beautify.isActive ? 1 : 0.4)
                    if !document.beautify.isActive {
                        Text("Wähle einen Hintergrund, um den Screenshot zu gestalten.")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                }

                section("Export") {
                    HStack(spacing: 10) {
                        Picker("Format", selection: $document.beautify.exportFormat) {
                            ForEach(ExportFormat.allCases) { Text($0.title).tag($0) }
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                        Picker("Auflösung", selection: $document.beautify.exportScale) {
                            Text("1x").tag(1)
                            Text("2x").tag(2)
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                        .help("1x = Punktgröße, 2x = Retina")
                    }
                }
            }
            .padding(16)
        }
        .background(Color(white: 0.14))
    }

    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title.uppercased())
                .font(.system(size: 11, weight: .semibold))
                .kerning(0.6)
                .foregroundStyle(.secondary)
            content()
        }
    }
}

private struct AspectTile: View {
    let preset: AspectPreset
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 4) {
                ZStack {
                    let box = iconSize
                    RoundedRectangle(cornerRadius: 3)
                        .strokeBorder(style: StrokeStyle(lineWidth: 1.5, dash: preset == .fit ? [3, 2] : []))
                        .frame(width: box.width, height: box.height)
                }
                .frame(height: 24)
                Text(preset.title)
                    .font(.system(size: 11, weight: .medium))
                Text(preset.subtitle)
                    .font(.system(size: 9))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
            .background(RoundedRectangle(cornerRadius: 8)
                .fill(isSelected ? Color.accentColor.opacity(0.25) : Color.white.opacity(0.05)))
            .overlay(RoundedRectangle(cornerRadius: 8)
                .strokeBorder(isSelected ? Color.accentColor : .clear, lineWidth: 1.5))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var iconSize: CGSize {
        let ratio = preset.ratio ?? 1.3
        return ratio >= 1 ? CGSize(width: 24, height: 24 / ratio) : CGSize(width: 22 * ratio, height: 22)
    }
}

private struct BackgroundSwatch: View {
    let choice: BackgroundChoice
    let customHex: String
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            fill
                .frame(height: 34)
                .clipShape(RoundedRectangle(cornerRadius: 7))
                .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(Color.white.opacity(0.12)))
                .padding(2)
                .overlay(RoundedRectangle(cornerRadius: 9)
                    .strokeBorder(isSelected ? Color.accentColor : .clear, lineWidth: 2))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(choice.title)
    }

    @ViewBuilder
    private var fill: some View {
        switch choice {
        case .none:
            ZStack {
                Color(white: 0.2)
                Image(systemName: "circle.slash").foregroundStyle(.secondary)
            }
        case .transparent:
            Checkerboard(size: 6)
        case .custom:
            ZStack {
                Color(hex: customHex)
                Image(systemName: "eyedropper").font(.system(size: 11)).foregroundStyle(.white.opacity(0.8))
            }
        default:
            LinearGradient(colors: choice.colors, startPoint: .topLeading, endPoint: .bottomTrailing)
        }
    }
}

private struct SliderRow: View {
    let label: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    let format: (Double) -> String

    var body: some View {
        HStack(spacing: 8) {
            Text(label)
                .font(.system(size: 12))
                .frame(width: 62, alignment: .leading)
            Slider(value: $value, in: range)
                .controlSize(.small)
            Text(format(value))
                .font(.system(size: 11).monospacedDigit())
                .foregroundStyle(.secondary)
                .frame(width: 40, alignment: .trailing)
        }
    }
}
