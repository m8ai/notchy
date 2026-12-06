import AppKit
import ImageIO
import SwiftUI

@MainActor
final class EditorDocument: ObservableObject {
    enum Tool: String, CaseIterable, Identifiable {
        case arrow, rectangle, pen, text, crop
        var id: String { rawValue }

        var title: String {
            switch self {
            case .arrow: "Pfeil"
            case .rectangle: "Rechteck"
            case .pen: "Stift"
            case .text: "Text"
            case .crop: "Zuschneiden"
            }
        }

        var systemImage: String {
            switch self {
            case .arrow: "arrow.up.right"
            case .rectangle: "rectangle"
            case .pen: "scribble"
            case .text: "textformat"
            case .crop: "crop"
            }
        }

        var hint: String {
            switch self {
            case .arrow: "Ziehen, um einen Pfeil zu zeichnen"
            case .rectangle: "Ziehen, um ein Rechteck zu zeichnen"
            case .pen: "Freihand zeichnen"
            case .text: "Klicken, Text tippen, Enter"
            case .crop: "Bereich ziehen, der übrig bleiben soll"
            }
        }
    }

    enum StrokeSize: String, CaseIterable, Identifiable {
        case small = "S", medium = "M", large = "L"
        var id: String { rawValue }
        /// in Punkten; wird mit dem Bildmaßstab in Pixel umgerechnet
        var lineWidth: CGFloat { switch self { case .small: 2; case .medium: 4; case .large: 7 } }
        var fontSize: CGFloat { switch self { case .small: 14; case .medium: 20; case .large: 30 } }
    }

    static let palette: [Color] = [.red, .orange, .yellow, .green, .blue, .white, .black]

    let sourceURL: URL
    let image: CGImage
    /// Pixel pro Punkt (2 bei Retina)
    let scale: CGFloat
    var fullRect: CGRect { CGRect(x: 0, y: 0, width: image.width, height: image.height) }

    @Published var annotations: [Annotation] = []
    @Published var cropRect: CGRect
    @Published var tool: Tool = .arrow
    @Published var color: Color = .red
    @Published var strokeSize: StrokeSize = .medium

    private struct Snapshot {
        let annotations: [Annotation]
        let cropRect: CGRect
    }
    @Published private var undoStack: [Snapshot] = []
    var canUndo: Bool { !undoStack.isEmpty }

    init?(url: URL) {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { return nil }
        let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
        let dpi = (props?[kCGImagePropertyDPIWidth] as? NSNumber)?.doubleValue ?? 72
        self.sourceURL = url
        self.image = image
        self.scale = max(1, CGFloat(dpi / 72).rounded())
        self.cropRect = CGRect(x: 0, y: 0, width: image.width, height: image.height)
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

    func undo() {
        guard let last = undoStack.popLast() else { return }
        annotations = last.annotations
        cropRect = last.cropRect
    }

    private func pushUndo() {
        undoStack.append(Snapshot(annotations: annotations, cropRect: cropRect))
    }

    // MARK: Export

    /// Rendert das Ergebnis (zugeschnitten, mit Markierungen) als PNG in voller Auflösung.
    func renderPNG() -> Data? {
        let crop = cropRect.integral
        let image = self.image
        let annotations = self.annotations
        let content = Canvas { ctx, _ in
            ctx.translateBy(x: -crop.minX, y: -crop.minY)
            AnnotationRenderer.drawScene(ctx, image: image, annotations: annotations)
        }
        .frame(width: crop.width, height: crop.height)

        let renderer = ImageRenderer(content: content)
        renderer.scale = 1
        guard let cg = renderer.cgImage else { return nil }
        let rep = NSBitmapImageRep(cgImage: cg)
        // Punktgröße setzen, damit Retina-Bilder in Vorschau & Co. in Originalgröße erscheinen
        rep.size = NSSize(width: crop.width / scale, height: crop.height / scale)
        return rep.representation(using: .png, properties: [:])
    }

    var suggestedFileName: String {
        sourceURL.deletingPathExtension().lastPathComponent + ".png"
    }
}
