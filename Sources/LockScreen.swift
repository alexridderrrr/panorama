import AppKit
import SwiftUI

/// Pose une fenêtre au-dessus de l'écran verrouillé.
/// macOS n'a pas de fonction officielle pour cela : on charge celles de SkyLight à la demande,
/// et si une version de macOS les retire, le réglage disparaît sans rien casser.
/// La fenêtre ne fait que s'afficher : elle ne touche ni au mot de passe ni au déverrouillage.
@MainActor
private enum LockSpace {
    private typealias Connection = @convention(c) () -> Int32
    private typealias Create = @convention(c) (Int32, Int32, Int32) -> Int32
    private typealias Level = @convention(c) (Int32, Int32, Int32) -> Int32
    private typealias Show = @convention(c) (Int32, CFArray) -> Int32
    private typealias Add = @convention(c) (Int32, Int32, CFArray, Int32) -> Int32

    private static let place: ((NSWindow) -> Void)? = {
        guard let library = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_NOW) else { return nil }
        func find<Function>(_ name: String, _ type: Function.Type) -> Function? {
            dlsym(library, name).map { unsafeBitCast($0, to: type) }
        }
        guard let connection = find("SLSMainConnectionID", Connection.self), let create = find("SLSSpaceCreate", Create.self),
              let level = find("SLSSpaceSetAbsoluteLevel", Level.self), let show = find("SLSShowSpaces", Show.self),
              let add = find("SLSSpaceAddWindowsAndRemoveFromSpaces", Add.self) else { return nil }
        let id = connection(), space = create(id, 1, 0)
        guard space != 0 else { return nil }
        _ = level(id, space, 400)       // juste au-dessus de l'écran verrouillé
        _ = show(id, [space] as CFArray)
        return { _ = add(id, space, [$0.windowNumber] as CFArray, 7) }
    }()

    static var isAvailable: Bool { place != nil }
    static func add(_ window: NSWindow) { place?(window) }
}

@MainActor
final class LockScreenStore: ObservableObject {
    static var isInUse: Bool {
        let defaults = UserDefaults.standard
        return defaults.object(forKey: "lockMusic") as? Bool ?? true || defaults.bool(forKey: "lockWeather")
    }

    @Published var showsMusic = UserDefaults.standard.object(forKey: "lockMusic") as? Bool ?? true {
        didSet { UserDefaults.standard.set(showsMusic, forKey: "lockMusic") }
    }
    @Published var showsWeather = UserDefaults.standard.bool(forKey: "lockWeather") {
        didSet { UserDefaults.standard.set(showsWeather, forKey: "lockWeather") }
    }
    var isAvailable: Bool { LockSpace.isAvailable }

    private var panel: OverlayPanel?
    private var content: (() -> AnyView)?

    func start(content: @escaping () -> AnyView) {
        self.content = content
        let center = DistributedNotificationCenter.default()
        center.addObserver(forName: Notification.Name("com.apple.screenIsLocked"), object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.show() }
        }
        center.addObserver(forName: Notification.Name("com.apple.screenIsUnlocked"), object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.hide() }
        }
    }

    private func show() {
        guard panel == nil, showsMusic || showsWeather, isAvailable, let content, let screen = NSScreen.screens.first else { return }
        // Sous l'heure, bien au-dessus du mot de passe.
        let size = CGSize(width: 460, height: 260)
        let frame = CGRect(x: screen.frame.midX - size.width / 2, y: screen.frame.minY + screen.frame.height * 0.52 - size.height / 2,
                           width: size.width, height: size.height)
        let view = OverlayView(rootView: content())
        view.sizingOptions = []
        let panel = OverlayPanel(content: view, frame: frame, level: .statusBar, title: L("Écran verrouillé"))
        panel.alphaValue = 0
        panel.orderFrontRegardless()
        LockSpace.add(panel)
        NSAnimationContext.runAnimationGroup { $0.duration = 0.5; panel.animator().alphaValue = 1 }
        self.panel = panel
    }

    private func hide() {
        panel?.close()
        panel = nil
    }
}

/// La carte de l'écran verrouillé : la musique, puis la météo si elle est choisie.
struct LockCard: View {
    @EnvironmentObject private var lock: LockScreenStore
    @EnvironmentObject private var music: MusicService
    @EnvironmentObject private var weather: WeatherService
    @Environment(\.palette) private var palette

    var body: some View {
        let tint = music.tones.first ?? palette.accent
        VStack(spacing: 12) {
            if lock.showsMusic && music.track != nil {
                HStack(spacing: 16) {
                    ArtworkView().frame(width: 104, height: 104).clipShape(.rect(cornerRadius: 18))
                    VStack(alignment: .leading, spacing: 6) {
                        TrackTitles()
                        TrackScrubber(showsTimes: false)
                        MusicButtons()
                    }
                }
                .padding(16)
                .background { GlassCard(tint: tint) }
                .environment(\.palette, Palette(accent: tint, second: tint, third: tint))
            }
            if lock.showsWeather && weather.forecast != nil {
                HStack {
                    Text(weather.city?.name ?? "").font(.headline)
                    Spacer()
                    WeatherGlance(size: 22)
                }
                .padding(.horizontal, 20).padding(.vertical, 12)
                .background { GlassCard(tint: palette.accent) }
            }
        }
        .foregroundStyle(.white)
        .padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .environment(\.colorScheme, .dark)
        .onAppear { music.activate(); weather.activate() }
    }
}

private struct GlassCard: View {
    let tint: Color
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 32, style: .continuous)
        shape.fill(LinearGradient(colors: [tint.mix(with: .black, by: 0.45).opacity(0.78), Color.black.opacity(0.6)],
                                  startPoint: .topLeading, endPoint: .bottomTrailing))
            .glassEffect(.clear, in: shape)
            .overlay {
                shape.strokeBorder(LinearGradient(colors: [.white.opacity(0.6), .white.opacity(0.1), .white.opacity(0.3)],
                                                  startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1.2)
            }
            .shadow(color: .black.opacity(0.3), radius: 12, y: 5)
    }
}
