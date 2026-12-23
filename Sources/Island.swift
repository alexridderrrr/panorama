import AppKit
import SwiftUI

/// La place de l'îlot en haut d'un écran : l'encoche du MacBook, ou une pastille quand il n'y en a pas.
struct IslandSpot: Equatable {
    var isNotch: Bool
    var width: CGFloat, height: CGFloat
    var gap: CGFloat = 0        // espace au-dessus de la pastille

    static let pill = IslandSpot(isNotch: false, width: 92, height: 24, gap: 3)
    /// Encoche d'un MacBook Air 13 pouces, pour l'aperçu.
    static let sample = IslandSpot(isNotch: true, width: 184, height: 32)

    @MainActor
    init(_ screen: NSScreen) {
        if let left = screen.auxiliaryTopLeftArea, let right = screen.auxiliaryTopRightArea,
           screen.safeAreaInsets.top > 0, right.minX > left.maxX {
            self.init(isNotch: true, width: right.minX - left.maxX, height: screen.safeAreaInsets.top)
        } else { self = .pill }
    }
    init(isNotch: Bool, width: CGFloat, height: CGFloat, gap: CGFloat = 0) {
        (self.isNotch, self.width, self.height, self.gap) = (isNotch, width, height, gap)
    }
}

// MARK: - Réglages et fenêtre

@MainActor
final class IslandStore: ObservableObject {
    /// Message bref, comme le branchement du chargeur.
    enum Notice: Equatable { case charging(Double), low(Double) }

    static var isInUse: Bool { UserDefaults.standard.object(forKey: "island") as? Bool ?? true }

    @Published var isOn = IslandStore.isInUse { didSet { UserDefaults.standard.set(isOn, forKey: "island"); update() } }
    /// Faux : seulement quand le bureau est visible.
    @Published var isAlways = UserDefaults.standard.bool(forKey: "islandAlways") {
        didSet { UserDefaults.standard.set(isAlways, forKey: "islandAlways"); update() }
    }
    @Published var screen = UserDefaults.standard.string(forKey: "islandScreen") ?? "" {
        didSet { UserDefaults.standard.set(screen, forKey: "islandScreen"); update() }
    }
    @Published private(set) var spot = IslandSpot.pill
    @Published var isOpen = false
    @Published private(set) var notice: Notice?
    /// Montre l'îlot pendant qu'on le règle, même si une fenêtre couvre l'écran.
    var isPreviewing = false { didSet { if isPreviewing != oldValue { update() } } }
    let pointer = IslandPointer()
    /// Taille dessinée, pour ne capter la souris que sur l'îlot.
    var shape = CGSize.zero

    private static let canvas = CGSize(width: 520, height: 300)
    private var content: (() -> AnyView)?
    private var panel: OverlayPanel?
    private var covered: Set<String> = []
    private var monitors: [Any] = []
    private var pending: DispatchWorkItem?
    private var wasPlugged: Bool?, lastLevel = 1.0

    /// L'écran à encoche d'abord, sinon l'écran principal.
    var target: NSScreen? {
        NSScreen.screens.first { $0.key == screen } ?? NSScreen.screens.first { IslandSpot($0).isNotch } ?? NSScreen.screens.first
    }

    func start(_ watcher: ScreenWatcher, content: @escaping () -> AnyView) {
        self.content = content
        watcher.start { [weak self] state in
            guard let self, covered != state.covered else { return }
            covered = state.covered
            update()
        }
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification,
                                               object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.update() }
        }
        update()
    }

    private func update() {
        guard let content, let screen = target, isOn, isAlways || isPreviewing || !covered.contains(screen.key) else { return hide() }
        let spot = IslandSpot(screen)
        if spot != self.spot { self.spot = spot }
        let frame = CGRect(x: (screen.frame.midX - Self.canvas.width / 2).rounded(), y: screen.frame.maxY - Self.canvas.height,
                           width: Self.canvas.width, height: Self.canvas.height)
        if panel == nil {
            let view = OverlayView(rootView: content())
            view.sizingOptions = []
            view.moved = { [weak self] in self?.followMouse() }
            let panel = OverlayPanel(content: view, frame: frame, level: NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.mainMenuWindow)) + 3),
                                     title: L("Îlot"))
            panel.ignoresMouseEvents = true
            self.panel = panel
        }
        guard let panel else { return }
        if panel.frame != frame { panel.setFrame(frame, display: true) }
        guard !panel.isVisible else { return }
        panel.alphaValue = 0
        panel.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { $0.duration = 0.25; panel.animator().alphaValue = 1 }
        watchMouse(true)
    }

    private func hide() {
        watchMouse(false)
        isOpen = false
        pointer.position = nil
        panel?.orderOut(nil)
    }

    // MARK: Souris

    private func watchMouse(_ on: Bool) {
        monitors.forEach(NSEvent.removeMonitor)
        monitors = []
        guard on else { return }
        let events: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDragged]
        if let global = NSEvent.addGlobalMonitorForEvents(matching: events, handler: { [weak self] _ in
            MainActor.assumeIsolated { self?.followMouse() }
        }) { monitors.append(global) }
        if let local = NSEvent.addLocalMonitorForEvents(matching: events, handler: { [weak self] event in
            MainActor.assumeIsolated { self?.followMouse() }
            return event
        }) { monitors.append(local) }
    }

    /// Hors de l'îlot, les clics traversent la fenêtre. Dessus, il s'ouvre aussitôt et suit la souris.
    private func followMouse() {
        guard let panel, panel.isVisible else { return }
        let area = CGRect(x: panel.frame.midX - shape.width / 2, y: panel.frame.maxY - spot.gap - shape.height,
                          width: shape.width, height: shape.height + spot.gap + 1)
        let mouse = NSEvent.mouseLocation
        let isInside = area.insetBy(dx: -4, dy: -3).contains(mouse)
        // Un geste commencé dans l'îlot, comme avancer dans le morceau, peut déborder sans le refermer.
        let isHeld = isOpen && NSEvent.pressedMouseButtons & 1 == 1
        pointer.position = isInside || isHeld ? CGPoint(x: mouse.x - area.minX, y: panel.frame.maxY - spot.gap - mouse.y) : nil
        if panel.ignoresMouseEvents == isInside { panel.ignoresMouseEvents = !isInside }
        guard isInside != isOpen, !isHeld else { pending?.cancel(); pending = nil; return }
        guard pending == nil else { return }
        let work = DispatchWorkItem { [weak self] in
            self?.pending = nil
            self?.isOpen = isInside
        }
        pending = work
        DispatchQueue.main.asyncAfter(deadline: .now() + (isInside ? 0.05 : 0.22), execute: work)
    }

    // MARK: Batterie

    /// À chaque relevé : signale le branchement du chargeur et la batterie faible.
    func follow(_ battery: BatteryReading?) {
        guard let battery else { return }
        defer { (wasPlugged, lastLevel) = (battery.plugged, battery.level) }
        guard let wasPlugged else { return }
        if battery.plugged && !wasPlugged { show(.charging(battery.level)) }
        if !battery.plugged && battery.level <= 0.2 && lastLevel > 0.2 { show(.low(battery.level)) }
    }

    private func show(_ notice: Notice) {
        self.notice = notice
        DispatchQueue.main.asyncAfter(deadline: .now() + 4) { [weak self] in
            if self?.notice == notice { self?.notice = nil }
        }
    }
}

/// Où se trouve la souris dans l'îlot. À part des réglages : seules les vues qui la suivent se redessinent.
@MainActor
final class IslandPointer: ObservableObject { @Published var position: CGPoint? }

// MARK: - Forme

/// L'encoche prolongée : coins creux en haut, comme si elle coulait du bord de l'écran, et ronds en bas.
private struct NotchShape: Shape {
    var ear: CGFloat, radius: CGFloat
    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(ear, radius) }
        set { (ear, radius) = (newValue.first, newValue.second) }
    }

    func path(in rect: CGRect) -> Path {
        let radius = min(radius, rect.height / 2), left = rect.minX, right = rect.maxX
        var path = Path()
        path.move(to: CGPoint(x: left - ear, y: rect.minY))
        path.addQuadCurve(to: CGPoint(x: left, y: rect.minY + ear), control: CGPoint(x: left, y: rect.minY))
        path.addLine(to: CGPoint(x: left, y: rect.maxY - radius))
        path.addQuadCurve(to: CGPoint(x: left + radius, y: rect.maxY), control: CGPoint(x: left, y: rect.maxY))
        path.addLine(to: CGPoint(x: right - radius, y: rect.maxY))
        path.addQuadCurve(to: CGPoint(x: right, y: rect.maxY - radius), control: CGPoint(x: right, y: rect.maxY))
        path.addLine(to: CGPoint(x: right, y: rect.minY + ear))
        path.addQuadCurve(to: CGPoint(x: right + ear, y: rect.minY), control: CGPoint(x: right, y: rect.minY))
        path.closeSubpath()
        return path
    }
}

// MARK: - Îlot

/// L'îlot posé en haut de l'écran.
struct IslandOverlay: View {
    @EnvironmentObject private var island: IslandStore
    @EnvironmentObject private var store: LayoutStore
    @EnvironmentObject private var desktop: DesktopStore

    var body: some View {
        IslandView(spot: island.spot, notice: island.notice, pointer: island.pointer, isOpen: $island.isOpen) { island.shape = $0 }
            .contextMenu {
                Button("Personnaliser…", systemImage: "slider.horizontal.3") { store.customize(.island); desktop.openMain() }
                Button("Masquer l’îlot", systemImage: "eye.slash") { island.isOn = false }
                Divider()
                Button("Quitter Panorama") { NSApp.terminate(nil) }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .ignoresSafeArea()
            .environment(\.colorScheme, .dark)
    }
}

struct IslandView: View {
    @EnvironmentObject private var media: MediaService
    @EnvironmentObject private var timer: TimerController
    @EnvironmentObject private var weather: WeatherService
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.palette) private var palette
    let spot: IslandSpot
    var notice: IslandStore.Notice?
    let pointer: IslandPointer
    @Binding var isOpen: Bool
    /// Vrai un instant quand un morceau démarre : l'îlot s'étire, puis se pose.
    @State private var isArriving = false
    var measured: (CGSize) -> Void = { _ in }

    static let space = "îlot"
    private static let margin: CGFloat = 20

    private var hasTimer: Bool { timer.phase != .ready }
    private var isPlaying: Bool { media.item?.isPlaying == true }
    private var isActive: Bool { isPlaying || hasTimer || notice != nil }
    /// Le morceau ou la vidéo en cours de lecture ; rien en pause.
    private var playing: String? { media.item.flatMap { $0.isPlaying ? $0.identity : nil } }
    private var tint: Color { media.tones.first ?? palette.accent }
    private var showsCover: Bool { isOpen ? media.item != nil : isPlaying && notice == nil }

    private var size: CGSize {
        if isOpen {
            let body: CGFloat = media.item != nil ? (media.isWide ? 170 : 176) + (hasTimer ? 50 : 0) : hasTimer ? 84 : 92
            return CGSize(width: max(spot.width + 180, 372), height: body + (spot.isNotch ? spot.height - 6 : 0))
        }
        guard isActive else { return CGSize(width: spot.width, height: spot.height) }
        // Autour de l'encoche, deux ailes ; sinon une pastille à peine plus large que l'image et les barres.
        let extra: CGFloat = isArriving && notice == nil ? 10 : 0, wide: CGFloat = isPlaying && media.isWide ? 12 : 0
        let wing: CGFloat = notice != nil ? 78 : hasTimer ? 56 + wide : spot.height + 16 + wide
        let pill: CGFloat = notice != nil ? 210 : (hasTimer ? 116 : 96) + wide
        return CGSize(width: spot.isNotch ? spot.width + 2 * (wing + extra) : pill + 2 * extra, height: spot.height)
    }

    /// Une seule image pour les deux états : elle grandit d'un trait quand l'îlot s'ouvre.
    private var cover: CGRect {
        let ratio: CGFloat = media.isWide ? 16 / 9 : 1
        if isOpen {
            let height: CGFloat = media.isWide ? 54 : 60
            return CGRect(x: Self.margin, y: top + 18, width: (height * ratio).rounded(), height: height)
        }
        return CGRect(x: spot.isNotch ? 8 : 5, y: 4, width: ((spot.height - 8) * ratio).rounded(), height: spot.height - 8)
    }
    private var top: CGFloat { spot.isNotch ? spot.height - 6 : 0 }

    var body: some View {
        let size = size, cover = cover
        ZStack(alignment: .topLeading) {
            if isOpen {
                open.transition(.asymmetric(insertion: .opacity.combined(with: .offset(y: -10)).animation(.smooth(duration: 0.28).delay(0.06)),
                                            removal: .opacity.animation(.easeOut(duration: 0.1))))
            } else if isActive {
                closed.transition(.asymmetric(insertion: .opacity.animation(.smooth(duration: 0.2).delay(0.12)),
                                              removal: .opacity.animation(.easeOut(duration: 0.08))))
            }
            if showsCover {
                IslandCover(isOpen: isOpen, size: cover.size)
                    .frame(width: cover.width, height: cover.height)
                    .offset(x: cover.minX, y: cover.minY)
                    .transition(.scale(scale: 0.5).combined(with: .opacity))
                if isPlaying && (isOpen || !hasTimer) {
                    Waveform(color: tint.mix(with: .white, by: 0.25), isPlaying: true).frame(width: 20, height: 14)
                        .offset(x: size.width - 20 - (isOpen ? Self.margin : spot.isNotch ? 8 : 9),
                                y: isOpen ? cover.midY - 7 : (spot.height - 14) / 2)
                        .transition(.opacity)
                }
            }
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        .background { clip.fill(.black) }
        .clipShape(clip)
        .background { clip.fill(.black).shadow(color: .black.opacity(isOpen ? 0.35 : 0), radius: 16, y: 6) }
        .contentShape(Rectangle())
        .coordinateSpace(.named(Self.space))
        .onTapGesture { if !isOpen { isOpen = true } }
        .padding(.top, spot.gap)
        .animation(reduceMotion ? .easeInOut(duration: 0.15) : isOpen ? .spring(duration: 0.42, bounce: 0.2) : .spring(duration: 0.36, bounce: 0.1), value: size)
        .animation(.smooth(duration: 0.3), value: notice)
        .onChange(of: size, initial: true) { measured(size) }
        .onAppear { media.start(); weather.activate() }
        .task(id: playing) {
            guard playing != nil else { return isArriving = false }
            isArriving = true
            try? await Task.sleep(for: .seconds(0.9))
            if !Task.isCancelled { isArriving = false }
        }
        .environment(\.palette, Palette(accent: tint, second: palette.second, third: palette.third))
        .foregroundStyle(.white)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Îlot")
        .accessibilityAction(named: "Ouvrir l’îlot") { isOpen.toggle() }
    }

    private var clip: AnyShape {
        spot.isNotch ? AnyShape(NotchShape(ear: isOpen ? 12 : 6, radius: isOpen ? 36 : 11))
            : AnyShape(RoundedRectangle(cornerRadius: isOpen ? 36 : spot.height / 2, style: .continuous))
    }

    // MARK: Fermé

    /// L'image et les barres sont dessinées à part : elles restent quand l'îlot s'ouvre.
    private var closed: some View {
        HStack(spacing: 8) {
            if let notice { alert(notice) } else {
                if !isPlaying {
                    Image(systemName: "timer").font(.system(size: 13, weight: .semibold)).foregroundStyle(Palette.warning)
                }
                Spacer(minLength: spot.isNotch ? spot.width : 0)
                if hasTimer { Countdown() }
            }
        }
        .padding(.horizontal, 8)
        .frame(height: spot.height)
    }

    @ViewBuilder
    private func alert(_ notice: IslandStore.Notice) -> some View {
        let (text, level, color, symbol) = switch notice {
        case .charging(let level): (L("En charge"), level, Palette.good, "battery.100percent.bolt")
        case .low(let level): (L("Batterie faible"), level, Palette.critical, "battery.25percent")
        }
        Text(text).font(.system(size: 12, weight: .medium)).lineLimit(1).minimumScaleFactor(0.7)
        Spacer(minLength: spot.isNotch ? spot.width : 0)
        Text(Format.percent(level)).font(.system(size: 12, weight: .semibold)).monospacedDigit().foregroundStyle(color)
        Image(systemName: symbol).font(.system(size: 13)).foregroundStyle(color)
    }

    private struct Countdown: View {
        @EnvironmentObject private var timer: TimerController
        var body: some View {
            TimelineView(.periodic(from: .now, by: 1)) { context in
                Text(Format.playback(timer.remaining(at: context.date).rounded(.up)))
                    .font(.system(size: 12, weight: .semibold)).monospacedDigit().foregroundStyle(Palette.warning)
            }
        }
    }

    // MARK: Ouvert

    private var open: some View {
        VStack(spacing: 0) {
            if let item = media.item {
                VStack(alignment: .leading, spacing: 2) {
                    Marquee(text: item.title).font(.system(size: 15, weight: .semibold))
                    if !item.artist.isEmpty {
                        Text(item.artist).font(.system(size: 14)).foregroundStyle(Color(white: 0.62)).lineLimit(1)
                    }
                }
                .id(item.identity)
                .transition(.blurReplace)
                .accessibilityElement(children: .combine)
                .frame(maxWidth: .infinity, alignment: .leading)
                .frame(height: cover.height)
                .padding(.leading, cover.width + 13).padding(.trailing, item.isPlaying ? 34 : 0)
                .animation(.smooth(duration: 0.35), value: item.identity)
                IslandScrubber(pointer: pointer).padding(.top, 12)
                HStack(spacing: 22) {
                    // Une vidéo seule n'a pas de titre suivant : on y avance de dix secondes.
                    let skips = item.canSkip
                    if skips || item.canSeek {
                        IslandKey(pointer: pointer, symbol: skips ? "backward.fill" : "gobackward.10", size: 22,
                                  title: skips ? L("Titre précédent") : L("Reculer de 10 secondes")) {
                            skips ? media.skip(forward: false) : media.seek(by: -10)
                        }
                    }
                    IslandKey(pointer: pointer, symbol: item.isPlaying ? "pause.fill" : "play.fill", size: 32,
                              title: item.isPlaying ? "Pause" : L("Lire")) { media.toggle() }
                    if skips || item.canSeek {
                        IslandKey(pointer: pointer, symbol: skips ? "forward.fill" : "goforward.10", size: 22,
                                  title: skips ? L("Titre suivant") : L("Avancer de 10 secondes")) {
                            skips ? media.skip(forward: true) : media.seek(by: 10)
                        }
                    }
                }
                .padding(.top, 4)
                if hasTimer { timerRow.padding(.top, 6) }
            } else if hasTimer { timerRow } else { today }
        }
        .padding(.horizontal, Self.margin)
        .padding(.top, media.item == nil ? 0 : 18)
        .frame(maxHeight: .infinity, alignment: media.item == nil ? .center : .top)
        .padding(.top, top)
    }

    private var timerRow: some View {
        HStack(spacing: 10) {
            Image(systemName: "timer").font(.system(size: 16)).foregroundStyle(Palette.warning)
            TimelineView(.periodic(from: .now, by: 1)) { context in
                Text(timer.phase == .finished ? L("Fini") : Format.playback(timer.remaining(at: context.date).rounded(.up)))
                    .font(.system(size: 26, weight: .medium)).monospacedDigit().foregroundStyle(Palette.warning)
                    .contentTransition(.numericText(countsDown: true)).animation(.smooth(duration: 0.3), value: context.date)
            }
            Spacer()
            if timer.phase != .finished {
                IslandKey(pointer: pointer, symbol: timer.phase == .running ? "pause.fill" : "play.fill", size: 17,
                          title: timer.phase == .running ? L("Mettre le minuteur en pause") : L("Démarrer le minuteur")) { timer.toggle() }
            }
            IslandKey(pointer: pointer, symbol: "xmark", size: 15, title: L("Réinitialiser")) { timer.reset() }
        }
        .frame(height: 46)
    }

    /// Rien en cours : l'heure, la date et le temps qu'il fait.
    private var today: some View {
        TimelineView(.everyMinute) { context in
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 0) {
                    Text(context.date.formatted(.dateTime.hour().minute())).font(.system(size: 34, weight: .medium)).monospacedDigit()
                    Text(context.date.formatted(.dateTime.weekday(.wide).day().month(.wide)))
                        .font(.callout).foregroundStyle(Color(white: 0.75))
                }
                Spacer()
                WeatherGlance(size: 26)
            }
        }
    }
}

// MARK: - Commandes

/// La pochette ou la miniature. Un clic montre l'app qui joue.
private struct IslandCover: View {
    @EnvironmentObject private var media: MediaService
    @Environment(\.palette) private var palette
    let isOpen: Bool, size: CGSize

    var body: some View {
        Button { media.open() } label: {
            Color.clear
                .overlay {
                    if let image = media.artwork {
                        Image(nsImage: image).resizable().interpolation(.high).scaledToFill().id(ObjectIdentifier(image)).transition(.blurReplace)
                    } else {
                        // Sans image, l'icône de l'app suffit.
                        Color(white: 0.16).overlay {
                            if let icon = media.icon { Image(nsImage: icon).resizable().scaledToFit().padding(size.height * 0.14) }
                        }
                    }
                }
                .frame(width: size.width, height: size.height)
                .clipShape(.rect(cornerRadius: isOpen ? 13 : 5, style: .continuous))
                .contentShape(Rectangle())
        }
        .buttonStyle(Press(scale: 0.95))
        .allowsHitTesting(isOpen)
        .animation(.smooth(duration: 0.35), value: media.artwork.map(ObjectIdentifier.init))
        .help(isOpen ? L("Ouvrir le lecteur") : "")
        // Le cadre annoncé à VoiceOver est celui de l'image, pas celui de tout l'îlot.
        .frame(width: size.width, height: size.height)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Ouvrir le lecteur").accessibilityAddTraits(.isButton)
        .accessibilityAction { media.open() }
    }
}

/// Un titre trop long défile lentement, comme sur iPhone.
private struct Marquee: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var length: CGFloat = 0
    @State private var isMoving = false
    let text: String
    private static let gap: CGFloat = 40

    var body: some View {
        Text(text).lineLimit(1).opacity(length > 0 && !reduceMotion ? 0 : 1)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background { Text(text).fixedSize().hidden().onGeometryChange(for: CGFloat.self) { $0.size.width } action: { length = $0 } }
            .overlay {
                GeometryReader { space in
                    if length > 0 && !reduceMotion {
                        let isLong = length > space.size.width
                        HStack(spacing: Self.gap) {
                            Text(text).fixedSize()
                            if isLong { Text(text).fixedSize() }
                        }
                        .offset(x: isLong && isMoving ? -(length + Self.gap) : 0)
                        .frame(width: space.size.width, alignment: .leading)
                        .mask {
                            HStack(spacing: 0) {
                                LinearGradient(colors: [.black.opacity(isLong && isMoving ? 0 : 1), .black], startPoint: .leading, endPoint: .trailing).frame(width: 8)
                                Rectangle()
                                LinearGradient(colors: [.black, .black.opacity(isLong ? 0 : 1)], startPoint: .leading, endPoint: .trailing).frame(width: 18)
                            }
                        }
                        .task(id: isLong) {
                            isMoving = false
                            guard isLong else { return }
                            try? await Task.sleep(for: .seconds(1.6))
                            guard !Task.isCancelled else { return }
                            withAnimation(.linear(duration: Double(length + Self.gap) / 28).repeatForever(autoreverses: false)) { isMoving = true }
                        }
                    }
                }
                .accessibilityHidden(true)
            }
            .accessibilityLabel(text)
    }
}

/// Barre de lecture : elle s'épaissit sous la souris, et le temps suit le geste.
private struct IslandScrubber: View {
    @EnvironmentObject private var media: MediaService
    @ObservedObject var pointer: IslandPointer
    @State private var target: Double?      // position visée pendant le geste, de 0 à 1

    var body: some View {
        if let item = media.item, item.duration > 0 {
            TimelineView(.periodic(from: .now, by: item.isPlaying ? 0.5 : 60)) { context in
                let elapsed = target.map { $0 * item.duration } ?? item.elapsed(at: context.date)
                GeometryReader { space in
                    let isActive = target != nil || item.canSeek && pointer.position.map(space.frame(in: .named(IslandView.space)).contains) == true
                    HStack(spacing: 10) {
                        Text(Format.playback(elapsed)).frame(width: 40, alignment: .leading)
                        GeometryReader { bar(elapsed / item.duration, isActive, item, max($0.size.width, 1)) }
                        Text("-" + Format.playback(item.duration - elapsed)).frame(width: 40, alignment: .trailing)
                    }
                    .foregroundStyle(isActive ? Color.white : Color(white: 0.62))
                    .animation(.smooth(duration: 0.2), value: isActive)
                }
                .font(.system(size: 11.5, weight: .medium)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.8)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Position dans le morceau")
                .accessibilityValue("\(Format.playback(elapsed)) sur \(Format.playback(item.duration))")
                .accessibilityAdjustableAction { media.seek(by: $0 == .increment ? 10 : -10) }
            }
            .frame(height: 20)
        } else { Color.clear.frame(height: 20) }     // un direct n'a pas de durée
    }

    private func bar(_ value: Double, _ isActive: Bool, _ item: MediaService.Item, _ width: CGFloat) -> some View {
        Capsule().fill(.white.opacity(0.24))
            .overlay(alignment: .leading) {
                Rectangle().fill(.white.opacity(isActive ? 1 : 0.7)).frame(width: width * min(max(value, 0), 1))
            }
            .clipShape(.capsule)
            .frame(height: isActive ? 10 : 6)
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { target = min(max($0.location.x / width, 0), 1) }
                .onEnded { _ in
                    if let target { media.seek(to: target * item.duration) }
                    target = nil
                }, isEnabled: item.canSeek)
    }
}

/// Bouton de l'îlot : un symbole blanc, un rond discret sous la souris.
private struct IslandKey: View {
    @ObservedObject var pointer: IslandPointer
    let symbol: String, size: CGFloat
    let title: String, action: () -> Void

    private static let side: CGFloat = 48

    var body: some View {
        GeometryReader { space in
            let frame = space.frame(in: .named(IslandView.space))
            let isOver = pointer.position.map { hypot($0.x - frame.midX, $0.y - frame.midY) < Self.side / 2 } == true
            Button(action: action) {
                Image(systemName: symbol).font(.system(size: size, weight: .medium))
                    .contentTransition(.symbolEffect(.replace, options: .speed(1.6)))
                    .frame(width: Self.side, height: Self.side)
                    .background(.white.opacity(isOver ? 0.12 : 0), in: .circle)
                    .contentShape(.circle)
            }
            .buttonStyle(Press(scale: 0.86))
            .animation(.smooth(duration: 0.15), value: isOver)
            .help(title).accessibilityLabel(title)
        }
        .frame(width: Self.side, height: Self.side)
    }
}

/// S'enfonce dès que l'on appuie, et rebondit quand on relâche.
private struct Press: ButtonStyle {
    let scale: CGFloat
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.scaleEffect(configuration.isPressed ? scale : 1)
            .animation(configuration.isPressed ? .easeOut(duration: 0.06) : .spring(duration: 0.3, bounce: 0.5), value: configuration.isPressed)
    }
}

/// Icône et température ; rien tant qu'aucune ville n'est choisie.
struct WeatherGlance: View {
    @EnvironmentObject private var weather: WeatherService
    let size: CGFloat

    var body: some View {
        if let current = weather.forecast?.current {
            let now = WeatherCode.describe(current.weather_code, day: current.is_day == 1)
            HStack(spacing: size * 0.3) {
                Image(systemName: now.symbol).symbolRenderingMode(.multicolor).font(.system(size: size))
                Text(WeatherView.degrees(current.temperature_2m)).font(.system(size: size, weight: .medium)).monospacedDigit()
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(now.text), \(WeatherView.degrees(current.temperature_2m))")
        }
    }
}

/// Petites barres qui bougent pendant la lecture. macOS les anime tout seul : l'app, elle, ne travaille pas.
struct Waveform: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let color: Color, isPlaying: Bool

    var body: some View {
        WaveBars(color: NSColor(color), isPlaying: isPlaying && !reduceMotion).accessibilityHidden(true)
    }
}

private struct WaveBars: NSViewRepresentable {
    let color: NSColor, isPlaying: Bool

    func makeNSView(context: Context) -> BarsView { BarsView() }
    func updateNSView(_ view: BarsView, context: Context) { view.show(color, isPlaying) }

    final class BarsView: NSView {
        private let bars = (0..<5).map { _ in CALayer() }
        private var isPlaying = false

        override init(frame: NSRect) {
            super.init(frame: frame)
            wantsLayer = true
            bars.forEach { layer?.addSublayer($0) }
        }
        required init?(coder: NSCoder) { nil }

        func show(_ color: NSColor, _ playing: Bool) {
            bars.forEach { $0.backgroundColor = color.cgColor }
            guard playing != isPlaying else { return }
            isPlaying = playing
            animate()
        }

        override func layout() {
            super.layout()
            let step = bounds.width / CGFloat(bars.count), width = step * 0.6
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            for (index, bar) in bars.enumerated() {
                bar.bounds = CGRect(x: 0, y: 0, width: width, height: max(width, bounds.height * 0.18))
                bar.position = CGPoint(x: (CGFloat(index) + 0.5) * step, y: bounds.midY)
                bar.cornerRadius = width / 2
            }
            CATransaction.commit()
            animate()
        }

        /// Une fenêtre masquée perd ses animations : on les relance à son retour.
        override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); animate() }

        private func animate() {
            for (index, bar) in bars.enumerated() {
                bar.removeAllAnimations()
                guard isPlaying, bounds.height > 0 else { continue }
                let heights = [0.3, 0.95, 0.45, 0.8, 0.25, 0.6, 0.3], turn = index * 2 % 6
                let wave = CAKeyframeAnimation(keyPath: "bounds.size.height")
                wave.values = (Array(heights[turn..<6]) + Array(heights[0...turn])).map { max(bar.bounds.width, bounds.height * $0) }
                wave.calculationMode = .cubic
                wave.duration = 1.5 + Double(index) * 0.13
                wave.repeatCount = .infinity
                wave.isRemovedOnCompletion = false
                wave.preferredFrameRateRange = CAFrameRateRange(minimum: 15, maximum: 30, preferred: 24)
                bar.add(wave, forKey: "wave")
            }
        }
    }
}
