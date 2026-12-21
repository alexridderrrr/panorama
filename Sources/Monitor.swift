import AppKit
import SwiftUI

struct Point: Identifiable {
    let id: Int          // numéro du relevé
    let value: Double
}

struct Screen: Identifiable {
    let id: Int
    let name: String
    let frame: CGRect
    let pixels: CGSize
    let hertz: Int
    let isMain: Bool
}

struct Alert: Identifiable {
    enum Level { case warning, critical }
    var id: String { text }
    let text: String
    let level: Level
}

@MainActor
final class Monitor: ObservableObject {
    static let interval = 2.0
    static let historyLength = 60       // 60 relevés, soit deux minutes

    private(set) var now = Snapshot()
    private(set) var tick = 0
    @Published private(set) var screens: [Screen] = []
    @Published private(set) var batteryHealth: Int?
    @Published private(set) var accessories: [Accessory]?
    /// Appelé à chaque relevé, même fenêtre cachée (texte de la barre des menus).
    var onSample: (() -> Void)?
    /// Les accessoires ne sont lus qu'une fois leur widget affiché.
    var wantsAccessories = false { didSet { if wantsAccessories, !oldValue { readAccessories() } } }
    let machine = Sampler.machineInfo()

    private(set) var cpu: [Point] = [], gpu: [Point] = [], down: [Point] = [], up: [Point] = [],
                     diskRead: [Point] = [], diskWrite: [Point] = []
    /// Activité de chaque cœur à chaque relevé, du plus ancien au plus récent.
    private(set) var coreHistory: [[Double]] = []

    private let sampler = Sampler()
    private let queue = DispatchQueue(label: "panorama.sampler", qos: .utility)
    private var timer: Timer?

    init() {
        readScreens()
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification,
                                               object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.readScreens() }
        }
        NotificationCenter.default.addObserver(forName: NSWindow.didChangeOcclusionStateNotification,
                                               object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.objectWillChange.send() }
        }
        // Premier relevé de référence, puis un relevé rapproché pour remplir le panneau aussitôt.
        queue.async { [sampler] in _ = sampler.sample() }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in self?.refresh() }
        let timer = Timer(timeInterval: Self.interval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
        timer.tolerance = 0.2
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        DispatchQueue.global(qos: .utility).async {
            let health = Sampler.batteryHealth()
            DispatchQueue.main.async { [weak self] in self?.batteryHealth = health }
        }
    }

    private func refresh() {
        queue.async { [sampler] in
            let snapshot = sampler.sample()
            DispatchQueue.main.async { [weak self] in self?.apply(snapshot) }
        }
    }

    private func apply(_ snapshot: Snapshot) {
        let next = tick + 1
        func push(_ list: inout [Point], _ value: Double) {
            list.append(Point(id: next, value: value))
            if list.count > Self.historyLength { list.removeFirst(list.count - Self.historyLength) }
        }
        push(&cpu, snapshot.cpu.total)
        push(&gpu, snapshot.gpu.usage)
        push(&down, snapshot.network.down)
        push(&up, snapshot.network.up)
        push(&diskRead, snapshot.disk.read)
        push(&diskWrite, snapshot.disk.write)
        coreHistory.append(snapshot.cpu.cores)
        if coreHistory.count > Self.historyLength { coreHistory.removeFirst() }
        now = snapshot
        tick = next
        // Fenêtre cachée : on garde l'historique sans rien redessiner.
        if hasVisibleWindow { objectWillChange.send() }
        onSample?()
        if wantsAccessories, tick % 15 == 0 { readAccessories() }
    }

    /// Une fenêtre de Panorama est-elle visible ? L'icône de la barre des menus, elle, ne compte pas.
    private var hasVisibleWindow: Bool {
        NSApp.windows.contains {
            $0.isVisible && $0.occlusionState.contains(.visible) && !$0.className.contains("StatusBar")
        }
    }

    private func readAccessories() {
        DispatchQueue.global(qos: .utility).async {
            let list = Sampler.accessories()
            DispatchQueue.main.async { [weak self] in self?.accessories = list }
        }
    }

    private func readScreens() {
        let main = NSScreen.screens.first
        screens = NSScreen.screens.enumerated().map { index, screen in
            // macOS numérote les écrans identiques « (1) », « (2) » : on garde notre seul numéro.
            Screen(id: index + 1,
                   name: screen.localizedName.replacingOccurrences(of: " \\(\\d+\\)$", with: "",
                                                                    options: .regularExpression), frame: screen.frame,
                   pixels: screen.convertRectToBacking(screen.frame).size,
                   hertz: screen.maximumFramesPerSecond, isMain: screen == main)
        }
    }

    // MARK: Points à surveiller

    var systemVolume: VolumeReading? { now.volumes.first(where: \.isSystem) }

    var alerts: [Alert] {
        var list: [Alert] = []
        if let disk = systemVolume {
            if disk.fraction > 0.95 { list.append(Alert(text: L("Stockage saturé"), level: .critical)) }
            else if disk.fraction > 0.9 { list.append(Alert(text: L("Stockage presque plein"), level: .warning)) }
        }
        if now.memory.pressure >= 4 { list.append(Alert(text: L("Mémoire saturée"), level: .critical)) }
        else if now.memory.pressure >= 2 { list.append(Alert(text: L("Mémoire sous pression"), level: .warning)) }
        switch now.thermal {
        case .serious: list.append(Alert(text: L("Le Mac chauffe"), level: .warning))
        case .critical: list.append(Alert(text: L("Surchauffe"), level: .critical))
        default: break
        }
        if let battery = now.battery, !battery.plugged, battery.level <= 0.2 {
            list.append(Alert(text: L("Batterie faible"), level: battery.level <= 0.1 ? .critical : .warning))
        }
        if let health = batteryHealth, health < 80 {
            list.append(Alert(text: L("Batterie usée"), level: .warning))
        }
        return list
    }
}

// MARK: - Mise en forme

/// Texte dans la langue du Mac. La clé est le texte français ; l'anglais est dans Resources/en.lproj.
func L(_ text: String.LocalizationValue) -> String { String(localized: text) }

enum Format {
    static func percent(_ value: Double) -> String {
        min(max(value, 0), 1).formatted(.percent.precision(.fractionLength(0)))
    }

    /// Avec une décimale, pour distinguer les petites parts.
    static func finePercent(_ value: Double) -> String {
        value.formatted(.percent.precision(.fractionLength(1)))
    }

    /// Mémoire vive, en unités binaires (16 Go = 16 × 1024³), comme macOS.
    static func memory(_ bytes: UInt64) -> String {
        let gigabytes = Double(bytes) / 1_073_741_824
        if gigabytes >= 1 {
            return L("\(gigabytes.formatted(.number.precision(.fractionLength(0...1)))) Go")
        }
        return L("\((Double(bytes) / 1_048_576).formatted(.number.precision(.fractionLength(0)))) Mo")
    }

    /// Fichiers et disques, en unités décimales, comme le Finder.
    static func disk(_ bytes: Int64) -> String {
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        // À partir de 10 Go, les décimales n'apportent rien.
        let rounded = bytes >= 10_000_000_000 && bytes < 1_000_000_000_000
            ? (bytes + 500_000_000) / 1_000_000_000 * 1_000_000_000 : bytes
        formatter.allowedUnits = bytes >= 1_000_000_000_000 ? .useTB : .useGB
        return formatter.string(fromByteCount: rounded)
    }

    static func rate(_ bytesPerSecond: Double) -> String {
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        formatter.allowedUnits = bytesPerSecond < 1_000_000 ? .useKB : [.useMB, .useGB]
        formatter.allowsNonnumericFormatting = false
        return formatter.string(fromByteCount: Int64(bytesPerSecond)) + "/s"
    }

    static func uptime(since boot: Date) -> String {
        let minutes = max(0, Int(Date().timeIntervalSince(boot) / 60))
        let days = minutes / 1440, hours = minutes / 60 % 24
        if days > 0 { return L("\(days) j \(hours) h") }
        return hours > 0 ? "\(hours) h \(minutes % 60) min" : "\(minutes) min"
    }

    static func duration(_ minutes: Int) -> String {
        minutes >= 60 ? L("\(minutes / 60) h \(String(format: "%02d", minutes % 60))") : "\(minutes) min"
    }

    /// Plafond rond juste au-dessus du débit le plus élevé affiché.
    static func ceiling(_ points: [Point]) -> Double {
        let peak = max(points.map(\.value).max() ?? 0, 100_000)
        let magnitude = pow(10, floor(log10(peak)))
        return [1, 2, 4, 6, 8, 10].map { $0 * magnitude }.first { $0 >= peak } ?? peak
    }

    /// Position dans un morceau : 0:04, 1:20.
    static func playback(_ seconds: TimeInterval) -> String {
        let total = Int(max(0, seconds)), rest = String(format: "%02d", total % 60)
        return total >= 3600 ? "\(total / 3600):\(String(format: "%02d", total / 60 % 60)):\(rest)" : "\(total / 60):\(rest)"
    }
    static func countdown(_ seconds: TimeInterval) -> String {
        let total = Int(seconds.rounded(.up))
        let minutes = String(format: "%02d:%02d", total / 60 % 60, total % 60)
        return total >= 3600 ? "\(total / 3600):\(minutes)" : minutes
    }
}
