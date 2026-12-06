// Zeichnet das App-Icon und legt Support/AppIcon.icns an.
// Aufruf: scripts/make-icon.sh
// Motiv: aufgeklappte schwarze Notch mit Tab-Leiste auf einem violett-blauen Verlauf.
import AppKit

let size: CGFloat = 1024
let out = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "AppIcon-1024.png"

guard let ctx = CGContext(data: nil, width: Int(size), height: Int(size), bitsPerComponent: 8, bytesPerRow: 0,
                          space: CGColorSpace(name: CGColorSpace.sRGB)!,
                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { exit(1) }

func color(_ hex: UInt32, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255, alpha: alpha)
}

// Koordinaten wie in SwiftUI: Ursprung oben links
ctx.translateBy(x: 0, y: size)
ctx.scaleBy(x: 1, y: -1)

// Grundform nach Apples Icon-Raster: 824 × 824, Radius 185, mit Schatten
let body = CGRect(x: 100, y: 100, width: 824, height: 824)
let bodyPath = CGPath(roundedRect: body, cornerWidth: 185, cornerHeight: 185, transform: nil)
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: 12), blur: 28, color: color(0x000000, 0.35))
ctx.addPath(bodyPath)
ctx.setFillColor(color(0x000000))
ctx.fillPath()
ctx.restoreGState()

ctx.saveGState()
ctx.addPath(bodyPath)
ctx.clip()

// Hintergrund: Verlauf wie ein Schreibtischhintergrund
let gradient = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB),
                          colors: [color(0x8A5CF6), color(0x4F7CF7), color(0x2EC4F0)] as CFArray,
                          locations: [0, 0.55, 1])!
ctx.drawLinearGradient(gradient, start: CGPoint(x: body.minX, y: body.minY),
                       end: CGPoint(x: body.maxX, y: body.maxY), options: [])

// Leichter Glanz oben
let shine = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB),
                       colors: [color(0xFFFFFF, 0.18), color(0xFFFFFF, 0)] as CFArray, locations: [0, 1])!
ctx.drawLinearGradient(shine, start: CGPoint(x: 0, y: body.minY), end: CGPoint(x: 0, y: body.midY), options: [])

// Aufgeklappte Notch: hängt an der Oberkante, oben kleine „Ohren“, unten runde Ecken
let notchW: CGFloat = 560, notchH: CGFloat = 330
let left = body.midX - notchW / 2, right = body.midX + notchW / 2
let top = body.minY, bottom = body.minY + notchH
let ear: CGFloat = 34, corner: CGFloat = 92
let notch = CGMutablePath()
notch.move(to: CGPoint(x: left - ear, y: top))
notch.addQuadCurve(to: CGPoint(x: left, y: top + ear), control: CGPoint(x: left, y: top))
notch.addLine(to: CGPoint(x: left, y: bottom - corner))
notch.addQuadCurve(to: CGPoint(x: left + corner, y: bottom), control: CGPoint(x: left, y: bottom))
notch.addLine(to: CGPoint(x: right - corner, y: bottom))
notch.addQuadCurve(to: CGPoint(x: right, y: bottom - corner), control: CGPoint(x: right, y: bottom))
notch.addLine(to: CGPoint(x: right, y: top + ear))
notch.addQuadCurve(to: CGPoint(x: right + ear, y: top), control: CGPoint(x: right, y: top))
notch.closeSubpath()

ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: 18), blur: 40, color: color(0x000000, 0.45))
ctx.addPath(notch)
ctx.setFillColor(color(0x000000))
ctx.fillPath()
ctx.restoreGState()

// Tab-Leiste in der Notch: aktiver Tab als Kapsel, daneben Punkte
let rowY = top + 200
let pill = CGRect(x: body.midX - 175, y: rowY - 32, width: 150, height: 64)
ctx.addPath(CGPath(roundedRect: pill, cornerWidth: 32, cornerHeight: 32, transform: nil))
ctx.setFillColor(color(0xFFFFFF, 0.22))
ctx.fillPath()
ctx.addPath(CGPath(roundedRect: CGRect(x: pill.minX + 26, y: rowY - 14, width: 28, height: 28),
                   cornerWidth: 8, cornerHeight: 8, transform: nil))
ctx.addPath(CGPath(roundedRect: CGRect(x: pill.minX + 66, y: rowY - 7, width: 58, height: 14),
                   cornerWidth: 7, cornerHeight: 7, transform: nil))
ctx.setFillColor(color(0xFFFFFF))
ctx.fillPath()
for i in 0..<3 {
    let x = body.midX + 20 + CGFloat(i) * 58
    ctx.addEllipse(in: CGRect(x: x, y: rowY - 14, width: 28, height: 28))
}
ctx.setFillColor(color(0xFFFFFF, 0.5))
ctx.fillPath()

// Kamera in der Notch
ctx.addEllipse(in: CGRect(x: body.midX - 13, y: top + 58, width: 26, height: 26))
ctx.setFillColor(color(0x1C2333))
ctx.fillPath()
ctx.addEllipse(in: CGRect(x: body.midX - 6, y: top + 65, width: 12, height: 12))
ctx.setFillColor(color(0x2F3B57))
ctx.fillPath()

ctx.restoreGState()

guard let image = ctx.makeImage(),
      let data = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) else { exit(2) }
try! data.write(to: URL(fileURLWithPath: out))
print("✓ \(out)")
