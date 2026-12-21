import AppKit
import AudioToolbox
import CoreAudio
import IOKit.pwr_mgt
import SwiftUI

// MARK: - Son

@MainActor
final class SoundController: ObservableObject {
    struct Output: Identifiable, Hashable {
        let id: AudioObjectID
        let name: String
    }

    @Published private(set) var outputs: [Output] = []
    @Published private(set) var current: AudioObjectID = 0
    /// `nil` quand le volume se règle sur l'appareil lui-même (certains écrans, par exemple).
    @Published private(set) var volume: Double?
    @Published private(set) var muted = false
    private var observed: Set<AudioObjectID> = []

    private static let system = AudioObjectID(kAudioObjectSystemObject)
    private static let volumeSelector = kAudioHardwareServiceDeviceProperty_VirtualMainVolume

    init() {
        for selector in [kAudioHardwarePropertyDefaultOutputDevice, kAudioHardwarePropertyDevices] {
            listen(Self.system, selector, kAudioObjectPropertyScopeGlobal)
        }
        refresh()
    }

    var currentName: String { outputs.first { $0.id == current }?.name ?? L("Aucune sortie") }

    func setVolume(_ value: Double) {
        volume = value
        write(current, Self.volumeSelector, Float32(value))
        if muted, value > 0 { toggleMute() }
    }

    func toggleMute() {
        write(current, kAudioDevicePropertyMute, UInt32(muted ? 0 : 1))
        refresh()
    }

    func select(_ output: AudioObjectID) {
        write(Self.system, kAudioHardwarePropertyDefaultOutputDevice, output, scope: kAudioObjectPropertyScopeGlobal)
        refresh()
    }

    private func refresh() {
        current = read(Self.system, kAudioHardwarePropertyDefaultOutputDevice, AudioObjectID(0),
                       scope: kAudioObjectPropertyScopeGlobal) ?? 0
        if current != 0, observed.insert(current).inserted {
            listen(current, Self.volumeSelector, kAudioDevicePropertyScopeOutput)
            listen(current, kAudioDevicePropertyMute, kAudioDevicePropertyScopeOutput)
        }
        volume = read(current, Self.volumeSelector, Float32(0)).map(Double.init)
        muted = read(current, kAudioDevicePropertyMute, UInt32(0)) == 1
        outputs = devices().filter(hasOutput).map { Output(id: $0, name: name($0)) }
    }

    private func address(_ selector: AudioObjectPropertySelector,
                         _ scope: AudioObjectPropertyScope) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }

    private func listen(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector, _ scope: AudioObjectPropertyScope) {
        var address = address(selector, scope)
        AudioObjectAddPropertyListenerBlock(object, &address, .main) { [weak self] _, _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
    }

    private func read<Value: BitwiseCopyable>(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector, _ initial: Value,
                             scope: AudioObjectPropertyScope = kAudioDevicePropertyScopeOutput) -> Value? {
        var address = address(selector, scope), value = initial
        var size = UInt32(MemoryLayout<Value>.size)
        guard object != 0, AudioObjectHasProperty(object, &address),
              AudioObjectGetPropertyData(object, &address, 0, nil, &size, &value) == noErr else { return nil }
        return value
    }

    private func write<Value: BitwiseCopyable>(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector, _ value: Value,
                              scope: AudioObjectPropertyScope = kAudioDevicePropertyScopeOutput) {
        var address = address(selector, scope), value = value
        guard object != 0, AudioObjectHasProperty(object, &address) else { return }
        AudioObjectSetPropertyData(object, &address, 0, nil, UInt32(MemoryLayout<Value>.size), &value)
    }

    private func devices() -> [AudioObjectID] {
        var address = address(kAudioHardwarePropertyDevices, kAudioObjectPropertyScopeGlobal)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(Self.system, &address, 0, nil, &size) == noErr else { return [] }
        var list = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(Self.system, &address, 0, nil, &size, &list) == noErr else { return [] }
        return list
    }

    private func hasOutput(_ device: AudioObjectID) -> Bool {
        var address = address(kAudioDevicePropertyStreams, kAudioDevicePropertyScopeOutput)
        var size: UInt32 = 0
        return AudioObjectGetPropertyDataSize(device, &address, 0, nil, &size) == noErr && size > 0
    }

    private func name(_ device: AudioObjectID) -> String {
        var address = address(kAudioObjectPropertyName, kAudioObjectPropertyScopeGlobal)
        var name: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(device, &address, 0, nil, &size, &name) == noErr else { return L("Sortie audio") }
        return name?.takeRetainedValue() as String? ?? L("Sortie audio")
    }
}

// MARK: - Rester éveillé

@MainActor
final class AwakeController: ObservableObject {
    @Published private(set) var isOn = false
    @Published private(set) var until: Date?
    @AppStorage("awakeMinutes") var minutes = 0         // 0 : sans limite
    private var assertion = IOPMAssertionID(0)
    private var timer: Timer?

    func set(_ on: Bool) { on ? start() : stop() }

    func choose(_ value: Int) {
        minutes = value
        objectWillChange.send()
        if isOn { start() }
    }

    private func start() {
        stop()
        let result = IOPMAssertionCreateWithName(kIOPMAssertionTypePreventUserIdleDisplaySleep as CFString,
                                                 IOPMAssertionLevel(kIOPMAssertionLevelOn),
                                                 "Panorama keeps the display awake" as CFString, &assertion)
        guard result == kIOReturnSuccess else { return }
        isOn = true
        guard minutes > 0 else { return }
        let end = Date().addingTimeInterval(Double(minutes) * 60)
        until = end
        let timer = Timer(fire: end, interval: 0, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.stop() }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func stop() {
        timer?.invalidate()
        timer = nil
        until = nil
        if isOn { IOPMAssertionRelease(assertion) }
        isOn = false
    }
}

// MARK: - Minuteur

@MainActor
final class TimerController: ObservableObject {
    enum Phase { case ready, running, paused, finished }

    @Published private(set) var phase = Phase.ready
    @AppStorage("timerMinutes") var minutes = 25
    private var end = Date()
    private var left: TimeInterval = 0
    private var timer: Timer?

    func remaining(at date: Date = Date()) -> TimeInterval {
        switch phase {
        case .ready: Double(minutes) * 60
        case .running: max(0, end.timeIntervalSince(date))
        case .paused: left
        case .finished: 0
        }
    }

    var progress: Double { 1 - remaining() / (Double(max(minutes, 1)) * 60) }

    func choose(_ value: Int) {
        reset()
        minutes = value
        objectWillChange.send()
    }

    func toggle() {
        if phase == .running {
            left = remaining()
            timer?.invalidate()
            phase = .paused
            return
        }
        if phase == .finished { phase = .ready }
        end = Date().addingTimeInterval(remaining())
        let timer = Timer(fire: end, interval: 0, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.finish() }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        phase = .running
    }

    func reset() {
        timer?.invalidate()
        phase = .ready
    }

    private func finish() {
        phase = .finished
        NSSound(named: "Glass")?.play()
        NSApp.requestUserAttention(.criticalRequest)
    }
}
