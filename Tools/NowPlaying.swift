import Foundation

// Lit ce qui joue sur le Mac, quelle que soit l'app : Spotify, un navigateur, un lecteur vidéo…
// macOS ne le dit qu'à ses propres outils. Cette bibliothèque est donc chargée par `perl`, fourni avec macOS,
// et parle à Panorama ligne par ligne : une ligne JSON par changement, une commande par ligne en retour.

private let framework = "/System/Library/PrivateFrameworks/MediaRemote.framework"
private let library = dlopen(framework + "/MediaRemote", RTLD_NOW)

private func function<T>(_ name: String, _ type: T.Type) -> T? {
    dlsym(library, name).map { unsafeBitCast($0, to: type) }
}

private typealias GetInfo = @convention(c) (DispatchQueue, @escaping @convention(block) (NSDictionary?) -> Void) -> Void
private typealias GetPlaying = @convention(c) (DispatchQueue, @escaping @convention(block) (Bool) -> Void) -> Void
private typealias Register = @convention(c) (DispatchQueue) -> Void
private typealias Send = @convention(c) (Int32, NSDictionary?) -> Bool
private typealias Seek = @convention(c) (Double) -> Void

private let getInfo = function("MRMediaRemoteGetNowPlayingInfo", GetInfo.self)
private let getPlaying = function("MRMediaRemoteGetNowPlayingApplicationIsPlaying", GetPlaying.self)
private let register = function("MRMediaRemoteRegisterForNowPlayingNotifications", Register.self)
private let sendCommand = function("MRMediaRemoteSendCommand", Send.self)
private let setElapsed = function("MRMediaRemoteSetElapsedTime", Seek.self)

/// Une valeur de la classe MRNowPlayingRequest, ou rien si macOS ne la connaît plus.
private func current(_ name: String) -> Any? {
    guard let type = NSClassFromString("MRNowPlayingRequest"), type.responds(to: NSSelectorFromString(name)) else { return nil }
    return (type as AnyObject).value(forKey: name)
}

@objc private protocol Request {
    @objc(requestNowPlayingItemArtworkOnQueue:completion:)
    func requestArtwork(on queue: DispatchQueue, completion: @escaping @convention(block) (NSObject?, NSError?) -> Void)
}

private final class Reader {
    private var last = "", artworkKey = "", artworkTries = 0
    private var pending: DispatchWorkItem?

    func start() {
        guard getInfo != nil, getPlaying != nil else { exit(2) }
        register?(.main)
        for name in ["InfoDidChange", "ApplicationIsPlayingDidChange", "ApplicationDidChange", "ApplicationClientStateDidChange"] {
            NotificationCenter.default.addObserver(forName: Notification.Name("kMRMediaRemoteNowPlaying\(name)Notification"),
                                                   object: nil, queue: .main) { [weak self] _ in self?.schedule() }
        }
        // Les commandes arrivent par l'entrée standard. Quand Panorama se ferme, elle se ferme aussi, et l'outil s'arrête.
        Thread.detachNewThread {
            while let line = readLine() { DispatchQueue.main.async { self.receive(line) } }
            exit(0)
        }
        read()
    }

    private func receive(_ line: String) {
        let words = line.split(separator: " ")
        switch words.first {
        case "toggle": _ = sendCommand?(2, nil)
        case "next": _ = sendCommand?(4, nil)
        case "previous": _ = sendCommand?(5, nil)
        case "seek": if words.count > 1, let time = Double(words[1]) { setElapsed?(time) }
        default: last = ""
        }
        schedule()
    }

    /// Plusieurs annonces arrivent souvent ensemble : on les regroupe.
    private func schedule() {
        guard pending == nil else { return }
        let work = DispatchWorkItem { [weak self] in self?.pending = nil; self?.read() }
        pending = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05, execute: work)
    }

    private func read() {
        getInfo?(.main) { [self] info in
            getPlaying?(.main) { [self] playing in report(info, playing) }
        }
    }

    private func report(_ info: NSDictionary?, _ playing: Bool) {
        func value(_ key: String) -> Any? { info?["kMRMediaRemoteNowPlayingInfo" + key] }
        guard let title = value("Title") as? String, !title.isEmpty else { artworkKey = ""; return emit([:]) }
        let client = (current("localNowPlayingPlayerPath") as? NSObject)?.value(forKey: "client") as? NSObject
        let bundle = client?.value(forKey: "parentApplicationBundleIdentifier") as? String ?? client?.value(forKey: "bundleIdentifier") as? String
        let commands = Set((current("localSupportedCommands") as? [NSObject] ?? [])
            .filter { ($0.value(forKey: "enabled") as? Bool) == true }.compactMap { $0.value(forKey: "command") as? Int })
        let artist = value("Artist") as? String ?? ""
        emit(["bundle": bundle ?? "", "title": title, "artist": artist, "playing": playing,
              "duration": value("Duration") as? Double ?? 0, "elapsed": value("ElapsedTime") as? Double ?? 0,
              "rate": value("PlaybackRate") as? Double ?? 1,
              "date": (value("Timestamp") as? Date ?? Date()).timeIntervalSince1970,
              "next": commands.contains(4), "previous": commands.contains(5), "seek": commands.contains(24)])

        let key = [bundle ?? "", title, artist, value("ArtworkIdentifier") as? String ?? ""].joined(separator: "\n")
        if key != artworkKey { artworkKey = key; artworkTries = 0; loadArtwork(key) }
    }

    /// L'image arrive parfois un peu après le titre.
    private func loadArtwork(_ key: String) {
        guard key == artworkKey, let type = NSClassFromString("MRNowPlayingRequest") as? NSObject.Type,
              let path = current("localNowPlayingPlayerPath") else { return }
        let request = type.perform(NSSelectorFromString("alloc"))?.takeUnretainedValue()
            .perform(NSSelectorFromString("initWithPlayerPath:"), with: path)?.takeRetainedValue()
        (request as AnyObject?)?.requestArtwork?(on: .main) { [self] artwork, _ in
            guard key == artworkKey else { return }
            if let data = artwork?.value(forKey: "imageData") as? Data, !data.isEmpty {
                write(["artwork": data.base64EncodedString()])
            } else if artworkTries < 6 {
                artworkTries += 1
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { self.loadArtwork(key) }
            } else { write(["artwork": ""]) }
        }
    }

    private func emit(_ state: [String: Any]) {
        guard let data = try? JSONSerialization.data(withJSONObject: state, options: .sortedKeys) else { return }
        let text = String(decoding: data, as: UTF8.self)
        guard text != last else { return }
        last = text
        write(state)
    }

    private func write(_ object: [String: Any]) {
        guard var data = try? JSONSerialization.data(withJSONObject: object, options: .sortedKeys) else { return }
        data.append(10)
        FileHandle.standardOutput.write(data)
    }
}

private let reader = Reader()

@_cdecl("panorama_now_playing")
public func panoramaNowPlaying(_ first: UnsafeMutableRawPointer?, _ second: UnsafeMutableRawPointer?) {
    signal(SIGPIPE, SIG_DFL)
    Bundle(path: framework)?.load()
    reader.start()
    RunLoop.main.run()
}
