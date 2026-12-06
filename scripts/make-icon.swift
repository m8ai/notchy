// Zeichnet das App-Icon und legt Support/AppIcon.icns an.
// Aufruf: scripts/make-icon.sh
// Motiv: großes schwarzes „N“ auf einem violett-blauen Verlauf.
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

// Großes schwarzes „N“ (SF Pro Rounded, Black), optisch mittig
let base = NSFont.systemFont(ofSize: 640, weight: .black)
let font = NSFont(descriptor: base.fontDescriptor.withDesign(.rounded) ?? base.fontDescriptor, size: 640) ?? base
var glyph = CGGlyph(0)
var letter: [UniChar] = Array("N".utf16)
CTFontGetGlyphsForCharacters(font as CTFont, &letter, &glyph, 1)
if let glyphPath = CTFontCreatePathForGlyph(font as CTFont, glyph, nil) {
    let box = glyphPath.boundingBoxOfPath
    // Glyph-Koordinaten zeigen nach oben → spiegeln und in die Mitte schieben
    var transform = CGAffineTransform(translationX: body.midX - box.midX, y: body.midY + box.midY)
        .scaledBy(x: 1, y: -1)
    if let placed = glyphPath.copy(using: &transform) {
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: 14), blur: 30, color: color(0x000000, 0.35))
        ctx.addPath(placed)
        ctx.setFillColor(color(0x000000))
        ctx.fillPath()
        ctx.restoreGState()
    }
}

ctx.restoreGState()

guard let image = ctx.makeImage(),
      let data = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) else { exit(2) }
try! data.write(to: URL(fileURLWithPath: out))
print("✓ \(out)")
