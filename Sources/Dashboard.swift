import AppKit
import SwiftUI

struct Dashboard: View {
    @EnvironmentObject private var store: LayoutStore
    @EnvironmentObject private var desktop: DesktopStore
    @Environment(\.openWindow) private var openWindow
    @AppStorage("floating") private var floating = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var width: CGFloat = 0
    @State private var position = ScrollPosition()
    @State private var isFullScreen = false

    private static let margin: CGFloat = 20, panel: CGFloat = 340

    var body: some View {
        let full = max(1, width - 2 * Self.margin)
        // En mode Personnaliser, la grille rétrécit d'un bloc : les tuiles gardent leur place exacte.
        let available = store.isEditing ? max(1, full - Self.panel) : full
        HStack(alignment: .top, spacing: 0) {
            ScrollView {
                Group {
                    if store.isEditing && store.area == .menuBar { MenuBarPreview() } else if store.isEditing && store.area == .desktop {
                        DesktopMap()
                    } else if width > 0 {
                        Board(width: full, scale: available / full)
                    }
                }
                .padding(.horizontal, Self.margin)
                .padding(.vertical, 12)
            }
            .scrollPosition($position)
            .scrollBounceBehavior(.basedOnSize)
            .scrollIndicators(.never)     // une barre toujours visible décalerait la grille
            if store.isEditing {
                Customizer()
                    .frame(width: Self.panel - 12)
                    .padding(.trailing, 12).padding(.vertical, 12)
                    .transition(.move(edge: .trailing).combined(with: .opacity))
            }
        }
        .safeAreaBar(edge: .top, spacing: 0) { HeaderBar(floating: $floating, isFullScreen: isFullScreen) }
        .ignoresSafeArea(.container, edges: .top)
        .frame(minWidth: 640, minHeight: 480)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .animation(reduceMotion ? nil : .smooth, value: store.isEditing)
        .background { Backdrop(hidesDesktop: isFullScreen).ignoresSafeArea() }
        .background(WindowSetup(floating: floating, isFullScreen: $isFullScreen))
        .containerBackground(.clear, for: .window)
        .onChange(of: store.revealed) {
            guard let kind = store.revealed, let frame = BoardLayout(store.tiles, width: full).frames[kind] else { return }
            withAnimation(reduceMotion ? nil : .smooth) { position.scrollTo(y: max(0, frame.minY * available / full - 40)) }
            store.revealed = nil
        }
        .onAppear {
            desktop.openMain = {
                openWindow(id: "main")
                NSApp.activate()
            }
            // Sinon la note prend le clavier dès l'ouverture.
            DispatchQueue.main.async { NSApp.windows.first { $0.isMainWindow }?.makeFirstResponder(nil) }
        }
    }
}

enum Links {
    static func activityMonitor() {
        NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/Utilities/Activity Monitor.app"))
    }
    static func settings() {
        NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/System Settings.app"))
    }
    static func storage() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.settings.Storage") {
            NSWorkspace.shared.open(url)
        }
    }
}

// MARK: - En-tête

/// Une seule barre de verre, qui contient aussi les boutons de la fenêtre. Les tuiles défilent dessous.
struct HeaderBar: View {
    @EnvironmentObject private var monitor: Monitor
    @EnvironmentObject private var store: LayoutStore
    @Environment(\.palette) private var palette
    @Binding var floating: Bool
    var isFullScreen = false

    var body: some View {
        HStack(spacing: 12) {
            if !isFullScreen { Color.clear.frame(width: 66, height: 1) }     // place des boutons rouge, jaune et vert
            Image(nsImage: NSImage(named: NSImage.computerName) ?? NSImage())
                .resizable().scaledToFit().frame(width: 34, height: 34).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 0) {
                Text(monitor.machine.name).font(.system(size: 14, weight: .semibold))
                Text("\(monitor.machine.model) · \(monitor.machine.os) · allumé depuis \(Format.uptime(since: monitor.machine.boot))")
                    .font(.caption).foregroundStyle(Color.quiet)
            }
            .lineLimit(1)
            Spacer(minLength: 8)
            StatusBadges()
            HStack(spacing: 2) {
                BarButton(floating ? L("Ne plus garder au premier plan") : L("Garder au premier plan"),
                          symbol: floating ? "pin.fill" : "pin", isOn: floating) { floating.toggle() }
                Menu {
                    Button("Moniteur d’activité", systemImage: "waveform.path.ecg") { Links.activityMonitor() }
                    Button("Réglages du stockage", systemImage: "internaldrive") { Links.storage() }
                    Button("Réglages Système", systemImage: "gearshape") { Links.settings() }
                } label: {
                    Image(systemName: "arrow.up.forward.app").font(.system(size: 14)).frame(width: 32, height: 32)
                }
                .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
                .help("Ouvrir les outils de macOS").accessibilityLabel("Ouvrir les outils de macOS")
                if store.isEditing {
                    Button("Terminé") { store.isEditing = false }
                        .buttonStyle(.borderedProminent).buttonBorderShape(.capsule).tint(palette.accent)
                } else {
                    BarButton(L("Personnaliser"), symbol: "slider.horizontal.3") { store.customize(.window) }
                }
            }
        }
        .padding(.leading, 12).padding(.trailing, 8)
        .frame(height: 46)
        .contentShape(.capsule)
        .gesture(WindowDragGesture())
        .tileGlassBar()
        .padding(.horizontal, 8).padding(.top, 4).padding(.bottom, 2)
    }
}

private struct BarGlass: ViewModifier {
    @EnvironmentObject private var theme: ThemeStore
    func body(content: Content) -> some View {
        content.glassEffect(theme.style.clearGlass ? .clear : .regular, in: .capsule)
    }
}

extension View {
    fileprivate func tileGlassBar() -> some View { modifier(BarGlass()) }
}

struct BarButton: View {
    let title: String, symbol: String, isOn: Bool, action: () -> Void
    @Environment(\.palette) private var palette
    @State private var isHovering = false

    init(_ title: String, symbol: String, isOn: Bool = false, action: @escaping () -> Void) {
        self.title = title
        self.symbol = symbol
        self.isOn = isOn
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 14))
                .foregroundStyle(isOn ? AnyShapeStyle(palette.accent) : AnyShapeStyle(.primary))
                .frame(width: 32, height: 32)
                .background(.primary.opacity(isHovering ? 0.1 : 0), in: .circle)
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .onHover { isHovering = $0 }
        .help(title)
        .accessibilityLabel(title)
    }
}

struct StatusBadges: View {
    @EnvironmentObject private var monitor: Monitor

    var body: some View {
        if monitor.tick > 0 {
            ViewThatFits(in: .horizontal) {
                badges(withText: true)
                badges(withText: false)
            }
        }
    }

    private func badges(withText: Bool) -> some View {
        HStack(spacing: 14) {
            if monitor.alerts.isEmpty {
                badge(L("Tout va bien"), "checkmark.circle.fill", Palette.good, withText)
            }
            ForEach(monitor.alerts) { alert in
                badge(alert.text, alert.level == .critical ? "exclamationmark.octagon.fill" : "exclamationmark.triangle.fill",
                      alert.level == .critical ? Palette.critical : Palette.warning, withText)
            }
        }
    }

    private func badge(_ text: String, _ symbol: String, _ color: Color, _ withText: Bool) -> some View {
        HStack(spacing: 6) {
            Image(systemName: symbol).foregroundStyle(color)
            if withText { Text(text) }
        }
        .font(.callout.weight(.medium)).fixedSize()
        .help(text)
        .accessibilityElement(children: .ignore).accessibilityLabel(text)
    }
}

// MARK: - Grille

struct Board: View {
    @EnvironmentObject private var store: LayoutStore
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let width: CGFloat
    let scale: CGFloat
    @State private var drag: Drag?
    @State private var stretch: Stretch?

    private struct Drag {
        let kind: WidgetKind
        let grip: CGSize            // du coin de la tuile au pointeur
        var location: CGPoint
        var over: WidgetKind?       // évite les allers-retours entre deux tuiles de tailles différentes
        var onRight = false         // moitié de la tuile survolée où se trouve le pointeur
    }
    private struct Stretch { let kind: WidgetKind, start: CGSize }

    var body: some View {
        let layout = BoardLayout(store.tiles, width: width)
        // Pas de GlassEffectContainer : les tuiles se croisent sans fondre l'une dans l'autre.
        ZStack(alignment: .topLeading) {
            Color.clear
            ForEach(store.tiles) { tile in
                let frame = layout.frames[tile.kind] ?? .zero
                let origin = drag.flatMap { $0.kind == tile.kind ? $0 : nil }.map {
                    CGPoint(x: $0.location.x - $0.grip.width, y: $0.location.y - $0.grip.height)
                } ?? frame.origin
                BoardTile(tile: tile, columns: layout.columns, move: move(tile.kind, layout), stretch: stretch(tile.kind, layout))
                    .frame(width: frame.width, height: frame.height)
                    .offset(x: origin.x, y: origin.y)
                    .zIndex(drag?.kind == tile.kind || stretch?.kind == tile.kind ? 1 : 0)
                    .transition(.opacity)
            }
        }
        .frame(width: width, height: layout.height)
        .coordinateSpace(.named("board"))
        .scaleEffect(scale, anchor: .topLeading)
        .frame(width: width * scale, height: layout.height * scale, alignment: .topLeading)
        .overlay {
            if store.tiles.isEmpty {
                ContentUnavailableView("Votre Panorama est vide", systemImage: "square.grid.2x2",
                                       description: Text("Cliquez sur Personnaliser pour ajouter des widgets."))
                    .padding(.top, 260)
            }
        }
    }

    private func move(_ kind: WidgetKind, _ layout: BoardLayout) -> some Gesture {
        DragGesture(minimumDistance: 4, coordinateSpace: .named("board"))
            .onChanged { value in
                if drag == nil, let frame = layout.frames[kind] {
                    drag = Drag(kind: kind, grip: CGSize(width: value.startLocation.x - frame.minX,
                                                         height: value.startLocation.y - frame.minY),
                                location: value.location)
                }
                drag?.location = value.location
                let hit = BoardLayout(store.tiles, width: width).frames.first {
                    $0.key != kind && $0.value.contains(value.location)
                }
                let onRight = hit.map { value.location.x > $0.value.midX } ?? false
                let isNew = hit?.key != drag?.over, crossed = onRight != drag?.onRight
                drag?.over = hit?.key
                drag?.onRight = onRight
                guard let hit, isNew || crossed,
                      let source = store.tiles.firstIndex(where: { $0.kind == kind }),
                      let index = store.tiles.firstIndex(where: { $0.kind == hit.key }) else { return }
                // Sur une tuile plus large : moitié gauche = avant, moitié droite = après. Sinon, on prend sa place.
                let isWider = hit.value.width > (layout.frames[kind]?.width ?? 0) + 1
                if isWider ? (source < index) == onRight : isNew {
                    withAnimation(reduceMotion ? nil : .smooth) { store.move(kind, to: index) }
                }
            }
            .onEnded { _ in withAnimation(reduceMotion ? nil : .smooth) { drag = nil } }
    }

    private func stretch(_ kind: WidgetKind, _ layout: BoardLayout) -> some Gesture {
        DragGesture(minimumDistance: 2, coordinateSpace: .named("board"))
            .onChanged { value in
                if stretch == nil, let frame = layout.frames[kind] { stretch = Stretch(kind: kind, start: frame.size) }
                guard let start = stretch?.start else { return }
                let size = layout.size(for: CGSize(width: start.width + value.translation.width,
                                                   height: start.height + value.translation.height))
                withAnimation(reduceMotion ? nil : .smooth) { store.resize(kind, to: size) }
            }
            .onEnded { _ in stretch = nil }
    }
}

struct BoardTile<Move: Gesture, Resize: Gesture>: View {
    @EnvironmentObject private var store: LayoutStore
    @EnvironmentObject private var theme: ThemeStore
    @EnvironmentObject private var desktop: DesktopStore
    let tile: TileConfig
    let columns: Int
    let move: Move
    let stretch: Resize

    var body: some View {
        WidgetTile(kind: tile.kind)
            .environment(\.tileSize, TileSize(w: min(tile.size.w, columns), h: tile.size.h))
            .environment(\.palette, tile.tint?.palette ?? theme.palette)
            .environment(\.tileTint, tile.tint?.palette.accent)
            // Le verre seul ne reçoit pas les clics : sans cette forme, le menu ne s'ouvre que sur un texte ou un dessin.
            .contentShape(.rect(cornerRadius: 26))
            .allowsHitTesting(!store.isEditing)
            .overlay {
                if store.isEditing {
                    RoundedRectangle(cornerRadius: 26).strokeBorder(.primary.opacity(0.28), lineWidth: 1)
                        .contentShape(.rect(cornerRadius: 26))
                        .gesture(move)
                        .help("Faites glisser pour déplacer")
                }
            }
            .overlay(alignment: .topLeading) {
                if store.isEditing {
                    Button { animate { store.toggle(tile.kind) } } label: {
                        Image(systemName: "minus").font(.system(size: 12, weight: .bold)).foregroundStyle(.white)
                            .frame(width: 26, height: 26)
                            .background(Color(white: 0.42), in: .circle)
                            .overlay { Circle().strokeBorder(.white.opacity(0.35), lineWidth: 1) }
                            .contentShape(.circle)
                    }
                    .buttonStyle(.plain)
                    .offset(x: -7, y: -7)
                    .help("Retirer").accessibilityLabel("Retirer \(tile.kind.title)")
                }
            }
            .overlay(alignment: .bottomTrailing) {
                if store.isEditing && tile.kind.canResize {
                    ResizeHandle().gesture(stretch).help("Étirez pour changer la taille")
                        .accessibilityLabel("Changer la taille de \(tile.kind.title)")
                        .accessibilityAdjustableAction { direction in
                            let step = direction == .increment ? 1 : -1
                            animate { store.resize(tile.kind, to: TileSize(w: tile.size.w + step, h: tile.size.h)) }
                        }
                }
            }
            .contextMenu {
                if tile.kind.presets.count > 1 {
                    Picker("Taille", selection: Binding(get: { tile.size }, set: { size in animate { store.resize(tile.kind, to: size) } })) {
                        ForEach(tile.kind.presets, id: \.size) { Text($0.title).tag($0.size) }
                    }
                }
                Picker("Couleur", selection: Binding(get: { tile.tint }, set: { store.paint(tile.kind, $0) })) {
                    Text("Comme le thème").tag(Theme?.none)
                    ForEach(Theme.allCases) { Text($0.title).tag(Theme?.some($0)) }
                }
                Divider()
                Button(desktop.contains(tile.kind) ? "Retirer du bureau" : "Mettre sur le bureau", systemImage: "menubar.dock.rectangle") {
                    desktop.toggle(tile.kind, like: tile)
                }
                Button("Avancer", systemImage: "arrow.left") { animate { store.move(tile.kind, by: -1) } }
                Button("Reculer", systemImage: "arrow.right") { animate { store.move(tile.kind, by: 1) } }
                Button("Retirer", systemImage: "minus.circle") { animate { store.toggle(tile.kind) } }
                Divider()
                Button("Personnaliser…", systemImage: "slider.horizontal.3") { store.customize(.window) }
            }
    }

    private func animate(_ action: () -> Void) { withAnimation(.smooth, action) }
}

/// Poignée en arc qui épouse le coin de la tuile.
struct ResizeHandle: View {
    @State private var isHovering = false

    var body: some View {
        Path { path in
            path.addArc(center: CGPoint(x: 14, y: 14), radius: 21, startAngle: .degrees(8), endAngle: .degrees(82), clockwise: false)
        }
        .stroke(.primary.opacity(0.85), style: StrokeStyle(lineWidth: isHovering ? 7 : 5, lineCap: .round))
        .frame(width: 40, height: 40)
        .contentShape(Rectangle())
        .onHover { isHovering = $0 }
        .pointerStyle(.frameResize(position: .bottomTrailing))
    }
}

/// Aperçu fidèle du panneau pendant qu'on le compose.
struct MenuBarPreview: View {
    @EnvironmentObject private var monitor: Monitor
    @EnvironmentObject private var store: LayoutStore

    var body: some View {
        VStack(spacing: 12) {
            HStack { Text(monitor.machine.name).font(.headline); Spacer() }
            MenuBarContent(kinds: store.menu)
        }
        .padding(16)
        .frame(width: 340)
        .tileGlass()
        .frame(maxWidth: .infinity)
        .padding(.top, 16)
    }
}
