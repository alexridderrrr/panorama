import AppKit
import SwiftUI

/// Ce qui occupe chaque écran : une fenêtre ordinaire, ou l'app en cours en plein écran.
/// Ne lit que la place des fenêtres, jamais leur titre ni leur contenu.
@MainActor
final class ScreenWatcher {
    struct State: Equatable { var covered: Set<String> = [], full: Set<String> = [] }

    private(set) var state = State()
    private var listeners: [(State) -> Void] = []
    private var timer: Timer?

    func start(_ listener: @escaping (State) -> Void) {
        listeners.append(listener)
        guard timer == nil else { return listener(state) }
        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didActivateApplicationNotification, NSWorkspace.activeSpaceDidChangeNotification,
                     NSWorkspace.didHideApplicationNotification, NSWorkspace.didUnhideApplicationNotification,
                     NSWorkspace.didTerminateApplicationNotification] {
            center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.read()
                    // La fenêtre arrive parfois un instant après l'annonce.
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { self?.read() }
                }
            }
        }
        let timer = Timer(timeInterval: 0.8, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.read() } }
        timer.tolerance = 0.2
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        read()
        listener(state)
    }

    private func read() {
        let next = Self.look()
        guard next != state else { return }
        state = next
        for listener in listeners { listener(next) }
    }

    private static func look() -> State {
        let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[CFString: Any]] ?? []
        let top = NSScreen.screens.first?.frame.maxY ?? 0
        let front = NSWorkspace.shared.frontmostApplication?.processIdentifier
        let frames = windows.compactMap { window -> (frame: CGRect, isFront: Bool)? in
            guard window[kCGWindowLayer] as? Int == 0, (window[kCGWindowAlpha] as? Double ?? 1) > 0.05,
                  let bounds = window[kCGWindowBounds], let frame = CGRect(dictionaryRepresentation: bounds as! CFDictionary)
            else { return nil }
            // Le système compte depuis le haut, AppKit depuis le bas.
            return (CGRect(x: frame.minX, y: top - frame.maxY, width: frame.width, height: frame.height),
                    window[kCGWindowOwnerPID] as? Int32 == front)
        }
        var state = State()
        for screen in NSScreen.screens {
            let area = screen.frame.width * screen.frame.height
            for (frame, isFront) in frames {
                let shared = frame.intersection(screen.frame)
                guard !shared.isNull else { continue }
                // Une petite fenêtre, comme la calculatrice, laisse le bureau visible.
                if shared.width * shared.height > area * 0.06 { state.covered.insert(screen.key) }
                // Avec une encoche, le plein écran s'arrête juste dessous.
                // Un second écran n'a pas toujours de barre des menus : une fenêtre simplement agrandie y ressemble à un jeu,
                // d'où la condition sur l'app en cours.
                if isFront, shared.width >= screen.frame.width - 1, shared.height >= screen.frame.height - screen.safeAreaInsets.top - 1 {
                    state.full.insert(screen.key)
                }
            }
        }
        return state
    }
}

// MARK: - Fenêtre flottante

/// Fenêtre sans bord que l'îlot, la veille et l'écran verrouillé partagent. Elle ne prend jamais la main sur l'app en cours.
class OverlayPanel: NSPanel {
    init(content: NSView, frame: CGRect, level: NSWindow.Level, title: String) {
        super.init(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        self.level = level
        collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        isExcludedFromWindowsMenu = true
        becomesKeyOnlyIfNeeded = true
        animationBehavior = .none
        self.title = title
        contentView = content
    }
    override var canBecomeKey: Bool { true }
    /// macOS repousse sinon toute fenêtre sous la barre des menus.
    override func constrainFrameRect(_ frame: NSRect, to screen: NSScreen?) -> NSRect { frame }
}

/// Le premier clic agit tout de suite, et les mouvements de la souris sont signalés même en arrière-plan.
final class OverlayView: NSHostingView<AnyView> {
    var moved: () -> Void = {}
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        for area in trackingAreas where area.owner === self && area.userInfo?["overlay"] != nil { removeTrackingArea(area) }
        addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                       owner: self, userInfo: ["overlay": true]))
    }
    override func mouseMoved(with event: NSEvent) { super.mouseMoved(with: event); moved() }
    override func mouseExited(with event: NSEvent) { super.mouseExited(with: event); moved() }
}

/// Choix d'un écran, avec un choix automatique.
struct ScreenPicker: View {
    let automatic: String
    @Binding var selection: String

    var body: some View {
        Picker("Écran", selection: $selection) {
            Text(automatic).tag("")
            ForEach(NSScreen.screens, id: \.key) { Text($0.localizedName).tag($0.key) }
            // Un écran débranché reste choisi : il reprendra sa place.
            if !selection.isEmpty && !NSScreen.screens.contains(where: { $0.key == selection }) {
                Text("Écran débranché").tag(selection)
            }
        }
    }
}
