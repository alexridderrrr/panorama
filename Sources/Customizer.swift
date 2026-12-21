import SwiftUI

/// Panneau latéral du mode Personnaliser.
struct Customizer: View {
    @EnvironmentObject private var store: LayoutStore
    @EnvironmentObject private var desktop: DesktopStore
    @AppStorage("menuBar") private var menuBar = true
    @AppStorage("menuText") private var menuText = MenuText.none
    @State private var confirmsReset = false

    var body: some View {
        VStack(spacing: 0) {
            Picker("Que personnaliser ?", selection: $store.area) {
                Text("Widgets").tag(LayoutStore.Area.window)
                Text("Style").tag(LayoutStore.Area.style)
                Text("Bureau").tag(LayoutStore.Area.desktop)
                Text("Menus").tag(LayoutStore.Area.menuBar)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .padding(.horizontal, 16).padding(.top, 16).padding(.bottom, 10)

            if store.area == .style { StyleEditor() } else {
                List {
                    switch store.area {
                    case .window: windowSections
                    case .desktop: desktopSections
                    default: menuSections
                    }
                }
                .listStyle(.sidebar)
                .scrollContentBackground(.hidden)
                .scrollIndicators(.never)

                if store.area != .desktop {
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
        }
        .tileGlass()
        .clipShape(.rect(cornerRadius: 26))
    }

    @ViewBuilder
    private var windowSections: some View {
        ForEach(WidgetKind.Category.allCases) { category in
            Section(category.title) {
                ForEach(category.kinds) { kind in
                    WidgetRow(kind: kind, isOn: store.contains(kind)) {
                        withAnimation(.smooth) { store.toggle(kind) }
                    }
                }
            }
        }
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

    @ViewBuilder
    private var menuSections: some View {
        Section("Icône") {
            Toggle("Afficher dans la barre des menus", isOn: $menuBar)
            Picker("À côté de l’icône", selection: $menuText) {
                ForEach(MenuText.allCases) { Text($0.title).tag($0) }
            }
            .disabled(!menuBar)
        }
        Section("Dans le panneau") {
            if store.menu.isEmpty { Text("Ajoutez un widget ci-dessous.").foregroundStyle(Color.quiet) }
            ForEach(store.menu) { kind in
                WidgetRow(kind: kind, isOn: true) { withAnimation(.smooth) { store.toggleMenu(kind) } }
            }
            .onMove { store.menu.move(fromOffsets: $0, toOffset: $1) }
        }
        Section("Ajouter") {
            ForEach(WidgetKind.available.filter { $0.menuStyle != .unavailable && !store.menu.contains($0) }) { kind in
                WidgetRow(kind: kind, isOn: false) { withAnimation(.smooth) { store.toggleMenu(kind) } }
            }
        }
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
                        get: { theme.palette.accent },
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
                    .foregroundStyle(.white, isOn ? AnyShapeStyle(.gray) : AnyShapeStyle(palette.accent))
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(isOn ? "Retirer \(kind.title)" : "Ajouter \(kind.title)")
        }
        .padding(.vertical, 3)
    }
}
