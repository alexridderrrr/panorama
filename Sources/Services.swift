import AppKit
import Combine
import SwiftUI

/// Lance un petit outil de macOS hors du fil principal. `nil` si la commande échoue.
enum Tool {
    static func run(_ path: String, _ arguments: [String]) async -> String? {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let process = Process(), pipe = Pipe()
                process.executableURL = URL(fileURLWithPath: path)
                process.arguments = arguments
                process.standardOutput = pipe
                process.standardError = FileHandle.nullDevice
                guard (try? process.run()) != nil else { return continuation.resume(returning: nil) }
                let data = pipe.fileHandleForReading.readDataToEndOfFile()
                process.waitUntilExit()
                continuation.resume(returning: process.terminationStatus == 0 ? String(decoding: data, as: UTF8.self) : nil)
            }
        }
    }
}

// MARK: - Musique

/// Titre en cours. Les lecteurs annoncent leurs changements ; AppleScript sert à la pochette et aux commandes.
@MainActor
final class MusicService: ObservableObject {
    enum Player: String, CaseIterable {
        case spotify = "Spotify", music = "Music"
        var bundle: String { self == .spotify ? "com.spotify.client" : "com.apple.Music" }
        var notification: String { self == .spotify ? "com.spotify.client.PlaybackStateChanged" : "com.apple.Music.playerInfo" }
        var title: String { self == .spotify ? "Spotify" : L("Musique") }
        var isRunning: Bool { !NSRunningApplication.runningApplications(withBundleIdentifier: bundle).isEmpty }
    }

    struct Track {
        var player: Player
        var title: String, artist: String
        var isPlaying: Bool
        var duration: Double, position: Double      // secondes
        var measured = Date()

        func elapsed(at date: Date) -> Double {
            min(duration, position + (isPlaying ? max(0, date.timeIntervalSince(measured)) : 0))
        }
    }

    /// Ce que l'on sait des titres suivants.
    enum Upcoming: Equatable {
        case loading, needsSpotify, shuffled, unknown, songs([Song])
    }

    @Published private(set) var track: Track? {
        didSet { if track?.title != oldValue?.title || track?.player != oldValue?.player { refreshUpcoming() } }
    }
    @Published private(set) var upcoming = Upcoming.loading
    @Published private(set) var artwork: NSImage? { didSet { tones = artwork.map(Self.tones) ?? [] } }
    /// Les couleurs dominantes de la pochette, de la plus présente à la moins présente.
    @Published private(set) var tones: [Color] = []
    /// Vrai quand macOS refuse à Panorama de piloter le lecteur.
    @Published private(set) var isBlocked = false
    private var artworkURL = ""
    private var isActive = false
    private let spotify: SpotifyAccount
    private var links: Set<AnyCancellable> = []

    init(spotify: SpotifyAccount) {
        self.spotify = spotify
        spotify.$isConnected.dropFirst().receive(on: RunLoop.main)
            .sink { [weak self] _ in MainActor.assumeIsolated { self?.refreshUpcoming() } }.store(in: &links)
    }

    /// À appeler quand un widget Musique apparaît : rien n'est demandé au lecteur avant.
    func activate() {
        guard !isActive else { return }
        isActive = true
        for player in Player.allCases {
            DistributedNotificationCenter.default().addObserver(forName: Notification.Name(player.notification), object: nil,
                                                                queue: .main) { [weak self] note in
                let info = note.userInfo ?? [:]
                MainActor.assumeIsolated { self?.receive(player, info) }
            }
        }
        Task { await refresh() }
    }

    func open() {
        let player = track?.player ?? Player.allCases.first { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0.bundle) != nil }
        if let player, let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: player.bundle) {
            NSWorkspace.shared.openApplication(at: url, configuration: .init())
        }
    }

    func send(_ command: String) {
        guard let player = track?.player, player.isRunning else { return open() }
        Task {
            isBlocked = await Tool.run("/usr/bin/osascript", ["-e", "tell application \"\(player.rawValue)\" to \(command)"]) == nil
            await refresh()
        }
    }

    /// Va directement à un moment du morceau.
    func seek(to seconds: Double) {
        guard var track, track.player.isRunning else { return }
        let target = min(max(seconds, 0), max(track.duration - 1, 0))
        track.position = target
        track.measured = Date()
        self.track = track
        script("on run a\ntell application \"\(track.player.rawValue)\" to set player position to ((item 1 of a) as integer)\nend run",
               [String(Int(target.rounded()))])
    }

    /// Joue un des titres à venir. Spotify avance titre par titre, pour garder la file d'attente intacte.
    func play(upcoming song: Song) {
        guard let player = track?.player, case .songs(let songs) = upcoming,
              let index = songs.firstIndex(of: song) else { return }
        switch player {
        case .spotify: script("tell application \"Spotify\"\nrepeat \(index + 1) times\nnext track\ndelay 0.15\nend repeat\nplay\nend tell")
        case .music: script("on run a\ntell application \"Music\" to play track ((item 1 of a) as integer) of current playlist\nend run", [song.id])
        }
    }

    // MARK: Recherche

    var searchPlayer: Player? {
        if let player = track?.player { return player == .music || spotify.isConnected ? player : nil }
        if spotify.isConnected && Player.spotify.isRunning { return .spotify }
        return Player.music.isRunning ? .music : nil
    }

    func search(_ text: String) async -> [Song] {
        switch searchPlayer {
        case .spotify: return await spotify.search(text)
        case .music:
            let code = """
            on run a
            tell application "Music"
            set out to ""
            set found to search library playlist 1 for (item 1 of a) only songs
            repeat with i from 1 to (count found)
            if i > 6 then exit repeat
            set t to item i of found
            set out to out & (persistent ID of t) & tab & (name of t) & tab & (artist of t) & linefeed
            end repeat
            return out
            end tell
            end run
            """
            return Self.songs(await Tool.run("/usr/bin/osascript", ["-e", code, text]) ?? "")
        case nil: return []
        }
    }

    func play(found song: Song) {
        switch searchPlayer {
        case .spotify: script("on run a\ntell application \"Spotify\" to play track (item 1 of a)\nend run", [song.id])
        case .music: script("on run a\ntell application \"Music\" to play (first track of library playlist 1 whose persistent ID is (item 1 of a))\nend run", [song.id])
        case nil: break
        }
    }

    // MARK: Titres suivants

    /// Les textes venus de l'extérieur passent en arguments, jamais dans le code du script.
    private func script(_ code: String, _ arguments: [String] = []) {
        Task {
            isBlocked = await Tool.run("/usr/bin/osascript", ["-e", code] + arguments) == nil
            await refresh()
        }
    }

    private static func songs(_ text: String) -> [Song] {
        text.components(separatedBy: "\n").compactMap { line in
            let parts = line.components(separatedBy: "\t")
            return parts.count == 3 ? Song(id: parts[0], title: parts[1], artist: parts[2]) : nil
        }
    }

    func refreshUpcoming() {
        guard isActive, let player = track?.player else { return }
        Task {
            // Spotify met un instant à mettre sa file à jour après un changement de titre.
            if player == .spotify && spotify.isConnected { try? await Task.sleep(for: .milliseconds(600)) }
            let result = await loadUpcoming(player)
            if track?.player == player { upcoming = result }
        }
    }

    private func loadUpcoming(_ player: Player) async -> Upcoming {
        if player == .spotify {
            guard spotify.isConnected else { return .needsSpotify }
            return await spotify.upcoming().map(Upcoming.songs) ?? (spotify.isConnected ? .unknown : .needsSpotify)
        }
        let code = """
        tell application "Music"
        if shuffle enabled then return "shuffled"
        set out to ""
        set p to current playlist
        set i to index of current track
        repeat with k from (i + 1) to (i + 5)
        if k > (count tracks of p) then exit repeat
        set t to track k of p
        set out to out & k & tab & (name of t) & tab & (artist of t) & linefeed
        end repeat
        return out
        end tell
        """
        guard let answer = await Tool.run("/usr/bin/osascript", ["-e", code]) else { return .unknown }
        return answer.hasPrefix("shuffled") ? .shuffled : .songs(Self.songs(answer))
    }

    private func receive(_ player: Player, _ info: [AnyHashable: Any]) {
        guard let state = info["Player State"] as? String else { return }
        if state == "Stopped" {
            if track?.player == player { track = nil }
            return
        }
        let milliseconds = (info["Duration"] as? NSNumber ?? info["Total Time"] as? NSNumber)?.doubleValue ?? 0
        let known = track?.title == info["Name"] as? String ? track?.elapsed(at: Date()) : nil
        track = Track(player: player, title: info["Name"] as? String ?? "", artist: info["Artist"] as? String ?? "",
                      isPlaying: state == "Playing", duration: milliseconds / 1000,
                      position: (info["Playback Position"] as? NSNumber)?.doubleValue ?? known ?? 0)
        Task { await refresh() }
    }

    private func refresh() async {
        for player in Player.allCases where player.isRunning {
            // Spotify donne la durée en millisecondes et l'adresse de la pochette ; Musique, non.
            let length = player == .spotify ? "((duration of current track) / 1000)" : "(duration of current track)"
            let cover = player == .spotify ? "(artwork url of current track)" : "\"\""
            let script = """
            tell application "\(player.rawValue)"
            if player state is stopped then return "stopped"
            set s to player state as text
            return s & linefeed & (name of current track) & linefeed & (artist of current track) & linefeed & \
            (\(length) as text) & linefeed & (player position as text) & linefeed & \(cover)
            end tell
            """
            guard let answer = await Tool.run("/usr/bin/osascript", ["-e", script]) else { isBlocked = true; continue }
            isBlocked = false
            let lines = answer.trimmingCharacters(in: .whitespacesAndNewlines).components(separatedBy: "\n")
            guard lines.count >= 5 else { continue }
            func number(_ text: String) -> Double { Double(text.replacingOccurrences(of: ",", with: ".")) ?? 0 }
            track = Track(player: player, title: lines[1], artist: lines[2], isPlaying: lines[0] == "playing",
                          duration: number(lines[3]), position: number(lines[4]))
            await loadArtwork(lines.count > 5 ? lines[5] : "")
            return
        }
    }

    private func loadArtwork(_ address: String) async {
        guard address != artworkURL else { return }
        artworkURL = address
        // L'ancienne pochette reste affichée jusqu'à l'arrivée de la nouvelle : pas d'éclair entre deux titres.
        guard let url = URL(string: address), url.scheme == "https",
              let (data, _) = try? await URLSession.shared.data(from: url) else {
            if address == artworkURL { artwork = nil }
            return
        }
        if address == artworkURL { artwork = NSImage(data: data) }
    }

    static func tones(_ image: NSImage) -> [Color] {
        let side = 24
        guard let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: side, pixelsHigh: side, bitsPerSample: 8, samplesPerPixel: 4,
                                            hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
              let context = NSGraphicsContext(bitmapImageRep: bitmap) else { return [] }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = context
        image.draw(in: NSRect(x: 0, y: 0, width: side, height: side))
        NSGraphicsContext.restoreGraphicsState()
        // Douze familles de teintes ; les pixels vifs comptent plus que les gris.
        var groups = Array(repeating: (weight: 0.0, hue: 0.0, saturation: 0.0, light: 0.0), count: 12)
        var gray = 0.0
        for x in 0..<side {
            for y in 0..<side {
                guard let color = bitmap.colorAt(x: x, y: y)?.usingColorSpace(.sRGB) else { continue }
                let (h, s, b) = (color.hueComponent, color.saturationComponent, color.brightnessComponent)
                gray += b / Double(side * side)
                let weight = s * s * b
                guard weight > 0.04 else { continue }
                let index = min(11, Int(h * 12))
                groups[index].weight += weight
                groups[index].hue += h * weight
                groups[index].saturation += s * weight
                groups[index].light += b * weight
            }
        }
        let found = groups.filter { $0.weight > 2 }.sorted { $0.weight > $1.weight }.prefix(3).map {
            Color(hue: $0.hue / $0.weight, saturation: min(0.85, $0.saturation / $0.weight), brightness: max(0.68, $0.light / $0.weight))
        }
        // Pochette en noir et blanc : on reste dans les gris.
        return found.isEmpty ? [Color(white: max(0.7, gray)), Color(white: 0.45), Color(white: 0.3)] : Array(found)
    }
}

// MARK: - Météo

struct City: Codable, Equatable, Identifiable {
    var id: String { "\(latitude),\(longitude)" }
    var name: String, latitude: Double, longitude: Double
    var country: String?, admin1: String?
    var detail: String { [admin1, country].compactMap { $0 }.joined(separator: ", ") }
}

struct Forecast: Decodable {
    struct Current: Decodable {
        var temperature_2m: Double, apparent_temperature: Double, weather_code: Int, is_day: Int, wind_speed_10m: Double
    }
    struct Hourly: Decodable { var time: [Double], temperature_2m: [Double], weather_code: [Int], is_day: [Int] }
    struct Daily: Decodable {
        var time: [Double], weather_code: [Int], temperature_2m_max: [Double], temperature_2m_min: [Double]
        var sunrise: [Double], sunset: [Double]
    }
    var timezone: String
    var current: Current, hourly: Hourly, daily: Daily
    var zone: TimeZone { TimeZone(identifier: timezone) ?? .current }
}

/// Météo d'Open-Meteo, sans compte. Seuls le nom cherché et les coordonnées de la ville choisie sont envoyés.
@MainActor
final class WeatherService: ObservableObject {
    @Published private(set) var city: City?
    @Published private(set) var forecast: Forecast?
    @Published private(set) var failed = false
    private var updated = Date.distantPast
    private var timer: Timer?

    init() {
        city = UserDefaults.standard.data(forKey: "city").flatMap { try? JSONDecoder().decode(City.self, from: $0) }
    }

    func activate() {
        guard timer == nil else { return }
        let timer = Timer(timeInterval: 60, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refreshIfNeeded() }
        }
        timer.tolerance = 10
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        refreshIfNeeded()
    }

    func select(_ city: City) {
        self.city = city
        UserDefaults.standard.set(try? JSONEncoder().encode(city), forKey: "city")
        forecast = nil
        updated = .distantPast
        refreshIfNeeded()
    }

    static func search(_ text: String) async -> [City] {
        struct Answer: Decodable { var results: [City]? }
        var parts = URLComponents(string: "https://geocoding-api.open-meteo.com/v1/search")!
        parts.queryItems = [.init(name: "name", value: text), .init(name: "count", value: "6"), .init(name: "language", value: Bundle.main.preferredLocalizations.first ?? "en")]
        guard let url = parts.url, let (data, _) = try? await URLSession.shared.data(from: url) else { return [] }
        return (try? JSONDecoder().decode(Answer.self, from: data))?.results ?? []
    }

    /// Toutes les 30 minutes, ou chaque minute après un échec.
    private func refreshIfNeeded() {
        guard let city, failed || Date().timeIntervalSince(updated) > 1800 else { return }
        updated = Date()
        Task {
            var parts = URLComponents(string: "https://api.open-meteo.com/v1/forecast")!
            parts.queryItems = [
                .init(name: "latitude", value: "\(city.latitude)"), .init(name: "longitude", value: "\(city.longitude)"),
                .init(name: "current", value: "temperature_2m,apparent_temperature,weather_code,is_day,wind_speed_10m"),
                .init(name: "hourly", value: "temperature_2m,weather_code,is_day"),
                .init(name: "daily", value: "weather_code,temperature_2m_max,temperature_2m_min,sunrise,sunset"),
                .init(name: "timezone", value: "auto"), .init(name: "timeformat", value: "unixtime"),
                .init(name: "forecast_days", value: "6"),
            ]
            guard let url = parts.url, let (data, _) = try? await URLSession.shared.data(from: url),
                  let answer = try? JSONDecoder().decode(Forecast.self, from: data) else { failed = true; return }
            guard city == self.city else { return }
            failed = false
            forecast = answer
        }
    }
}

enum WeatherCode {
    /// Codes météo de l'OMM, regroupés.
    static func describe(_ code: Int, day: Bool) -> (text: String, symbol: String) {
        switch code {
        case 0: (L("Dégagé"), day ? "sun.max.fill" : "moon.stars.fill")
        case 1, 2: (L("Peu nuageux"), day ? "cloud.sun.fill" : "cloud.moon.fill")
        case 3: (L("Couvert"), "cloud.fill")
        case 45, 48: (L("Brouillard"), "cloud.fog.fill")
        case 51...57: (L("Bruine"), "cloud.drizzle.fill")
        case 61...67: (L("Pluie"), "cloud.rain.fill")
        case 71...77, 85, 86: (L("Neige"), "cloud.snow.fill")
        case 80...82: (L("Averses"), "cloud.heavyrain.fill")
        case 95...99: (L("Orage"), "cloud.bolt.rain.fill")
        default: ("—", "cloud.fill")
        }
    }
}

// MARK: - Raccourcis

@MainActor
final class ShortcutsService: ObservableObject {
    @Published private(set) var names: [String]?
    @Published private(set) var running: Set<String> = []

    func load() {
        Task {
            let list = await Tool.run("/usr/bin/shortcuts", ["list"]) ?? ""
            names = list.components(separatedBy: "\n").filter { !$0.isEmpty }
        }
    }

    func run(_ name: String) {
        guard running.insert(name).inserted else { return }
        Task {
            _ = await Tool.run("/usr/bin/shortcuts", ["run", name])
            running.remove(name)
        }
    }
}

// MARK: - Tâches

struct TaskItem: Codable, Identifiable, Equatable {
    var id = UUID()
    var text: String
    var done = false
}

@MainActor
final class TaskStore: ObservableObject {
    @Published var items: [TaskItem] {
        didSet { UserDefaults.standard.set(try? JSONEncoder().encode(items), forKey: "tasks") }
    }
    init() {
        items = UserDefaults.standard.data(forKey: "tasks").flatMap { try? JSONDecoder().decode([TaskItem].self, from: $0) } ?? []
    }
    func add(_ text: String) {
        let text = text.trimmingCharacters(in: .whitespaces)
        if !text.isEmpty { items.append(TaskItem(text: text)) }
    }
}
