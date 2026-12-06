import AppKit
import SwiftUI

// MARK: Einstellungen

enum AspectPreset: String, CaseIterable, Codable, Identifiable {
    case fit, wide, square, portrait, story, linkedin
    var id: String { rawValue }

    var title: String {
        switch self {
        case .fit: "Passend"
        case .wide: "16:9"
        case .square: "Quadrat"
        case .portrait: "4:5"
        case .story: "9:16"
        case .linkedin: "1,91:1"
        }
    }

    var subtitle: String {
        switch self {
        case .fit: "ohne Format"
        case .wide: "X, YouTube"
        case .square: "1:1"
        case .portrait: "Instagram"
        case .story: "Story, Reel"
        case .linkedin: "LinkedIn"
        }
    }

    /// Breite / Höhe (nil = Seitenverhältnis des Screenshots)
    var ratio: CGFloat? {
        switch self {
        case .fit: nil
        case .wide: 16.0 / 9.0
        case .square: 1
        case .portrait: 4.0 / 5.0
        case .story: 9.0 / 16.0
        case .linkedin: 1.91
        }
    }
}

enum BackgroundChoice: String, CaseIterable, Codable, Identifiable {
    case none, transparent, sunset, ocean, peach, night, mint, fog, blossom, graphite, aurora, custom
    var id: String { rawValue }

    var title: String {
        switch self {
        case .none: "Kein Hintergrund"
        case .transparent: "Transparent"
        case .sunset: "Abendrot"
        case .ocean: "Ozean"
        case .peach: "Pfirsich"
        case .night: "Nacht"
        case .mint: "Minze"
        case .fog: "Nebel"
        case .blossom: "Blüte"
        case .graphite: "Graphit"
        case .aurora: "Polarlicht"
        case .custom: "Eigene Farbe"
        }
    }

    /// Farbverlauf (oben links → unten rechts)
    var colors: [Color] {
        switch self {
        case .sunset: [Color(hex: "#F2766B"), Color(hex: "#A24FE0")]
        case .ocean: [Color(hex: "#3B82F6"), Color(hex: "#5EE0E8")]
        case .peach: [Color(hex: "#FFB35C"), Color(hex: "#FF6F7D")]
        case .night: [Color(hex: "#1E1B4B"), Color(hex: "#3F2D7A")]
        case .mint: [Color(hex: "#34C79A"), Color(hex: "#2C8C99")]
        case .fog: [Color(hex: "#F4F5F8"), Color(hex: "#C9CEDA")]
        case .blossom: [Color(hex: "#FF8FB1"), Color(hex: "#FFC98B")]
        case .graphite: [Color(hex: "#3A3B40"), Color(hex: "#1C1D21")]
        case .aurora: [Color(hex: "#7B3FE4"), Color(hex: "#E6488F"), Color(hex: "#FF9B54")]
        case .none, .transparent, .custom: []
        }
    }
}

enum ExportFormat: String, CaseIterable, Codable, Identifiable {
    case png, jpeg
    var id: String { rawValue }
    var title: String { self == .png ? "PNG" : "JPEG" }
    var fileExtension: String { self == .png ? "png" : "jpg" }
}

struct BeautifySettings: Codable, Equatable {
    var background: BackgroundChoice = .none
    var customColorHex = "#3B82F6"
    var aspect: AspectPreset = .fit
    /// Abstand um den Screenshot, Anteil der längeren Seite (0 … 0,3)
    var padding: Double = 0.08
    /// Eckenradius in Punkt
    var corners: Double = 12
    /// Schattenstärke 0 … 1
    var shadow: Double = 0.5
    /// Neigung in Grad (−20 … 20)
    var tilt: Double = 0
    var windowFrame = false
    var exportFormat: ExportFormat = .png
    /// 1 = Punktgröße, 2 = Retina
    var exportScale = 2

    /// Mit Hintergrund wird verschönert; ohne bleibt es der reine Screenshot.
    var isActive: Bool { background != .none }

    private static let key = "screenshotBeautify"

    static func load() -> BeautifySettings {
        guard let data = UserDefaults.standard.data(forKey: key),
              let settings = try? JSONDecoder().decode(BeautifySettings.self, from: data) else { return BeautifySettings() }
        return settings
    }

    func save() {
        if let data = try? JSONEncoder().encode(self) {
            UserDefaults.standard.set(data, forKey: Self.key)
        }
    }
}

// MARK: Layout

/// Aufteilung der fertigen Grafik in Punkt: Leinwand und Position des Screenshots darauf.
struct CompositionLayout {
    let canvas: CGSize
    /// Screenshot inkl. Fensterrahmen
    let shotFrame: CGRect
    let titleBarHeight: CGFloat

    static let titleBarPoints: CGFloat = 28

    init(shot: CGSize, settings: BeautifySettings) {
        guard settings.isActive else {
            canvas = shot
            shotFrame = CGRect(origin: .zero, size: shot)
            titleBarHeight = 0
            return
        }
        titleBarHeight = settings.windowFrame ? Self.titleBarPoints : 0
        let content = CGSize(width: shot.width, height: shot.height + titleBarHeight)
        let pad = settings.padding * max(content.width, content.height)
        var size = CGSize(width: content.width + 2 * pad, height: content.height + 2 * pad)
        if let ratio = settings.aspect.ratio {
            if size.width / size.height < ratio {
                size.width = size.height * ratio
            } else {
                size.height = size.width / ratio
            }
        }
        canvas = CGSize(width: size.width.rounded(), height: size.height.rounded())
        shotFrame = CGRect(x: (canvas.width - content.width) / 2, y: (canvas.height - content.height) / 2,
                           width: content.width, height: content.height)
    }
}

// MARK: Darstellung (Vorschau und Export)

/// Hintergrund + Screenshot mit Rahmen, Ecken, Schatten und Neigung.
/// `k` rechnet Punkt in Ansichtsgröße um (Vorschau verkleinert, Export = 1).
struct CompositionView<Shot: View>: View {
    let settings: BeautifySettings
    let layout: CompositionLayout
    let k: CGFloat
    /// Vorschau zeigt bei „Transparent“ ein Schachbrett
    let showsCheckerboard: Bool
    let darkTitleBar: Bool
    @ViewBuilder let shot: () -> Shot

    var body: some View {
        let active = settings.isActive
        let longest = max(layout.shotFrame.width, layout.shotFrame.height)
        ZStack(alignment: .topLeading) {
            background
                .frame(width: layout.canvas.width * k, height: layout.canvas.height * k)

            VStack(spacing: 0) {
                if layout.titleBarHeight > 0 {
                    titleBar
                }
                shot()
                    .frame(width: layout.shotFrame.width * k,
                           height: (layout.shotFrame.height - layout.titleBarHeight) * k)
            }
            .clipShape(RoundedRectangle(cornerRadius: active ? settings.corners * k : 0, style: .continuous))
            .shadow(color: .black.opacity(active ? 0.15 + settings.shadow * 0.45 : 0),
                    radius: active ? settings.shadow * longest * 0.03 * k : 0,
                    y: active ? settings.shadow * longest * 0.012 * k : 0)
            .rotation3DEffect(.degrees(active ? settings.tilt : 0), axis: (x: 0, y: 1, z: 0), perspective: 0.5)
            .offset(x: layout.shotFrame.minX * k, y: layout.shotFrame.minY * k)
        }
        .frame(width: layout.canvas.width * k, height: layout.canvas.height * k, alignment: .topLeading)
    }

    @ViewBuilder
    private var background: some View {
        switch settings.background {
        case .none:
            Color.clear
        case .transparent:
            if showsCheckerboard { Checkerboard(size: 10) } else { Color.clear }
        case .custom:
            Color(hex: settings.customColorHex)
        default:
            LinearGradient(colors: settings.background.colors, startPoint: .topLeading, endPoint: .bottomTrailing)
        }
    }

    private var titleBar: some View {
        let d = 12 * k
        return HStack(spacing: 8 * k) {
            Circle().fill(Color(hex: "#FF5F57")).frame(width: d, height: d)
            Circle().fill(Color(hex: "#FEBC2E")).frame(width: d, height: d)
            Circle().fill(Color(hex: "#28C840")).frame(width: d, height: d)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12 * k)
        .frame(width: layout.shotFrame.width * k, height: layout.titleBarHeight * k)
        .background(darkTitleBar ? Color(white: 0.17) : Color(white: 0.93))
    }
}

struct Checkerboard: View {
    let size: CGFloat

    var body: some View {
        Canvas { ctx, canvasSize in
            ctx.fill(Path(CGRect(origin: .zero, size: canvasSize)), with: .color(Color(white: 0.85)))
            let cols = Int(canvasSize.width / size) + 1, rows = Int(canvasSize.height / size) + 1
            var path = Path()
            for r in 0..<rows {
                for c in 0..<cols where (r + c) % 2 == 0 {
                    path.addRect(CGRect(x: CGFloat(c) * size, y: CGFloat(r) * size, width: size, height: size))
                }
            }
            ctx.fill(path, with: .color(Color(white: 0.65)))
        }
    }
}

extension Color {
    init(hex: String) {
        let s = hex.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        let v = UInt64(s, radix: 16) ?? 0
        self.init(.sRGB,
                  red: Double((v >> 16) & 0xFF) / 255,
                  green: Double((v >> 8) & 0xFF) / 255,
                  blue: Double(v & 0xFF) / 255,
                  opacity: 1)
    }

    var hexString: String {
        guard let c = NSColor(self).usingColorSpace(.sRGB) else { return "#000000" }
        return String(format: "#%02X%02X%02X",
                      Int((c.redComponent * 255).rounded()),
                      Int((c.greenComponent * 255).rounded()),
                      Int((c.blueComponent * 255).rounded()))
    }
}
