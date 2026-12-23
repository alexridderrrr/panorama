import SwiftUI

// Widgets visuels : anneaux, cœurs, musique, météo, soleil, lune, année, photo.

// MARK: - Anneaux

struct RingsTile: View {
    @EnvironmentObject private var monitor: Monitor
    @Environment(\.palette) private var palette
    @Environment(\.tileSize) private var size

    var body: some View {
        let values = [(L("Processeur"), monitor.now.cpu.total, palette.accent),
                      (L("Mémoire"), monitor.now.memory.fraction, palette.second),
                      (L("Stockage"), monitor.systemVolume?.fraction ?? 0, palette.third)]
        Tile(.rings) {
            let rings = ZStack {
                ForEach(values.indices, id: \.self) { index in
                    let width: CGFloat = size.isTall && !size.isNarrow ? 26 : 14
                    Circle().stroke(values[index].2.opacity(0.2), lineWidth: width)
                        .overlay {
                            Circle().trim(from: 0, to: min(max(values[index].1, 0), 1))
                                .stroke(values[index].2, style: StrokeStyle(lineWidth: width, lineCap: .round))
                                .rotationEffect(.degrees(-90))
                        }
                        .padding(width / 2 + CGFloat(index) * (width + 3))
                }
            }
            .aspectRatio(1, contentMode: .fit)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(values.map { "\($0.0) \(Format.percent($0.1))" }.joined(separator: ", "))

            let legend = VStack(spacing: 6) {
                ForEach(values, id: \.0) { InfoRow(label: $0.0, value: Format.percent($0.1), color: $0.2) }
            }
            if size.isSmall {
                rings.help(values.map { "\($0.0) : \(Format.percent($0.1))" }.joined(separator: "\n"))
            } else if size.isTall {
                rings
                legend
            } else {
                HStack(spacing: 20) { rings; legend }
            }
        }
    }
}

// MARK: - Carte des cœurs

struct CoreMap: View {
    @EnvironmentObject private var monitor: Monitor
    @Environment(\.palette) private var palette

    var body: some View {
        let order = monitor.machine.performanceCores + monitor.machine.efficiencyCores
        let split = monitor.machine.performanceCores.count, names = monitor.machine.coreNames
        VStack(spacing: 6) {
            Canvas { context, space in
                let columns = Monitor.historyLength, gap: CGFloat = 2, step: CGFloat = split > 0 && split < order.count ? 6 : 0
                let width = space.width / CGFloat(columns)
                let height = (space.height - step) / CGFloat(max(order.count, 1))
                let start = columns - monitor.coreHistory.count
                for column in 0..<columns {
                    for (row, core) in order.enumerated() {
                        let sample = column >= start ? monitor.coreHistory[column - start] : []
                        let value = sample.indices.contains(core) ? sample[core] : 0
                        let cell = CGRect(x: CGFloat(column) * width, y: CGFloat(row) * height + (row >= split ? step : 0),
                                          width: max(1, width - gap), height: max(1, height - gap))
                        context.fill(Path(roundedRect: cell, cornerRadius: 2.5),
                                     with: .color(palette.accent.opacity(0.1 + 0.9 * min(max(value, 0), 1))))
                    }
                }
            }
            HStack {
                Text("il y a 2 min")
                Spacer()
                Text(split == order.count ? L("\(split) cœurs")
                     : "\(split) \(names.fast.lowercased()), \(order.count - split) \(names.slow.lowercased())")
                Spacer()
                Text("maintenant")
            }
            .font(.caption).foregroundStyle(Color.quiet)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Activité des \(order.count) cœurs sur deux minutes")
        .accessibilityValue("Moyenne actuelle \(Format.percent(monitor.now.cpu.total))")
    }
}

// MARK: - Musique

struct MusicTile: View {
    @EnvironmentObject private var music: MusicService
    @EnvironmentObject private var spotify: SpotifyAccount
    @Environment(\.tileSize) private var size
    @Environment(\.isCalm) private var isCalm

    /// La suite ne prend de la place que lorsqu'on la connaît.
    private var hasUpcoming: Bool { if case .songs(let songs) = music.upcoming { !songs.isEmpty } else { false } }

    var body: some View {
        if size.isSmall, music.artwork != nil, music.track != nil {
            // Pochette plein cadre, commandes posées sur du verre.
            ArtworkView()
                .overlay(alignment: .bottom) {
                    VStack(spacing: 4) {
                        TrackTitles(centered: true)
                        TrackScrubber(showsTimes: false)
                        MusicButtons(compact: true)
                    }
                    .padding(.vertical, 8).padding(.horizontal, 12)
                    .frame(maxWidth: .infinity)
                    .glassEffect(.regular, in: .rect(cornerRadius: 18))
                    .padding(8)
                }
                .clipShape(.rect(cornerRadius: 26))
                .onAppear { music.activate() }
                .accessibilityElement(children: .contain)
                .accessibilityLabel("Musique")
        } else if isCalm, music.track != nil, size.isTall, !size.isNarrow {
            Tile(.music, keepsAccessory: true, picture: AnyView(ArtworkGlow()), accessory: { SongSearchButton() }) {
                HStack(spacing: 34) {
                    VStack(spacing: 14) {
                        GeometryReader { space in
                            let side = min(space.size.width, space.size.height)
                            ArtworkView().frame(width: side, height: side).clipShape(.rect(cornerRadius: 24))
                                .shadow(color: .black.opacity(0.4), radius: 22, y: 12)
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                        }
                        TrackTitles(centered: true, size: 21)
                        TrackScrubber()
                        MusicButtons()
                    }
                    if size.w >= 4 && hasUpcoming { UpNext().frame(width: 330) }
                }
                .environment(\.palette, Palette(accent: .white, second: .white, third: .white))
            }
            .onAppear { music.activate() }
        } else {
            Tile(.music, keepsAccessory: true, accessory: {
                HStack(spacing: 2) {
                    if !size.isNarrow { Text(music.track?.player.title ?? "").font(.callout).foregroundStyle(Color.quiet) }
                    SongSearchButton()
                }
            }) {
                if music.track == nil || !(size.isTall || size.w >= 3) {
                    MusicControls()
                } else if size.isTall {
                    MusicControls().frame(height: size.isNarrow ? 128 : 150)
                    Divider()
                    UpNext()
                } else {
                    HStack(spacing: 18) {
                        MusicControls()
                        UpNext().frame(width: size.w >= 4 ? 380 : 230)
                    }
                }
            }
        }
    }
}

struct MusicControls: View {
    @EnvironmentObject private var music: MusicService
    @Environment(\.tileSize) private var size

    var body: some View {
        Group {
            if music.isBlocked && music.track == nil {
                Message(L("Autorisez Panorama dans Réglages Système > Confidentialité et sécurité > Automatisation."),
                        action: L("Ouvrir les réglages")) {
                    if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation") {
                        NSWorkspace.shared.open(url)
                    }
                }
            } else if music.track == nil {
                Message(L("Aucune musique en cours."), action: L("Ouvrir le lecteur")) { music.open() }
            } else {
                HStack(spacing: 14) {
                    if !size.isNarrow {
                        ArtworkView().aspectRatio(1, contentMode: .fit).clipShape(.rect(cornerRadius: 14))
                    }
                    VStack(alignment: .leading, spacing: 8) {
                        TrackTitles()
                        TrackScrubber()
                        MusicButtons()
                    }
                }
                .frame(maxHeight: .infinity)
            }
        }
        .onAppear { music.activate() }
    }
}

// MARK: Titres suivants

/// Les cinq prochains titres ; un clic joue celui que l'on veut.
struct UpNext: View {
    @EnvironmentObject private var music: MusicService
    @EnvironmentObject private var spotify: SpotifyAccount

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("À suivre").font(.callout.weight(.semibold)).accessibilityAddTraits(.isHeader)
            switch music.upcoming {
            case .loading: EmptyView()
            case .needsSpotify: SpotifyPrompt()
            case .shuffled: note(L("La lecture aléatoire est active : Musique ne dit pas ce qui suit."))
            case .unknown: note(spotify.problem ?? L("Le lecteur ne donne pas la suite pour ce titre."))
            case .songs(let songs):
                if songs.isEmpty { note(L("Rien après ce titre.")) }
                ForEach(Array(songs.enumerated()), id: \.offset) { _, song in
                    SongRow(song: song, side: 22) { music.play(upcoming: song) }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func note(_ text: String) -> some View {
        Text(text).font(.callout).foregroundStyle(Color.quiet).fixedSize(horizontal: false, vertical: true)
    }
}

struct SongRow: View {
    let song: Song, side: CGFloat, action: () -> Void
    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                AsyncImage(url: song.cover) { $0.resizable().scaledToFill() } placeholder: {
                    Color.primary.opacity(0.1).overlay { Image(systemName: "music.note").font(.system(size: side * 0.45)) }
                }
                .frame(width: side, height: side).clipShape(.rect(cornerRadius: 5))
                .overlay { if isHovering { Image(systemName: "play.fill").font(.system(size: side * 0.45)).foregroundStyle(.white).shadow(radius: 2) } }
                Text(song.title).lineLimit(1).layoutPriority(1)
                Text(song.artist).foregroundStyle(Color.quiet).lineLimit(1)
                Spacer(minLength: 0)
            }
            .font(.callout)
            .padding(.vertical, 1).padding(.horizontal, 4)
            .background(.primary.opacity(isHovering ? 0.1 : 0), in: .rect(cornerRadius: 7))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.horizontal, -4)
        .onHover { isHovering = $0 }
        .help("\(song.title), \(song.artist)")
        .accessibilityLabel("Jouer \(song.title), \(song.artist)")
    }
}

// MARK: Recherche

struct SongSearchButton: View {
    @EnvironmentObject private var music: MusicService
    @EnvironmentObject private var spotify: SpotifyAccount
    @State private var isOpen = false

    var body: some View {
        if music.searchPlayer != nil {
            TileButton(L("Chercher un titre"), symbol: "magnifyingglass") { isOpen = true }
                .popover(isPresented: $isOpen, arrowEdge: .bottom) { SongSearch { isOpen = false } }
        }
    }
}

private struct SongSearch: View {
    @EnvironmentObject private var music: MusicService
    @State private var text = ""
    @State private var results: [Song] = []
    @State private var searched = false
    let done: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            TextField("Titre ou artiste", text: $text).textFieldStyle(.roundedBorder)
            ForEach(results) { song in
                SongRow(song: song, side: 30) { music.play(found: song); done() }
            }
            if searched && results.isEmpty { Text("Aucun titre trouvé.").foregroundStyle(Color.quiet) }
        }
        .padding(14).frame(width: 320)
        .task(id: text) {
            searched = false
            guard text.count >= 2 else { results = []; return }
            try? await Task.sleep(for: .milliseconds(350))
            guard !Task.isCancelled else { return }
            let found = await music.search(text)
            guard !Task.isCancelled else { return }
            results = found
            searched = true
        }
    }
}

// MARK: Connexion à Spotify

struct SpotifyPrompt: View {
    @State private var isOpen = false

    var body: some View {
        Message(L("Reliez votre compte pour voir et choisir les titres suivants."), action: L("Relier Spotify")) { isOpen = true }
            .popover(isPresented: $isOpen, arrowEdge: .bottom) { SpotifySetup() }
    }
}

private struct SpotifySetup: View {
    @EnvironmentObject private var spotify: SpotifyAccount
    @AppStorage("spotifyClient") private var saved = ""
    @State private var client = ""
    @State private var copied = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Relier Spotify").font(.headline)
            step(1, L("Sur le site développeur de Spotify, créez une app et cochez Web API.")) {
                Button("Ouvrir le site") {
                    if let url = URL(string: "https://developer.spotify.com/dashboard") { NSWorkspace.shared.open(url) }
                }
            }
            step(2, L("Collez cette adresse dans Redirect URIs, puis enregistrez.")) {
                Button(copied ? "Copié" : "Copier \(SpotifyAccount.redirect)") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(SpotifyAccount.redirect, forType: .string)
                    copied = true
                }
            }
            step(3, L("Copiez le Client ID de votre app et collez-le ici.")) {
                TextField("Client ID", text: $client).textFieldStyle(.roundedBorder)
            }
            HStack {
                Button("Relier") { spotify.connect(client: client) }
                    .buttonStyle(.borderedProminent).disabled(client.trimmingCharacters(in: .whitespaces).count < 20)
                if let problem = spotify.problem { Text(problem).font(.callout).foregroundStyle(Color.quiet) }
            }
            Text("Il faut un compte Premium. Vous vous connectez sur la page de Spotify : Panorama reçoit seulement le droit de lire ce qui passe et ce qui suit.")
                .font(.caption).foregroundStyle(Color.quiet).fixedSize(horizontal: false, vertical: true)
        }
        .padding(16).frame(width: 320)
        .onAppear { client = saved }
    }

    private func step(_ number: Int, _ text: String, @ViewBuilder action: () -> some View) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text("\(number)").font(.callout.weight(.semibold)).foregroundStyle(Color.quiet)
            VStack(alignment: .leading, spacing: 6) {
                Text(text).font(.callout).fixedSize(horizontal: false, vertical: true)
                action()
            }
        }
    }
}

struct ArtworkView: View {
    @EnvironmentObject private var music: MusicService
    @Environment(\.palette) private var palette

    var body: some View {
        Color.clear.overlay {
            if let artwork = music.artwork {
                Image(nsImage: artwork).resizable().scaledToFill()
            } else {
                LinearGradient(colors: [palette.accent, palette.third], startPoint: .topLeading, endPoint: .bottomTrailing)
                    .overlay { Image(systemName: "music.note").font(.system(size: 34)).foregroundStyle(palette.onAccent) }
            }
        }
        .clipped()
        .accessibilityHidden(true)
    }
}

/// La pochette, floutée et assombrie, comme lumière de fond.
struct ArtworkGlow: View {
    @EnvironmentObject private var music: MusicService
    @Environment(\.palette) private var palette

    var body: some View {
        let tones = music.tones.isEmpty ? [palette.accent, palette.third] : music.tones
        ZStack {
            LinearGradient(colors: [tones[0], tones[tones.count - 1]].map { $0.mix(with: .black, by: 0.5) },
                           startPoint: .topLeading, endPoint: .bottomTrailing)
            if let artwork = music.artwork {
                Color.clear.overlay { Image(nsImage: artwork).resizable().scaledToFill().blur(radius: 46, opaque: true).saturation(1.25) }
                    .overlay { LinearGradient(colors: [.black.opacity(0.3), .black.opacity(0.62)], startPoint: .top, endPoint: .bottom) }
            }
        }
        .clipped()
    }
}

struct TrackTitles: View {
    @EnvironmentObject private var music: MusicService
    var centered = false
    var size: CGFloat = 13

    var body: some View {
        VStack(alignment: centered ? .center : .leading, spacing: size > 15 ? 3 : 1) {
            Text(music.track?.title ?? "").font(.system(size: size, weight: .semibold)).lineLimit(1)
            Text(music.track?.artist ?? "").font(.system(size: max(12, size * 0.76))).foregroundStyle(Color.quiet).lineLimit(1)
        }
        .accessibilityElement(children: .combine)
    }
}

/// Barre de lecture : cliquez ou faites glisser pour aller à un moment du morceau.
struct TrackScrubber: View {
    @EnvironmentObject private var music: MusicService
    @Environment(\.palette) private var palette
    var showsTimes = true
    @State private var target: Double?      // position visée pendant le geste, de 0 à 1
    @State private var isHovering = false

    var body: some View {
        if let track = music.track, track.duration > 0 {
            TimelineView(.periodic(from: .now, by: track.isPlaying ? 1 : 60)) { context in
                let elapsed = target.map { $0 * track.duration } ?? track.elapsed(at: context.date)
                VStack(spacing: 2) {
                    bar(elapsed / track.duration, track)
                    if showsTimes {
                        HStack {
                            Text(Format.playback(elapsed))
                                .foregroundStyle(target == nil ? AnyShapeStyle(Color.quiet) : AnyShapeStyle(.primary))
                            Spacer()
                            Text(Format.playback(track.duration)).foregroundStyle(Color.quiet)
                        }
                        .font(.caption).monospacedDigit()
                    }
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Position dans le morceau")
                .accessibilityValue("\(Format.playback(elapsed)) sur \(Format.playback(track.duration))")
                .accessibilityAdjustableAction { music.seek(to: elapsed + ($0 == .increment ? 10 : -10)) }
            }
        }
    }

    private func bar(_ value: Double, _ track: MusicService.Track) -> some View {
        GeometryReader { space in
            let active = isHovering || target != nil, height: CGFloat = active ? 8 : 6
            let filled = space.size.width * min(max(value, 0), 1)
            ZStack(alignment: .leading) {
                Capsule().fill(palette.accent.opacity(0.28)).frame(height: height)
                Capsule().fill(palette.accent).frame(width: max(height, filled), height: height)
                if active {
                    Circle().fill(.white).shadow(color: .black.opacity(0.3), radius: 1.5).frame(width: 14, height: 14)
                        .offset(x: min(max(filled - 7, 0), space.size.width - 14))
                }
            }
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { target = min(max($0.location.x / max(space.size.width, 1), 0), 1) }
                .onEnded { _ in
                    if let target { music.seek(to: target * track.duration) }
                    target = nil
                })
        }
        .frame(height: 16)
        .onHover { isHovering = $0 }
        .overlay(alignment: .topLeading) {
            if !showsTimes, let target {
                Text(Format.playback(target * track.duration))
                    .font(.caption.weight(.semibold)).monospacedDigit()
                    .padding(.horizontal, 7).padding(.vertical, 2).background(.black.opacity(0.6), in: .capsule).foregroundStyle(.white)
                    .frame(maxWidth: .infinity).offset(y: -20)
            }
        }
    }
}

struct MusicButtons: View {
    @EnvironmentObject private var music: MusicService
    var compact = false

    var body: some View {
        HStack(spacing: compact ? 14 : 20) {
            button("backward.fill", L("Titre précédent"), "previous track", 14)
            button(music.track?.isPlaying == true ? "pause.fill" : "play.fill",
                   music.track?.isPlaying == true ? "Pause" : L("Lire"), "playpause", 20)
            button("forward.fill", L("Titre suivant"), "next track", 14)
        }
        .frame(maxWidth: .infinity)
    }

    private func button(_ symbol: String, _ title: String, _ command: String, _ size: CGFloat) -> some View {
        Button { music.send(command) } label: {
            Image(systemName: symbol).font(.system(size: size)).frame(width: 30, height: 26).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
    }
}

/// Texte d'état avec un bouton, pour un widget qui attend quelque chose de l'utilisateur.
struct Message: View {
    let text: String, action: String, perform: () -> Void
    init(_ text: String, action: String, perform: @escaping () -> Void) {
        self.text = text
        self.action = action
        self.perform = perform
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(text).font(.callout).foregroundStyle(Color.quiet).fixedSize(horizontal: false, vertical: true)
            Button(action, action: perform)
        }
    }
}

// MARK: - Météo

struct CityButton: View {
    @State private var isOpen = false
    var body: some View {
        TileButton(L("Choisir la ville"), symbol: "location") { isOpen = true }
            .popover(isPresented: $isOpen, arrowEdge: .bottom) { CitySearch { isOpen = false } }
    }
}

struct CitySearch: View {
    @EnvironmentObject private var weather: WeatherService
    @State private var text = ""
    @State private var results: [City] = []
    @State private var searched = false
    let done: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            TextField("Nom de la ville", text: $text).textFieldStyle(.roundedBorder)
            ForEach(results) { city in
                Button { weather.select(city); done() } label: {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(city.name)
                        Text(city.detail).font(.caption).foregroundStyle(Color.quiet)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            if searched && results.isEmpty { Text("Aucune ville trouvée.").foregroundStyle(Color.quiet) }
            Text("Météo fournie par Open-Meteo, qui reçoit seulement votre recherche et la position de la ville.")
                .font(.caption).foregroundStyle(Color.quiet).fixedSize(horizontal: false, vertical: true)
        }
        .padding(14).frame(width: 260)
        .task(id: text) {
            searched = false
            guard text.count >= 2 else { results = []; return }
            try? await Task.sleep(for: .milliseconds(350))
            guard !Task.isCancelled else { return }
            let found = await WeatherService.search(text)
            guard !Task.isCancelled else { return }
            results = found
            searched = true
        }
    }
}

/// Le ciel du moment, en couleurs : clair, couvert, pluie, neige ou nuit.
struct Sky: View {
    let now: Forecast.Current

    var body: some View {
        let isDay = now.is_day == 1
        let (top, bottom): (UInt32, UInt32) = switch now.weather_code {
        case 0, 1, 2: isDay ? (0x1F6FC9, 0x6FAFE0) : (0x0B1236, 0x3A3E7C)
        case 45...67, 80...99: isDay ? (0x33475E, 0x64809A) : (0x0E1626, 0x33475E)
        case 71...77: isDay ? (0x5B7590, 0x93A9BD) : (0x1A2438, 0x4C5F78)
        default: isDay ? (0x4A6380, 0x7E98B0) : (0x141C2E, 0x3E5068)
        }
        LinearGradient(colors: [Color(hex: top), Color(hex: bottom)], startPoint: .top, endPoint: .bottom)
            .overlay {
                RadialGradient(colors: [.white.opacity(isDay ? 0.3 : 0.14), .clear], center: UnitPoint(x: 0.82, y: 0.12), startRadius: 0, endRadius: 320)
            }
    }
}

struct WeatherView: View {
    @EnvironmentObject private var weather: WeatherService
    @Environment(\.isCalm) private var isCalm
    @Environment(\.tileSize) private var size

    var body: some View {
        Group {
            if weather.city == nil {
                CityPrompt()
            } else if let forecast = weather.forecast {
                let now = WeatherCode.describe(forecast.current.weather_code, day: forecast.current.is_day == 1)
                if isCalm && size.isTall && !size.isNarrow {
                    VStack(alignment: .leading, spacing: 4) {
                        Spacer(minLength: 0)
                        icon(now.symbol, 58)
                        Text(degrees(forecast.current.temperature_2m)).font(.system(size: 104, weight: .semibold, design: .default).width(.compressed))
                            .accessibilityLabel(degrees(forecast.current.temperature_2m))
                        Text(now.text).font(.system(size: 21, weight: .medium))
                        Spacer(minLength: 18)
                        hours(forecast)
                    }
                    .frame(maxHeight: .infinity)
                } else { VStack(alignment: .leading, spacing: size.isNarrow ? 6 : 12) {
                    HStack(spacing: 12) {
                        icon(now.symbol, 34)
                        Text(degrees(forecast.current.temperature_2m)).font(.system(size: 40, weight: .semibold))
                        if !size.isNarrow {
                            VStack(alignment: .leading, spacing: 1) {
                                Text(now.text).font(.headline)
                                Text("Ressenti \(degrees(forecast.current.apparent_temperature)), vent \(wind(forecast.current.wind_speed_10m))")
                                    .font(.callout).foregroundStyle(Color.quiet).lineLimit(1).minimumScaleFactor(0.8)
                            }
                        }
                    }
                    .accessibilityElement(children: .combine)
                    if size.isNarrow {
                        Text(now.text).font(.headline)
                        Text("\(weather.city?.name ?? ""), ressenti \(degrees(forecast.current.apparent_temperature))")
                            .font(.callout).foregroundStyle(Color.quiet).lineLimit(2)
                    } else {
                        hours(forecast)
                    }
                    if size.isTall {
                        if !size.isNarrow { Divider() }
                        days(forecast)
                    }
                } }
            } else {
                Text(weather.failed ? "Météo indisponible. Nouvel essai dans une minute." : "Chargement…")
                    .font(.callout).foregroundStyle(Color.quiet)
            }
        }
        .onAppear { weather.activate() }
    }

    // L'unité suit les réglages du Mac : °C ou °F, km/h ou mph.
    static func degrees(_ value: Double) -> String {
        let unit = UnitTemperature(forLocale: .autoupdatingCurrent, usage: .weather)
        return "\(Int(Measurement(value: value, unit: UnitTemperature.celsius).converted(to: unit).value.rounded()))°"
    }
    private func wind(_ value: Double) -> String {
        let unit = Locale.autoupdatingCurrent.measurementSystem == .metric ? UnitSpeed.kilometersPerHour : .milesPerHour
        return "\(Int(Measurement(value: value, unit: UnitSpeed.kilometersPerHour).converted(to: unit).value.rounded())) \(unit.symbol)"
    }

    private func degrees(_ value: Double) -> String { Self.degrees(value) }

    private func icon(_ symbol: String, _ size: CGFloat) -> some View {
        Image(systemName: symbol).symbolRenderingMode(.multicolor).font(.system(size: size))
            .shadow(color: .black.opacity(0.3), radius: 1.5).accessibilityHidden(true)     // nuages blancs lisibles en mode clair
    }

    private func hours(_ forecast: Forecast) -> some View {
        let start = forecast.hourly.time.firstIndex { $0 > Date().timeIntervalSince1970 } ?? 0
        let count = size.w >= 4 ? 12 : size.w == 3 ? 9 : 6
        var style = Date.FormatStyle.dateTime.hour()
        style.timeZone = forecast.zone
        return HStack(spacing: 0) {
            ForEach(Array(forecast.hourly.time.indices.dropFirst(start).prefix(count)), id: \.self) { index in
                VStack(spacing: 6) {
                    Text(Date(timeIntervalSince1970: forecast.hourly.time[index]).formatted(style))
                        .font(.caption).foregroundStyle(Color.quiet)
                    icon(WeatherCode.describe(forecast.hourly.weather_code[index], day: forecast.hourly.is_day[index] == 1).symbol, 16)
                        .frame(height: 20)
                    Text(degrees(forecast.hourly.temperature_2m[index])).font(.callout).monospacedDigit()
                }
                .frame(maxWidth: .infinity)
                .accessibilityElement(children: .combine)
            }
        }
    }

    private func days(_ forecast: Forecast) -> some View {
        var style = Date.FormatStyle.dateTime.weekday(size.isNarrow ? .abbreviated : .wide)
        style.timeZone = forecast.zone
        return VStack(spacing: 9) {
            ForEach(Array(forecast.daily.time.indices.dropFirst().prefix(5)), id: \.self) { index in
                HStack {
                    Text(Date(timeIntervalSince1970: forecast.daily.time[index]).formatted(style))
                    Spacer()
                    icon(WeatherCode.describe(forecast.daily.weather_code[index], day: true).symbol, 14).frame(width: 26)
                    Text(degrees(forecast.daily.temperature_2m_min[index])).foregroundStyle(Color.quiet)
                        .frame(width: 34, alignment: .trailing)
                    Text(degrees(forecast.daily.temperature_2m_max[index])).frame(width: 34, alignment: .trailing)
                }
                .font(.callout).monospacedDigit()
                .accessibilityElement(children: .combine)
            }
        }
    }
}

struct CityPrompt: View {
    @State private var isOpen = false
    var body: some View {
        Message(L("Choisissez une ville pour commencer."), action: L("Choisir une ville")) { isOpen = true }
            .popover(isPresented: $isOpen, arrowEdge: .bottom) { CitySearch { isOpen = false } }
    }
}

struct WeatherTile: View {
    @EnvironmentObject private var weather: WeatherService
    @Environment(\.isCalm) private var isCalm
    var body: some View {
        Tile(.weather, keepsAccessory: true, picture: isCalm ? weather.forecast.map { AnyView(Sky(now: $0.current)) } : nil, accessory: {
            HStack(spacing: 2) {
                CityName()
                if weather.city != nil { CityButton() }
            }
        }) { WeatherView() }
    }
}

private struct CityName: View {
    @EnvironmentObject private var weather: WeatherService
    @Environment(\.tileSize) private var size
    var body: some View {
        if !size.isNarrow { Text(weather.city?.name ?? "").font(.callout).foregroundStyle(Color.quiet).lineLimit(1) }
    }
}

// MARK: - Soleil

struct SunView: View {
    @EnvironmentObject private var weather: WeatherService
    @Environment(\.palette) private var palette
    @Environment(\.tileSize) private var size

    var body: some View {
        Group {
            if weather.city == nil {
                CityPrompt()
            } else if let forecast = weather.forecast, let rise = forecast.daily.sunrise.first, let set = forecast.daily.sunset.first {
                TimelineView(.everyMinute) { context in
                    let now = context.date.timeIntervalSince1970
                    VStack(spacing: 6) {
                        arc(progress: (now - rise) / max(set - rise, 1))
                        HStack {
                            Label(time(rise, forecast.zone), systemImage: "sunrise.fill").accessibilityLabel("Lever à \(time(rise, forecast.zone))")
                            Spacer()
                            Label(time(set, forecast.zone), systemImage: "sunset.fill").accessibilityLabel("Coucher à \(time(set, forecast.zone))")
                        }
                        .labelStyle(TightLabel())
                        .font(.callout).monospacedDigit()
                        if !size.isNarrow || size.isTall {
                            Text(caption(now, rise, set)).font(.callout).foregroundStyle(Color.quiet).lineLimit(1).minimumScaleFactor(0.8)
                        }
                    }
                }
            } else {
                Text(weather.failed ? "Données indisponibles." : "Chargement…").font(.callout).foregroundStyle(Color.quiet)
            }
        }
        .onAppear { weather.activate() }
    }

    /// Le soleil suit sa courbe le jour, et passe sous l'horizon la nuit.
    private func arc(progress: Double) -> some View {
        Canvas { context, space in
            let horizon = space.height * 0.76, inset: CGFloat = 12
            func point(_ t: Double) -> CGPoint {
                CGPoint(x: inset + (space.width - 2 * inset) * (t + 0.25) / 1.5, y: horizon - sin(t * .pi) * (sin(t * .pi) > 0 ? horizon - inset : (space.height - horizon - 9) / 0.71))
            }
            func curve(_ range: ClosedRange<Double>) -> Path {
                Path { $0.addLines(stride(from: range.lowerBound, through: range.upperBound, by: 0.01).map(point)) }
            }
            context.stroke(curve(-0.25...1.25), with: .color(.primary.opacity(0.16)), style: StrokeStyle(lineWidth: 3, lineCap: .round))
            let line = Path { $0.move(to: CGPoint(x: 0, y: horizon)); $0.addLine(to: CGPoint(x: space.width, y: horizon)) }
            context.stroke(line, with: .color(.primary.opacity(0.28)), lineWidth: 1)
            let now = min(max(progress, -0.25), 1.25)
            if now > 0 {
                context.stroke(curve(0...min(now, 1)), with: .color(Palette.warning), style: StrokeStyle(lineWidth: 3, lineCap: .round))
            }
            let isDay = (0...1).contains(progress), center = point(now)
            if isDay {
                context.fill(Path(ellipseIn: CGRect(x: center.x - 13, y: center.y - 13, width: 26, height: 26)),
                             with: .color(Palette.warning.opacity(0.28)))
            }
            let disc = Path(ellipseIn: CGRect(x: center.x - 8, y: center.y - 8, width: 16, height: 16))
            context.fill(disc, with: .color(isDay ? Palette.warning : .secondary))
        }
        .accessibilityHidden(true)
    }

    private func time(_ stamp: Double, _ zone: TimeZone) -> String {
        var style = Date.FormatStyle.dateTime.hour().minute()
        style.timeZone = zone
        return Date(timeIntervalSince1970: stamp).formatted(style)
    }

    private func caption(_ now: Double, _ rise: Double, _ set: Double) -> String {
        if now < rise { return L("Lever dans \(Format.duration(Int((rise - now) / 60)))") }
        if now < set { return L("Encore \(Format.duration(Int((set - now) / 60))) de jour") }
        return L("\(Format.duration(Int((set - rise) / 60))) de jour aujourd’hui")
    }
}

private struct TightLabel: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 5) { configuration.icon.foregroundStyle(Palette.warning); configuration.title }
    }
}

// MARK: - Lune

enum Moon {
    static let month = 29.530588853
    /// Âge de la lune en jours, à partir de la nouvelle lune du 6 janvier 2000 à 18 h 14 UTC.
    static func age(_ date: Date) -> Double {
        let days = date.timeIntervalSince1970 / 86400 - 10962.7597
        return (days.truncatingRemainder(dividingBy: month) + month).truncatingRemainder(dividingBy: month)
    }
    static func light(_ date: Date) -> Double { (1 - cos(2 * .pi * age(date) / month)) / 2 }
    static func name(_ date: Date) -> String {
        let names = [L("Nouvelle lune"), L("Premier croissant"), L("Premier quartier"), L("Gibbeuse croissante"),
                     L("Pleine lune"), L("Gibbeuse décroissante"), L("Dernier quartier"), L("Dernier croissant")]
        return names[Int((age(date) / month * 8).rounded()) % 8]
    }
    static func nextFull(_ date: Date) -> Date {
        let wait = (month / 2 - age(date) + month).truncatingRemainder(dividingBy: month)
        return date.addingTimeInterval(wait * 86400)
    }
}

struct MoonView: View {
    @Environment(\.tileSize) private var size

    var body: some View {
        TimelineView(.everyMinute) { context in
            let date = context.date
            let text = VStack(alignment: size.isNarrow ? .center : .leading, spacing: 3) {
                Text(Moon.name(date)).font(.headline).lineLimit(1).minimumScaleFactor(0.8)
                if !size.isSmall {
                    Text("Éclairée à \(Format.percent(Moon.light(date)))").font(.callout).foregroundStyle(Color.quiet)
                    Text("Pleine lune le \(Moon.nextFull(date).formatted(.dateTime.day().month(.wide)))")
                        .font(.callout).foregroundStyle(Color.quiet).multilineTextAlignment(size.isNarrow ? .center : .leading)
                }
            }
            if size.isNarrow || size.isTall {
                VStack(spacing: 10) { MoonDisc(phase: Moon.age(date) / Moon.month); text }.frame(maxWidth: .infinity)
            } else {
                HStack(spacing: 20) { MoonDisc(phase: Moon.age(date) / Moon.month); text }
            }
        }
    }
}

/// Disque lunaire vu de l'hémisphère nord. `phase` va de 0 (nouvelle) à 1.
struct MoonDisc: View {
    let phase: Double

    var body: some View {
        Canvas { context, space in
            let radius = min(space.width, space.height) / 2 - 1
            let center = CGPoint(x: space.width / 2, y: space.height / 2)
            let disc = Path(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2))
            context.fill(disc, with: .color(Color(hex: 0x2A3040)))
            // Bord éclairé d'un côté, terminateur elliptique de l'autre.
            let waxing = phase < 0.5, edge = cos(2 * .pi * phase)
            let steps = 60
            let lit = Path { path in
                for step in 0...steps {
                    let angle = Double.pi * Double(step) / Double(steps) - .pi / 2
                    let point = CGPoint(x: center.x + (waxing ? 1 : -1) * radius * cos(angle), y: center.y + radius * sin(angle))
                    step == 0 ? path.move(to: point) : path.addLine(to: point)
                }
                for step in 0...steps {
                    let angle = .pi / 2 - Double.pi * Double(step) / Double(steps)
                    path.addLine(to: CGPoint(x: center.x + (waxing ? 1 : -1) * radius * edge * cos(angle), y: center.y + radius * sin(angle)))
                }
            }
            context.fill(lit, with: .linearGradient(Gradient(colors: [Color(hex: 0xFBF7EA), Color(hex: 0xD5D3CC)]),
                                                    startPoint: CGPoint(x: center.x - radius, y: center.y - radius),
                                                    endPoint: CGPoint(x: center.x + radius, y: center.y + radius)))
            context.clip(to: lit)
            for (x, y, r) in [(-0.35, -0.3, 0.2), (0.25, -0.42, 0.13), (0.1, 0.05, 0.24), (-0.4, 0.32, 0.13), (0.42, 0.35, 0.16)] {
                let crater = CGRect(x: center.x + radius * (x - r), y: center.y + radius * (y - r), width: radius * r * 2, height: radius * r * 2)
                context.fill(Path(ellipseIn: crater), with: .color(Color(hex: 0x9A988F).opacity(0.28)))
            }
        }
        .aspectRatio(1, contentMode: .fit)
        .frame(maxHeight: .infinity)
        .accessibilityHidden(true)
    }
}

// MARK: - Année

struct YearView: View {
    @Environment(\.palette) private var palette
    @Environment(\.tileSize) private var size

    var body: some View {
        TimelineView(.everyMinute) { context in
            let calendar = Calendar.current
            let day = calendar.ordinality(of: .day, in: .year, for: context.date) ?? 1
            let count = calendar.range(of: .day, in: .year, for: context.date)?.count ?? 365
            VStack(alignment: .leading, spacing: 8) {
                Canvas { drawing, space in
                    // Le plus grand pas de grille qui loge tous les jours.
                    var columns = 1
                    while CGFloat((count + columns - 1) / columns) * (space.width / CGFloat(columns)) > space.height { columns += 1 }
                    let step = space.width / CGFloat(columns), dot = step * 0.66
                    for index in 0..<count {
                        let frame = CGRect(x: CGFloat(index % columns) * step + (step - dot) / 2,
                                           y: CGFloat(index / columns) * step + (step - dot) / 2, width: dot, height: dot)
                        let isToday = index == day - 1
                        let color: Color = isToday ? palette.second : index < day ? palette.accent : .primary.opacity(0.14)
                        drawing.fill(Path(ellipseIn: isToday ? frame.insetBy(dx: -dot * 0.2, dy: -dot * 0.2) : frame), with: .color(color))
                    }
                }
                .accessibilityHidden(true)
                HStack {
                    let left = count - day
                    if size.isNarrow { Text(left == 1 ? "\(left) jour" : "\(left) jours") }
                    else { Text(left == 1 ? "Encore \(left) jour" : "Encore \(left) jours") }
                    Spacer()
                    Text(Format.percent(Double(day) / Double(count))).foregroundStyle(Color.quiet)
                }
                .font(.callout).monospacedDigit()
            }
        }
    }
}

// MARK: - Photo

struct PhotoTile: View {
    @State private var image = ImageFile.photo.load()
    @State private var isHovering = false

    var body: some View {
        if let image {
            Color.clear
                .overlay { Image(nsImage: image).resizable().scaledToFill() }
                .clipShape(.rect(cornerRadius: 26))
                .overlay { RoundedRectangle(cornerRadius: 26).strokeBorder(.white.opacity(0.28), lineWidth: 1) }
                .overlay(alignment: .topTrailing) {
                    if isHovering {
                        Button("Changer") { choose() }.buttonStyle(.glass).padding(12)
                    }
                }
                .onHover { isHovering = $0 }
                .accessibilityElement(children: .contain)
                .accessibilityLabel("Photo")
        } else {
            Tile(.photo) {
                Message(L("Ajoutez une image qui vous fait plaisir."), action: L("Choisir une photo")) { choose() }
            }
        }
    }

    private func choose() { if let picked = ImageFile.photo.choose() { image = picked } }
}
