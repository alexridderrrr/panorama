import AppKit
import ServiceManagement
import SwiftUI

/// Un widget posé sur le bureau. Sa position part du coin haut gauche de la zone libre de son écran.
struct DesktopItem: Codable, Identifiable, Equatable {
    var tile: TileConfig
    var screen: String
    var x: Double, y: Double
    var id: WidgetKind { tile.kind }
}

/// Les widgets du bureau : leur liste, leur place, et la petite fenêtre de chacun.
@MainActor
final class DesktopStore: ObservableObject {
    static let cell: CGFloat = 220, gap: CGFloat = 14
    /// Marge autour du verre, pour son ombre.
    static let halo: CGFloat = 12

    @Published private(set) var items: [DesktopItem] {
        didSet { save(); sync() }
    }
    @Published var isLocked: Bool { didSet { UserDefaults.standard.set(isLocked, forKey: "desktopLocked") } }
    @Published var isCompact: Bool {
        didSet {
            guard isCompact != oldValue else { return }
            UserDefaults.standard.set(isCompact, forKey: "desktopCompact")
            // La disposition garde sa forme quand les widgets changent d'échelle.
            let ratio = scale / Self.scale(oldValue)
            items = items.map { item in
                var item = item
                item.x *= ratio
                item.y *= ratio
                return item
            }
        }
    }
    /// Change quand on branche ou débranche un écran.
    @Published private(set) var screensVersion = 0
    /// Ouvre la fenêtre principale ; fourni par celle-ci.
    var openMain: () -> Void = {}

    private var panels: [WidgetKind: DesktopPanel] = [:]
    private var content: ((WidgetKind) -> AnyView)?

    init() {
        let defaults = UserDefaults.standard
        items = defaults.data(forKey: "desktop").flatMap { try? JSONDecoder().decode([DesktopItem].self, from: $0) } ?? []
        isLocked = defaults.bool(forKey: "desktopLocked")
        isCompact = defaults.object(forKey: "desktopCompact") as? Bool ?? true
    }

    /// Des widgets sont-ils sur le bureau ? Dans ce cas, fermer la fenêtre ne quitte pas l'app.
    static var isInUse: Bool { (UserDefaults.standard.data(forKey: "desktop")?.count ?? 0) > 2 }

    func start(content: @escaping (WidgetKind) -> AnyView) {
        self.content = content
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification,
                                               object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.screensVersion += 1
                self?.sync()
            }
        }
        sync()
    }

    // MARK: Liste

    func item(_ kind: WidgetKind) -> DesktopItem? { items.first { $0.tile.kind == kind } }
    func contains(_ kind: WidgetKind) -> Bool { item(kind) != nil }

    func toggle(_ kind: WidgetKind, like tile: TileConfig? = nil) {
        if contains(kind) { items.removeAll { $0.tile.kind == kind } } else {
            add(tile ?? TileConfig(kind))
        }
    }

    func resize(_ kind: WidgetKind, to size: TileSize) {
        update(kind) { $0.tile.size = kind.clamp(size) }
    }

    func paint(_ kind: WidgetKind, _ tint: Theme?) { update(kind) { $0.tile.tint = tint } }

    private func update(_ kind: WidgetKind, _ change: (inout DesktopItem) -> Void) {
        guard let index = items.firstIndex(where: { $0.tile.kind == kind }) else { return }
        var item = items[index]
        change(&item)
        if item != items[index] { items[index] = item }
    }

    /// Première place libre, de haut en bas depuis la gauche : les icônes du bureau sont rangées à droite.
    private func add(_ tile: TileConfig) {
        let screen = NSApp.mainWindow?.screen ?? NSScreen.screens.first
        guard let screen else { return }
        let size = size(of: tile), step = (Self.cell + Self.gap) * scale, area = area(of: screen)
        let taken = (items.filter { self.screen(of: $0) == screen }.map(frame) + Self.otherWidgets()).map { $0.insetBy(dx: -4, dy: -4) }
        var item = DesktopItem(tile: tile, screen: screen.key, x: 0, y: 0)
        search: for x in stride(from: 0, through: max(0, area.width - size.width), by: step) {
            for y in stride(from: 0, through: max(0, area.height - size.height), by: step) {
                (item.x, item.y) = (x, y)
                if !taken.contains(where: { $0.intersects(frame(of: item)) }) { break search }
                (item.x, item.y) = (0, 0)
            }
        }
        items.append(item)
    }

    /// Les widgets d'Apple déjà posés sur le bureau, pour ne pas les recouvrir.
    private static func otherWidgets() -> [CGRect] {
        let icons = Int(CGWindowLevelForKey(.desktopIconWindow)), top = NSScreen.screens.first?.frame.maxY ?? 0
        let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[CFString: Any]] ?? []
        return windows.compactMap { window in
            guard let layer = window[kCGWindowLayer] as? Int, layer > icons, layer < icons + 10,
                  window[kCGWindowOwnerPID] as? Int32 != ProcessInfo.processInfo.processIdentifier,
                  let bounds = window[kCGWindowBounds], let frame = CGRect(dictionaryRepresentation: bounds as! CFDictionary),
                  frame.width > 100, frame.width < 1000, frame.height > 100 else { return nil }
            // Le système compte depuis le haut, AppKit depuis le bas.
            return CGRect(x: frame.minX, y: top - frame.maxY, width: frame.width, height: frame.height)
        }
    }

    // MARK: Géométrie (repère d'AppKit : l'axe vertical monte)

    var scale: CGFloat { Self.scale(isCompact) }
    /// En taille compacte, un carré occupe 180 points, comme les widgets d'Apple.
    private static func scale(_ compact: Bool) -> CGFloat { compact ? 180 / (cell + gap) : 1 }

    func baseSize(of tile: TileConfig) -> CGSize {
        CGSize(width: CGFloat(tile.size.w) * (Self.cell + Self.gap) - Self.gap,
               height: CGFloat(tile.size.h) * (Self.cell + Self.gap) - Self.gap)
    }
    private func size(of tile: TileConfig) -> CGSize {
        let base = baseSize(of: tile)
        return CGSize(width: base.width * scale, height: base.height * scale)
    }
    private func area(of screen: NSScreen) -> CGRect { screen.visibleFrame.insetBy(dx: Self.gap, dy: Self.gap) }

    /// L'écran du widget, ou l'écran principal tant que le sien est débranché.
    private func screen(of item: DesktopItem) -> NSScreen? {
        NSScreen.screens.first { $0.key == item.screen } ?? NSScreen.screens.first
    }

    func frame(of item: DesktopItem) -> CGRect {
        let size = size(of: item.tile)
        guard let screen = screen(of: item) else { return CGRect(origin: .zero, size: size) }
        let area = area(of: screen)
        let left = min(max(area.minX + item.x, area.minX), max(area.minX, area.maxX - size.width))
        let top = max(min(area.maxY - item.y, area.maxY), min(area.maxY, area.minY + size.height))
        return CGRect(x: left, y: top - size.height, width: size.width, height: size.height)
    }

    /// Pose le widget près d'un point, aligné sur une grille fine pour que les bords tombent juste.
    func place(_ kind: WidgetKind, at origin: CGPoint) {
        guard let item = item(kind) else { return }
        let size = size(of: item.tile)
        let center = CGPoint(x: origin.x + size.width / 2, y: origin.y + size.height / 2)
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(center) }) ?? screen(of: item) else { return }
        let area = area(of: screen), step = (Self.cell + Self.gap) * scale / 4
        func snap(_ value: CGFloat, _ limit: CGFloat) -> CGFloat {
            // Près du bord opposé, on s'aligne sur ce bord.
            value > limit - step / 2 ? max(0, limit) : max(0, (value / step).rounded() * step)
        }
        update(kind) {
            $0.screen = screen.key
            $0.x = snap(origin.x - area.minX, area.width - size.width)
            $0.y = snap(area.maxY - origin.y - size.height, area.height - size.height)
        }
        // Même place qu'avant : la fenêtre doit quand même y revenir.
        sync(animated: true)
    }

    // MARK: Fenêtres

    /// Déplace la fenêtre pendant un geste, sans rien enregistrer.
    func drag(_ kind: WidgetKind, to origin: CGPoint) {
        panels[kind]?.setFrameOrigin(CGPoint(x: origin.x - Self.halo, y: origin.y - Self.halo))
    }

    private func sync(animated: Bool = false) {
        guard let content else { return }
        for (kind, panel) in panels where !contains(kind) {
            panel.close()
            panels[kind] = nil
        }
        for item in items {
            let frame = frame(of: item).insetBy(dx: -Self.halo, dy: -Self.halo)
            if let panel = panels[item.id] {
                if panel.frame != frame { panel.setFrame(frame, display: true, animate: animated) }
            } else {
                let panel = DesktopPanel(content: content(item.id), frame: frame, title: item.id.title)
                panels[item.id] = panel
                panel.orderFront(nil)
            }
        }
    }

    private func save() { UserDefaults.standard.set(try? JSONEncoder().encode(items), forKey: "desktop") }
}

extension NSScreen {
    /// Identifiant stable d'un écran, même après un redémarrage.
    var key: String {
        let number = deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID ?? 0
        guard let uuid = CGDisplayCreateUUIDFromDisplayID(number)?.takeRetainedValue() else { return "\(number)" }
        return CFUUIDCreateString(nil, uuid) as String
    }
}

/// Fenêtre sans bord, posée sur le fond d'écran, derrière toutes les autres.
private final class DesktopPanel: NSPanel {
    init(content: AnyView, frame: CGRect, title: String) {
        super.init(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) + 1)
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
        let host = FirstClickView(rootView: content)
        host.sizingOptions = []
        contentView = host
    }

    // Une fenêtre sans bord refuse le clavier par défaut ; Note et Tâches en ont besoin.
    override var canBecomeKey: Bool { true }
}

/// Le premier clic agit tout de suite, même si une autre app est active.
private final class FirstClickView: NSHostingView<AnyView> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

// MARK: - Widget du bureau

struct DesktopTile: View {
    @EnvironmentObject private var desktop: DesktopStore
    @EnvironmentObject private var store: LayoutStore
    @EnvironmentObject private var theme: ThemeStore
    let kind: WidgetKind
    @State private var isHovering = false
    @State private var grip: CGSize?                                // du coin du widget au pointeur
    @State private var stretch: (mouse: CGPoint, size: CGSize)?     // au début de l'étirement

    var body: some View {
        if let item = desktop.item(kind) {
            let size = desktop.baseSize(of: item.tile), scale = desktop.scale
            WidgetTile(kind: kind)
                .environment(\.tileSize, item.tile.size)
                .environment(\.palette, item.tile.tint?.palette ?? theme.palette)
                .environment(\.tileTint, item.tile.tint?.palette.accent)
                .frame(width: size.width, height: size.height)
                .background { DesktopGlass(palette: item.tile.tint?.palette ?? theme.palette, isClear: theme.style.clearGlass) }
                .overlay { GlassRim() }
                .contentShape(.rect(cornerRadius: 26))
                .gesture(move(item), isEnabled: !desktop.isLocked)
                .overlay(alignment: .bottomTrailing) {
                    if !desktop.isLocked && kind.canResize {
                        // Toujours présente, même invisible : la retirer quand la souris sort du widget couperait le geste.
                        ResizeHandle().opacity(isHovering || stretch != nil ? 1 : 0.01)
                            .gesture(resize(item)).help("Étirez pour changer la taille")
                    }
                }
                .contextMenu { menu(item) }
                .scaleEffect(scale, anchor: .topLeading)
                .frame(width: size.width * scale, height: size.height * scale, alignment: .topLeading)
                .onHover { isHovering = $0 }
                .padding(DesktopStore.halo)
        }
    }

    // La fenêtre bouge sous le pointeur : on suit la souris à l'écran, pas dans la fenêtre.
    private func move(_ item: DesktopItem) -> some Gesture {
        DragGesture(minimumDistance: 4)
            .onChanged { value in
                let mouse = NSEvent.mouseLocation
                if grip == nil {
                    let frame = desktop.frame(of: item)
                    grip = CGSize(width: mouse.x - frame.minX, height: mouse.y - frame.minY)
                }
                if let grip { desktop.drag(kind, to: CGPoint(x: mouse.x - grip.width, y: mouse.y - grip.height)) }
            }
            .onEnded { _ in
                let mouse = NSEvent.mouseLocation
                if let grip { desktop.place(kind, at: CGPoint(x: mouse.x - grip.width, y: mouse.y - grip.height)) }
                grip = nil
            }
    }

    private func resize(_ item: DesktopItem) -> some Gesture {
        DragGesture(minimumDistance: 2)
            .onChanged { _ in
                let mouse = NSEvent.mouseLocation
                if stretch == nil { stretch = (mouse, desktop.frame(of: item).size) }
                guard let stretch else { return }
                let step = (DesktopStore.cell + DesktopStore.gap) * desktop.scale
                desktop.resize(kind, to: TileSize(w: Int(((stretch.size.width + mouse.x - stretch.mouse.x) / step).rounded()),
                                                  h: Int(((stretch.size.height + stretch.mouse.y - mouse.y) / step).rounded())))
            }
            .onEnded { _ in stretch = nil }
    }

    @ViewBuilder
    private func menu(_ item: DesktopItem) -> some View {
        if kind.presets.count > 1 {
            Picker("Taille", selection: Binding(get: { item.tile.size }, set: { desktop.resize(kind, to: $0) })) {
                ForEach(kind.presets, id: \.size) { Text($0.title).tag($0.size) }
            }
        }
        Picker("Couleur", selection: Binding(get: { item.tile.tint }, set: { desktop.paint(kind, $0) })) {
            Text("Comme le thème").tag(Theme?.none)
            ForEach(Theme.allCases) { Text($0.title).tag(Theme?.some($0)) }
        }
        Toggle("Verrouiller les positions", isOn: $desktop.isLocked)
        Divider()
        Button("Retirer du bureau", systemImage: "minus.circle") { desktop.toggle(kind) }
        Button("Gérer le bureau…", systemImage: "slider.horizontal.3") {
            store.customize(.desktop)
            desktop.openMain()
        }
    }
}

/// Teinte du verre sur le bureau : les couleurs du thème, et assez de fond pour que le texte reste lisible
/// devant n'importe quelle image. Sans elle, le verre devient gris sur un fond d'écran neutre.
private struct DesktopGlass: View {
    @Environment(\.colorScheme) private var scheme
    let palette: Palette, isClear: Bool

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 26), dark = scheme == .dark
        ZStack {
            shape.fill((dark ? Color(hex: 0x0A0D14) : .white).opacity(isClear ? 0.42 : 0.66))
            shape.fill(LinearGradient(colors: [palette.accent.opacity(dark ? 0.5 : 0.3), palette.accent.opacity(dark ? 0.22 : 0.12),
                                               palette.third.opacity(dark ? 0.36 : 0.22)],
                                      startPoint: .topLeading, endPoint: .bottomTrailing))
        }
    }
}

/// Reflet du bord : macOS ne le dessine pas sur une fenêtre en arrière-plan.
struct GlassRim: View {
    var body: some View {
        RoundedRectangle(cornerRadius: 26)
            .strokeBorder(LinearGradient(colors: [.white.opacity(0.6), .white.opacity(0.12), .white.opacity(0.08), .white.opacity(0.36)],
                                         startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1.2)
            .allowsHitTesting(false)
    }
}

// MARK: - Plan du bureau

/// Plan des écrans, où l'on range les widgets même quand des fenêtres cachent le bureau.
struct DesktopMap: View {
    @EnvironmentObject private var desktop: DesktopStore
    @EnvironmentObject private var theme: ThemeStore
    @State private var drag: (kind: WidgetKind, offset: CGSize)?

    var body: some View {
        let bounds = NSScreen.screens.reduce(CGRect.null) { $0.union($1.frame) }
        VStack(alignment: .leading, spacing: 14) {
            GeometryReader { space in
                let scale = bounds.isNull ? 1 : min(space.size.width / bounds.width, space.size.height / bounds.height)
                ZStack(alignment: .topLeading) {
                    Color.clear
                    ForEach(NSScreen.screens, id: \.key) { screen in
                        let frame = local(screen.frame, bounds, scale).insetBy(dx: 3, dy: 3)
                        RoundedRectangle(cornerRadius: 14)
                            .fill(LinearGradient(colors: [theme.palette.accent.opacity(0.35), theme.palette.third.opacity(0.25)],
                                                 startPoint: .topLeading, endPoint: .bottomTrailing))
                            .strokeBorder(.primary.opacity(0.3), lineWidth: 1)
                            .overlay(alignment: .bottom) { Text(screen.localizedName).font(.caption).foregroundStyle(Color.quiet).padding(6) }
                            .frame(width: frame.width, height: frame.height).offset(x: frame.minX, y: frame.minY)
                    }
                    ForEach(desktop.items) { item in
                        let real = desktop.frame(of: item), frame = local(real, bounds, scale)
                        let offset = drag?.kind == item.id ? drag?.offset ?? .zero : .zero
                        block(item, frame)
                            .offset(x: frame.minX + offset.width, y: frame.minY + offset.height)
                            .gesture(DragGesture(minimumDistance: 2, coordinateSpace: .global)
                                .onChanged { drag = (item.id, $0.translation) }
                                .onEnded {
                                    desktop.place(item.id, at: CGPoint(x: real.minX + $0.translation.width / scale,
                                                                       y: real.minY - $0.translation.height / scale))
                                    drag = nil
                                })
                    }
                }
            }
            .aspectRatio(bounds.isNull ? 1.6 : bounds.width / bounds.height, contentMode: .fit)
            .id(desktop.screensVersion)
            Text(desktop.items.isEmpty ? "Ajoutez un widget à droite : il apparaît aussitôt sur votre bureau."
                 : "Faites glisser un widget ici, ou directement sur le bureau.")
                .font(.callout).foregroundStyle(Color.quiet)
        }
        .padding(16).tileGlass()
    }

    /// Du repère des écrans à celui du plan.
    private func local(_ frame: CGRect, _ bounds: CGRect, _ scale: CGFloat) -> CGRect {
        CGRect(x: (frame.minX - bounds.minX) * scale, y: (bounds.maxY - frame.maxY) * scale,
               width: frame.width * scale, height: frame.height * scale)
    }

    private func block(_ item: DesktopItem, _ frame: CGRect) -> some View {
        RoundedRectangle(cornerRadius: 26 * frame.height / max(desktop.baseSize(of: item.tile).height, 1))
            .fill((item.tile.tint?.palette ?? theme.palette).accent.opacity(0.75))
            .overlay {
                Image(systemName: item.id.symbol).font(.system(size: min(frame.width, frame.height) * 0.36)).foregroundStyle((item.tile.tint?.palette ?? theme.palette).onAccent)
            }
            .frame(width: frame.width, height: frame.height)
            .help(item.id.title).accessibilityLabel(item.id.title)
    }
}

// MARK: - Ouverture au démarrage

struct LoginToggle: View {
    @State private var status = SMAppService.mainApp.status
    @State private var failed = false

    var body: some View {
        Toggle("Ouvrir au démarrage du Mac", isOn: Binding(get: { status == .enabled }, set: { on in
            do {
                if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
                failed = false
            } catch { failed = true }
            status = SMAppService.mainApp.status
        }))
        if status == .requiresApproval {
            Button("Autoriser dans les Réglages…") { SMAppService.openSystemSettingsLoginItems() }
        } else if failed {
            Text("macOS a refusé. Ajoutez Panorama dans Réglages Système > Général > Ouverture.")
                .font(.callout).foregroundStyle(Color.quiet).fixedSize(horizontal: false, vertical: true)
        }
    }
}
