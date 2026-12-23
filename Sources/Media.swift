import AppKit
import Combine
import SwiftUI

/// Ce qui joue sur le Mac, dans n'importe quelle app : un morceau de Spotify, une vidéo dans un navigateur…
/// Un petit outil lancé à côté (Tools/NowPlaying.swift) écoute macOS et transmet les commandes.
/// S'il ne marche plus après une mise à jour, on se contente de Spotify et de Musique.
@MainActor
final class MediaService: ObservableObject {
    struct Item: Equatable {
        var bundle: String, title: String, artist: String
        var isPlaying: Bool
        var duration: Double, position: Double, rate = 1.0
        var measured: Date
        var canSkip = true, canSeek = true

        func elapsed(at date: Date) -> Double {
            let time = position + (isPlaying ? max(0, date.timeIntervalSince(measured)) * rate : 0)
            return duration > 0 ? min(duration, time) : time
        }
        /// Le même morceau ou la même vidéo, en lecture ou non.
        var identity: String { [bundle, title, artist].joined(separator: "\n") }
    }

    @Published private(set) var item: Item?
    @Published private(set) var artwork: NSImage?
    @Published private(set) var tones: [Color] = []
    /// L'icône de l'app qui joue.
    @Published private(set) var icon: NSImage?

    /// Une miniature de vidéo plutôt qu'une pochette carrée.
    var isWide: Bool { artwork.map { $0.size.width > $0.size.height * 1.25 } ?? false }

    private let music: MusicService
    private var process: Process?, input: FileHandle?
    private var buffer = Data()
    private var failures = 0, isStarted = false
    private var links: Set<AnyCancellable> = []
    private var clearing: DispatchWorkItem?
    /// Ce que l'on vient de demander : l'écran répond tout de suite, sans attendre la confirmation de l'app.
    private var expected: (isPlaying: Bool, until: Date)?

    init(music: MusicService) { self.music = music }

    func start() {
        guard !isStarted else { return }
        isStarted = true
        launch()
    }

    // MARK: Commandes

    func toggle() {
        guard var item else { return }
        let now = Date()
        item.position = item.elapsed(at: now)
        item.measured = now
        item.isPlaying.toggle()
        expected = (item.isPlaying, now.addingTimeInterval(1.2))
        self.item = item
        send("toggle") { $0.send("playpause") }
        // Si l'app n'a pas suivi, l'écran revient à la réalité.
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.3) { [weak self] in self?.write("refresh") }
    }

    func skip(forward: Bool) { send(forward ? "next" : "previous") { $0.send(forward ? "next track" : "previous track") } }

    func seek(to seconds: Double) {
        guard var item, item.canSeek else { return }
        item.position = min(max(seconds, 0), max(item.duration - 0.5, 0))
        item.measured = Date()
        self.item = item
        send("seek \(item.position)") { $0.seek(to: item.position) }
    }

    func seek(by seconds: Double) { if let item { seek(to: item.elapsed(at: Date()) + seconds) } }

    /// Montre l'app qui joue.
    func open() {
        guard let bundle = item?.bundle, let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundle) else { return music.open() }
        NSWorkspace.shared.openApplication(at: url, configuration: .init())
    }

    private func send(_ command: String, fallback: (MusicService) -> Void) {
        if input != nil { write(command) } else { fallback(music) }
    }

    private func write(_ command: String) { try? input?.write(contentsOf: Data((command + "\n").utf8)) }

    // MARK: Lecture de l'outil

    private static let loader = """
    use DynaLoader; my $l = DynaLoader::dl_load_file($ARGV[0], 0) or exit 3; \
    my $s = DynaLoader::dl_find_symbol($l, "panorama_now_playing") or exit 3; \
    my $f = DynaLoader::dl_install_xsub("main::listen", $s); &$f();
    """

    private func launch() {
        guard failures < 3, let library = Bundle.main.url(forResource: "NowPlaying", withExtension: "dylib") else { return followMusic() }
        let process = Process(), output = Pipe(), commands = Pipe()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/perl")
        process.arguments = ["-e", Self.loader, library.path]
        process.standardOutput = output
        process.standardInput = commands
        process.standardError = FileHandle.nullDevice
        // Écrire à un outil qui vient de s'arrêter ne doit pas arrêter Panorama.
        _ = fcntl(commands.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1)
        output.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            if data.isEmpty { handle.readabilityHandler = nil } else { DispatchQueue.main.async { self?.receive(data) } }
        }
        let started = Date()
        process.terminationHandler = { [weak self] _ in
            DispatchQueue.main.async {
                guard let self else { return }
                self.input = nil
                self.buffer = Data()
                self.failures = Date().timeIntervalSince(started) > 60 ? 1 : self.failures + 1
                DispatchQueue.main.asyncAfter(deadline: .now() + 1) { self.launch() }
            }
        }
        guard (try? process.run()) != nil else { return followMusic() }
        self.process = process
        input = commands.fileHandleForWriting
    }

    private func receive(_ data: Data) {
        buffer.append(data)
        while let end = buffer.firstIndex(of: 10) {
            let line = Data(buffer[buffer.startIndex..<end])
            buffer = Data(buffer[buffer.index(after: end)...])
            if let object = try? JSONSerialization.jsonObject(with: line) as? [String: Any] { read(object) }
        }
    }

    private func read(_ object: [String: Any]) {
        if let image = object["artwork"] as? String {
            return setArtwork(Data(base64Encoded: image).flatMap(NSImage.init(data:)))
        }
        guard let title = object["title"] as? String else {
            // Entre deux titres, macOS annonce souvent un court vide.
            let work = DispatchWorkItem { [weak self] in self?.show(nil); self?.setArtwork(nil) }
            clearing = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8, execute: work)
            return
        }
        clearing?.cancel()
        func number(_ key: String) -> Double { (object[key] as? NSNumber)?.doubleValue ?? 0 }
        func flag(_ key: String) -> Bool { object[key] as? Bool ?? false }
        let rate = number("rate")
        var next = Item(bundle: object["bundle"] as? String ?? "", title: title, artist: object["artist"] as? String ?? "",
                        isPlaying: flag("playing"), duration: number("duration"), position: number("elapsed"), rate: rate > 0 ? rate : 1,
                        measured: Date(timeIntervalSince1970: number("date")), canSkip: flag("next"), canSeek: flag("seek"))
        if let expected, Date() < expected.until, next.identity == item?.identity {
            if next.isPlaying == expected.isPlaying { self.expected = nil } else { return }
        }
        // En pause sans nouvelle mesure, la position est celle où l'on s'est arrêté.
        if !next.isPlaying, let item, item.identity == next.identity, item.isPlaying, item.measured == next.measured {
            next.position = item.elapsed(at: Date())
            next.measured = Date()
        }
        show(next)
    }

    private func show(_ next: Item?) {
        if next?.bundle != item?.bundle {
            icon = next.flatMap { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0.bundle) }
                .map { NSWorkspace.shared.icon(forFile: $0.path) }
        }
        if next != item { item = next }
    }

    private func setArtwork(_ image: NSImage?) {
        artwork = image
        tones = image.map(MusicService.tones) ?? []
    }

    /// Secours : seulement Spotify et Musique.
    private func followMusic() {
        guard links.isEmpty else { return }
        music.activate()
        music.$track.sink { [weak self] track in
            self?.show(track.map { Item(bundle: $0.player.bundle, title: $0.title, artist: $0.artist, isPlaying: $0.isPlaying,
                                        duration: $0.duration, position: $0.position, measured: $0.measured) })
        }.store(in: &links)
        music.$artwork.sink { [weak self] in self?.setArtwork($0) }.store(in: &links)
    }
}
