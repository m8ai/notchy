import AppKit
import SwiftUI

/// Eine Markierung auf dem Screenshot. Alle Koordinaten und Größen in Bildpixeln.
struct Annotation: Identifiable {
    enum Shape {
        case arrow(from: CGPoint, to: CGPoint)
        case line(from: CGPoint, to: CGPoint)
        case rectangle(CGRect)
        case ellipse(CGRect)
        case pen([CGPoint])
        case highlighter([CGPoint])
        case text(at: CGPoint, String)
        case counter(center: CGPoint, number: Int)
        case blur(CGRect)
        case pixelate(CGRect)
    }

    let id = UUID()
    var shape: Shape
    var color: Color
    var lineWidth: CGFloat
    var fontSize: CGFloat

    /// Zu kleine Striche (versehentliche Klicks) verwerfen
    var isMeaningful: Bool {
        switch shape {
        case let .arrow(from, to), let .line(from, to):
            return hypot(to.x - from.x, to.y - from.y) > 4
        case let .rectangle(r), let .ellipse(r), let .blur(r), let .pixelate(r):
            return abs(r.width) > 3 && abs(r.height) > 3
        case let .pen(points), let .highlighter(points):
            return points.count > 1
        case let .text(_, s):
            return !s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        case .counter:
            return true
        }
    }

    /// Wird vor allen anderen Markierungen gezeichnet (verdeckt das Bild, nicht die Pfeile)
    var isImageEffect: Bool {
        switch shape {
        case .blur, .pixelate: true
        default: false
        }
    }

    var counterRadius: CGFloat { fontSize * 0.75 }

    /// Umgebendes Rechteck inkl. Strichstärke (für Auswahl & Treffer)
    var bounds: CGRect {
        let pad = lineWidth
        switch shape {
        case let .arrow(from, to), let .line(from, to):
            return CGRect(from: from, to: to).insetBy(dx: -pad * 3, dy: -pad * 3)
        case let .rectangle(r), let .ellipse(r):
            return r.standardized.insetBy(dx: -pad, dy: -pad)
        case let .blur(r), let .pixelate(r):
            return r.standardized
        case let .pen(points), let .highlighter(points):
            let xs = points.map(\.x), ys = points.map(\.y)
            let rect = CGRect(x: xs.min() ?? 0, y: ys.min() ?? 0,
                              width: (xs.max() ?? 0) - (xs.min() ?? 0), height: (ys.max() ?? 0) - (ys.min() ?? 0))
            let width = if case .highlighter = shape { highlighterWidth } else { lineWidth }
            return rect.insetBy(dx: -width, dy: -width)
        case let .text(origin, string):
            let lines = string.components(separatedBy: .newlines)
            let longest = CGFloat(lines.map(\.count).max() ?? 1)
            return CGRect(x: origin.x, y: origin.y,
                          width: max(fontSize, longest * fontSize * 0.6), height: CGFloat(lines.count) * fontSize * 1.3)
        case let .counter(center, _):
            let r = counterRadius
            return CGRect(x: center.x - r, y: center.y - r, width: 2 * r, height: 2 * r)
        }
    }

    var highlighterWidth: CGFloat { max(lineWidth * 4, 12) }

    func hitTest(_ p: CGPoint, tolerance: CGFloat) -> Bool {
        switch shape {
        case let .arrow(from, to), let .line(from, to):
            return Self.distance(p, from, to) <= lineWidth / 2 + tolerance
        case let .pen(points), let .highlighter(points):
            let width = if case .highlighter = shape { highlighterWidth } else { lineWidth }
            guard bounds.insetBy(dx: -tolerance, dy: -tolerance).contains(p) else { return false }
            return zip(points, points.dropFirst()).contains { Self.distance(p, $0, $1) <= width / 2 + tolerance }
        default:
            return bounds.insetBy(dx: -tolerance, dy: -tolerance).contains(p)
        }
    }

    func translated(by d: CGSize) -> Annotation {
        func m(_ p: CGPoint) -> CGPoint { CGPoint(x: p.x + d.width, y: p.y + d.height) }
        func m(_ r: CGRect) -> CGRect { r.offsetBy(dx: d.width, dy: d.height) }
        var copy = self
        copy.shape = switch shape {
        case let .arrow(from, to): .arrow(from: m(from), to: m(to))
        case let .line(from, to): .line(from: m(from), to: m(to))
        case let .rectangle(r): .rectangle(m(r))
        case let .ellipse(r): .ellipse(m(r))
        case let .pen(points): .pen(points.map(m))
        case let .highlighter(points): .highlighter(points.map(m))
        case let .text(origin, s): .text(at: m(origin), s)
        case let .counter(center, n): .counter(center: m(center), number: n)
        case let .blur(r): .blur(m(r))
        case let .pixelate(r): .pixelate(m(r))
        }
        return copy
    }

    private static func distance(_ p: CGPoint, _ a: CGPoint, _ b: CGPoint) -> CGFloat {
        let dx = b.x - a.x, dy = b.y - a.y
        let len2 = dx * dx + dy * dy
        guard len2 > 0 else { return hypot(p.x - a.x, p.y - a.y) }
        let t = max(0, min(1, ((p.x - a.x) * dx + (p.y - a.y) * dy) / len2))
        return hypot(p.x - (a.x + t * dx), p.y - (a.y + t * dy))
    }
}

/// Bild + vorberechnete Varianten für Weichzeichnen/Verpixeln
struct RenderAssets {
    let image: CGImage
    let blurred: CGImage?
    let pixelated: CGImage?
}

enum AnnotationRenderer {
    /// Zeichnet Bild + Markierungen in Bildpixel-Koordinaten.
    static func drawScene(_ ctx: GraphicsContext, assets: RenderAssets, annotations: [Annotation]) {
        let full = CGRect(x: 0, y: 0, width: assets.image.width, height: assets.image.height)
        ctx.draw(Image(decorative: assets.image, scale: 1), in: full)
        // Weichzeichnen/Verpixeln zuerst, damit Pfeile & Co. darüber liegen
        for annotation in annotations where annotation.isImageEffect {
            draw(annotation, in: ctx, assets: assets)
        }
        for annotation in annotations where !annotation.isImageEffect {
            draw(annotation, in: ctx, assets: assets)
        }
    }

    static func draw(_ a: Annotation, in ctx: GraphicsContext, assets: RenderAssets) {
        let shading = GraphicsContext.Shading.color(a.color)
        let full = CGRect(x: 0, y: 0, width: assets.image.width, height: assets.image.height)

        switch a.shape {
        case let .arrow(from, to):
            drawArrow(from: from, to: to, annotation: a, in: ctx)

        case let .line(from, to):
            var path = Path()
            path.move(to: from)
            path.addLine(to: to)
            ctx.stroke(path, with: shading, style: StrokeStyle(lineWidth: a.lineWidth, lineCap: .round))

        case let .rectangle(rect):
            ctx.stroke(Path(roundedRect: rect.standardized, cornerRadius: a.lineWidth),
                       with: shading, style: StrokeStyle(lineWidth: a.lineWidth, lineJoin: .round))

        case let .ellipse(rect):
            ctx.stroke(Path(ellipseIn: rect.standardized), with: shading, style: StrokeStyle(lineWidth: a.lineWidth))

        case let .pen(points):
            ctx.stroke(polyline(points), with: shading,
                       style: StrokeStyle(lineWidth: a.lineWidth, lineCap: .round, lineJoin: .round))

        case let .highlighter(points):
            var c = ctx
            c.blendMode = .multiply
            c.stroke(polyline(points), with: .color(a.color.opacity(0.45)),
                     style: StrokeStyle(lineWidth: a.highlighterWidth, lineCap: .round, lineJoin: .round))

        case let .text(origin, string):
            var c = ctx
            c.addFilter(.shadow(color: .black.opacity(0.45), radius: max(1, a.fontSize * 0.08)))
            c.draw(Text(string)
                    .font(.system(size: a.fontSize, weight: .semibold))
                    .foregroundStyle(a.color),
                   at: origin, anchor: .topLeading)

        case let .counter(center, number):
            let r = a.counterRadius
            let circle = Path(ellipseIn: CGRect(x: center.x - r, y: center.y - r, width: 2 * r, height: 2 * r))
            var c = ctx
            c.addFilter(.shadow(color: .black.opacity(0.35), radius: r * 0.15, y: r * 0.05))
            c.fill(circle, with: shading)
            ctx.stroke(circle, with: .color(.white), lineWidth: max(1.5, r * 0.12))
            ctx.draw(Text("\(number)")
                        .font(.system(size: r * 1.1, weight: .bold).monospacedDigit())
                        .foregroundStyle(a.color.prefersDarkText ? Color.black : Color.white),
                     at: center, anchor: .center)

        case let .blur(rect):
            guard let blurred = assets.blurred else { return }
            var c = ctx
            c.clip(to: Path(rect.standardized))
            c.draw(Image(decorative: blurred, scale: 1), in: full)

        case let .pixelate(rect):
            guard let pixelated = assets.pixelated else { return }
            var c = ctx
            c.clip(to: Path(rect.standardized))
            c.draw(Image(decorative: pixelated, scale: 1), in: full)
        }
    }

    private static func polyline(_ points: [CGPoint]) -> Path {
        var path = Path()
        guard let first = points.first else { return path }
        path.move(to: first)
        for p in points.dropFirst() { path.addLine(to: p) }
        return path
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
        ctx.stroke(shaft, with: .color(a.color), style: StrokeStyle(lineWidth: a.lineWidth, lineCap: .round))

        var tip = Path()
        tip.move(to: to)
        tip.addLine(to: left)
        tip.addLine(to: right)
        tip.closeSubpath()
        ctx.fill(tip, with: .color(a.color))
        ctx.stroke(tip, with: .color(a.color), style: StrokeStyle(lineWidth: max(1, a.lineWidth * 0.5), lineJoin: .round))
    }
}

extension Color {
    /// Helle Farben (Weiß, Gelb) brauchen dunkle Schrift
    var prefersDarkText: Bool {
        guard let c = NSColor(self).usingColorSpace(.sRGB) else { return false }
        return 0.299 * c.redComponent + 0.587 * c.greenComponent + 0.114 * c.blueComponent > 0.7
    }
}

extension CGRect {
    init(from a: CGPoint, to b: CGPoint) {
        self.init(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(b.x - a.x), height: abs(b.y - a.y))
    }
}
