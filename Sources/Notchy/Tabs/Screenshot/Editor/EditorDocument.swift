import AppKit
import CoreImage
import ImageIO
import SwiftUI
import UniformTypeIdentifiers

@MainActor
final class EditorDocument: ObservableObject {
    enum Tool: String, CaseIterable, Identifiable {
        case select, arrow, line, rectangle, ellipse, pen, highlighter, text, counter, blur, pixelate, crop
        var id: String { rawValue }

        var title: String {
            switch self {
            case .select: "Auswählen & verschieben"
            case .arrow: "Pfeil"
            case .line: "Linie"
            case .rectangle: "Rechteck"
            case .ellipse: "Ellipse"
            case .pen: "Stift"
            case .highlighter: "Textmarker"
            case .text: "Text"
            case .counter: "Nummer"
            case .blur: "Weichzeichnen"
            case .pixelate: "Verpixeln"
            case .crop: "Zuschneiden"
            }
        }

        var systemImage: String {
            switch self {
            case .select: "cursorarrow"
            case .arrow: "arrow.up.right"
            case .line: "line.diagonal"
            case .rectangle: "rectangle"
            case .ellipse: "circle"
            case .pen: "scribble"
            case .highlighter: "highlighter"
            case .text: "textformat"
            case .counter: "1.circle"
            case .blur: "drop"
            case .pixelate: "checkerboard.rectangle"
            case .crop: "crop"
            }
        }

        var hint: String {
            switch self {
            case .select: "Markierung anklicken und ziehen · ⌫ löscht sie"
            case .arrow: "Ziehen, um einen Pfeil zu zeichnen"
            case .line: "Ziehen, um eine Linie zu zeichnen"
            case .rectangle: "Ziehen, um ein Rechteck zu zeichnen"
            case .ellipse: "Ziehen, um eine Ellipse zu zeichnen"
            case .pen: "Freihand zeichnen"
            case .highlighter: "Über Text ziehen, um ihn hervorzuheben"
            case .text: "Klicken, Text tippen, Enter"
            case .counter: "Klicken setzt fortlaufende Nummern ①②③"
            case .blur: "Bereich ziehen, der unscharf werden soll (z. B. Passwörter)"
            case .pixelate: "Bereich ziehen, der verpixelt werden soll"
            case .crop: "Bereich ziehen, der übrig bleiben soll"
            }
        }

        /// Gruppen in der Werkzeugleiste (zwischen den Gruppen ein Trennstrich)
        static let groups: [[Tool]] = [
            [.select],
            [.arrow, .line, .rectangle, .ellipse],
            [.pen, .highlighter, .text, .counter],
            [.blur, .pixelate],
            [.crop],
        ]
    }

    enum StrokeSize: String, CaseIterable, Identifiable {
        case small = "S", medium = "M", large = "L"
        var id: String { rawValue }
        /// in Punkten; wird mit dem Bildmaßstab in Pixel umgerechnet
        var lineWidth: CGFloat { switch self { case .small: 2; case .medium: 4; case .large: 7 } }
        var fontSize: CGFloat { switch self { case .small: 14; case .medium: 20; case .large: 30 } }
    }

    static let palette: [Color] = [
        Color(hex: "#FF3B30"), Color(hex: "#FF9500"), Color(hex: "#FFCC00"), Color(hex: "#34C759"),
        Color(hex: "#0A84FF"), Color(hex: "#AF52DE"), Color(hex: "#FF2D55"), .white, .black,
    ]

    let sourceURL: URL
    let image: CGImage
    /// Pixel pro Punkt (2 bei Retina)
    let scale: CGFloat
    var fullRect: CGRect { CGRect(x: 0, y: 0, width: image.width, height: image.height) }

    @Published var annotations: [Annotation] = []
    @Published var cropRect: CGRect {
        didSet { titleBarIsDark = nil }
    }
    @Published var tool: Tool = .arrow {
        didSet { if tool != .select { selectedID = nil } }
    }
    @Published var color: Color = EditorDocument.palette[0]
    @Published var strokeSize: StrokeSize = .medium
    @Published var selectedID: UUID?
    @Published var beautify: BeautifySettings {
        didSet { if persistsSettings { beautify.save() } }
    }
    /// Für Tests ausschalten, damit nichts in den Einstellungen landet
    var persistsSettings = true

    private struct Snapshot {
        let annotations: [Annotation]
        let cropRect: CGRect
    }
    @Published private var undoStack: [Snapshot] = []
    @Published private var redoStack: [Snapshot] = []
    var canUndo: Bool { !undoStack.isEmpty }
    var canRedo: Bool { !redoStack.isEmpty }

    private var blurredImage: CGImage?
    private var pixelatedImage: CGImage?
    private var titleBarIsDark: Bool?

    init?(url: URL) {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { return nil }
        let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
        let dpi = (props?[kCGImagePropertyDPIWidth] as? NSNumber)?.doubleValue ?? 72
        self.sourceURL = url
        self.image = image
        self.scale = max(1, CGFloat(dpi / 72).rounded())
        self.cropRect = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        self.beautify = BeautifySettings.load()
    }

    // MARK: Abgeleitete Werte

    /// Größe des (zugeschnittenen) Screenshots in Punkt
    var shotPointSize: CGSize {
        CGSize(width: (cropRect.width / scale).rounded(), height: (cropRect.height / scale).rounded())
    }

    var layout: CompositionLayout {
        CompositionLayout(shot: shotPointSize, settings: beautify)
    }

    /// Pixelgröße der exportierten Grafik
    var exportPixelSize: CGSize {
        let canvas = layout.canvas
        let factor = CGFloat(beautify.exportScale)
        return CGSize(width: (canvas.width * factor).rounded(), height: (canvas.height * factor).rounded())
    }

    var assets: RenderAssets {
        let needsBlur = annotations.contains { if case .blur = $0.shape { true } else { false } }
        let needsPixels = annotations.contains { if case .pixelate = $0.shape { true } else { false } }
        return RenderAssets(image: image,
                            blurred: needsBlur ? blurred() : nil,
                            pixelated: needsPixels ? pixelated() : nil)
    }

    func assets(including draft: Annotation?) -> RenderAssets {
        guard let draft else { return assets }
        let base = assets
        return RenderAssets(image: image,
                            blurred: base.blurred ?? (draft.isBlur ? blurred() : nil),
                            pixelated: base.pixelated ?? (draft.isPixelate ? pixelated() : nil))
    }

    /// Fensterrahmen dunkel, wenn der obere Rand des Screenshots dunkel ist
    var darkTitleBar: Bool {
        if let titleBarIsDark { return titleBarIsDark }
        let strip = CGRect(x: cropRect.minX, y: cropRect.minY, width: cropRect.width, height: max(4, cropRect.height * 0.04))
        var pixel = [UInt8](repeating: 0, count: 4)
        var dark = false
        if let part = image.cropping(to: strip.integral),
           let ctx = CGContext(data: &pixel, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                               space: CGColorSpace(name: CGColorSpace.sRGB)!,
                               bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) {
            ctx.interpolationQuality = .medium
            ctx.draw(part, in: CGRect(x: 0, y: 0, width: 1, height: 1))
            let luminance = 0.299 * Double(pixel[0]) + 0.587 * Double(pixel[1]) + 0.114 * Double(pixel[2])
            dark = luminance < 110
        }
        titleBarIsDark = dark
        return dark
    }

    var nextCounterNumber: Int {
        annotations.reduce(0) { result, a in
            if case let .counter(_, n) = a.shape { return max(result, n) }
            return result
        } + 1
    }

    // MARK: Bearbeiten

    func makeAnnotation(_ shape: Annotation.Shape) -> Annotation {
        Annotation(shape: shape,
                   color: color,
                   lineWidth: strokeSize.lineWidth * scale,
                   fontSize: strokeSize.fontSize * scale)
    }

    func add(_ annotation: Annotation) {
        guard annotation.isMeaningful else { return }
        pushUndo()
        annotations.append(annotation)
    }

    func crop(to rect: CGRect) {
        let r = rect.standardized.intersection(cropRect).integral
        guard r.width >= 8, r.height >= 8 else { return }
        pushUndo()
        cropRect = r
    }

    func resetCrop() {
        guard cropRect != fullRect else { return }
        pushUndo()
        cropRect = fullRect
    }

    /// Oberste Markierung an dieser Stelle
    func annotation(at point: CGPoint, tolerance: CGFloat) -> Annotation? {
        annotations.reversed().first { $0.hitTest(point, tolerance: tolerance) }
    }

    /// Vor dem Verschieben aufrufen (ein Widerrufen-Schritt pro Verschiebung)
    func beginChange() {
        pushUndo()
    }

    func replace(_ annotation: Annotation) {
        guard let index = annotations.firstIndex(where: { $0.id == annotation.id }) else { return }
        annotations[index] = annotation
    }

    func deleteSelected() {
        guard let selectedID, annotations.contains(where: { $0.id == selectedID }) else { return }
        pushUndo()
        annotations.removeAll { $0.id == selectedID }
        self.selectedID = nil
    }

    /// Farbe/Stärke auf die ausgewählte Markierung anwenden
    func applyStyleToSelection() {
        guard let selectedID, let index = annotations.firstIndex(where: { $0.id == selectedID }) else { return }
        pushUndo()
        annotations[index].color = color
        annotations[index].lineWidth = strokeSize.lineWidth * scale
        annotations[index].fontSize = strokeSize.fontSize * scale
    }

    func undo() {
        guard let last = undoStack.popLast() else { return }
        redoStack.append(Snapshot(annotations: annotations, cropRect: cropRect))
        restore(last)
    }

    func redo() {
        guard let next = redoStack.popLast() else { return }
        undoStack.append(Snapshot(annotations: annotations, cropRect: cropRect))
        restore(next)
    }

    private func restore(_ snapshot: Snapshot) {
        annotations = snapshot.annotations
        cropRect = snapshot.cropRect
        if let selectedID, !annotations.contains(where: { $0.id == selectedID }) {
            self.selectedID = nil
        }
    }

    private func pushUndo() {
        undoStack.append(Snapshot(annotations: annotations, cropRect: cropRect))
        redoStack.removeAll()
    }

    // MARK: Weichzeichnen / Verpixeln

    private static let ciContext = CIContext()

    private func blurred() -> CGImage? {
        if let blurredImage { return blurredImage }
        let input = CIImage(cgImage: image)
        let radius = max(8, Double(image.width) / 90)
        let output = input.clampedToExtent().applyingGaussianBlur(sigma: radius).cropped(to: input.extent)
        blurredImage = Self.ciContext.createCGImage(output, from: input.extent)
        return blurredImage
    }

    private func pixelated() -> CGImage? {
        if let pixelatedImage { return pixelatedImage }
        let input = CIImage(cgImage: image)
        guard let filter = CIFilter(name: "CIPixellate") else { return nil }
        filter.setValue(input.clampedToExtent(), forKey: kCIInputImageKey)
        filter.setValue(max(10, Double(image.width) / 70), forKey: kCIInputScaleKey)
        filter.setValue(CIVector(x: 0, y: 0), forKey: kCIInputCenterKey)
        guard let output = filter.outputImage?.cropped(to: input.extent) else { return nil }
        pixelatedImage = Self.ciContext.createCGImage(output, from: input.extent)
        return pixelatedImage
    }

    // MARK: Export

    /// Zugeschnittener Screenshot mit Markierungen in voller Auflösung
    func renderAnnotated() -> CGImage? {
        let crop = cropRect.integral
        let assets = self.assets
        let annotations = self.annotations
        let content = Canvas { ctx, _ in
            ctx.translateBy(x: -crop.minX, y: -crop.minY)
            AnnotationRenderer.drawScene(ctx, assets: assets, annotations: annotations)
        }
        .frame(width: crop.width, height: crop.height)
        let renderer = ImageRenderer(content: content)
        renderer.scale = 1
        return renderer.cgImage
    }

    /// Fertige Grafik (Hintergrund, Rahmen, Schatten …) in Exportgröße
    func renderFinal(format: ExportFormat? = nil) -> CGImage? {
        guard let shot = renderAnnotated() else { return nil }
        let settings = beautify
        let layout = self.layout
        let opaque = (format ?? settings.exportFormat) == .jpeg
        let view = ZStack {
            if opaque { Color.white }
            CompositionView(settings: settings, layout: layout, k: 1, showsCheckerboard: false,
                            darkTitleBar: darkTitleBar) {
                Image(decorative: shot, scale: 1)
                    .resizable()
                    .interpolation(.high)
            }
        }
        .frame(width: layout.canvas.width, height: layout.canvas.height)
        let renderer = ImageRenderer(content: view)
        renderer.scale = CGFloat(settings.exportScale)
        return renderer.cgImage
    }

    func exportData(format: ExportFormat? = nil) -> Data? {
        let format = format ?? beautify.exportFormat
        guard let cg = renderFinal(format: format) else { return nil }
        let rep = NSBitmapImageRep(cgImage: cg)
        // Punktgröße setzen, damit Retina-Bilder in Vorschau & Co. in richtiger Größe erscheinen
        rep.size = NSSize(width: layout.canvas.width, height: layout.canvas.height)
        switch format {
        case .png: return rep.representation(using: .png, properties: [:])
        case .jpeg: return rep.representation(using: .jpeg, properties: [.compressionFactor: 0.9])
        }
    }

    var suggestedBaseName: String {
        sourceURL.deletingPathExtension().lastPathComponent
    }

    /// Schreibt die fertige Grafik in einen temporären Ordner (zum Ziehen und Teilen).
    func writeTemporaryFile() throws -> URL {
        guard let data = exportData() else { throw ToolError("Bild konnte nicht erzeugt werden") }
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("Notchy-Export", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = dir.appendingPathComponent(suggestedBaseName).appendingPathExtension(beautify.exportFormat.fileExtension)
        try data.write(to: url, options: .atomic)
        return url
    }
}

private extension Annotation {
    var isBlur: Bool { if case .blur = shape { true } else { false } }
    var isPixelate: Bool { if case .pixelate = shape { true } else { false } }
}
