import AppKit
import CoreText
import SwiftUI

/// Ce que l'écran en veille montre.
enum StandbyScene: String, CaseIterable, Identifiable {
    case auto, clock, music, gauges
    var id: String { rawValue }
    var title: String {
        switch self {
        case .auto: L("Auto")
        case .clock: L("Heure")
        case .music: L("Musique")
        case .gauges: L("Jeu")
        }
    }
    var summary: String {
        switch self {
        case .auto: L("La musique quand il y en a, sinon l’heure")
        case .clock: L("L’heure en verre, la date et la météo")
        case .music: L("La pochette en grand, aux couleurs de l’album")
        case .gauges: L("Processeur, graphismes et mémoire pendant que vous jouez")
        }
    }
    var symbol: String {
        switch self {
        case .auto: "sparkles"
        case .clock: "clock"
        case .music: "music.note"
        case .gauges: "gamecontroller"
        }
    }
}

// MARK: - Réglages et fenêtre

/// Le mode veille : un écran entier pour une seule chose, pendant que l'on joue ou travaille sur l'autre.
@MainActor
final class StandbyStore: ObservableObject {
    @Published var scene = StandbyScene(rawValue: UserDefaults.standard.string(forKey: "standbyScene") ?? "") ?? .auto {
        didSet { UserDefaults.standard.set(scene.rawValue, forKey: "standbyScene") }
    }
    @Published var screen = UserDefaults.standard.string(forKey: "standbyScreen") ?? "" {
        didSet {
            UserDefaults.standard.set(screen, forKey: "standbyScreen")
            if isShown { show() }
        }
    }
    /// Démarre seul quand une app passe en plein écran sur un autre écran.
    @Published var isAutomatic = UserDefaults.standard.bool(forKey: "standbyAuto") {
        didSet { UserDefaults.standard.set(isAutomatic, forKey: "standbyAuto"); follow() }
    }
    @Published private(set) var isShown = false
    /// La souris vient de bouger sur la veille : les commandes apparaissent.
    @Published private(set) var isAwake = false

    private var content: (() -> AnyView)?
    private var panel: StandbyPanel?
    private var full: Set<String> = []
    private var startedAlone = false, wasDismissed = false
    private var pending: DispatchWorkItem?, sleeping: DispatchWorkItem?

    /// L'écran choisi, sinon le premier qui n'est pas l'écran principal.
    var target: NSScreen? {
        NSScreen.screens.first { $0.key == screen } ?? NSScreen.screens.dropFirst().first ?? NSScreen.screens.first
    }

    func start(_ watcher: ScreenWatcher, content: @escaping () -> AnyView) {
        self.content = content
        watcher.start { [weak self] state in
            guard let self, full != state.full else { return }
            full = state.full
            follow()
        }
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification,
                                               object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { if self?.isShown == true { self?.show() } }
        }
    }

    func toggle() { isShown ? dismiss() : show() }

    func show() {
        guard let content, let screen = target else { return }
        if panel == nil {
            let view = OverlayView(rootView: content())
            view.sizingOptions = []
            view.moved = { [weak self] in self?.wake() }
            let panel = StandbyPanel(content: view, frame: screen.frame, level: NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.mainMenuWindow)) + 4),
                                     title: L("Veille"))
            panel.collectionBehavior.insert(.fullScreenAuxiliary)
            panel.isOpaque = true
            panel.backgroundColor = .black
            panel.escaped = { [weak self] in self?.dismiss() }
            self.panel = panel
        }
        guard let panel else { return }
        panel.setFrame(screen.frame, display: true)
        guard !panel.isVisible else { return }
        panel.alphaValue = 0
        panel.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { $0.duration = 0.7; panel.animator().alphaValue = 1 }
        isShown = true
    }

    /// Fermée par l'utilisateur : elle ne revient pas toute seule avant la prochaine partie.
    func dismiss() {
        wasDismissed = !full.isEmpty
        close()
    }

    private func close() {
        startedAlone = false
        isShown = false
        guard let panel else { return }
        self.panel = nil        // la vue disparaît avec la fenêtre : rien ne tourne en cachette
        NSAnimationContext.runAnimationGroup({ $0.duration = 0.4; panel.animator().alphaValue = 0 }) {
            MainActor.assumeIsolated { panel.close() }
        }
    }

    private func follow() {
        pending?.cancel()
        if full.isEmpty { wasDismissed = false }
        let isPlaying = target.map { !full.subtracting([$0.key]).isEmpty } == true
        if !isPlaying || !isAutomatic {
            if startedAlone { close() }
            return
        }
        guard !isShown, !wasDismissed else { return }
        // Un court délai : une vidéo agrandie par erreur ne déclenche rien.
        let work = DispatchWorkItem { [weak self] in
            self?.show()
            self?.startedAlone = true
        }
        pending = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 2, execute: work)
    }

    private func wake() {
        sleeping?.cancel()
        if !isAwake { isAwake = true }
        let work = DispatchWorkItem { [weak self] in self?.isAwake = false }
        sleeping = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5, execute: work)
    }
}

private final class StandbyPanel: OverlayPanel {
    var escaped: () -> Void = {}
    override func cancelOperation(_ sender: Any?) { escaped() }
}

// MARK: - Vue

struct StandbyOverlay: View {
    @EnvironmentObject private var standby: StandbyStore

    var body: some View {
        StandbyView(scene: standby.scene, isAwake: standby.isAwake)
            .overlay(alignment: .bottom) {
                HStack(spacing: 4) {
                    ForEach(StandbyScene.allCases) { scene in
                        BarButton(scene.title, symbol: scene.symbol, isOn: standby.scene == scene) {
                            withAnimation(.smooth(duration: 0.6)) { standby.scene = scene }
                        }
                    }
                    Divider().frame(height: 18).padding(.horizontal, 4)
                    BarButton(L("Quitter la veille"), symbol: "xmark") { standby.dismiss() }
                }
                .padding(6).glassEffect(.regular, in: .capsule)
                .opacity(standby.isAwake ? 1 : 0)
                .animation(.smooth(duration: 0.4), value: standby.isAwake)
                .padding(.bottom, 34)
            }
            .ignoresSafeArea()
            .environment(\.colorScheme, .dark)
    }
}

/// La veille, dessinée pour un écran de 1920 × 1080 et mise à l'échelle des autres.
struct StandbyView: View {
    @EnvironmentObject private var music: MusicService
    @EnvironmentObject private var weather: WeatherService
    @Environment(\.palette) private var palette
    let scene: StandbyScene
    var isAwake = false

    private var shown: StandbyScene {
        if scene == .auto { return music.track?.isPlaying == true ? .music : .clock }
        return scene == .music && music.track == nil ? .clock : scene
    }
    private var tones: [Color] {
        let own = [palette.accent, palette.second, palette.third]
        guard shown == .music, let first = music.tones.first else { return own }
        return [first, music.tones.dropFirst().first ?? first, music.tones.dropFirst(2).first ?? first]
    }

    var body: some View {
        GeometryReader { space in
            let scale = min(space.size.width / 1920, space.size.height / 1080)
            TimelineView(.everyMinute) { context in
                let minute = Int(context.date.timeIntervalSinceReferenceDate / 60)
                ZStack {
                    StandbyBackdrop(tones: tones, step: minute / 10)
                    Group {
                        switch shown {
                        case .music: MusicScene(date: context.date, isAwake: isAwake)
                        case .gauges: GaugesScene(date: context.date)
                        default: ClockScene(date: context.date)
                        }
                    }
                    .transition(.opacity)
                    .frame(width: space.size.width / scale, height: space.size.height / scale)
                    // Quelques points de décalage chaque minute, pour ménager les écrans OLED.
                    .offset(x: CGFloat(minute % 5 - 2) * 4, y: CGFloat(minute % 3 - 1) * 4)
                    .scaleEffect(scale)
                    .frame(width: space.size.width, height: space.size.height)
                }
            }
        }
        .foregroundStyle(.white)
        .environment(\.colorScheme, .dark)
        .animation(.smooth(duration: 1), value: shown)
        .onAppear { music.activate(); weather.activate() }
    }
}

/// Nappes de couleur sur fond noir. Elles glissent quelques secondes toutes les dix minutes, puis s'arrêtent : rien ne pèse sur un jeu.
private struct StandbyBackdrop: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let tones: [Color], step: Int

    var body: some View {
        let turn = Double(step) * 0.9, x = Float(0.5 + 0.2 * cos(turn)), y = Float(0.5 + 0.18 * sin(turn))
        func deep(_ index: Int, _ amount: Double) -> Color { tones[index].mix(with: .black, by: amount) }
        return MeshGradient(width: 3, height: 3,
                            points: [[0, 0], [x, 0], [1, 0], [0, y], [x, y], [1, 1 - y], [0, 1], [1 - x, 1], [1, 1]],
                            colors: [deep(0, 0.5), deep(0, 0.72), deep(1, 0.62),
                                     deep(0, 0.8), deep(0, 0.34), deep(1, 0.76),
                                     deep(2, 0.86), deep(2, 0.6), deep(1, 0.5)])
            .animation(reduceMotion ? nil : .easeInOut(duration: 4), value: step)
            .animation(.easeInOut(duration: 1.6), value: tones)
            .accessibilityHidden(true)
    }
}

// MARK: Heure

/// Des chiffres hauts et étroits, taillés dans le verre.
struct GlassTime: View {
    let date: Date

    var body: some View {
        let shape = GlyphShape(text: date.formatted(.dateTime.hour().minute()))
        Color.clear
            .glassEffect(.clear, in: shape)
            .background { shape.fill(LinearGradient(colors: [.white.opacity(0.88), .white.opacity(0.42)], startPoint: .top, endPoint: .bottom)) }
            .overlay {
                shape.stroke(LinearGradient(colors: [.white, .white.opacity(0.3), .white.opacity(0.75)],
                                            startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 2.5)
            }
            .accessibilityElement()
            .accessibilityLabel(date.formatted(.dateTime.hour().minute()))
    }
}

/// Le contour d'un texte, ajusté à la place disponible.
struct GlyphShape: Shape {
    let text: String

    func path(in rect: CGRect) -> Path {
        // Pas de AM ni PM dans les chiffres géants.
        let digits = text.filter { $0.isNumber || $0 == ":" }
        let font = NSFont.systemFont(ofSize: 400, weight: .bold, width: .compressed)
        let outline = CGMutablePath()
        var x: CGFloat = 0
        for unit in digits.utf16 {
            var letter = unit, glyph = CGGlyph(), advance = CGSize.zero
            guard CTFontGetGlyphsForCharacters(font, &letter, &glyph, 1) else { continue }
            CTFontGetAdvancesForGlyphs(font, .horizontal, &glyph, &advance, 1)
            // Les deux-points, plus petits, laissent la vedette aux chiffres.
            let size: CGFloat = unit == 58 ? 0.62 : 1
            // `normalized` fond les traits qui se croisent : sans cela, le bord dessinerait aussi l'intérieur du 6.
            if let path = CTFontCreatePathForGlyph(font, glyph, nil)?.normalized(using: .winding) {
                let lift = path.boundingBoxOfPath.midY * (1 - size)
                outline.addPath(path, transform: CGAffineTransform(translationX: x, y: lift).scaledBy(x: size, y: size))
            }
            x += advance.width * size + 8
        }
        let box = outline.boundingBoxOfPath
        guard box.width > 0, box.height > 0 else { return Path() }
        let scale = min(rect.width / box.width, rect.height / box.height)
        let place = CGAffineTransform(translationX: rect.midX, y: rect.midY).scaledBy(x: scale, y: -scale).translatedBy(x: -box.midX, y: -box.midY)
        return Path(outline).applying(place)
    }
}

private struct ClockScene: View {
    let date: Date

    var body: some View {
        VStack(spacing: 44) {
            HStack(spacing: 30) {
                Text(date.formatted(.dateTime.weekday(.wide).day().month(.wide))).font(.system(size: 44, weight: .medium))
                WeatherGlance(size: 40)
            }
            GlassTime(date: date).frame(width: 1500, height: 620)
        }
        .padding(.bottom, 40)
    }
}

// MARK: Musique

private struct MusicScene: View {
    @EnvironmentObject private var music: MusicService
    let date: Date, isAwake: Bool

    var body: some View {
        HStack(spacing: 100) {
            ArtworkView()
                .frame(width: 660, height: 660).clipShape(.rect(cornerRadius: 44))
                .shadow(color: .black.opacity(0.45), radius: 60, y: 30)
                .scaleEffect(music.track?.isPlaying == true ? 1 : 0.92)
                .animation(.spring(response: 0.6, dampingFraction: 0.7), value: music.track?.isPlaying)
            VStack(alignment: .leading, spacing: 18) {
                Text(date.formatted(.dateTime.hour().minute())).font(.system(size: 40, weight: .medium)).monospacedDigit().opacity(0.8)
                Spacer()
                Text(music.track?.title ?? "").font(.system(size: 84, weight: .bold)).lineLimit(3).minimumScaleFactor(0.5)
                Text(music.track?.artist ?? "").font(.system(size: 42, weight: .medium)).opacity(0.8).lineLimit(2)
                Spacer()
                VStack(spacing: 26) {
                    TrackScrubber().scaleEffect(1.7, anchor: .topLeading)
                        .frame(width: 800 / 1.7, height: 40, alignment: .topLeading)
                        .frame(width: 800, height: 64, alignment: .topLeading)
                    MusicButtons().scaleEffect(2.2).frame(height: 60)
                        .opacity(isAwake ? 1 : 0).animation(.smooth, value: isAwake)
                }
            }
            .frame(width: 800, height: 660, alignment: .leading)
            .environment(\.palette, Palette(accent: .white, second: .white, third: .white))
        }
    }
}

// MARK: Jeu

/// Trois tubes de verre dont le niveau monte avec l'effort du Mac.
private struct GaugesScene: View {
    @EnvironmentObject private var monitor: Monitor
    @Environment(\.palette) private var palette
    let date: Date

    var body: some View {
        VStack(spacing: 60) {
            Text(date.formatted(.dateTime.hour().minute())).font(.system(size: 64, weight: .medium)).monospacedDigit()
            HStack(spacing: 110) {
                tube(L("Processeur"), monitor.now.cpu.total, palette.accent)
                tube(L("Graphismes"), monitor.now.gpu.usage, palette.second)
                tube(L("Mémoire"), monitor.now.memory.fraction, palette.third)
            }
        }
    }

    private func tube(_ title: String, _ value: Double, _ color: Color) -> some View {
        let level = min(max(value, 0), 1)
        return VStack(spacing: 28) {
            Capsule().fill(.white.opacity(0.07))
                .overlay(alignment: .bottom) {
                    GeometryReader { space in
                        UnevenRoundedRectangle(topLeadingRadius: 26, topTrailingRadius: 26)
                            .fill(LinearGradient(colors: [color.mix(with: .white, by: 0.3), color], startPoint: .top, endPoint: .bottom))
                            .frame(height: max(60, space.size.height * level))
                            .frame(maxHeight: .infinity, alignment: .bottom)
                            .animation(.spring(response: 0.9, dampingFraction: 0.62), value: level)
                    }
                }
                .clipShape(.capsule)
                .padding(12)
                .glassEffect(.clear, in: .capsule)
                .overlay {
                    Capsule().strokeBorder(LinearGradient(colors: [.white.opacity(0.8), .white.opacity(0.12), .white.opacity(0.4)],
                                                          startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 2.5)
                }
                .frame(width: 210, height: 540)
            VStack(spacing: 2) {
                Text(Format.percent(value)).font(.system(size: 76, weight: .semibold)).monospacedDigit().contentTransition(.numericText())
                Text(title).font(.system(size: 30, weight: .medium)).opacity(0.75)
            }
            .fixedSize()
        }
        .frame(width: 300)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title).accessibilityValue(Format.percent(value))
    }
}
