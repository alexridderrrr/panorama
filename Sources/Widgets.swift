import AppKit
import SwiftUI
import UniformTypeIdentifiers

// Les vues « …Controls » servent à la fois dans la fenêtre et dans le panneau de la barre des menus.

// MARK: - Accessoires Bluetooth

struct AccessoryList: View {
    @EnvironmentObject private var monitor: Monitor
    @Environment(\.palette) private var palette
    @Environment(\.tileSize) private var size

    var body: some View {
        // Un ZStack existe même vide : `onAppear` lance donc bien la première lecture.
        ZStack(alignment: .topLeading) {
            Color.clear
            if let list = monitor.accessories {
                if list.isEmpty {
                    Text("Aucun accessoire connecté.").font(.callout).foregroundStyle(Color.quiet)
                } else if size.isSmall {
                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                        ForEach(list.prefix(4)) { item in
                            VStack(spacing: 3) {
                                dial(item, 46)
                                Text(lowest(item).map { Format.percent(Double($0) / 100) } ?? L("Connecté"))
                                    .font(.caption).monospacedDigit().foregroundStyle(Color.quiet)
                            }
                            .help("\(item.name) : \(levels(item))")
                            .accessibilityElement(children: .ignore)
                            .accessibilityLabel("\(item.name), \(levels(item))")
                        }
                    }
                } else {
                    VStack(spacing: 10) {
                        ForEach(list.prefix(size.isTall ? 8 : 4)) { item in
                            HStack(spacing: 10) {
                                dial(item, size.isTall ? 34 : 30)
                                if size.isNarrow {
                                    VStack(alignment: .leading, spacing: 0) {
                                        Text(item.name).lineLimit(1)
                                        Text(levels(item)).font(.caption).foregroundStyle(Color.quiet)
                                    }
                                    Spacer(minLength: 0)
                                } else {
                                    Text(item.name).lineLimit(1)
                                    Spacer(minLength: 8)
                                    if isLow(item) {
                                        Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Palette.warning)
                                            .accessibilityLabel("Batterie faible")
                                    }
                                    Text(levels(item)).monospacedDigit().foregroundStyle(Color.quiet).fixedSize()
                                }
                            }
                            .font(.callout)
                            .accessibilityElement(children: .combine)
                        }
                    }
                }
            }
        }
        .onAppear { monitor.wantsAccessories = true }
    }

    /// Icône de l'appareil dans un anneau qui montre sa batterie.
    private func dial(_ item: Accessory, _ side: CGFloat) -> some View {
        let color = isLow(item) ? Palette.warning : palette.accent
        return ZStack {
            Circle().stroke(.primary.opacity(0.12), lineWidth: side / 10)
            if let level = lowest(item) {
                Circle().trim(from: 0, to: Double(level) / 100)
                    .stroke(color, style: StrokeStyle(lineWidth: side / 10, lineCap: .round))
                    .rotationEffect(.degrees(-90))
            }
            Image(systemName: symbol(item.type)).font(.system(size: side * 0.36))
        }
        .frame(width: side, height: side)
        .accessibilityHidden(true)
    }

    private func lowest(_ item: Accessory) -> Int? { item.levels.map(\.value).min() }
    private func isLow(_ item: Accessory) -> Bool { (lowest(item) ?? 100) <= 20 }

    private func levels(_ item: Accessory) -> String {
        if item.levels.isEmpty { return L("Connecté") }
        return item.levels.map { ($0.label.isEmpty ? "" : $0.label + " ") + Format.percent(Double($0.value) / 100) }.joined(separator: "  ")
    }

    private func symbol(_ type: String) -> String {
        switch type {
        case "Headphones", "Headset": "headphones"
        case "Keyboard": "keyboard"
        case "Mouse": "computermouse"
        case "Magic Trackpad", "Trackpad": "rectangle.and.hand.point.up.left"
        case "Speaker": "hifispeaker"
        case "Gamepad", "Game Controller": "gamecontroller"
        case "Mobile Phone", "Phone": "iphone"
        default: "dot.radiowaves.left.and.right"
        }
    }
}

// MARK: - Fiche du Mac

struct MachineTile: View {
    @EnvironmentObject private var monitor: Monitor
    @Environment(\.tileSize) private var size

    var body: some View {
        let machine = monitor.machine
        Tile(.machine) {
            if size.isNarrow || size.isTall {
                Image(nsImage: NSImage(named: NSImage.computerName) ?? NSImage()).resizable().scaledToFit()
                    .frame(maxWidth: .infinity, maxHeight: size.isTall ? 130 : 76).accessibilityHidden(true)
            }
            if size.isSmall {
                VStack(spacing: 1) {
                    Text(machine.chip).font(.headline)
                    Text("\(Format.memory(monitor.now.memory.total)), \(machine.os)").font(.callout).foregroundStyle(Color.quiet)
                }
                .lineLimit(1).minimumScaleFactor(0.8).frame(maxWidth: .infinity)
            } else {
                VStack(spacing: 8) {
                    if !size.isNarrow { InfoRow(label: L("Modèle"), value: machine.model) }
                    InfoRow(label: L("Puce"), value: machine.chip)
                    InfoRow(label: L("Cœurs"), value: "\(machine.performanceCores.count + machine.efficiencyCores.count)")
                    InfoRow(label: L("Mémoire"), value: Format.memory(monitor.now.memory.total))
                    InfoRow(label: L("Système"), value: machine.os)
                    InfoRow(label: L("Allumé depuis"), value: Format.uptime(since: machine.boot))
                }
            }
        }
    }
}

// MARK: - Son

struct SoundControls: View {
    @EnvironmentObject private var sound: SoundController
    @Environment(\.palette) private var palette
    @Environment(\.tileSize) private var size

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let volume = sound.volume {
                if size.isNarrow { BigValue(value: Format.percent(sound.muted ? 0 : volume), size: 34) }
                HStack(spacing: 10) {
                    Button { sound.toggleMute() } label: {
                        Image(systemName: sound.muted ? "speaker.slash.fill" : "speaker.wave.2.fill").frame(width: 22)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(sound.muted ? "Rétablir le son" : "Couper le son")
                    Slider(value: Binding(get: { sound.muted ? 0 : volume }, set: sound.setVolume), in: 0...1)
                        .tint(palette.accent)
                        .accessibilityLabel("Volume")
                    if !size.isNarrow {
                        Text(Format.percent(sound.muted ? 0 : volume))
                            .font(.callout).monospacedDigit().frame(width: 44, alignment: .trailing)
                    }
                }
            } else {
                Text("Le volume se règle sur l’appareil.").font(.callout).foregroundStyle(Color.quiet)
            }
            Picker("Sortie audio", selection: Binding(get: { sound.current }, set: sound.select)) {
                ForEach(sound.outputs) { Text($0.name).tag($0.id) }
            }
            .labelsHidden()
        }
    }
}

// MARK: - Rester éveillé

struct AwakeControls: View {
    @EnvironmentObject private var awake: AwakeController
    @Environment(\.palette) private var palette
    @Environment(\.tileSize) private var size

    var body: some View {
        if size.isNarrow {
            VStack(spacing: 8) {
                Button { awake.set(!awake.isOn) } label: {
                    Image(systemName: awake.isOn ? "cup.and.saucer.fill" : "moon.zzz.fill")
                        .font(.system(size: 30))
                        .foregroundStyle(awake.isOn ? AnyShapeStyle(.white) : AnyShapeStyle(Color.quiet))
                        .frame(width: 84, height: 84)
                        .background(awake.isOn ? AnyShapeStyle(palette.accent) : AnyShapeStyle(.primary.opacity(0.1)), in: .circle)
                        .contentShape(.circle)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(awake.isOn ? "Rétablir la veille" : "Garder le Mac éveillé")
                Text(status).font(.callout).foregroundStyle(Color.quiet).multilineTextAlignment(.center).lineLimit(2)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            VStack(alignment: .leading, spacing: 12) {
                Toggle(isOn: Binding(get: { awake.isOn }, set: awake.set)) {
                    Text(status).frame(maxWidth: .infinity, alignment: .leading)
                }
                .toggleStyle(.switch)
                .tint(palette.accent)
                Picker("Durée", selection: Binding(get: { awake.minutes }, set: awake.choose)) {
                    Text("∞").accessibilityLabel("Sans limite").tag(0)
                    Text("30 min").tag(30)
                    Text("1 h").tag(60)
                    Text("2 h").tag(120)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
            }
        }
    }

    private var status: String {
        guard awake.isOn else { return L("Veille normale") }
        return awake.until.map { L("Éveillé jusqu’à \($0.formatted(.dateTime.hour().minute()))") } ?? L("Le Mac reste éveillé")
    }
}

// MARK: - Lancement rapide

struct LaunchGrid: View {
    @EnvironmentObject private var store: LayoutStore

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 44), spacing: 8)], alignment: .leading, spacing: 10) {
            ForEach(store.launchApps.filter(FileManager.default.fileExists), id: \.self) { path in
                let name = FileManager.default.displayName(atPath: path).replacingOccurrences(of: ".app", with: "")
                Button {
                    NSWorkspace.shared.openApplication(at: URL(fileURLWithPath: path), configuration: .init())
                } label: {
                    Image(nsImage: AppIcons.icon(path)).resizable().frame(width: 42, height: 42)
                }
                .buttonStyle(.plain)
                .help(name)
                .accessibilityLabel("Ouvrir \(name)")
                .contextMenu {
                    Button("Retirer \(name)", systemImage: "minus.circle") { store.launchApps.removeAll { $0 == path } }
                }
            }
        }
    }

    static func add(to store: LayoutStore) {
        let panel = NSOpenPanel()
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.allowedContentTypes = [.application]
        panel.allowsMultipleSelection = true
        panel.prompt = L("Ajouter")
        guard panel.runModal() == .OK else { return }
        store.launchApps += panel.urls.map(\.path).filter { !store.launchApps.contains($0) }
    }
}

struct QuickLaunchTile: View {
    @EnvironmentObject private var store: LayoutStore

    var body: some View {
        Tile(.quickLaunch, keepsAccessory: true, accessory: {
            TileButton(L("Ajouter une app"), symbol: "plus") { LaunchGrid.add(to: store) }
        }) {
            if store.launchApps.isEmpty {
                Text("Ajoutez vos apps préférées avec le bouton +.").font(.callout).foregroundStyle(Color.quiet)
            } else {
                ScrollView { LaunchGrid() }.scrollIndicators(.never).scrollBounceBehavior(.basedOnSize)
            }
        }
    }
}

/// Petit bouton discret dans l'en-tête d'une tuile.
struct TileButton: View {
    let title: String, symbol: String, action: () -> Void
    init(_ title: String, symbol: String, action: @escaping () -> Void) {
        self.title = title
        self.symbol = symbol
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol).foregroundStyle(Color.quiet).frame(width: 24, height: 22).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(title)
        .accessibilityLabel(title)
    }
}

// MARK: - Horloge

struct ClockFace: View {
    var size: CGFloat = 46

    var body: some View {
        TimelineView(.everyMinute) { context in
            let date = context.date
            VStack(alignment: .leading, spacing: 2) {
                Text(date, format: .dateTime.hour().minute())
                    .font(.system(size: size, weight: .semibold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
                Text(date.formatted(.dateTime.weekday(.wide).day().month(.wide))).font(.title3).lineLimit(1).minimumScaleFactor(0.7)
                Text("Semaine \(Calendar(identifier: .iso8601).component(.weekOfYear, from: date))")
                    .font(.callout).foregroundStyle(Color.quiet)
            }
        }
    }
}

struct ClockTile: View {
    @Environment(\.tileSize) private var size
    @Environment(\.isCalm) private var isCalm

    var body: some View {
        Tile(.clock) {
            if isCalm && !size.isNarrow {
                TimelineView(.everyMinute) { context in
                    VStack(spacing: size.isTall ? 22 : 8) {
                        GlassTime(date: context.date).frame(maxHeight: size.isTall ? 270 : .infinity)
                        Text(context.date.formatted(.dateTime.weekday(.wide).day().month(.wide)))
                            .font(.system(size: size.isTall ? 21 : 15, weight: .medium))
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            } else if size.isSmall {
                AnalogClock().frame(maxWidth: .infinity)
            } else if size.isTall {
                AnalogClock().frame(maxWidth: .infinity)
                ClockFace(size: 40)
            } else {
                HStack {
                    ClockFace()
                    Spacer(minLength: 12)
                    AnalogClock()
                }
            }
        }
    }
}

struct AnalogClock: View {
    @Environment(\.palette) private var palette

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let parts = Calendar.current.dateComponents([.hour, .minute, .second], from: context.date)
            let second = Double(parts.second ?? 0), minute = Double(parts.minute ?? 0) + second / 60
            let hour = Double((parts.hour ?? 0) % 12) + minute / 60
            Canvas { drawing, space in
                let radius = min(space.width, space.height) / 2, center = CGPoint(x: space.width / 2, y: space.height / 2)
                func point(_ turn: Double, _ length: Double) -> CGPoint {
                    CGPoint(x: center.x + sin(turn * 2 * .pi) * radius * length, y: center.y - cos(turn * 2 * .pi) * radius * length)
                }
                func hand(_ turn: Double, _ from: Double, _ to: Double, _ width: CGFloat, _ color: Color) {
                    let path = Path { $0.move(to: point(turn, from)); $0.addLine(to: point(turn, to)) }
                    drawing.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: width, lineCap: .round))
                }
                for mark in 0..<60 {
                    let isHour = mark % 5 == 0
                    hand(Double(mark) / 60, isHour ? 0.86 : 0.92, 0.95, isHour ? 2.5 : 1, .primary.opacity(isHour ? 0.7 : 0.25))
                }
                hand(hour / 12, 0, 0.5, 5, .primary)
                hand(minute / 60, 0, 0.76, 3.5, .primary)
                hand(second / 60, -0.14, 0.82, 1.5, palette.accent)
                drawing.fill(Path(ellipseIn: CGRect(x: center.x - 4, y: center.y - 4, width: 8, height: 8)), with: .color(palette.accent))
            }
            .aspectRatio(1, contentMode: .fit)
            .accessibilityLabel(context.date.formatted(.dateTime.hour().minute()))
        }
    }
}

// MARK: - Horloges du monde

struct WorldClocks: View {
    static let cities: [(name: String, zone: String)] = [
        ("Auckland", "Pacific/Auckland"), ("Bangkok", "Asia/Bangkok"), (L("Bruxelles"), "Europe/Brussels"),
        (L("Le Caire"), "Africa/Cairo"), ("Chicago", "America/Chicago"), ("Dakar", "Africa/Dakar"), (L("Dubaï"), "Asia/Dubai"),
        ("Hong Kong", "Asia/Hong_Kong"), ("Istanbul", "Europe/Istanbul"), ("Kinshasa", "Africa/Kinshasa"),
        (L("Londres"), "Europe/London"), ("Los Angeles", "America/Los_Angeles"), (L("Mexico"), "America/Mexico_City"),
        (L("Montréal"), "America/Toronto"), ("New Delhi", "Asia/Kolkata"), ("New York", "America/New_York"),
        ("Paris", "Europe/Paris"), (L("Pékin"), "Asia/Shanghai"), (L("Réunion"), "Indian/Reunion"),
        ("São Paulo", "America/Sao_Paulo"), (L("Séoul"), "Asia/Seoul"), ("Sydney", "Australia/Sydney"), ("Tokyo", "Asia/Tokyo"),
    ]
    static let initial = "America/New_York,Europe/London,Asia/Tokyo"

    @AppStorage("worldClocks") private var saved = WorldClocks.initial
    @Environment(\.tileSize) private var size

    var body: some View {
        let chosen = saved.split(separator: ",").compactMap { id in Self.cities.first { $0.zone == id } }
        TimelineView(.everyMinute) { context in
            VStack(spacing: size.isTall ? 14 : 9) {
                ForEach(chosen.prefix(size.isTall ? 8 : 4), id: \.zone) { city in
                    let zone = TimeZone(identifier: city.zone) ?? .current
                    HStack(spacing: 8) {
                        Image(systemName: isDay(context.date, zone) ? "sun.max.fill" : "moon.fill")
                            .foregroundStyle(isDay(context.date, zone) ? AnyShapeStyle(Palette.warning) : AnyShapeStyle(Color.quiet))
                            .frame(width: 18).accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 0) {
                            Text(city.name).lineLimit(1)
                            if !size.isSmall { Text(offset(context.date, zone)).font(.caption).foregroundStyle(Color.quiet) }
                        }
                        Spacer(minLength: 4)
                        Text(time(context.date, zone)).font(.title3.weight(.semibold)).monospacedDigit().fixedSize()
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }

    private func time(_ date: Date, _ zone: TimeZone) -> String {
        var style = Date.FormatStyle.dateTime.hour().minute()
        style.timeZone = zone
        return date.formatted(style)
    }
    private func isDay(_ date: Date, _ zone: TimeZone) -> Bool {
        (7..<20).contains(Calendar.current.dateComponents(in: zone, from: date).hour ?? 12)
    }
    private func offset(_ date: Date, _ zone: TimeZone) -> String {
        let minutes = (zone.secondsFromGMT(for: date) - TimeZone.current.secondsFromGMT(for: date)) / 60
        if minutes == 0 { return L("Même heure qu’ici") }
        let hours = abs(minutes) / 60, rest = abs(minutes) % 60
        return "\(minutes > 0 ? "+" : "−")\(hours) h\(rest > 0 ? " \(rest)" : "")"
    }
}

struct WorldClocksTile: View {
    @AppStorage("worldClocks") private var saved = WorldClocks.initial

    var body: some View {
        Tile(.worldClocks, keepsAccessory: true, accessory: {
            Menu {
                ForEach(WorldClocks.cities, id: \.zone) { city in
                    Toggle(city.name, isOn: Binding(get: { ids.contains(city.zone) }, set: { set(city.zone, $0) }))
                }
            } label: { Image(systemName: "plus").foregroundStyle(Color.quiet) }
                .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
                .accessibilityLabel("Choisir les villes")
        }) { WorldClocks() }
    }

    private var ids: [String] { saved.split(separator: ",").map(String.init) }
    private func set(_ zone: String, _ on: Bool) {
        saved = (on ? ids + [zone] : ids.filter { $0 != zone }).joined(separator: ",")
    }
}

// MARK: - Calendrier

struct MonthGrid: View {
    @Environment(\.palette) private var palette
    @Environment(\.tileSize) private var size

    var body: some View {
        TimelineView(.everyMinute) { context in
            let calendar = Calendar.current
            let days = Self.days(of: context.date, calendar)
            let symbols = calendar.veryShortStandaloneWeekdaySymbols
            VStack(spacing: 0) {
                HStack(spacing: 0) {
                    ForEach(0..<7, id: \.self) { index in
                        Text(symbols[(index + calendar.firstWeekday - 1) % 7])
                            .foregroundStyle(Color.quiet).frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                }
                .accessibilityHidden(true)
                ForEach(0..<(days.count / 7), id: \.self) { week in
                    HStack(spacing: 0) {
                        ForEach(0..<7, id: \.self) { day in cell(days[week * 7 + day], context.date, calendar) }
                    }
                }
            }
            .font(.system(size: size.isTall && !size.isNarrow ? 17 : size.isNarrow ? 11 : 12))
            .monospacedDigit()
        }
    }

    @ViewBuilder
    private func cell(_ date: Date?, _ now: Date, _ calendar: Calendar) -> some View {
        let isToday = date.map { calendar.isDate($0, inSameDayAs: now) } ?? false
        Text(date.map { "\(calendar.component(.day, from: $0))" } ?? "")
            .fontWeight(isToday ? .bold : .regular)
            .foregroundStyle(isToday ? palette.onAccent : .primary)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background { if isToday { Circle().fill(palette.accent).frame(width: disc, height: disc) } }
    }

    private var disc: CGFloat { size.isTall && !size.isNarrow ? 34 : size.isNarrow ? 19 : 22 }

    /// Jours du mois, complétés par des cases vides pour former des semaines entières.
    static func days(of date: Date, _ calendar: Calendar) -> [Date?] {
        guard let month = calendar.dateInterval(of: .month, for: date),
              let count = calendar.range(of: .day, in: .month, for: date)?.count else { return [] }
        let lead = (calendar.component(.weekday, from: month.start) - calendar.firstWeekday + 7) % 7
        var days: [Date?] = Array(repeating: nil, count: lead)
        days += (0..<count).map { calendar.date(byAdding: .day, value: $0, to: month.start) }
        while days.count % 7 != 0 { days.append(nil) }
        return days
    }
}

struct CalendarTile: View {
    var body: some View {
        Tile(.calendar, accessory: {
            TimelineView(.everyMinute) { context in
                Text(context.date.formatted(.dateTime.month(.wide).year())).font(.callout).foregroundStyle(Color.quiet)
            }
        }) { MonthGrid() }
    }
}

// MARK: - Minuteur

struct TimerControls: View {
    @EnvironmentObject private var timer: TimerController
    @Environment(\.palette) private var palette
    var size: CGFloat = 44

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                TimelineView(.periodic(from: .now, by: timer.phase == .running ? 1 : 60)) { context in
                    Text(timer.phase == .finished ? L("Terminé") : Format.countdown(timer.remaining(at: context.date)))
                        .font(.system(size: size, weight: .semibold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
                }
                Spacer(minLength: 8)
                Button { timer.reset() } label: { Image(systemName: "arrow.counterclockwise").frame(width: 18, height: 18) }
                    .buttonBorderShape(.circle)
                    .disabled(timer.phase == .ready)
                    .accessibilityLabel("Réinitialiser")
                Button { timer.toggle() } label: {
                    Image(systemName: timer.phase == .running ? "pause.fill" : "play.fill").foregroundStyle(palette.onAccent)
                        .frame(width: 30, height: 30).background(palette.accent, in: .circle).contentShape(.circle)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(timer.phase == .running ? "Mettre en pause" : "Démarrer")
            }
            .controlSize(.large)
            Picker("Durée", selection: Binding(get: { timer.minutes }, set: timer.choose)) {
                ForEach([5, 15, 25, 50], id: \.self) { Text("\($0) min").tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
        }
    }
}

/// Version carrée : un anneau à toucher pour démarrer ou mettre en pause.
struct TimerDial: View {
    @EnvironmentObject private var timer: TimerController

    var body: some View {
        Button { timer.toggle() } label: {
            TimelineView(.periodic(from: .now, by: timer.phase == .running ? 1 : 60)) { context in
                Gauge(value: timer.remaining(at: context.date) / (Double(max(timer.minutes, 1)) * 60), width: 9) {
                    Text(timer.phase == .finished ? L("Fini") : Format.countdown(timer.remaining(at: context.date)))
                        .font(.system(size: 25, weight: .semibold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
                    Image(systemName: timer.phase == .running ? "pause.fill" : "play.fill").foregroundStyle(Color.quiet)
                }
            }
            .frame(maxWidth: .infinity)
            .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(timer.phase == .running ? "Mettre le minuteur en pause" : "Démarrer le minuteur")
        .contextMenu {
            ForEach([5, 15, 25, 50], id: \.self) { minutes in Button("\(minutes) min") { timer.choose(minutes) } }
            Button("Réinitialiser") { timer.reset() }
        }
    }
}

struct TimerTile: View {
    @Environment(\.tileSize) private var size
    var body: some View { Tile(.timer) { if size.isNarrow { TimerDial() } else { TimerControls() } } }
}

// MARK: - Compte à rebours

struct CountdownFace: View {
    @AppStorage("countdownTitle") private var title = L("Nouvel An")
    @AppStorage("countdownDate") private var stamp = Countdown.nextNewYear.timeIntervalSince1970
    var size: CGFloat = 46

    var body: some View {
        TimelineView(.everyMinute) { context in
            let days = Countdown.days(from: context.date, to: Date(timeIntervalSince1970: stamp))
            VStack(alignment: .leading, spacing: 2) {
                Text(days == 0 ? "Aujourd’hui" : abs(days) > 1 ? "\(abs(days)) jours" : "\(abs(days)) jour")
                    .font(.system(size: size, weight: .semibold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.5)
                Text(days < 0 ? L("depuis \(title)") : title).font(.title3).lineLimit(1)
                Text(Date(timeIntervalSince1970: stamp).formatted(.dateTime.weekday(.wide).day().month(.wide).year()))
                    .font(.callout).foregroundStyle(Color.quiet).lineLimit(2)
            }
        }
    }
}

enum Countdown {
    static var nextNewYear: Date {
        Calendar.current.nextDate(after: Date(), matching: DateComponents(month: 1, day: 1), matchingPolicy: .nextTime)
            ?? Date()
    }
    static func days(from start: Date, to end: Date) -> Int {
        let calendar = Calendar.current
        return calendar.dateComponents([.day], from: calendar.startOfDay(for: start), to: calendar.startOfDay(for: end)).day ?? 0
    }
}

struct CountdownTile: View {
    @AppStorage("countdownTitle") private var title = L("Nouvel An")
    @AppStorage("countdownDate") private var stamp = Countdown.nextNewYear.timeIntervalSince1970
    @State private var isEditing = false

    var body: some View {
        Tile(.countdown, keepsAccessory: true, accessory: {
            TileButton(L("Modifier la date"), symbol: "pencil") { isEditing = true }
                .popover(isPresented: $isEditing, arrowEdge: .bottom) {
                    Form {
                        TextField("Nom", text: $title)
                        DatePicker("Date", selection: Binding(get: { Date(timeIntervalSince1970: stamp) },
                                                              set: { stamp = $0.timeIntervalSince1970 }),
                                   displayedComponents: .date)
                    }
                    .padding(16).frame(width: 260)
                }
        }) { CountdownFace() }
    }
}

// MARK: - Note

struct NoteEditor: View {
    @AppStorage("note") private var note = ""

    var body: some View {
        TextEditor(text: $note)
            .font(.body)
            .scrollContentBackground(.hidden)
            .scrollIndicators(.never)
            .padding(.horizontal, -5)
            .overlay(alignment: .topLeading) {
                if note.isEmpty {
                    Text("Écrivez ici…").foregroundStyle(Color.quiet).allowsHitTesting(false)
                }
            }
            .accessibilityLabel("Note")
    }
}

// MARK: - Tâches

struct TaskList: View {
    @EnvironmentObject private var tasks: TaskStore
    @Environment(\.palette) private var palette
    @State private var draft = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: "plus").foregroundStyle(Color.quiet).frame(width: 18).accessibilityHidden(true)
                TextField("Nouvelle tâche", text: $draft)
                    .textFieldStyle(.plain)
                    .onSubmit { tasks.add(draft); draft = "" }
            }
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach($tasks.items) { $item in
                        Button { item.done.toggle() } label: {
                            HStack(alignment: .firstTextBaseline, spacing: 8) {
                                Image(systemName: item.done ? "checkmark.circle.fill" : "circle")
                                    .foregroundStyle(item.done ? AnyShapeStyle(palette.accent) : AnyShapeStyle(Color.quiet)).frame(width: 18)
                                Text(item.text).strikethrough(item.done)
                                    .foregroundStyle(item.done ? Color.quiet : .primary).multilineTextAlignment(.leading)
                                Spacer(minLength: 0)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityValue(item.done ? "Terminée" : "À faire")
                        .contextMenu { Button("Supprimer") { tasks.items.removeAll { $0.id == item.id } } }
                    }
                }
            }
            .scrollIndicators(.never).scrollBounceBehavior(.basedOnSize)
        }
    }
}

struct TasksTile: View {
    @EnvironmentObject private var tasks: TaskStore

    var body: some View {
        Tile(.tasks, keepsAccessory: true, accessory: {
            if tasks.items.contains(where: \.done) {
                TileButton(L("Effacer les tâches terminées"), symbol: "checkmark.circle.badge.xmark") {
                    withAnimation(.smooth) { tasks.items.removeAll(where: \.done) }
                }
            }
        }) { TaskList() }
    }
}

// MARK: - Raccourcis

struct ShortcutGrid: View {
    @EnvironmentObject private var shortcuts: ShortcutsService
    @Environment(\.palette) private var palette

    var body: some View {
        Group {
            if let names = shortcuts.names, names.isEmpty {
                Message(L("Vous n’avez pas encore de raccourci."), action: L("Ouvrir Raccourcis")) {
                    NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/Shortcuts.app"))
                }
            } else {
                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 170), spacing: 8)], spacing: 8) {
                        ForEach(shortcuts.names ?? [], id: \.self) { name in
                            Button { shortcuts.run(name) } label: {
                                HStack(spacing: 8) {
                                    if shortcuts.running.contains(name) { ProgressView().controlSize(.small) } else {
                                        Image(systemName: "play.fill").foregroundStyle(palette.accent)
                                    }
                                    Text(name).lineLimit(1)
                                    Spacer(minLength: 0)
                                }
                                .font(.callout)
                                .padding(.horizontal, 12).frame(height: 38)
                                .background(.primary.opacity(0.08), in: .rect(cornerRadius: 12))
                                .contentShape(.rect(cornerRadius: 12))
                            }
                            .buttonStyle(.plain)
                            .help(name)
                            .accessibilityLabel("Lancer \(name)")
                        }
                    }
                }
                .scrollIndicators(.never).scrollBounceBehavior(.basedOnSize)
            }
        }
        .onAppear { shortcuts.load() }
    }
}

// MARK: - Aiguillage

/// La tuile de la fenêtre pour chaque type de widget.
struct WidgetTile: View {
    let kind: WidgetKind

    var body: some View {
        switch kind {
        case .processor: ProcessorTile()
        case .memory: MemoryTile()
        case .graphics: GraphicsTile()
        case .storage: StorageTile()
        case .diskActivity: DiskActivityTile()
        case .network: NetworkTile()
        case .apps: AppsTile()
        case .battery: BatteryTile()
        case .bluetooth: Tile(.bluetooth) { AccessoryList() }
        case .screens: ScreensTile()
        case .machine: MachineTile()
        case .sound: Tile(.sound) { SoundControls() }
        case .keepAwake: Tile(.keepAwake) { AwakeControls() }
        case .quickLaunch: QuickLaunchTile()
        case .clock: ClockTile()
        case .calendar: CalendarTile()
        case .timer: TimerTile()
        case .countdown: CountdownTile()
        case .note: Tile(.note) { NoteEditor() }
        case .rings: RingsTile()
        case .coreMap: Tile(.coreMap) { CoreMap() }
        case .shortcuts: Tile(.shortcuts) { ShortcutGrid() }
        case .worldClocks: WorldClocksTile()
        case .tasks: TasksTile()
        case .music: MusicTile()
        case .weather: WeatherTile()
        case .sun: Tile(.sun) { SunView() }
        case .moon: Tile(.moon) { MoonView() }
        case .year: Tile(.year) { YearView() }
        case .photo: PhotoTile()
        }
    }
}
