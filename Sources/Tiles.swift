import AppKit
import SwiftUI

// Chaque tuile lit `tileSize` et montre plus ou moins de détails selon la place.

// MARK: - Processeur

struct ProcessorTile: View {
    @EnvironmentObject private var monitor: Monitor
    @Environment(\.isCalm) private var isCalm
    @Environment(\.palette) private var palette
    @Environment(\.tileSize) private var size

    var body: some View {
        let cpu = monitor.now.cpu
        Tile(.processor, accessory: {
            Text(monitor.machine.chip).font(.callout).foregroundStyle(Color.quiet)
        }) {
            if size.w >= 3 && !size.isTall {
                HStack(spacing: 24) {
                    VStack(alignment: .leading, spacing: 6) {
                        BigValue(value: Format.percent(cpu.total), size: 44)
                        Spacer(minLength: 0)
                        Details { details }
                    }
                    .frame(width: 158)
                    chart(showsTime: true)
                    if size.w >= 4 && !isCalm { bars }
                }
            } else {
                BigValue(value: Format.percent(cpu.total), caption: size.isNarrow ? nil : L("système \(Format.percent(cpu.system))"),
                         size: size.isTall ? 44 : 36)
                chart(showsTime: size.isTall && !size.isNarrow)
                if size.isTall && !isCalm {
                    HStack(alignment: .bottom, spacing: 24) {
                        if !size.isNarrow { VStack(spacing: 6) { details } }
                        bars
                    }
                    .frame(height: 120)
                    .frame(maxWidth: .infinity)
                }
            }
        }
    }

    @ViewBuilder
    private var details: some View {
        InfoRow(label: "Apps", value: Format.percent(monitor.now.cpu.user))
        InfoRow(label: L("Système"), value: Format.percent(monitor.now.cpu.system))
        InfoRow(label: L("Température"), value: thermal)
    }

    @ViewBuilder
    private var bars: some View {
        if !monitor.machine.performanceCores.isEmpty {
            CoreBars(title: monitor.machine.coreNames.fast, values: cores(monitor.machine.performanceCores))
        }
        if !monitor.machine.efficiencyCores.isEmpty {
            CoreBars(title: monitor.machine.coreNames.slow, values: cores(monitor.machine.efficiencyCores))
        }
    }

    private func cores(_ indices: [Int]) -> [Double] {
        indices.map { monitor.now.cpu.cores.indices.contains($0) ? monitor.now.cpu.cores[$0] : 0 }
    }

    private func chart(showsTime: Bool) -> some View {
        HistoryChart(series: [Series(name: L("Processeur"), color: palette.accent, points: monitor.cpu)],
                     tick: monitor.tick, top: 1, showsTime: showsTime, format: Format.percent)
    }

    private var thermal: String {
        switch monitor.now.thermal {
        case .nominal: L("Normale")
        case .fair: L("Tiède")
        case .serious: L("Élevée")
        case .critical: L("Critique")
        @unknown default: "—"
        }
    }
}

// MARK: - Mémoire

struct MemoryTile: View {
    @EnvironmentObject private var monitor: Monitor
    @Environment(\.palette) private var palette
    @Environment(\.tileSize) private var size

    var body: some View {
        let memory = monitor.now.memory
        let total = Double(max(memory.total, 1))
        Tile(.memory) {
            BigValue(value: Format.memory(memory.used), caption: size.isNarrow ? nil : L("sur \(Format.memory(memory.total))"),
                     size: size.isNarrow ? 32 : 34)
            SegmentedMeter(parts: [(Double(memory.app) / total, palette.accent),
                                   (Double(memory.wired) / total, palette.second),
                                   (Double(memory.compressed) / total, palette.third)])
            Details { VStack(spacing: 5) {
                InfoRow(label: "Apps", value: Format.memory(memory.app), color: palette.accent)
                InfoRow(label: L("Résidente"), value: Format.memory(memory.wired), color: palette.second)
                InfoRow(label: L("Compressée"), value: Format.memory(memory.compressed), color: palette.third)
                if !size.isNarrow || size.isTall {
                    InfoRow(label: size.isNarrow ? L("Échange") : L("Échange sur disque"), value: Format.memory(memory.swap))
                }
            } }
            if size.isTall {
                Divider()
                AppList(apps: Array(monitor.now.apps.sorted { $0.memory > $1.memory }.prefix(5)), byCPU: false)
            }
        }
    }
}

// MARK: - Graphismes

struct GraphicsTile: View {
    @EnvironmentObject private var monitor: Monitor
    @Environment(\.palette) private var palette
    @Environment(\.tileSize) private var size

    var body: some View {
        Tile(.graphics, accessory: {
            if let cores = monitor.machine.gpuCores {
                Text("\(cores) cœurs").font(.callout).foregroundStyle(Color.quiet)
            }
        }) {
            BigValue(value: Format.percent(monitor.now.gpu.usage),
                     caption: size.isNarrow ? nil : L("\(Format.memory(monitor.now.gpu.memory)) utilisés"),
                     size: size.isNarrow ? 36 : 34)
            HistoryChart(series: [Series(name: L("Graphismes"), color: palette.accent, points: monitor.gpu)],
                         tick: monitor.tick, top: 1, showsTime: size.isTall && !size.isNarrow, format: Format.percent)
        }
    }
}

// MARK: - Stockage

struct StorageTile: View {
    @Environment(\.isCalm) private var isCalm
    @EnvironmentObject private var monitor: Monitor
    @Environment(\.palette) private var palette
    @Environment(\.tileSize) private var size

    var body: some View {
        Tile(.storage) {
            if let disk = monitor.systemVolume {
                let others = monitor.now.volumes.filter { !$0.isSystem }
                if size.isTall {
                    Gauge(value: disk.fraction, color: palette.severity(disk.fraction)) {
                        BigValue(value: Format.disk(disk.free), size: 28)
                        Text("disponibles").font(.callout).foregroundStyle(Color.quiet)
                    }
                    .frame(maxWidth: .infinity, maxHeight: 190)
                } else {
                    BigValue(value: Format.disk(disk.free), caption: size.isNarrow ? L("libres") : L("disponibles"))
                    Meter(value: disk.fraction, color: palette.severity(disk.fraction))
                }
                if isCalm { EmptyView() } else if size.isNarrow {
                    Text("\(Format.disk(disk.used)) utilisés sur \(Format.disk(disk.total))")
                        .font(.callout).foregroundStyle(Color.quiet)
                } else {
                    InfoRow(label: disk.name, value: L("\(Format.disk(disk.used)) sur \(Format.disk(disk.total))"))
                }
                if !size.isSmall && !isCalm {
                    ForEach(others.prefix(size.isTall ? 4 : 2)) { volume in
                        InfoRow(label: volume.name, value: L("\(Format.disk(volume.free)) libres"))
                    }
                }
            }
        }
    }
}

/// Grande jauge ronde avec du texte au centre.
struct Gauge<Center: View>: View {
    @Environment(\.palette) private var palette
    let value: Double
    var color: Color?
    var width: CGFloat = 14
    @ViewBuilder var center: Center

    var body: some View {
        ZStack {
            Circle().stroke((color ?? palette.accent).opacity(0.2), lineWidth: width)
            Circle().trim(from: 0, to: min(max(value, 0), 1))
                .stroke(color ?? palette.accent, style: StrokeStyle(lineWidth: width, lineCap: .round))
                .rotationEffect(.degrees(-90))
            VStack(spacing: 0) { center }.padding(width + 6)
        }
        .padding(width / 2)
        .aspectRatio(1, contentMode: .fit)
    }
}

// MARK: - Batterie

struct BatteryTile: View {
    @EnvironmentObject private var monitor: Monitor
    @Environment(\.palette) private var palette
    @Environment(\.tileSize) private var size

    var body: some View {
        Tile(.battery) {
            if let battery = monitor.now.battery {
                let color = battery.plugged || battery.level > 0.2 ? palette.accent
                    : battery.level > 0.1 ? Palette.warning : Palette.critical
                if size.isTall {
                    Gauge(value: battery.level, color: color) {
                        BigValue(value: Format.percent(battery.level), size: 30)
                        if battery.plugged { Image(systemName: "bolt.fill").foregroundStyle(Color.quiet) }
                    }
                    .frame(maxWidth: .infinity, maxHeight: 190)
                    Text(state(battery)).font(.callout).foregroundStyle(Color.quiet)
                        .frame(maxWidth: .infinity)
                } else {
                    BigValue(value: Format.percent(battery.level), caption: size.isNarrow ? nil : state(battery))
                    Meter(value: battery.level, color: color)
                }
                if size.isSmall {
                    Text(state(battery)).font(.callout).foregroundStyle(Color.quiet).lineLimit(2)
                } else {
                    Details { VStack(spacing: 5) {
                        if let health = monitor.batteryHealth {
                            InfoRow(label: size.isNarrow ? L("Santé") : L("Capacité maximale"), value: Format.percent(Double(health) / 100))
                        }
                        if let cycles = battery.cycles { InfoRow(label: "Cycles", value: "\(cycles)") }
                        if let watts = battery.systemWatts {
                            InfoRow(label: size.isNarrow ? L("Consommation") : L("Consommation du Mac"),
                                    value: "\(watts.formatted(.number.precision(.fractionLength(1)))) W")
                        }
                    } }
                }
            } else {
                BigValue(value: L("Secteur"), size: 30)
                Text("Ce Mac n’a pas de batterie.").font(.callout).foregroundStyle(Color.quiet)
            }
        }
    }

    private func state(_ battery: BatteryReading) -> String {
        if battery.charging {
            return battery.minutesLeft.map { L("pleine dans \(Format.duration($0))") } ?? L("en charge")
        }
        if battery.plugged { return battery.adapterWatts.map { L("sur secteur, \($0) W") } ?? L("sur secteur") }
        return battery.minutesLeft.map { L("encore \(Format.duration($0))") } ?? L("sur batterie")
    }
}

// MARK: - Débits (réseau et disque)

struct NetworkTile: View {
    @Environment(\.isCalm) private var isCalm
    @EnvironmentObject private var monitor: Monitor
    @Environment(\.palette) private var palette
    @Environment(\.tileSize) private var size

    var body: some View {
        let network = monitor.now.network
        Tile(.network, accessory: {
            Text(network.interface == nil ? L("Hors ligne") : network.name ?? network.interface ?? "")
                .font(.callout).foregroundStyle(Color.quiet)
        }) {
            VStack(spacing: 5) {
                NetworkRates()
                if !size.isSmall && !isCalm { InfoRow(label: size.isNarrow ? L("Adresse") : L("Adresse locale"), value: network.address ?? "—") }
            }
            HistoryChart(series: [Series(name: L("Réception"), color: palette.accent, points: monitor.down),
                                  Series(name: L("Envoi"), color: palette.second, points: monitor.up)],
                         tick: monitor.tick, top: Format.ceiling(monitor.down + monitor.up),
                         showsTime: size.isTall && !size.isNarrow, format: Format.rate)
        }
    }
}

struct NetworkRates: View {
    @EnvironmentObject private var monitor: Monitor
    @Environment(\.palette) private var palette

    var body: some View {
        VStack(spacing: 5) {
            InfoRow(label: L("Réception"), value: Format.rate(monitor.now.network.down), color: palette.accent)
            InfoRow(label: L("Envoi"), value: Format.rate(monitor.now.network.up), color: palette.second)
        }
    }
}

struct DiskActivityTile: View {
    @EnvironmentObject private var monitor: Monitor
    @Environment(\.palette) private var palette
    @Environment(\.tileSize) private var size

    var body: some View {
        Tile(.diskActivity) {
            DiskRates()
            HistoryChart(series: [Series(name: L("Lecture"), color: palette.accent, points: monitor.diskRead),
                                  Series(name: L("Écriture"), color: palette.second, points: monitor.diskWrite)],
                         tick: monitor.tick, top: Format.ceiling(monitor.diskRead + monitor.diskWrite),
                         showsTime: size.isTall && !size.isNarrow, format: Format.rate)
        }
    }
}

struct DiskRates: View {
    @EnvironmentObject private var monitor: Monitor
    @Environment(\.palette) private var palette

    var body: some View {
        VStack(spacing: 5) {
            InfoRow(label: L("Lecture"), value: Format.rate(monitor.now.disk.read), color: palette.accent)
            InfoRow(label: L("Écriture"), value: Format.rate(monitor.now.disk.write), color: palette.second)
        }
    }
}

// MARK: - Apps

struct AppsTile: View {
    @Environment(\.isCalm) private var isCalm
    @EnvironmentObject private var monitor: Monitor
    @AppStorage("appsByCPU") private var byCPU = false
    @Environment(\.tileSize) private var size

    var body: some View {
        let rows = (isCalm ? [4, 8, 12] : [5, 12, 19])[min(size.h, 3) - 1], columns = size.w >= 3 ? 2 : 1
        let apps = monitor.now.apps.sorted { byCPU ? $0.cpu > $1.cpu : $0.memory > $1.memory }
        Tile(.apps, keepsAccessory: !size.isNarrow, accessory: {
            Picker("Trier les apps par", selection: $byCPU) {
                Text("Mémoire").tag(false)
                Text("Processeur").tag(true)
            }
            .pickerStyle(.segmented).labelsHidden().controlSize(.small).fixedSize()
        }) {
            HStack(alignment: .top, spacing: 28) {
                ForEach(0..<columns, id: \.self) { column in
                    AppList(apps: Array(apps.dropFirst(column * rows).prefix(rows)), byCPU: byCPU)
                }
            }
        }
    }
}

struct AppList: View {
    let apps: [AppReading]
    let byCPU: Bool

    var body: some View {
        VStack(spacing: 8) {
            ForEach(apps) { app in
                HStack(spacing: 8) {
                    Image(nsImage: AppIcons.icon(app.path)).resizable().frame(width: 23, height: 23)
                        .accessibilityHidden(true)
                    Text(app.name).lineLimit(1)
                    Spacer(minLength: 6)
                    Text(byCPU ? Format.finePercent(app.cpu) : Format.memory(app.memory))
                        .monospacedDigit().foregroundStyle(Color.quiet).fixedSize()
                }
                .font(.callout)
                .accessibilityElement(children: .combine)
            }
        }
        .frame(maxWidth: .infinity)
    }
}

// MARK: - Écrans

struct ScreensTile: View {
    @EnvironmentObject private var monitor: Monitor
    @Environment(\.palette) private var palette
    @Environment(\.tileSize) private var size

    var body: some View {
        Tile(.screens) {
            GeometryReader { space in
                let bounds = monitor.screens.reduce(CGRect.null) { $0.union($1.frame) }
                let scale = bounds.isNull ? 1 : min(space.size.width / bounds.width, space.size.height / bounds.height)
                let left = (space.size.width - bounds.width * scale) / 2
                let above = (space.size.height - bounds.height * scale) / 2
                ForEach(monitor.screens) { screen in
                    RoundedRectangle(cornerRadius: 7)
                        .fill(palette.accent.opacity(screen.isMain ? 0.5 : 0.2))
                        .strokeBorder(.primary.opacity(0.25), lineWidth: 1)
                        .overlay { Text("\(screen.id)").font(.title3.weight(.semibold)) }
                        .frame(width: max(0, screen.frame.width * scale - 4),
                               height: max(0, screen.frame.height * scale - 4))
                        .position(x: left + (screen.frame.midX - bounds.minX) * scale,
                                  y: above + (bounds.maxY - screen.frame.midY) * scale)
                }
            }
            .accessibilityHidden(true)
            VStack(spacing: 5) {
                ForEach(monitor.screens.prefix(3)) { screen in
                    if size.isNarrow {
                        Text("\(screen.id)  \(screen.name)").font(.callout).foregroundStyle(Color.quiet).lineLimit(1)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    } else {
                        InfoRow(label: "\(screen.id)  \(screen.name)",
                                value: "\(Int(screen.pixels.width)) × \(Int(screen.pixels.height)), \(screen.hertz) Hz")
                    }
                }
            }
        }
    }
}
