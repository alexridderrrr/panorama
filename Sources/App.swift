import AppKit
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate {
    static weak var desktop: DesktopStore?

    /// Sans icône dans la barre des menus ni widget sur le bureau, fermer la fenêtre quitte l'app.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        UserDefaults.standard.object(forKey: "menuBar") as? Bool == false && !Self.staysOpen
    }

    /// Le bureau, l'îlot et l'écran verrouillé vivent sans la fenêtre.
    @MainActor private static var staysOpen: Bool { DesktopStore.isInUse || IslandStore.isInUse || LockScreenStore.isInUse }

    /// Ouvert par macOS au démarrage : seuls les widgets du bureau apparaissent, sans la fenêtre.
    func applicationDidFinishLaunching(_ notification: Notification) {
        let event = NSAppleEventManager.shared().currentAppleEvent
        let isLogin = event?.eventID == kAEOpenApplication
            && event?.paramDescriptor(forKeyword: keyAEPropData)?.enumCodeValue == keyAELaunchedAsLogInItem
        if isLogin && Self.staysOpen { DispatchQueue.main.async { Self.mainWindow?.close() } }
        NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: nil, queue: .main) { note in
            guard let window = note.object as? NSWindow else { return }
            MainActor.assumeIsolated {
                guard window === Self.mainWindow else { return }
                // La fenêtre compte encore comme visible au moment de l'annonce.
                DispatchQueue.main.async { Self.updateDock() }
            }
        }
        NotificationCenter.default.addObserver(forName: NSWindow.didBecomeKeyNotification, object: nil, queue: .main) { note in
            guard let window = note.object as? NSWindow else { return }
            MainActor.assumeIsolated { if window === Self.mainWindow { Self.showInDock() } }
        }
    }

    /// Fenêtre fermée, Panorama continue sans icône dans le Dock. Il la garde si l'icône de la barre des menus
    /// est masquée : ce serait sinon difficile de le rouvrir.
    @MainActor static func updateDock() {
        let isShown = mainWindow.map { $0.isVisible || $0.isMiniaturized } ?? false
        let menuBar = UserDefaults.standard.object(forKey: "menuBar") as? Bool ?? true
        let policy: NSApplication.ActivationPolicy = isShown || !menuBar ? .regular : .accessory
        if NSApp.activationPolicy() != policy { NSApp.setActivationPolicy(policy) }
    }

    /// À appeler avant d'ouvrir la fenêtre, pour que les menus de l'app reviennent avec elle.
    @MainActor static func showInDock() {
        if NSApp.activationPolicy() != .regular { NSApp.setActivationPolicy(.regular) }
    }

    /// Les widgets du bureau comptent comme des fenêtres visibles : on rouvre nous-mêmes la fenêtre.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        Self.showInDock()
        guard hasVisibleWindows, Self.mainWindow?.isVisible != true, let desktop = Self.desktop else { return true }
        desktop.openMain()
        return false
    }

    private static var mainWindow: NSWindow? { NSApp.windows.first { $0.identifier?.rawValue.hasPrefix("main") == true } }
}

/// Tous les objets partagés entre la fenêtre et la barre des menus.
@MainActor
final class AppModel: ObservableObject {
    let monitor = Monitor()
    let store = LayoutStore()
    let sound = SoundController()
    let awake = AwakeController()
    let timer = TimerController()
    let menuText = MenuBarText()
    let theme = ThemeStore()
    let spotify: SpotifyAccount
    let music: MusicService
    let media: MediaService
    let weather = WeatherService()
    let shortcuts = ShortcutsService()
    let tasks = TaskStore()
    let desktop = DesktopStore()
    let island = IslandStore()
    let standby = StandbyStore()
    let lock = LockScreenStore()
    private let watcher = ScreenWatcher()

    init() {
        spotify = SpotifyAccount()
        music = MusicService(spotify: spotify)
        media = MediaService(music: music)
        monitor.onSample = { [monitor, menuText, island] in
            menuText.update(monitor)
            island.follow(monitor.now.battery)
        }
        // Après le lancement, quand les écrans sont connus.
        DispatchQueue.main.async { [self] in
            AppDelegate.desktop = desktop
            desktop.start { [unowned self] in AnyView(DesktopTile(kind: $0).sharing(self)) }
            island.start(watcher) { [unowned self] in AnyView(IslandOverlay().vivid().sharing(self)) }
            standby.start(watcher) { [unowned self] in AnyView(StandbyOverlay().vivid().sharing(self)) }
            lock.start { [unowned self] in AnyView(LockCard().vivid().sharing(self)) }
        }
    }
}

extension View {
    func sharing(_ model: AppModel) -> some View {
        modifier(Themed(theme: model.theme))
            .environmentObject(model.monitor).environmentObject(model.store).environmentObject(model.sound)
            .environmentObject(model.awake).environmentObject(model.timer).environmentObject(model.theme)
            .environmentObject(model.music).environmentObject(model.spotify).environmentObject(model.weather)
            .environmentObject(model.shortcuts).environmentObject(model.tasks).environmentObject(model.desktop)
            .environmentObject(model.island).environmentObject(model.standby).environmentObject(model.lock)
            .environmentObject(model.media)
    }
}

/// Diffuse les couleurs du thème.
private struct Themed: ViewModifier {
    @ObservedObject var theme: ThemeStore
    func body(content: Content) -> some View {
        content.environment(\.palette, theme.palette).environment(\.isCalm, !theme.style.isDetailed)
    }
}

@main
struct PanoramaApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @StateObject private var model = AppModel()
    @AppStorage("menuBar") private var menuBar = true
    @AppStorage("menuText") private var menuText = MenuText.none

    var body: some Scene {
        Window("Panorama", id: "main") {
            Dashboard().sharing(model)
                .onChange(of: menuText) { model.menuText.update(model.monitor) }
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1440, height: 800)
        .commands {
            CommandGroup(after: .toolbar) {
                Button("Personnaliser…") { model.store.customize(.window) }.keyboardShortcut("e")
                Button("Mettre en veille") { model.standby.show() }.keyboardShortcut("s", modifiers: [.command, .shift])
                Toggle("Afficher dans la barre des menus", isOn: $menuBar)
            }
        }
        MenuBarExtra(isInserted: $menuBar) {
            MenuBarPanel().sharing(model)
        } label: {
            MenuBarLabel(model: model.menuText)
        }
        .menuBarExtraStyle(.window)
        .onChange(of: menuBar) { AppDelegate.updateDock() }
    }
}
