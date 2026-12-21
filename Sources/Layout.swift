import SwiftUI

// MARK: - Catalogue

/// Un widget de Panorama. La valeur brute est enregistrée dans les préférences : ne pas la renommer.
enum WidgetKind: String, Codable, CaseIterable, Identifiable {
    case processor, memory, graphics, storage, diskActivity, network, apps
    case battery, bluetooth, screens, machine
    case sound, keepAwake, quickLaunch
    case clock, calendar, timer, countdown, note
    case rings, coreMap, shortcuts, worldClocks, tasks
    case music, weather, sun, moon, year, photo

    enum Category: String, CaseIterable, Identifiable {
        case activity, hardware, controls, day, mood
        var id: String { rawValue }
        var kinds: [WidgetKind] { WidgetKind.available.filter { $0.category == self } }
        var title: String {
            switch self {
            case .activity: L("Activité")
            case .hardware: L("Matériel")
            case .controls: L("Commandes")
            case .day: L("Quotidien")
            case .mood: L("Ambiance")
            }
        }
    }

    /// Les widgets utiles sur ce Mac : pas de batterie sur un Mac de bureau.
    static let available = allCases.filter { $0 != .battery || Sampler.hasBattery }

    /// Forme du widget dans le panneau de la barre des menus.
    enum MenuStyle { case ring, card, unavailable }

    var id: String { rawValue }

    var title: String {
        switch self {
        case .processor: L("Processeur")
        case .memory: L("Mémoire")
        case .graphics: L("Graphismes")
        case .storage: L("Stockage")
        case .diskActivity: L("Activité du disque")
        case .network: L("Réseau")
        case .apps: "Apps"
        case .battery: L("Batterie")
        case .bluetooth: L("Accessoires")
        case .screens: L("Écrans")
        case .machine: L("Fiche du Mac")
        case .sound: L("Son")
        case .keepAwake: L("Rester éveillé")
        case .quickLaunch: L("Lancement rapide")
        case .clock: L("Horloge")
        case .calendar: L("Calendrier")
        case .timer: L("Minuteur")
        case .countdown: L("Compte à rebours")
        case .note: "Note"
        case .rings: L("Anneaux")
        case .coreMap: L("Carte des cœurs")
        case .shortcuts: L("Raccourcis")
        case .worldClocks: L("Horloges du monde")
        case .tasks: L("Tâches")
        case .music: L("Musique")
        case .weather: L("Météo")
        case .sun: L("Soleil")
        case .moon: L("Lune")
        case .year: L("Année")
        case .photo: "Photo"
        }
    }

    var summary: String {
        switch self {
        case .processor: L("Utilisation et activité des cœurs")
        case .memory: L("Part utilisée et répartition")
        case .graphics: L("Utilisation de la puce graphique")
        case .storage: L("Espace libre et disques externes")
        case .diskActivity: L("Vitesses de lecture et d’écriture")
        case .network: L("Débits de réception et d’envoi")
        case .apps: L("Les apps les plus gourmandes")
        case .battery: L("Niveau, santé et consommation")
        case .bluetooth: L("Appareils Bluetooth et leur batterie")
        case .screens: L("Disposition et définition")
        case .machine: L("Modèle, puce et version de macOS")
        case .sound: L("Volume et sortie audio")
        case .keepAwake: L("Empêche le Mac de se mettre en veille")
        case .quickLaunch: L("Vos apps préférées à portée de clic")
        case .clock: L("Heure, date et numéro de semaine")
        case .calendar: L("Le mois en un coup d’œil")
        case .timer: L("Pour une pause ou une session de travail")
        case .countdown: L("Les jours avant une date importante")
        case .note: L("Un pense-bête toujours visible")
        case .rings: L("Processeur, mémoire et stockage réunis")
        case .coreMap: L("L’activité de chaque cœur dans le temps")
        case .shortcuts: L("Lance vos raccourcis macOS")
        case .worldClocks: L("L’heure ailleurs dans le monde")
        case .tasks: L("Une petite liste à cocher")
        case .music: L("Lecture et titres suivants, sur Spotify ou Musique")
        case .weather: L("Le temps qu’il fait dans votre ville")
        case .sun: L("Lever, coucher et course du soleil")
        case .moon: L("La phase de la lune ce soir")
        case .year: L("Chaque jour de l’année, un point")
        case .photo: L("Une image qui vous fait plaisir")
        }
    }

    var symbol: String {
        switch self {
        case .processor: "cpu"
        case .memory: "memorychip"
        case .graphics: "square.stack.3d.up"
        case .storage: "internaldrive"
        case .diskActivity: "arrow.up.arrow.down"
        case .network: "network"
        case .apps: "square.grid.2x2"
        case .battery: "battery.75percent"
        case .bluetooth: "headphones"
        case .screens: "display.2"
        case .machine: Sampler.hasBattery ? "laptopcomputer" : "desktopcomputer"
        case .sound: "speaker.wave.2"
        case .keepAwake: "cup.and.saucer"
        case .quickLaunch: "bolt"
        case .clock: "clock"
        case .calendar: "calendar"
        case .timer: "timer"
        case .countdown: "flag.checkered"
        case .note: "note.text"
        case .rings: "circle.circle"
        case .coreMap: "square.grid.4x3.fill"
        case .shortcuts: "square.2.layers.3d"
        case .worldClocks: "globe"
        case .tasks: "checklist"
        case .music: "music.note"
        case .weather: "cloud.sun"
        case .sun: "sunrise"
        case .moon: "moon"
        case .year: "circle.grid.3x3"
        case .photo: "photo"
        }
    }

    var category: Category {
        switch self {
        case .processor, .memory, .graphics, .storage, .diskActivity, .network, .apps, .rings, .coreMap: .activity
        case .battery, .bluetooth, .screens, .machine: .hardware
        case .sound, .keepAwake, .quickLaunch, .shortcuts: .controls
        case .clock, .calendar, .timer, .countdown, .note, .worldClocks, .tasks: .day
        case .music, .weather, .sun, .moon, .year, .photo: .mood
        }
    }

    /// Tailles permises, en carrés de la grille.
    var limits: (w: ClosedRange<Int>, h: ClosedRange<Int>) {
        switch self {
        case .processor, .memory, .graphics, .network, .diskActivity, .photo, .note: (1...6, 1...3)
        case .coreMap: (2...6, 1...2)
        case .apps, .tasks: (1...4, 1...3)
        case .screens, .year, .quickLaunch, .shortcuts, .music, .weather: (1...4, 1...2)
        case .timer, .countdown, .sound, .keepAwake: (1...2, 1...1)
        case .storage, .battery, .bluetooth, .machine, .clock, .calendar, .rings, .worldClocks, .sun, .moon: (1...2, 1...2)
        }
    }

    var defaultSize: TileSize {
        switch self {
        case .processor: TileSize(w: 4, h: 1)
        case .apps, .tasks, .music: TileSize(w: 2, h: 2)
        case .memory, .network, .diskActivity, .screens, .coreMap, .quickLaunch, .shortcuts, .weather, .note, .timer,
             .year, .sound: TileSize(w: 2, h: 1)
        default: TileSize(w: 1, h: 1)
        }
    }

    var canResize: Bool { limits.w.count > 1 || limits.h.count > 1 }

    func clamp(_ size: TileSize) -> TileSize {
        TileSize(w: min(max(size.w, limits.w.lowerBound), limits.w.upperBound),
                 h: min(max(size.h, limits.h.lowerBound), limits.h.upperBound))
    }

    /// Tailles nommées, pour le menu contextuel.
    var presets: [(title: String, size: TileSize)] {
        [(L("Carré"), TileSize(w: 1, h: 1)), (L("Large"), TileSize(w: 2, h: 1)), (L("Haut"), TileSize(w: 1, h: 2)),
         (L("Grand"), TileSize(w: 2, h: 2)), (L("Panoramique"), TileSize(w: 4, h: 1))].filter { clamp($0.1) == $0.1 }
    }

    var menuStyle: MenuStyle {
        switch self {
        case .processor, .memory, .graphics, .storage, .battery: .ring
        case .screens, .machine, .photo, .rings: .unavailable
        default: .card
        }
    }
}

struct TileConfig: Codable, Identifiable, Equatable {
    var kind: WidgetKind
    var size: TileSize
    var tint: Theme?
    var id: WidgetKind { kind }

    init(_ kind: WidgetKind, _ size: TileSize? = nil) {
        self.kind = kind
        self.size = size ?? kind.defaultSize
    }

    private enum CodingKeys: String, CodingKey { case kind, size, tint, wide }

    /// Relit aussi les dispositions de la version 1.1, où une tuile était simplement « wide » ou non.
    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        kind = try values.decode(WidgetKind.self, forKey: .kind)
        tint = try? values.decode(Theme.self, forKey: .tint)
        if let saved = try? values.decode(TileSize.self, forKey: .size) {
            size = kind.clamp(saved)
        } else {
            let wide = (try? values.decode(Bool.self, forKey: .wide)) ?? false
            size = kind == .bluetooth ? TileSize(w: 1, h: 1) : kind.clamp(TileSize(w: wide ? 4 : 2, h: 1))
        }
    }

    func encode(to encoder: Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(kind, forKey: .kind)
        try values.encode(size, forKey: .size)
        try values.encodeIfPresent(tint, forKey: .tint)
    }
}

/// Ce qui s'affiche à côté de l'icône de la barre des menus.
enum MenuText: String, CaseIterable, Identifiable {
    case none, processor, memory, network, storage
    var id: String { rawValue }
    var title: String {
        switch self {
        case .none: L("Rien")
        case .processor: L("Processeur")
        case .memory: L("Mémoire")
        case .network: L("Réception réseau")
        case .storage: L("Espace libre")
        }
    }
}

// MARK: - Disposition enregistrée

@MainActor
final class LayoutStore: ObservableObject {
    enum Area { case window, style, desktop, menuBar }

    static let defaultTiles: [TileConfig] = [
        TileConfig(.processor), TileConfig(.storage), TileConfig(Sampler.hasBattery ? .battery : .machine),
        TileConfig(.memory), TileConfig(.network), TileConfig(.apps),
        TileConfig(.graphics), TileConfig(.clock), TileConfig(.screens),
    ]
    static let defaultMenu: [WidgetKind] = [.processor, .memory, .storage, Sampler.hasBattery ? .battery : .graphics]

    @Published var tiles: [TileConfig] { didSet { save(tiles, "tiles") } }
    @Published var menu: [WidgetKind] { didSet { save(menu, "menuItems") } }
    @Published var launchApps: [String] { didSet { UserDefaults.standard.set(launchApps, forKey: "launchApps") } }
    @Published var isEditing = false
    /// Tuile à montrer après un ajout.
    @Published var revealed: WidgetKind?
    @Published var area = Area.window

    init() {
        tiles = Self.load("tiles") ?? Self.defaultTiles
        menu = Self.load("menuItems") ?? Self.defaultMenu
        launchApps = UserDefaults.standard.stringArray(forKey: "launchApps")
            ?? ["/Applications/Safari.app", "/System/Applications/Mail.app", "/System/Applications/Calendar.app",
                "/System/Applications/Notes.app", "/System/Applications/System Settings.app"]
    }

    func contains(_ kind: WidgetKind) -> Bool { tiles.contains { $0.kind == kind } }

    func toggle(_ kind: WidgetKind) {
        if contains(kind) { tiles.removeAll { $0.kind == kind } } else {
            tiles.append(TileConfig(kind))
            revealed = kind
        }
    }

    func resize(_ kind: WidgetKind, to size: TileSize) {
        guard let index = tiles.firstIndex(where: { $0.kind == kind }) else { return }
        let size = kind.clamp(size)
        if tiles[index].size != size { tiles[index].size = size }
    }

    func paint(_ kind: WidgetKind, _ tint: Theme?) {
        if let index = tiles.firstIndex(where: { $0.kind == kind }) { tiles[index].tint = tint }
    }

    func move(_ kind: WidgetKind, to target: Int) {
        guard let source = tiles.firstIndex(where: { $0.kind == kind }),
              tiles.indices.contains(target), source != target else { return }
        let tile = tiles.remove(at: source)
        tiles.insert(tile, at: target)
    }

    func move(_ kind: WidgetKind, by offset: Int) {
        guard let index = tiles.firstIndex(where: { $0.kind == kind }) else { return }
        move(kind, to: index + offset)
    }

    func toggleMenu(_ kind: WidgetKind) {
        if menu.contains(kind) { menu.removeAll { $0 == kind } } else { menu.append(kind) }
    }

    func reset() {
        if area == .menuBar { menu = Self.defaultMenu } else { tiles = Self.defaultTiles }
    }

    func customize(_ area: Area) {
        self.area = area
        isEditing = true
    }

    private func save(_ value: some Encodable, _ key: String) {
        UserDefaults.standard.set(try? JSONEncoder().encode(value), forKey: key)
    }

    /// Ignore un élément illisible (widget d'une autre version) au lieu de perdre toute la disposition.
    private static func load<Item: Decodable>(_ key: String) -> [Item]? {
        guard let data = UserDefaults.standard.data(forKey: key),
              let list = try? JSONDecoder().decode([Lossy<Item>].self, from: data) else { return nil }
        return list.compactMap(\.value)
    }
}

private struct Lossy<Item: Decodable>: Decodable {
    let value: Item?
    init(from decoder: Decoder) throws { value = try? Item(from: decoder) }
}

// MARK: - Placement

/// Range les tuiles dans une grille de carrés, chacune dans la première place libre assez grande.
struct BoardLayout {
    static let gap: CGFloat = 14, rowHeight: CGFloat = 220

    private(set) var frames: [WidgetKind: CGRect] = [:]
    private(set) var height: CGFloat = 0
    let columns: Int, column: CGFloat

    init(_ tiles: [TileConfig], width: CGFloat) {
        let columns = max(2, Int((width + Self.gap) / (214 + Self.gap)))
        column = max(1, (width - Self.gap * CGFloat(columns - 1)) / CGFloat(columns))
        self.columns = columns
        var rows: [[Bool]] = []
        func isFree(_ row: Int, _ first: Int, _ w: Int, _ h: Int) -> Bool {
            (row..<(row + h)).allSatisfy { $0 >= rows.count || !rows[$0][first..<(first + w)].contains(true) }
        }
        for tile in tiles {
            let w = min(tile.size.w, columns), h = tile.size.h
            var row = 0, first: Int?
            while first == nil {
                first = (0...(columns - w)).first { isFree(row, $0, w, h) }
                if first == nil { row += 1 }
            }
            let start = first ?? 0
            while rows.count < row + h { rows.append(Array(repeating: false, count: columns)) }
            for line in row..<(row + h) { for index in start..<(start + w) { rows[line][index] = true } }
            frames[tile.kind] = CGRect(x: CGFloat(start) * (column + Self.gap), y: CGFloat(row) * (Self.rowHeight + Self.gap),
                                       width: Self.length(w, column), height: Self.length(h, Self.rowHeight))
        }
        height = max(0, Self.length(rows.count, Self.rowHeight))
    }

    /// Taille de grille la plus proche de dimensions données, pendant un redimensionnement.
    func size(for size: CGSize) -> TileSize {
        TileSize(w: min(columns, Int(((size.width + Self.gap) / (column + Self.gap)).rounded())),
                 h: Int(((size.height + Self.gap) / (Self.rowHeight + Self.gap)).rounded()))
    }

    private static func length(_ count: Int, _ unit: CGFloat) -> CGFloat { CGFloat(count) * (unit + gap) - gap }
}
