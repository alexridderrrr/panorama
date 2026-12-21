import AppKit
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate {
    static weak var desktop: DesktopStore?

    /// Sans icône dans la barre des menus ni widget sur le bureau, fermer la fenêtre quitte l'app.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        UserDefaults.standard.object(forKey: "menuBar") as? Bool == false && !DesktopStore.isInUse
    }

    /// Ouvert par macOS au démarrage : seuls les widgets du bureau apparaissent, sans la fenêtre.
    func applicationDidFinishLaunching(_ notification: Notification) {
        let event = NSAppleEventManager.shared().currentAppleEvent
        let isLogin = event?.eventID == kAEOpenApplication
            && event?.paramDescriptor(forKeyword: keyAEPropData)?.enumCodeValue == keyAELaunchedAsLogInItem
        if isLogin && DesktopStore.isInUse { DispatchQueue.main.async { Self.mainWindow?.close() } }
    }

    /// Les widgets du bureau comptent comme des fenêtres visibles : on rouvre nous-mêmes la fenêtre.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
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
    let weather = WeatherService()
    let shortcuts = ShortcutsService()
    let tasks = TaskStore()
    let desktop = DesktopStore()

    init() {
        spotify = SpotifyAccount()
        music = MusicService(spotify: spotify)
        monitor.onSample = { [monitor, menuText] in menuText.update(monitor) }
        // Après le lancement, quand les écrans sont connus.
        DispatchQueue.main.async { [self] in
            AppDelegate.desktop = desktop
            desktop.start { [unowned self] in AnyView(DesktopTile(kind: $0).sharing(self)) }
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
    }
}

/// Diffuse les couleurs du thème.
private struct Themed: ViewModifier {
    @ObservedObject var theme: ThemeStore
    func body(content: Content) -> some View {
        content.environment(\.palette, theme.palette)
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
                Toggle("Afficher dans la barre des menus", isOn: $menuBar)
            }
        }
        MenuBarExtra(isInserted: $menuBar) {
            MenuBarPanel().sharing(model)
        } label: {
            MenuBarLabel(model: model.menuText)
        }
        .menuBarExtraStyle(.window)
    }
}
