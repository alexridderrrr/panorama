import AppKit
import ImageIO
import SwiftUI

// MARK: - Palette

/// Les trois couleurs d'un thème, nommées par rôle. Les couleurs d'état, elles, ne changent jamais.
struct Palette {
    var accent: Color, second: Color, third: Color

    static let good = Color(hex: 0x0AAC23), warning = Color(hex: 0xFBB315), critical = Color(hex: 0xDC3C3D)

    /// Couleur d'accent tant que tout va bien, puis avertissement, puis critique.
    func severity(_ value: Double, warning: Double = 0.9, critical: Double = 0.95) -> Color {
        value > critical ? Self.critical : value > warning ? Self.warning : accent
    }

    /// Les mêmes couleurs, assez claires pour un fond noir.
    var vivid: Palette { Palette(accent: accent.onBlack, second: second.onBlack, third: third.onBlack) }

    /// Texte posé sur la couleur d'accent : noir quand elle est très claire, blanc sinon.
    var onAccent: Color {
        let accent = accent
        return Color(nsColor: NSColor(name: nil) { appearance in
            var light = false
            appearance.performAsCurrentDrawingAppearance {
                if let color = NSColor(accent).usingColorSpace(.sRGB) {
                    light = 0.299 * color.redComponent + 0.587 * color.greenComponent + 0.114 * color.blueComponent > 0.72
                }
            }
            return light ? .black : .white
        })
    }

    /// Complète une couleur choisie librement avec les deux teintes les plus éloignées d'elle.
    /// Un gris donne une palette monochrome. Les jauges restent lisibles même avec une couleur très sombre.
    static func custom(_ hex: UInt32) -> Palette {
        let base = NSColor(hex: hex)
        if base.saturationComponent < 0.12 {
            func gray(_ light: CGFloat, _ dark: CGFloat) -> Color {
                Color(nsColor: NSColor(name: nil) { NSColor(white: $0.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light, alpha: 1) })
            }
            return Palette(accent: gray(0.2, 0.92), second: gray(0.45, 0.64), third: gray(0.66, 0.42))
        }
        let candidates: [Hue] = [.blue, .orange, .aqua, .violet, .magenta]
        let second = candidates.max { $0.distance(to: hex) < $1.distance(to: hex) } ?? .orange
        let third = candidates.filter { $0 != second }.max {
            min($0.distance(to: hex), $0.distance(to: second.dark)) < min($1.distance(to: hex), $1.distance(to: second.dark))
        } ?? .aqua
        let accent = Color(nsColor: NSColor(name: nil) { appearance in
            guard appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua, base.brightnessComponent < 0.62 else { return base }
            return NSColor(hue: base.hueComponent, saturation: base.saturationComponent, brightness: 0.62, alpha: 1)
        })
        return Palette(accent: accent, second: second.color, third: third.color)
    }
}

/// Teintes de base, chacune réglée pour le mode clair et le mode sombre.
enum Hue {
    case blue, orange, aqua, magenta, green, violet, gray

    var light: UInt32 {
        switch self {
        case .blue: 0x257DE0
        case .orange: 0xF47230
        case .aqua: 0x00B894
        case .magenta: 0xEE7FAC
        case .green: 0x008A17
        case .violet: 0x6A4CE2
        case .gray: 0x5B6472
        }
    }
    var dark: UInt32 {
        switch self {
        case .blue: 0x338CED
        case .orange: 0xE76624
        case .aqua: 0x00A888
        case .magenta: 0xE24D8B
        case .green: 0x0AAC23
        case .violet: 0x9887EF
        case .gray: 0xA9B2C0
        }
    }
    var color: Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            NSColor(hex: appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light)
        })
    }
    func distance(to hex: UInt32) -> Double {
        [16, 8, 0].map { shift in pow(Double(dark >> UInt32(shift) & 0xFF) - Double(hex >> UInt32(shift) & 0xFF), 2) }.reduce(0, +)
    }
}

/// Thèmes proposés. Leurs trios ont été vérifiés pour rester distincts en cas de daltonisme.
enum Theme: String, Codable, CaseIterable, Identifiable {
    case ocean, coral, lagoon, forest, lavender, candy, graphite

    var id: String { rawValue }
    var title: String {
        switch self {
        case .ocean: L("Océan")
        case .coral: L("Corail")
        case .lagoon: L("Lagon")
        case .forest: L("Forêt")
        case .lavender: L("Lavande")
        case .candy: L("Bonbon")
        case .graphite: "Graphite"
        }
    }
    var palette: Palette {
        let hues: (Hue, Hue, Hue) = switch self {
        case .ocean: (.blue, .orange, .aqua)
        case .coral: (.orange, .blue, .magenta)
        case .lagoon: (.aqua, .violet, .orange)
        case .forest: (.green, .blue, .orange)
        case .lavender: (.violet, .orange, .aqua)
        case .candy: (.magenta, .blue, .orange)
        case .graphite: (.gray, .blue, .orange)
        }
        return Palette(accent: hues.0.color, second: hues.1.color, third: hues.2.color)
    }
}

// MARK: - Style enregistré

struct Style: Codable, Equatable {
    enum Background: String, Codable, CaseIterable { case desktop, gradient, image }
    enum Mode: String, Codable, CaseIterable { case auto, light, dark }

    var theme = Theme.ocean
    var customAccent: UInt32?           // remplace le thème quand elle est choisie
    var background = Background.desktop
    var blur = 14.0
    var dim = 0.25
    var mode = Mode.auto
    var clearGlass = false
    var isDetailed = false              // faux : un chiffre et une courbe par widget, pas plus

    init() {}

    /// Chaque réglage absent ou inconnu reprend sa valeur par défaut.
    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        func read<Value: Decodable>(_ key: CodingKeys, _ fallback: Value) -> Value {
            (try? values.decode(Value.self, forKey: key)) ?? fallback
        }
        theme = read(.theme, .ocean)
        customAccent = try? values.decode(UInt32.self, forKey: .customAccent)
        background = read(.background, .desktop)
        blur = read(.blur, 14)
        dim = read(.dim, 0.25)
        mode = read(.mode, .auto)
        clearGlass = read(.clearGlass, false)
        isDetailed = read(.isDetailed, false)
    }
}

@MainActor
final class ThemeStore: ObservableObject {
    @Published var style: Style {
        didSet {
            UserDefaults.standard.set(try? JSONEncoder().encode(style), forKey: "style")
            if style.mode != oldValue.mode { applyMode() }
        }
    }
    @Published private(set) var image: NSImage?

    init() {
        style = UserDefaults.standard.data(forKey: "style").flatMap { try? JSONDecoder().decode(Style.self, from: $0) } ?? Style()
        image = ImageFile.background.load()
        DispatchQueue.main.async { [weak self] in self?.applyMode() }
    }

    var palette: Palette { style.customAccent.map(Palette.custom) ?? style.theme.palette }
    /// Les nappes du fond gardent la couleur choisie telle quelle, même sombre.
    var glow: Palette {
        guard let hex = style.customAccent else { return palette }
        let isGray = NSColor(hex: hex).saturationComponent < 0.12
        return Palette(accent: Color(hex: hex), second: palette.second, third: isGray ? Color(hex: hex) : palette.third)
    }

    func chooseImage() {
        guard let picked = ImageFile.background.choose() else { return }
        image = picked
        style.background = .image
    }

    /// Efface la copie gardée par l'app, jamais l'image d'origine, et revient au fond d'écran du Mac.
    func removeImage() {
        ImageFile.background.delete()
        image = nil
        style.background = .desktop
    }

    private func applyMode() {
        NSApp.appearance = switch style.mode {
        case .auto: nil
        case .light: NSAppearance(named: .aqua)
        case .dark: NSAppearance(named: .darkAqua)
        }
    }
}

/// Image choisie par l'utilisateur, copiée dans le dossier de l'app : l'original peut être déplacé sans dommage.
enum ImageFile: String {
    case background, photo

    private var url: URL? {
        guard let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first,
              let bundle = Bundle.main.bundleIdentifier else { return nil }
        return support.appendingPathComponent(bundle).appendingPathComponent("\(rawValue).jpg")
    }

    func load() -> NSImage? { url.flatMap(NSImage.init(contentsOf:)) }

    func delete() { if let url { try? FileManager.default.removeItem(at: url) } }

    @MainActor
    func choose() -> NSImage? {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.prompt = L("Choisir")
        guard panel.runModal() == .OK, let source = panel.url, let url else { return nil }
        return Self.copy(source, to: url)
    }

    /// Réduit l'image à une taille raisonnable et l'enregistre.
    private static func copy(_ source: URL, to destination: URL) -> NSImage? {
        let options: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true,
                                        kCGImageSourceCreateThumbnailWithTransform: true,
                                        kCGImageSourceThumbnailMaxPixelSize: 3000]
        guard let reader = CGImageSourceCreateWithURL(source as CFURL, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(reader, 0, options as CFDictionary),
              let data = NSBitmapImageRep(cgImage: image).representation(using: .jpeg, properties: [.compressionFactor: 0.88])
        else { return nil }
        try? FileManager.default.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
        guard (try? data.write(to: destination)) != nil else { return nil }
        return NSImage(data: data)
    }
}

// MARK: - Fond de la fenêtre

/// Ce que le verre des tuiles réfracte : le bureau flouté, un dégradé du thème ou une image.
struct Backdrop: View {
    @EnvironmentObject private var theme: ThemeStore
    @Environment(\.colorScheme) private var scheme
    /// En plein écran, il n'y a pas de bureau à voir : le verre serait posé sur du gris.
    var hidesDesktop = false

    var body: some View {
        ZStack {
            switch theme.style.background {
            case .desktop: if hidesDesktop { gradient } else { desktop }
            case .gradient: gradient
            case .image: if theme.image == nil { gradient } else { picture }
            }
        }
        .accessibilityHidden(true)
    }

    private var desktop: some View {
        ZStack {
            DesktopBackdrop()
            // Garde le texte lisible en mode sombre, même devant un fond d'écran clair.
            if scheme == .dark { Color(hex: 0x07090F).opacity(0.66) }
            RadialGradient(colors: [theme.glow.accent.opacity(0.5), .clear], center: .topLeading,
                           startRadius: 0, endRadius: 1000)
            RadialGradient(colors: [theme.glow.third.opacity(0.32), .clear], center: .bottomTrailing,
                           startRadius: 0, endRadius: 900)
            RadialGradient(colors: [theme.glow.accent.opacity(0.2), .clear], center: UnitPoint(x: 0.75, y: 0),
                           startRadius: 0, endRadius: 700)
        }
    }

    private var gradient: some View {
        let palette = theme.glow
        let base: Color = scheme == .dark ? Color(hex: 0x0A0D14) : .white
        let strength = scheme == .dark ? 0.52 : 0.42
        func tone(_ color: Color, _ extra: Double = 0) -> Color { color.mix(with: base, by: min(1, strength + extra)) }
        return MeshGradient(width: 3, height: 3,
                            points: [[0, 0], [0.5, 0], [1, 0], [0, 0.5], [0.42, 0.55], [1, 0.45], [0, 1], [0.6, 1], [1, 1]],
                            colors: [tone(palette.accent), tone(palette.accent, 0.12), tone(palette.second, 0.06),
                                     tone(palette.accent, 0.2), tone(palette.accent, 0.3), tone(palette.second, 0.2),
                                     tone(palette.third, 0.1), tone(palette.third), tone(palette.accent, 0.1)])
    }

    private var picture: some View {
        GeometryReader { space in
            if let image = theme.image {
                Image(nsImage: image).resizable().scaledToFill()
                    .frame(width: space.size.width, height: space.size.height)
                    .blur(radius: theme.style.blur, opaque: true)
                    .clipped()
                    .overlay((scheme == .dark ? Color.black : .white).opacity(theme.style.dim))
            }
        }
    }
}

// MARK: - Environnement

struct TileSize: Codable, Equatable, Hashable {
    var w: Int, h: Int
    var isSmall: Bool { w == 1 && h == 1 }
    var isNarrow: Bool { w == 1 }
    var isTall: Bool { h > 1 }
}

private struct PaletteKey: EnvironmentKey { static let defaultValue = Theme.ocean.palette }
private struct TileSizeKey: EnvironmentKey { static let defaultValue = TileSize(w: 2, h: 1) }
private struct CalmKey: EnvironmentKey { static let defaultValue = true }
private struct TileTintKey: EnvironmentKey { static let defaultValue: Color? = nil }

extension EnvironmentValues {
    var palette: Palette { get { self[PaletteKey.self] } set { self[PaletteKey.self] = newValue } }
    /// Taille de la tuile, en carrés de la grille.
    var tileSize: TileSize { get { self[TileSizeKey.self] } set { self[TileSizeKey.self] = newValue } }
    /// Contenu épuré : l'essentiel de chaque widget seulement.
    var isCalm: Bool { get { self[CalmKey.self] } set { self[CalmKey.self] = newValue } }
    /// Teinte du verre quand une tuile a sa propre couleur.
    var tileTint: Color? { get { self[TileTintKey.self] } set { self[TileTintKey.self] = newValue } }
}

// MARK: - Couleurs hexadécimales

extension NSColor {
    convenience init(hex: UInt32) {
        self.init(srgbRed: CGFloat(hex >> 16 & 0xFF) / 255, green: CGFloat(hex >> 8 & 0xFF) / 255,
                  blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
    }
    var hex: UInt32 {
        guard let color = usingColorSpace(.sRGB) else { return 0x257DE0 }
        func part(_ value: CGFloat) -> UInt32 { UInt32((min(max(value, 0), 1) * 255).rounded()) }
        return part(color.redComponent) << 16 | part(color.greenComponent) << 8 | part(color.blueComponent)
    }
}

extension Color {
    init(hex: UInt32) { self.init(nsColor: NSColor(hex: hex)) }

    var onBlack: Color {
        Color(nsColor: NSColor(name: nil) { _ in
            var color = NSColor.white
            NSAppearance(named: .darkAqua)?.performAsCurrentDrawingAppearance { color = NSColor(self).usingColorSpace(.sRGB) ?? .white }
            guard color.brightnessComponent < 0.72 else { return color }
            return NSColor(hue: color.hueComponent, saturation: color.saturationComponent, brightness: 0.72, alpha: 1)
        })
    }
}

/// Pour ce qui s'affiche sur du noir : l'îlot, la veille et l'écran verrouillé.
private struct Vivid: ViewModifier {
    @Environment(\.palette) private var palette
    func body(content: Content) -> some View { content.environment(\.palette, palette.vivid) }
}
extension View {
    func vivid() -> some View { modifier(Vivid()) }
}
