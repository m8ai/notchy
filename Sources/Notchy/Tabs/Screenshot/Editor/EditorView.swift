import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct EditorView: View {
    @ObservedObject var document: EditorDocument
    let onClose: () -> Void

    @State private var draft: Annotation?
    @State private var cropDraft: CGRect?
    @State private var textEntry: TextEntry?
    @State private var feedback: String?
    @FocusState private var textFieldFocused: Bool

    private struct TextEntry {
        var position: CGPoint // Bildpixel
        var text: String
    }

    var body: some View {
        VStack(spacing: 0) {
            toolbar
            Divider()
            canvas
            Divider()
            footer
        }
        .onChange(of: document.tool) { _, _ in commitText() }
    }

    // MARK: Werkzeugleiste

    private var toolbar: some View {
        HStack(spacing: 14) {
            HStack(spacing: 2) {
                ForEach(EditorDocument.Tool.allCases) { tool in
                    Button {
                        document.tool = tool
                    } label: {
                        Image(systemName: tool.systemImage)
                            .font(.system(size: 14))
                            .frame(width: 32, height: 26)
                            .background(RoundedRectangle(cornerRadius: 6)
                                .fill(document.tool == tool ? Color.accentColor.opacity(0.85) : .clear))
                            .foregroundStyle(document.tool == tool ? Color.white : Color.primary)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help(tool.title)
                }
            }

            HStack(spacing: 6) {
                ForEach(EditorDocument.palette, id: \.self) { color in
                    Circle()
                        .fill(color)
                        .frame(width: 16, height: 16)
                        .overlay(Circle().strokeBorder(Color.primary.opacity(0.25), lineWidth: 1))
                        .padding(2)
                        .overlay(Circle().strokeBorder(Color.accentColor,
                                                       lineWidth: document.color == color ? 2 : 0))
                        .onTapGesture { document.color = color }
                }
            }

            Picker("Stärke", selection: $document.strokeSize) {
                ForEach(EditorDocument.StrokeSize.allCases) { size in
                    Text(size.rawValue).tag(size)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .fixedSize()
            .help("Linienstärke / Textgröße")

            Spacer(minLength: 8)

            Button {
                commitText()
                document.undo()
            } label: {
                Image(systemName: "arrow.uturn.backward")
            }
            .keyboardShortcut("z", modifiers: .command)
            .disabled(!document.canUndo)
            .help("Widerrufen (⌘Z)")

            Button("Kopieren") { copy() }
                .keyboardShortcut("c", modifiers: .command)
                .help("In die Zwischenablage kopieren (⌘C)")
            Button("Sichern …") { save() }
                .keyboardShortcut("s", modifiers: .command)
                .help("Als PNG sichern (⌘S)")
            Button("Fertig") { onClose() }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }

    // MARK: Zeichenfläche

    private var canvas: some View {
        GeometryReader { geo in
            let mapping = CanvasMapping(viewSize: geo.size, crop: document.cropRect, maxZoom: 1 / document.scale)
            ZStack(alignment: .topLeading) {
                Canvas { ctx, _ in
                    ctx.translateBy(x: mapping.origin.x, y: mapping.origin.y)
                    ctx.scaleBy(x: mapping.zoom, y: mapping.zoom)
                    ctx.translateBy(x: -mapping.crop.minX, y: -mapping.crop.minY)
                    ctx.clip(to: Path(mapping.crop))

                    var all = document.annotations
                    if let draft { all.append(draft) }
                    AnnotationRenderer.drawScene(ctx, image: document.image, annotations: all)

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
                    if inside { NSCursor.crosshair.push() } else { NSCursor.pop() }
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
                    .background(RoundedRectangle(cornerRadius: 3).strokeBorder(Color.white.opacity(0.7), style: StrokeStyle(lineWidth: 1, dash: [3, 2])))
                    .focused($textFieldFocused)
                    .onSubmit { commitText() }
                    .offset(x: p.x - 2, y: p.y - 2)
                }
            }
        }
        .background(Color(nsColor: .underPageBackgroundColor))
    }

    private func drawGesture(_ mapping: CanvasMapping) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                let start = mapping.clamp(mapping.toImage(value.startLocation))
                let current = mapping.clamp(mapping.toImage(value.location))
                switch document.tool {
                case .arrow:
                    draft = document.makeAnnotation(.arrow(from: start, to: current))
                case .rectangle:
                    draft = document.makeAnnotation(.rectangle(CGRect(from: start, to: current)))
                case .pen:
                    if var d = draft, case var .pen(points) = d.shape {
                        points.append(current)
                        d.shape = .pen(points)
                        draft = d
                    } else {
                        draft = document.makeAnnotation(.pen([start, current]))
                    }
                case .crop:
                    cropDraft = CGRect(from: start, to: current)
                case .text:
                    break
                }
            }
            .onEnded { value in
                switch document.tool {
                case .text:
                    commitText()
                    textEntry = TextEntry(position: mapping.clamp(mapping.toImage(value.location)), text: "")
                    DispatchQueue.main.async { textFieldFocused = true }
                case .crop:
                    if let cropDraft { document.crop(to: cropDraft) }
                    cropDraft = nil
                default:
                    if let draft { document.add(draft) }
                    draft = nil
                }
            }
    }

    // MARK: Fußzeile

    private var footer: some View {
        HStack(spacing: 12) {
            Text(document.tool.hint)
            Spacer()
            if document.cropRect != document.fullRect {
                Button("Zuschnitt zurücksetzen") { document.resetCrop() }
                    .controlSize(.small)
            }
            Text("\(Int(document.cropRect.width / document.scale)) × \(Int(document.cropRect.height / document.scale)) pt")
                .monospacedDigit()
            if let feedback {
                Label(feedback, systemImage: "checkmark.circle.fill")
                    .foregroundStyle(.green)
            }
        }
        .font(.system(size: 11))
        .foregroundStyle(.secondary)
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
    }

    // MARK: Aktionen

    private func commitText() {
        guard let entry = textEntry else { return }
        textEntry = nil
        document.add(document.makeAnnotation(.text(at: entry.position, entry.text)))
    }

    private func copy() {
        commitText()
        guard let png = document.renderPNG() else { NSSound.beep(); return }
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setData(png, forType: .png)
        showFeedback("Kopiert")
    }

    private func save() {
        commitText()
        guard let png = document.renderPNG() else { NSSound.beep(); return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.png]
        panel.nameFieldStringValue = document.suggestedFileName
        panel.canCreateDirectories = true
        if UserDefaults.standard.url(forKey: Self.lastSaveDirectoryKey) == nil {
            panel.directoryURL = FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask).first
        } else {
            panel.directoryURL = UserDefaults.standard.url(forKey: Self.lastSaveDirectoryKey)
        }
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try png.write(to: url, options: .atomic)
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

/// Umrechnung zwischen Ansichts- und Bildpixel-Koordinaten.
struct CanvasMapping {
    let crop: CGRect
    let zoom: CGFloat
    let origin: CGPoint

    init(viewSize: CGSize, crop: CGRect, maxZoom: CGFloat, padding: CGFloat = 16) {
        self.crop = crop
        let w = max(viewSize.width - 2 * padding, 1)
        let h = max(viewSize.height - 2 * padding, 1)
        zoom = min(w / crop.width, h / crop.height, maxZoom)
        origin = CGPoint(x: (viewSize.width - crop.width * zoom) / 2,
                         y: (viewSize.height - crop.height * zoom) / 2)
    }

    func toImage(_ p: CGPoint) -> CGPoint {
        CGPoint(x: (p.x - origin.x) / zoom + crop.minX, y: (p.y - origin.y) / zoom + crop.minY)
    }

    func toView(_ p: CGPoint) -> CGPoint {
        CGPoint(x: (p.x - crop.minX) * zoom + origin.x, y: (p.y - crop.minY) * zoom + origin.y)
    }

    func clamp(_ p: CGPoint) -> CGPoint {
        CGPoint(x: min(max(p.x, crop.minX), crop.maxX), y: min(max(p.y, crop.minY), crop.maxY))
    }
}

extension CGRect {
    init(from a: CGPoint, to b: CGPoint) {
        self.init(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(b.x - a.x), height: abs(b.y - a.y))
    }
}
