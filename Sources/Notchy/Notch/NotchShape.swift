import SwiftUI

/// Form der MacBook-Notch: oben nach außen geschwungene Ecken, unten abgerundet.
struct NotchShape: Shape {
    var topRadius: CGFloat
    var bottomRadius: CGFloat

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(topRadius, bottomRadius) }
        set {
            topRadius = newValue.first
            bottomRadius = newValue.second
        }
    }

    func path(in rect: CGRect) -> Path {
        let t = max(0, min(topRadius, rect.width / 4, rect.height / 2))
        let b = max(0, min(bottomRadius, (rect.width - 2 * t) / 2, rect.height - t))
        let minX = rect.minX, maxX = rect.maxX, minY = rect.minY, maxY = rect.maxY

        var p = Path()
        p.move(to: CGPoint(x: minX, y: minY))
        p.addQuadCurve(to: CGPoint(x: minX + t, y: minY + t), control: CGPoint(x: minX + t, y: minY))
        p.addLine(to: CGPoint(x: minX + t, y: maxY - b))
        p.addQuadCurve(to: CGPoint(x: minX + t + b, y: maxY), control: CGPoint(x: minX + t, y: maxY))
        p.addLine(to: CGPoint(x: maxX - t - b, y: maxY))
        p.addQuadCurve(to: CGPoint(x: maxX - t, y: maxY - b), control: CGPoint(x: maxX - t, y: maxY))
        p.addLine(to: CGPoint(x: maxX - t, y: minY + t))
        p.addQuadCurve(to: CGPoint(x: maxX, y: minY), control: CGPoint(x: maxX - t, y: minY))
        p.closeSubpath()
        return p
    }
}

/// Schneidet den Inhalt je nach Bildschirm als Notch oder als Pille/abgerundetes Panel zu.
struct NotchClip: ViewModifier {
    let hasNotch: Bool
    let expanded: Bool
    let height: CGFloat

    func body(content: Content) -> some View {
        if hasNotch {
            content.clipShape(NotchShape(topRadius: expanded ? 14 : 4, bottomRadius: expanded ? 26 : 9))
        } else {
            content.clipShape(RoundedRectangle(cornerRadius: expanded ? 22 : height / 2, style: .continuous))
        }
    }
}
