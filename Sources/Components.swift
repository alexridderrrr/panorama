import AppKit
import SwiftUI

// MARK: - Tuile en verre

struct Tile<Accessory: View, Content: View>: View {
    let kind: WidgetKind
    let keepsAccessory: Bool
    let picture: AnyView?
    @ViewBuilder var accessory: Accessory
    @ViewBuilder var content: Content
    @Environment(\.tileSize) private var size
    @Environment(\.isCalm) private var isCalm

    /// `keepsAccessory` garde un bouton utile visible même dans une tuile étroite.
    /// `picture` remplace le verre par une image qui remplit la tuile.
    init(_ kind: WidgetKind, keepsAccessory: Bool = false, picture: AnyView? = nil,
         @ViewBuilder accessory: () -> Accessory = { EmptyView() }, @ViewBuilder content: () -> Content) {
        self.kind = kind
        self.keepsAccessory = keepsAccessory
        self.picture = picture
        self.accessory = accessory()
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Label(kind.title, systemImage: kind.symbol)
                    .font(isCalm ? .callout.weight(.medium) : size.isNarrow ? .subheadline.weight(.semibold) : .headline)
                    .foregroundStyle(isCalm ? AnyShapeStyle(Color.quiet) : AnyShapeStyle(.primary))
                    .lineLimit(1).minimumScaleFactor(0.8)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 0)
                if keepsAccessory || !size.isNarrow && !isCalm { accessory }
            }
            .frame(height: 20)
            content
        }
        .padding(isCalm ? 18 : 16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .modifier(TileSurface(picture: picture))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(kind.title)
    }
}

private struct TileSurface: ViewModifier {
    let picture: AnyView?
    func body(content: Content) -> some View {
        if let picture {
            content
                .foregroundStyle(.white)
                .background { picture.accessibilityHidden(true) }
                .clipShape(.rect(cornerRadius: 26))
                .overlay { GlassRim().opacity(0.7) }
                .environment(\.colorScheme, .dark)     // texte clair sur l'image, même en mode clair
        } else { content.tileGlass() }
    }
}

private struct TileGlass: ViewModifier {
    @EnvironmentObject private var theme: ThemeStore
    @Environment(\.tileTint) private var tint

    func body(content: Content) -> some View {
        let glass = theme.style.clearGlass ? Glass.clear : .regular
        content.glassEffect(tint.map { glass.tint($0.opacity(0.32)) } ?? glass, in: .rect(cornerRadius: 26))
    }
}

extension View {
    func tileGlass() -> some View { modifier(TileGlass()) }
}

struct BigValue: View {
    let value: String
    var caption: String?
    var size: CGFloat = 34
    @Environment(\.isCalm) private var isCalm

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(value)
                .font(.system(size: isCalm ? size * 1.3 : size, weight: isCalm ? .medium : .semibold))
                .monospacedDigit()
            if let caption {
                Text(caption).font(.callout).foregroundStyle(Color.quiet)
            }
        }
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .accessibilityElement(children: .combine)
    }
}

/// Ce que l'on ne montre qu'avec le contenu détaillé.
struct Details<Content: View>: View {
    @Environment(\.isCalm) private var isCalm
    @ViewBuilder var content: Content
    var body: some View { if !isCalm { content } }
}

struct InfoRow: View {
    let label: String
    let value: String
    var color: Color?

    var body: some View {
        HStack(spacing: 7) {
            if let color { Circle().fill(color).frame(width: 8, height: 8) }
            Text(label).foregroundStyle(Color.quiet)
            Spacer(minLength: 8)
            Text(value).monospacedDigit()
        }
        .font(.callout)
        .lineLimit(1)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Jauges

struct Meter: View {
    @Environment(\.palette) private var palette
    let value: Double
    var color: Color?

    var body: some View {
        GeometryReader { space in
            ZStack(alignment: .leading) {
                Capsule().fill((color ?? palette.accent).opacity(0.22))
                Capsule().fill(color ?? palette.accent)
                    .frame(width: max(8, space.size.width * min(max(value, 0), 1)))
            }
        }
        .frame(height: 8)
        .accessibilityHidden(true)
    }
}

struct SegmentedMeter: View {
    let parts: [(value: Double, color: Color)]      // fractions du total

    var body: some View {
        GeometryReader { space in
            HStack(spacing: 2) {
                ForEach(parts.indices, id: \.self) { index in
                    Rectangle().fill(parts[index].color)
                        .frame(width: max(0, space.size.width * parts[index].value - 2))
                }
                Rectangle().fill(.primary.opacity(0.1))
            }
        }
        .frame(height: 8)
        .clipShape(Capsule())
        .accessibilityHidden(true)
    }
}

struct CoreBars: View {
    @Environment(\.palette) private var palette
    let title: String
    let values: [Double]

    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 6) {
                ForEach(values.indices, id: \.self) { index in
                    GeometryReader { space in
                        ZStack(alignment: .bottom) {
                            Capsule().fill(palette.accent.opacity(0.22))
                            Capsule().fill(palette.accent)
                                .frame(height: max(9, space.size.height * min(values[index], 1)))
                        }
                    }
                    .frame(width: 9)
                    .help("Cœur \(index + 1) : \(Format.percent(values[index]))")
                }
            }
            .frame(maxHeight: .infinity)
            Text(title).font(.caption).foregroundStyle(Color.quiet).fixedSize()
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Cœurs \(title)")
        .accessibilityValue(values.map(Format.percent).joined(separator: ", "))
    }
}

struct Ring: View {
    @Environment(\.palette) private var palette
    let title: String
    let symbol: String
    let value: Double
    var color: Color?

    var body: some View {
        VStack(spacing: 7) {
            ZStack {
                Circle().stroke((color ?? palette.accent).opacity(0.22), lineWidth: 6)
                Circle().trim(from: 0, to: min(max(value, 0), 1))
                    .stroke(color ?? palette.accent, style: StrokeStyle(lineWidth: 6, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                Image(systemName: symbol).font(.system(size: 17))
            }
            .frame(width: 50, height: 50)
            VStack(spacing: 1) {
                Text(Format.percent(value)).font(.callout.weight(.semibold)).monospacedDigit()
                Text(title).font(.caption).foregroundStyle(Color.quiet)
            }
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(Format.percent(value))
    }
}

// MARK: - Historique

struct Series: Identifiable {
    var id: String { name }
    let name: String
    let color: Color
    let points: [Point]
}

/// Courbe tracée à la main : bien moins coûteuse à redessiner toutes les deux secondes que Swift Charts.
struct HistoryChart: View {
    let series: [Series]
    let tick: Int
    let top: Double
    var showsTime = false
    let format: (Double) -> String
    @State private var hovered: Int?

    @Environment(\.tileSize) private var size
    @Environment(\.isCalm) private var isCalm
    private var axisWidth: CGFloat { size.isNarrow || isCalm ? 0 : 52 }
    private var first: Int { tick - Monitor.historyLength + 1 }

    var body: some View {
        VStack(spacing: 4) {
            GeometryReader { space in
                let plot = CGSize(width: max(1, space.size.width - axisWidth), height: space.size.height)
                Canvas { context, _ in draw(in: context, plot) }
                ForEach(axisWidth == 0 ? [] : [1.0, 0.5], id: \.self) { level in
                    Text(format(top * level))
                        .font(.caption2).monospacedDigit().foregroundStyle(Color.quiet)
                        .lineLimit(1).minimumScaleFactor(0.8)
                        .frame(width: axisWidth - 6, alignment: .trailing)
                        .position(x: plot.width + axisWidth / 2 + 3, y: max(6, plot.height * (1 - level)))
                }
                Rectangle().fill(.clear).contentShape(Rectangle())
                    .frame(width: plot.width)
                    .onContinuousHover { phase in
                        if case .active(let location) = phase, let start = series.first?.points.first?.id {
                            let step = plot.width / CGFloat(Monitor.historyLength - 1)
                            hovered = min(max(first + Int((location.x / step).rounded()), start), tick)
                        } else { hovered = nil }
                    }
                if let hovered, hovered >= first {
                    tooltip(at: hovered)
                        .fixedSize()
                        .position(x: min(max(x(hovered, plot), 56), max(56, plot.width - 56)), y: 20)
                        .allowsHitTesting(false)
                }
            }
            if showsTime && !isCalm {
                HStack {
                    Text("il y a 2 min")
                    Spacer()
                    Text("maintenant")
                }
                .font(.caption).foregroundStyle(Color.quiet)
                .padding(.trailing, axisWidth)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Historique des deux dernières minutes")
        .accessibilityValue(series.map { "\($0.name) \(format($0.points.last?.value ?? 0))" }.joined(separator: ", "))
    }

    private func x(_ id: Int, _ plot: CGSize) -> CGFloat {
        plot.width * CGFloat(id - first) / CGFloat(Monitor.historyLength - 1)
    }

    private func draw(in context: GraphicsContext, _ plot: CGSize) {
        let inset: CGFloat = 1
        for level in isCalm ? [] : [0, 0.5, 1] {
            let y = inset + (plot.height - 2 * inset) * level
            let grid = Path { $0.move(to: CGPoint(x: 0, y: y)); $0.addLine(to: CGPoint(x: plot.width, y: y)) }
            context.stroke(grid, with: .color(.primary.opacity(0.12)), lineWidth: 1)
        }
        for line in series {
            let points = line.points.map { point in
                CGPoint(x: x(point.id, plot),
                        y: inset + (plot.height - 2 * inset) * (1 - min(max(point.value / top, 0), 1)))
            }
            guard let start = points.first, let end = points.last, points.count > 1 else { continue }
            let path = Path { $0.addLines(points) }
            if series.count == 1 || isCalm {
                var area = path
                area.addLine(to: CGPoint(x: end.x, y: plot.height))
                area.addLine(to: CGPoint(x: start.x, y: plot.height))
                area.closeSubpath()
                context.fill(area, with: isCalm
                    ? .linearGradient(Gradient(colors: [line.color.opacity(0.42), line.color.opacity(0)]),
                                      startPoint: .zero, endPoint: CGPoint(x: 0, y: plot.height))
                    : .color(line.color.opacity(0.16)))
            }
            context.stroke(path, with: .color(line.color),
                           style: StrokeStyle(lineWidth: isCalm ? 2.5 : 2, lineCap: .round, lineJoin: .round))
        }
        if let hovered, hovered >= first {
            let position = x(hovered, plot)
            let rule = Path { $0.move(to: CGPoint(x: position, y: 0)); $0.addLine(to: CGPoint(x: position, y: plot.height)) }
            context.stroke(rule, with: .color(.secondary), lineWidth: 1)
        }
    }

    private func tooltip(at id: Int) -> some View {
        let seconds = Int(Double(tick - id) * Monitor.interval)
        return VStack(alignment: .leading, spacing: 2) {
            ForEach(series) { line in
                if let point = line.points.first(where: { $0.id == id }) {
                    HStack(spacing: 5) {
                        Circle().fill(line.color).frame(width: 6, height: 6)
                        Text(format(point.value)).fontWeight(.semibold).monospacedDigit()
                    }
                }
            }
            Text(seconds == 0 ? "maintenant" : "il y a \(seconds) s").foregroundStyle(Color.quiet)
        }
        .font(.caption)
        .padding(.horizontal, 9).padding(.vertical, 5)
        .background(.thickMaterial, in: .rect(cornerRadius: 9))
    }
}

// MARK: - Ponts AppKit

/// Laisse deviner le bureau derrière la fenêtre : c'est ce que le verre des tuiles réfracte.
struct DesktopBackdrop: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .hudWindow
        view.blendingMode = .behindWindow
        view.state = .active
        return view
    }
    func updateNSView(_ view: NSVisualEffectView, context: Context) {}
}

/// Réglages de fenêtre que SwiftUI n'expose pas : barre de titre fondue dans l'en-tête et premier plan.
struct WindowSetup: NSViewRepresentable {
    let floating: Bool
    @Binding var isFullScreen: Bool

    func makeNSView(context: Context) -> NSView { NSView() }
    func makeCoordinator() -> Coordinator { Coordinator() }

    func updateNSView(_ view: NSView, context: Context) {
        context.coordinator.changed = { isFullScreen = $0 }
        DispatchQueue.main.async {
            guard let window = view.window else { return }
            window.level = floating ? .floating : .normal
            window.titleVisibility = .hidden
            window.titlebarAppearsTransparent = true
            context.coordinator.follow(window)
        }
    }

    @MainActor
    final class Coordinator {
        var changed: (Bool) -> Void = { _ in }
        private weak var window: NSWindow?

        func follow(_ window: NSWindow) {
            guard self.window !== window else { return }
            self.window = window
            apply(window.styleMask.contains(.fullScreen))
            for (name, value) in [(NSWindow.willEnterFullScreenNotification, true), (NSWindow.didExitFullScreenNotification, false)] {
                NotificationCenter.default.addObserver(forName: name, object: window, queue: .main) { [weak self] _ in
                    MainActor.assumeIsolated { self?.apply(value) }
                }
            }
        }

        /// Une barre d'outils vide centre les boutons de fenêtre dans l'en-tête.
        /// En plein écran, macOS la dessinerait en gris par-dessus l'en-tête : on l'enlève.
        private func apply(_ full: Bool) {
            window?.toolbar = full ? nil : NSToolbar()
            window?.toolbarStyle = .unified
            changed(full)
        }
    }
}

@MainActor
enum AppIcons {
    private static var cache: [String: NSImage] = [:]
    static func icon(_ path: String) -> NSImage {
        if let icon = cache[path] { return icon }
        let icon = NSWorkspace.shared.icon(forFile: path)
        cache[path] = icon
        return icon
    }
}

extension Color {
    /// Texte secondaire opaque : sur du verre, le gris système prend la couleur du fond et devient illisible.
    static let quiet = Color(nsColor: NSColor(name: nil) { appearance in
        NSColor(hex: appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? 0xD3D6DE : 0x45474F)
    })
}
