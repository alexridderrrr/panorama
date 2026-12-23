import SwiftUI

/// Panneau latéral du mode Personnaliser.
struct Customizer: View {
    @EnvironmentObject private var store: LayoutStore
    @EnvironmentObject private var desktop: DesktopStore
    @State private var confirmsReset = false

    var body: some View {
        VStack(spacing: 0) {
            AreaTabs(area: $store.area).padding(.horizontal, 12).padding(.top, 12).padding(.bottom, 8)

            switch store.area {
            case .style: StyleEditor()
            case .window: WidgetGallery()
            case .island: IslandEditor()
            case .standby: StandbyEditor()
            case .menuBar: MenuEditor()
            case .desktop:
                List { desktopSections }
                .listStyle(.sidebar)
                .scrollContentBackground(.hidden)
                .scrollIndicators(.never)
            }
            if store.area == .window || store.area == .menuBar {
                Button("Rétablir la disposition d’origine") { confirmsReset = true }
                    .buttonStyle(.borderless)
                    .padding(12)
                    .confirmationDialog("Rétablir la disposition d’origine ?", isPresented: $confirmsReset) {
                        Button("Rétablir", role: .destructive) { withAnimation(.smooth) { store.reset() } }
                    } message: {
                        Text("Vos widgets reviennent à leur place de départ. Vos notes et réglages sont conservés.")
                    }
            }
        }
        .tileGlass()
        .clipShape(.rect(cornerRadius: 26))
    }

    @ViewBuilder
    private var desktopSections: some View {
        Section("Réglages") {
            LoginToggle()
            Toggle("Verrouiller les positions", isOn: $desktop.isLocked)
            Picker("Taille", selection: $desktop.isCompact) {
                Text("Compacte").tag(true)
                Text("Normale").tag(false)
            }
        }
        if !desktop.items.isEmpty {
            Section("Sur le bureau") {
                ForEach(desktop.items) { item in WidgetRow(kind: item.id, isOn: true) { desktop.toggle(item.id) } }
            }
        }
        Section("Ajouter") {
            ForEach(WidgetKind.available.filter { !desktop.contains($0) }) { kind in
                WidgetRow(kind: kind, isOn: false) { desktop.toggle(kind) }
            }
        }
    }
}

// MARK: - Onglets

private struct AreaTabs: View {
    @Environment(\.palette) private var palette
    @Binding var area: LayoutStore.Area
    @Namespace private var space

    var body: some View {
        HStack(spacing: 2) {
            ForEach(LayoutStore.Area.allCases, id: \.self) { item in
                let (title, symbol) = label(item), isOn = area == item
                Button { withAnimation(.smooth(duration: 0.25)) { area = item } } label: {
                    VStack(spacing: 4) {
                        Image(systemName: symbol).font(.system(size: 15, weight: .medium)).frame(height: 18)
                        Text(title).font(.system(size: 10.5, weight: .medium)).lineLimit(1).minimumScaleFactor(0.8)
                    }
                    .foregroundStyle(isOn ? AnyShapeStyle(.primary) : AnyShapeStyle(Color.quiet))
                    .frame(maxWidth: .infinity).frame(height: 48)
                    .background {
                        if isOn { RoundedRectangle(cornerRadius: 15).fill(.primary.opacity(0.13)).matchedGeometryEffect(id: "tab", in: space) }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(title)
                .accessibilityAddTraits(isOn ? .isSelected : [])
            }
        }
    }

    private func label(_ area: LayoutStore.Area) -> (String, String) {
        switch area {
        case .window: (L("Panneau"), "square.grid.2x2")
        case .style: (L("Style"), "paintpalette")
        case .desktop: (L("Bureau"), "menubar.dock.rectangle")
        case .island: (L("Îlot"), "capsule.tophalf.filled")
        case .standby: (L("Veille"), "moon.stars")
        case .menuBar: (L("Menus"), "menubar.rectangle")
        }
    }
}

// MARK: - Panneau

/// Compositions prêtes à l'emploi, puis les widgets en petites cases à toucher.
private struct WidgetGallery: View {
    @EnvironmentObject private var store: LayoutStore

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                PanelSection(L("Composition")) {
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible())], spacing: 10) {
                        ForEach(store.compositions) { option in
                            CompositionCard(composition: option, tiles: store.tiles(of: option), isOn: store.composition == option) {
                                withAnimation(.smooth) { store.apply(option) }
                            }
                        }
                    }
                }
                ForEach(WidgetKind.Category.allCases) { category in
                    PanelSection(category.title) {
                        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
                            ForEach(category.kinds) { kind in
                                WidgetChip(kind: kind, isOn: store.contains(kind)) { withAnimation(.smooth) { store.toggle(kind) } }
                            }
                        }
                    }
                }
            }
            .padding(16)
        }
        .scrollIndicators(.never)
    }
}

// MARK: - Barre des menus

/// Ce qui accompagne l'icône, puis les widgets du panneau, présentés comme dans l'onglet Panneau.
private struct MenuEditor: View {
    @EnvironmentObject private var store: LayoutStore
    @AppStorage("menuBar") private var menuBar = true
    @AppStorage("menuText") private var menuText = MenuText.none

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                PanelSection(L("En haut de l’écran")) {
                    Toggle("Afficher dans la barre des menus", isOn: $menuBar)
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible())], spacing: 10) {
                        ForEach(MenuText.allCases) { option in
                            MenuTextCard(option: option, isOn: menuText == option) { withAnimation(.smooth) { menuText = option } }
                        }
                    }
                    .disabled(!menuBar).opacity(menuBar ? 1 : 0.45)
                }
                if store.menu.count > 1 {
                    PanelSection(L("Ordre")) {
                        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 5), spacing: 8) {
                            ForEach(store.menu) { OrderChip(kind: $0) }
                        }
                        Hint("Faites glisser une icône pour changer sa place dans le panneau.")
                    }
                }
                ForEach(WidgetKind.Category.allCases) { category in
                    let kinds = category.kinds.filter { $0.menuStyle != .unavailable }
                    if !kinds.isEmpty {
                        PanelSection(category.title) {
                            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
                                ForEach(kinds) { kind in
                                    WidgetChip(kind: kind, isOn: store.menu.contains(kind)) { withAnimation(.smooth) { store.toggleMenu(kind) } }
                                }
                            }
                        }
                    }
                }
            }
            .padding(16)
        }
        .scrollIndicators(.never)
    }
}

/// Un morceau de barre des menus avec la vraie valeur du moment.
private struct MenuTextCard: View {
    let option: MenuText, isOn: Bool, action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 8) {
                MenuStrip(text: option, isSmall: true).frame(minWidth: 0, maxWidth: .infinity).frame(height: 28)
                Text(option == .none ? L("Icône seule") : option.title).font(.callout.weight(isOn ? .semibold : .regular)).lineLimit(1).minimumScaleFactor(0.85)
            }
            .padding(9)
            .background(.primary.opacity(isOn ? 0.13 : 0.05), in: .rect(cornerRadius: 16))
            .overlay { RoundedRectangle(cornerRadius: 16).strokeBorder(.primary.opacity(isOn ? 0.75 : 0.1), lineWidth: isOn ? 1.5 : 1) }
            .contentShape(.rect(cornerRadius: 16))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(option == .none ? L("Icône seule") : option.title)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

private struct OrderChip: View {
    @EnvironmentObject private var store: LayoutStore
    @State private var isTargeted = false
    let kind: WidgetKind

    var body: some View {
        Image(systemName: kind.symbol).font(.system(size: 16))
            .frame(maxWidth: .infinity).frame(height: 40)
            .background(.primary.opacity(isTargeted ? 0.24 : 0.09), in: .rect(cornerRadius: 12))
            .contentShape(.rect(cornerRadius: 12))
            .draggable(kind.rawValue)
            .dropDestination(for: String.self) { items, _ in
                guard let moved = items.first.flatMap(WidgetKind.init(rawValue:)) else { return false }
                withAnimation(.smooth) { store.moveMenu(moved, to: kind) }
                return true
            } isTargeted: { isTargeted = $0 }
            .help(kind.title)
            .contextMenu {
                Button("Avancer") { shift(-1) }.disabled(store.menu.first == kind)
                Button("Reculer") { shift(1) }.disabled(store.menu.last == kind)
            }
            .accessibilityElement().accessibilityLabel(kind.title)
            .accessibilityAction(named: "Avancer") { shift(-1) }
            .accessibilityAction(named: "Reculer") { shift(1) }
    }

    private func shift(_ step: Int) {
        guard let index = store.menu.firstIndex(of: kind), store.menu.indices.contains(index + step) else { return }
        withAnimation(.smooth) { store.moveMenu(kind, to: store.menu[index + step]) }
    }
}

/// Le plan de la composition en miniature.
private struct CompositionCard: View {
    @Environment(\.palette) private var palette
    let composition: Composition, tiles: [TileConfig], isOn: Bool, action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 7) {
                let layout = BoardLayout(tiles, width: 1400, fill: 724)
                GeometryReader { space in
                    let scale = min(space.size.width / 1400, space.size.height / max(layout.height, 724))
                    ZStack(alignment: .topLeading) {
                        ForEach(tiles) { tile in
                            let frame = layout.frames[tile.kind] ?? .zero
                            RoundedRectangle(cornerRadius: 4)
                                .fill(palette.accent.opacity(tile.size.isTall ? 0.62 : 0.34))
                                .overlay { if tile.size.isTall { Image(systemName: tile.kind.symbol).font(.system(size: 11)).foregroundStyle(.white) } }
                                .frame(width: frame.width * scale - 2, height: frame.height * scale - 2)
                                .offset(x: frame.minX * scale, y: frame.minY * scale)
                        }
                    }
                    .frame(width: 1400 * scale, height: layout.height * scale, alignment: .topLeading)
                    .frame(width: space.size.width, height: space.size.height)
                }
                .frame(height: 66)
                Text(composition.title).font(.callout.weight(isOn ? .semibold : .regular))
            }
            .padding(9)
            .background(.primary.opacity(isOn ? 0.13 : 0.05), in: .rect(cornerRadius: 16))
            .overlay { RoundedRectangle(cornerRadius: 16).strokeBorder(.primary.opacity(isOn ? 0.75 : 0.1), lineWidth: isOn ? 1.5 : 1) }
            .contentShape(.rect(cornerRadius: 16))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(composition.title)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

private struct WidgetChip: View {
    @Environment(\.palette) private var palette
    let kind: WidgetKind, isOn: Bool, action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 6) {
                Image(systemName: kind.symbol).font(.system(size: 17)).frame(height: 20)
                Text(kind.title).font(.system(size: 10.5)).multilineTextAlignment(.center).lineLimit(2).minimumScaleFactor(0.85)
                    .frame(height: 26, alignment: .top)
            }
            .frame(maxWidth: .infinity).padding(.top, 11).padding(.horizontal, 4).padding(.bottom, 4)
            .background(isOn ? AnyShapeStyle(palette.accent.opacity(0.42)) : AnyShapeStyle(.primary.opacity(0.06)), in: .rect(cornerRadius: 14))
            .overlay(alignment: .topTrailing) {
                if isOn { Image(systemName: "checkmark.circle.fill").font(.system(size: 13)).padding(6) }
            }
            .contentShape(.rect(cornerRadius: 14))
        }
        .buttonStyle(.plain)
        .help(kind.summary)
        .accessibilityLabel(isOn ? "Retirer \(kind.title)" : "Ajouter \(kind.title)")
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

/// Un titre et son contenu, partagés par tous les onglets.
struct PanelSection<Content: View>: View {
    let title: String
    @ViewBuilder var content: Content
    init(_ title: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title).font(.headline).accessibilityAddTraits(.isHeader)
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct Hint: View {
    let text: LocalizedStringKey
    init(_ text: LocalizedStringKey) { self.text = text }
    var body: some View { Text(text).font(.callout).foregroundStyle(Color.quiet).fixedSize(horizontal: false, vertical: true) }
}

// MARK: - Îlot

private struct IslandEditor: View {
    @EnvironmentObject private var island: IslandStore

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                PanelSection(L("Îlot")) {
                    Toggle("Afficher l’îlot", isOn: $island.isOn)
                    Hint("La musique, les vidéos, le minuteur et le chargeur s’affichent autour de l’encoche. Passez la souris dessus pour l’ouvrir.")
                }
                Group {
                    PanelSection(L("Quand l’afficher")) {
                        Picker("Quand l’afficher", selection: $island.isAlways) {
                            Text("Sur le bureau").tag(false)
                            Text("Toujours").tag(true)
                        }
                        .pickerStyle(.segmented).labelsHidden()
                        Hint(island.isAlways ? "Il reste visible au-dessus de vos apps." : "Il disparaît dès qu’une fenêtre couvre l’écran, et revient avec le bureau.")
                    }
                    PanelSection(L("Où l’afficher")) {
                        ScreenPicker(automatic: L("Automatique"), selection: $island.screen).labelsHidden()
                        Hint("En automatique, il choisit l’écran du MacBook. Sans encoche, il flotte dans la barre des menus.")
                    }
                }
                .disabled(!island.isOn)
            }
            .padding(16)
        }
        .scrollIndicators(.never)
        .onAppear { island.isPreviewing = true }
        .onDisappear { island.isPreviewing = false }
    }
}

/// Le haut d'un MacBook avec l'îlot en vrai ; un clic l'ouvre ou le ferme.
struct IslandPreview: View {
    @Environment(\.palette) private var palette
    @State private var isOpen = true
    @State private var pointer = IslandPointer()

    var body: some View {
        VStack(spacing: 14) {
            ZStack(alignment: .top) {
                RoundedRectangle(cornerRadius: 26, style: .continuous)
                    .fill(LinearGradient(colors: [palette.vivid.accent.mix(with: .black, by: 0.35), palette.vivid.third.mix(with: .black, by: 0.55)],
                                         startPoint: .topLeading, endPoint: .bottomTrailing))
                IslandView(spot: .sample, pointer: pointer, isOpen: $isOpen).vivid()
                    .onContinuousHover(coordinateSpace: .local) { phase in
                        if case .active(let point) = phase { pointer.position = point } else { pointer.position = nil }
                    }
            }
            .clipShape(.rect(cornerRadius: 26, style: .continuous))
            .overlay { RoundedRectangle(cornerRadius: 26, style: .continuous).strokeBorder(.black, lineWidth: 8).padding(-6) }
            .frame(height: 360)
            .padding(8)
            .environment(\.colorScheme, .dark)
            Text("Cliquez sur l’îlot pour l’ouvrir. Le vrai est en haut de votre écran.").font(.callout).foregroundStyle(Color.quiet)
        }
        .padding(16).tileGlass()
        .onTapGesture { isOpen.toggle() }
    }
}

// MARK: - Veille et écran verrouillé

private struct StandbyEditor: View {
    @EnvironmentObject private var standby: StandbyStore
    @EnvironmentObject private var lock: LockScreenStore

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                PanelSection(L("Écran en veille")) {
                    ForEach(StandbyScene.allCases) { scene in
                        let isOn = standby.scene == scene
                        Button { withAnimation(.smooth) { standby.scene = scene } } label: {
                            HStack(spacing: 12) {
                                Image(systemName: scene.symbol).font(.system(size: 17)).frame(width: 26)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(scene.title).fontWeight(.medium)
                                    Text(scene.summary).font(.caption).foregroundStyle(Color.quiet).fixedSize(horizontal: false, vertical: true)
                                }
                                Spacer(minLength: 0)
                            }
                            .padding(10)
                            .background(.primary.opacity(isOn ? 0.13 : 0.05), in: .rect(cornerRadius: 14))
                            .overlay { RoundedRectangle(cornerRadius: 14).strokeBorder(.primary.opacity(isOn ? 0.75 : 0), lineWidth: 1.5) }
                            .contentShape(.rect(cornerRadius: 14))
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(isOn ? .isSelected : [])
                    }
                    .padding(.vertical, -3)
                }
                PanelSection(L("Où l’afficher")) {
                    ScreenPicker(automatic: L("Second écran"), selection: $standby.screen).labelsHidden()
                    Toggle("Démarrer quand je joue", isOn: $standby.isAutomatic)
                    Hint("La veille s’allume quand un jeu ou une app passe en plein écran sur l’autre écran, et s’éteint à la fin.")
                }
                if lock.isAvailable {
                    PanelSection(L("Écran verrouillé")) {
                        Toggle("Musique en cours", isOn: $lock.showsMusic)
                        Toggle("Météo", isOn: $lock.showsWeather)
                        Hint("Visible par toute personne devant votre Mac, sans mot de passe.")
                    }
                }
            }
            .padding(16)
        }
        .scrollIndicators(.never)
    }
}

/// La veille en miniature, avec le bouton pour la lancer.
struct StandbyPreview: View {
    @EnvironmentObject private var standby: StandbyStore
    @Environment(\.palette) private var palette

    var body: some View {
        VStack(spacing: 16) {
            StandbyView(scene: standby.scene).vivid()
                .aspectRatio((standby.target?.frame.size).map { $0.width / max($0.height, 1) } ?? 16 / 9, contentMode: .fit)
                .clipShape(.rect(cornerRadius: 20, style: .continuous))
                .allowsHitTesting(false)
            HStack(spacing: 14) {
                Text("Bougez la souris sur la veille pour changer de scène ou la quitter.").font(.callout).foregroundStyle(Color.quiet)
                Spacer()
                Button(standby.isShown ? "Quitter la veille" : "Mettre en veille") { standby.toggle() }
                    .buttonStyle(.glass).controlSize(.large)
            }
        }
        .padding(16).tileGlass()
    }
}

// MARK: - Style

struct StyleEditor: View {
    @EnvironmentObject private var theme: ThemeStore

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                section(L("Couleurs")) {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 4), spacing: 12) {
                        ForEach(Theme.allCases) { option in
                            Swatch(title: option.title, colors: option.palette,
                                   isOn: theme.style.customAccent == nil && theme.style.theme == option) {
                                theme.style.customAccent = nil
                                theme.style.theme = option
                            }
                        }
                    }
                    ColorPicker("Ma couleur", selection: Binding(
                        get: { theme.style.customAccent.map { Color(hex: $0) } ?? theme.palette.accent },
                        set: { theme.style.customAccent = NSColor($0).hex }), supportsOpacity: false)
                }
                section(L("Fond")) {
                    Picker("Fond", selection: $theme.style.background) {
                        Text("Bureau").tag(Style.Background.desktop)
                        Text("Dégradé").tag(Style.Background.gradient)
                        Text("Image").tag(Style.Background.image)
                    }
                    .pickerStyle(.segmented).labelsHidden()
                    if theme.style.background == .image {
                        if let image = theme.image {
                            Color.clear.frame(height: 110)
                                .overlay { Image(nsImage: image).resizable().scaledToFill() }
                                .clipShape(.rect(cornerRadius: 14))
                                .accessibilityLabel("Image de fond actuelle")
                        }
                        HStack {
                            Button(theme.image == nil ? "Choisir une image…" : "Changer d’image…") { theme.chooseImage() }
                            if theme.image != nil {
                                Button("Enlever", role: .destructive) { withAnimation(.smooth) { theme.removeImage() } }
                                    .help("Enlever l’image de fond")
                            }
                        }
                        if theme.image != nil {
                            slider(L("Flou"), $theme.style.blur, 0...60)
                            slider(L("Voile"), $theme.style.dim, 0...0.8)
                        }
                    }
                }
                section(L("Contenu")) {
                    Picker("Contenu", selection: $theme.style.isDetailed) {
                        Text("Épuré").tag(false)
                        Text("Détaillé").tag(true)
                    }
                    .pickerStyle(.segmented).labelsHidden()
                }
                section(L("Verre")) {
                    Picker("Verre", selection: $theme.style.clearGlass) {
                        Text("Normal").tag(false)
                        Text("Transparent").tag(true)
                    }
                    .pickerStyle(.segmented).labelsHidden()
                }
                section(L("Apparence")) {
                    Picker("Apparence", selection: $theme.style.mode) {
                        Text("Auto").tag(Style.Mode.auto)
                        Text("Clair").tag(Style.Mode.light)
                        Text("Sombre").tag(Style.Mode.dark)
                    }
                    .pickerStyle(.segmented).labelsHidden()
                }
                Text("Pour colorer un seul widget, faites un clic droit dessus.")
                    .font(.callout).foregroundStyle(Color.quiet).fixedSize(horizontal: false, vertical: true)
            }
            .padding(16)
        }
        .scrollIndicators(.never)
        .scrollBounceBehavior(.basedOnSize)
    }

    private func section(_ title: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title).font(.headline).accessibilityAddTraits(.isHeader)
            content()
        }
    }

    private func slider(_ title: String, _ value: Binding<Double>, _ range: ClosedRange<Double>) -> some View {
        HStack {
            Text(title).frame(width: 44, alignment: .leading)
            Slider(value: value, in: range).tint(theme.palette.accent).accessibilityLabel(title)
        }
    }
}

private struct Swatch: View {
    let title: String, colors: Palette, isOn: Bool, action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 5) {
                Circle()
                    .fill(LinearGradient(colors: [colors.accent, colors.accent, colors.second], startPoint: .topLeading, endPoint: .bottomTrailing))
                    .frame(width: 38, height: 38)
                    .padding(4)
                    .overlay { Circle().strokeBorder(isOn ? AnyShapeStyle(.primary) : AnyShapeStyle(.clear), lineWidth: 2) }
                Text(title).font(.caption).lineLimit(1).minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Thème \(title)")
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

struct WidgetRow: View {
    @Environment(\.palette) private var palette
    let kind: WidgetKind
    let isOn: Bool
    let action: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: kind.symbol).font(.system(size: 15)).frame(width: 24).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(kind.title)
                Text(kind.summary).font(.caption).foregroundStyle(Color.quiet).lineLimit(2)
            }
            Spacer(minLength: 4)
            Button(action: action) {
                Image(systemName: isOn ? "minus.circle.fill" : "plus.circle.fill")
                    .font(.system(size: 18))
                    .symbolRenderingMode(.palette)
                    .foregroundStyle(isOn ? .white : palette.onAccent, isOn ? AnyShapeStyle(.gray) : AnyShapeStyle(palette.accent))
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(isOn ? "Retirer \(kind.title)" : "Ajouter \(kind.title)")
        }
        .padding(.vertical, 3)
    }
}
