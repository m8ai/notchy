import SwiftUI

/// Eine Markierung auf dem Screenshot. Alle Koordinaten und Größen in Bildpixeln.
struct Annotation: Identifiable {
    enum Shape {
        case arrow(from: CGPoint, to: CGPoint)
        case rectangle(CGRect)
        case pen([CGPoint])
        case text(at: CGPoint, String)
    }

    let id = UUID()
    var shape: Shape
    var color: Color
    var lineWidth: CGFloat
    var fontSize: CGFloat

    /// Zu kleine Striche (versehentliche Klicks) verwerfen
    var isMeaningful: Bool {
        switch shape {
        case let .arrow(from, to): return hypot(to.x - from.x, to.y - from.y) > 4
        case let .rectangle(r): return abs(r.width) > 3 && abs(r.height) > 3
        case let .pen(points): return points.count > 1
        case let .text(_, s): return !s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
    }
}

enum AnnotationRenderer {
    /// Zeichnet Bild + Markierungen in Bildpixel-Koordinaten.
    static func drawScene(_ ctx: GraphicsContext, image: CGImage, annotations: [Annotation]) {
        ctx.draw(Image(decorative: image, scale: 1),
                 in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        for annotation in annotations {
            draw(annotation, in: ctx)
        }
    }

    static func draw(_ a: Annotation, in ctx: GraphicsContext) {
        let shading = GraphicsContext.Shading.color(a.color)
        switch a.shape {
        case let .arrow(from, to):
            drawArrow(from: from, to: to, annotation: a, in: ctx)

        case let .rectangle(rect):
            let r = rect.standardized
            ctx.stroke(Path(roundedRect: r, cornerRadius: a.lineWidth),
                       with: shading,
                       style: StrokeStyle(lineWidth: a.lineWidth, lineJoin: .round))

        case let .pen(points):
            guard let first = points.first else { return }
            var path = Path()
            path.move(to: first)
            for p in points.dropFirst() { path.addLine(to: p) }
            ctx.stroke(path, with: shading,
                       style: StrokeStyle(lineWidth: a.lineWidth, lineCap: .round, lineJoin: .round))

        case let .text(origin, string):
            var c = ctx
            c.addFilter(.shadow(color: .black.opacity(0.45), radius: max(1, a.fontSize * 0.08)))
            c.draw(Text(string)
                    .font(.system(size: a.fontSize, weight: .semibold))
                    .foregroundStyle(a.color),
                   at: origin, anchor: .topLeading)
        }
    }

    private static func drawArrow(from: CGPoint, to: CGPoint, annotation a: Annotation, in ctx: GraphicsContext) {
        let dx = to.x - from.x, dy = to.y - from.y
        let length = hypot(dx, dy)
        guard length > 1 else { return }
        let angle = atan2(dy, dx)
        let head = min(max(a.lineWidth * 4, 12), length * 0.7)
        let spread = CGFloat.pi / 7

        let left = CGPoint(x: to.x - head * cos(angle - spread), y: to.y - head * sin(angle - spread))
        let right = CGPoint(x: to.x - head * cos(angle + spread), y: to.y - head * sin(angle + spread))
        let base = CGPoint(x: to.x - head * 0.75 * cos(angle), y: to.y - head * 0.75 * sin(angle))

        var shaft = Path()
        shaft.move(to: from)
        shaft.addLine(to: base)
        ctx.stroke(shaft, with: .color(a.color),
                   style: StrokeStyle(lineWidth: a.lineWidth, lineCap: .round))

        var tip = Path()
        tip.move(to: to)
        tip.addLine(to: left)
        tip.addLine(to: right)
        tip.closeSubpath()
        ctx.fill(tip, with: .color(a.color))
        ctx.stroke(tip, with: .color(a.color),
                   style: StrokeStyle(lineWidth: max(1, a.lineWidth * 0.5), lineJoin: .round))
    }
}
