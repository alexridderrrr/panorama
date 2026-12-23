import AppKit
import SwiftUI

// MARK: - Icône

/// Texte affiché à côté de l'icône. Séparé de `Monitor` pour rester à jour même fenêtre fermée.
@MainActor
final class MenuBarText: ObservableObject {
    @Published private(set) var text = ""

    func update(_ monitor: Monitor) {
        let choice = MenuText(rawValue: UserDefaults.standard.string(forKey: "menuText") ?? "") ?? .none
        let value = choice.value(monitor)
        if value != text { text = value }
    }
}

extension MenuText {
    @MainActor
    func value(_ monitor: Monitor) -> String {
        switch self {
        case .none: ""
        case .processor: Format.percent(monitor.now.cpu.total)
        case .memory: Format.percent(monitor.now.memory.fraction)
        case .network: Format.rate(monitor.now.network.down)
        case .storage: monitor.systemVolume.map { Format.disk($0.free) } ?? ""
        }
    }
}

struct MenuBarLabel: View {
    @ObservedObject var model: MenuBarText

    static let glyph: NSImage = {
        let image = Bundle.main.url(forResource: "Glyph", withExtension: "svg").flatMap(NSImage.init(contentsOf:))
            ?? NSImage(systemSymbolName: "gauge.with.dots.needle.50percent", accessibilityDescription: nil) ?? NSImage()
        image.size = NSSize(width: 18, height: 18)
        image.isTemplate = true
        image.accessibilityDescription = "Panorama"
        return image
    }()

    var body: some View {
        HStack(spacing: 4) {
            Image(nsImage: Self.glyph)
            if !model.text.isEmpty { Text(model.text).monospacedDigit() }
        }
    }
}

// MARK: - Panneau

struct MenuBarPanel: View {
    @EnvironmentObject private var monitor: Monitor
    @EnvironmentObject private var store: LayoutStore
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        VStack(spacing: 12) {
            HStack {
                Text(monitor.machine.name).font(.headline).lineLimit(1)
                Spacer()
                TileButton(L("Personnaliser ce panneau"), symbol: "slider.horizontal.3") {
                    store.customize(.menuBar)
                    show()
                }
            }
            // Un panneau très rempli défile au lieu de dépasser l'écran.
            ScrollView { VStack(spacing: 12) { MenuBarContent(kinds: store.menu) } }
                .scrollBounceBehavior(.basedOnSize)
                .scrollIndicators(.never)
                .frame(maxHeight: max(240, (NSScreen.main?.visibleFrame.height ?? 800) - 160))
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                Button("Ouvrir Panorama") { show() }.buttonStyle(.glassProminent)
                Spacer()
                Button("Quitter") { NSApp.terminate(nil) }.buttonStyle(.glass)
            }
        }
        .padding(16)
        .frame(width: 340)
    }

    private func show() {
        AppDelegate.showInDock()
        openWindow(id: "main")
        NSApp.activate()
    }
}

struct MenuBarContent: View {
    let kinds: [WidgetKind]

    /// Les jauges qui se suivent partagent une même rangée, quatre au plus.
    private var rows: [[WidgetKind]] {
        kinds.filter { $0.menuStyle != .unavailable }.reduce(into: []) { rows, kind in
            if kind.menuStyle == .ring, let last = rows.last, last[0].menuStyle == .ring, last.count < 4 {
                rows[rows.count - 1].append(kind)
            } else { rows.append([kind]) }
        }
    }

    var body: some View {
        if rows.isEmpty {
            Text("Aucun widget dans ce panneau.").foregroundStyle(Color.quiet).padding(.vertical, 20)
        }
        ForEach(rows, id: \.self) { row in
            if row[0].menuStyle == .ring {
                HStack(alignment: .top, spacing: 6) { ForEach(row) { MenuBarRing(kind: $0) } }
                    .padding(.vertical, 4)
            } else {
                MenuBarCard(kind: row[0])
            }
        }
    }
}

struct MenuBarRing: View {
    @EnvironmentObject private var monitor: Monitor
    @Environment(\.palette) private var palette
    let kind: WidgetKind

    var body: some View {
        switch kind {
        case .memory: ring(monitor.now.memory.fraction)
        case .graphics: ring(monitor.now.gpu.usage)
        case .storage:
            let used = monitor.systemVolume?.fraction ?? 0
            Ring(title: kind.title, symbol: kind.symbol, value: used, color: palette.severity(used))
        case .battery:
            if let battery = monitor.now.battery {
                Ring(title: kind.title, symbol: battery.plugged ? "bolt.fill" : kind.symbol, value: battery.level)
            }
        default: ring(monitor.now.cpu.total)
        }
    }

    private func ring(_ value: Double) -> some View { Ring(title: kind.title, symbol: kind.symbol, value: value) }
}

struct MenuBarCard: View {
    @EnvironmentObject private var monitor: Monitor
    let kind: WidgetKind

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            Label(kind.title, systemImage: kind.symbol)
                .font(.caption.weight(.medium)).foregroundStyle(Color.quiet)
                .accessibilityAddTraits(.isHeader)
            content
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.primary.opacity(0.06), in: .rect(cornerRadius: 16))
    }

    @ViewBuilder
    private var content: some View {
        switch kind {
        case .diskActivity: DiskRates()
        case .network: NetworkRates()
        case .apps: AppList(apps: Array(monitor.now.apps.sorted { $0.memory > $1.memory }.prefix(3)), byCPU: false)
        case .bluetooth: AccessoryList()
        case .sound: SoundControls()
        case .keepAwake: AwakeControls()
        case .quickLaunch: LaunchGrid()
        case .clock: ClockFace(size: 32)
        case .calendar: MonthGrid().frame(height: 150)
        case .timer: TimerControls(size: 30)
        case .countdown: CountdownFace(size: 28)
        case .note: NoteEditor().frame(height: 90)
        case .coreMap: CoreMap().frame(height: 100)
        case .shortcuts: ShortcutGrid().frame(height: 84)
        case .worldClocks: WorldClocks()
        case .tasks: TaskList().frame(height: 130)
        case .music: MusicPanel()
        case .weather: WeatherView()
        case .sun: SunView().frame(height: 110)
        case .moon: MoonView().frame(height: 80)
        case .year: YearView().frame(height: 90)
        default: EmptyView()
        }
    }
}

/// Musique dans la barre des menus : les commandes, puis la suite quand on la connaît.
private struct MusicPanel: View {
    @EnvironmentObject private var music: MusicService
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            MusicControls().frame(height: 100)
            if case .songs = music.upcoming { UpNext() }
        }
    }
}
