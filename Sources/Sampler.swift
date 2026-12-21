import Darwin
import Foundation
import IOKit
import IOKit.ps
import SystemConfiguration

// MARK: - Valeurs lues

struct CPUReading {
    var total = 0.0, user = 0.0, system = 0.0   // 0...1
    var cores: [Double] = []                    // 0...1, dans l'ordre du noyau
}

struct MemoryReading {
    var total: UInt64 = 0
    var app: UInt64 = 0, wired: UInt64 = 0, compressed: UInt64 = 0, cached: UInt64 = 0
    var swap: UInt64 = 0
    var pressure = 1                            // 1 normale, 2 élevée, 4 critique
    var used: UInt64 { app + wired + compressed }
    var fraction: Double { total == 0 ? 0 : Double(used) / Double(total) }
}

struct GPUReading {
    var usage = 0.0
    var memory: UInt64 = 0
}

struct NetworkReading {
    var interface: String?
    var name: String?
    var address: String?
    var down = 0.0, up = 0.0                    // octets par seconde
}

struct BatteryReading {
    var level = 0.0
    var charging = false, plugged = false, charged = false
    var minutesLeft: Int?
    var cycles: Int?
    var systemWatts: Double?
    var adapterWatts: Int?
}

struct VolumeReading: Identifiable {
    var id: String { path }
    var path: String, name: String
    var total: Int64, free: Int64
    var isSystem: Bool
    var used: Int64 { max(0, total - free) }
    var fraction: Double { total == 0 ? 0 : Double(used) / Double(total) }
}

struct AppReading: Identifiable {
    var id: String { path }
    var path: String
    var name: String
    var cpu = 0.0                               // part du processeur entier, 0...1
    var memory: UInt64 = 0
}

struct DiskReading {
    var read = 0.0, write = 0.0                 // octets par seconde
}

struct Accessory: Identifiable {
    var id: String { name + type }
    var name: String, type: String
    var levels: [(label: String, value: Int)] = []  // vide si l'appareil n'annonce pas sa batterie
}

struct Snapshot {
    var cpu = CPUReading()
    var memory = MemoryReading()
    var gpu = GPUReading()
    var network = NetworkReading()
    var disk = DiskReading()
    var battery: BatteryReading?
    var volumes: [VolumeReading] = []
    var apps: [AppReading] = []
    var thermal = ProcessInfo.ThermalState.nominal
}

struct MachineInfo {
    var name = "Mac", model = "Mac", chip = "", os = ""
    var gpuCores: Int?
    /// Les cœurs les plus rapides, puis les autres. Leur nom vient de macOS : il change selon la puce.
    var performanceCores: [Int] = [], efficiencyCores: [Int] = []
    var coreNames = (fast: "", slow: "")
    var boot = Date()
}

// MARK: - Lecture

/// Lit l'état du Mac. Garde les compteurs précédents : n'appeler `sample` que depuis la file de `Monitor`.
final class Sampler: @unchecked Sendable {
    private let host = mach_host_self()
    private let coreCount = ProcessInfo.processInfo.activeProcessorCount
    private let timebase: Double = {
        var info = mach_timebase_info_data_t()
        mach_timebase_info(&info)
        return Double(info.numer) / Double(info.denom)
    }()
    private var lastTicks: [[UInt32]] = []
    private var lastNetwork: (interface: String, down: UInt64, up: UInt64, at: TimeInterval)?
    private var lastDisk: (read: UInt64, write: UInt64, at: TimeInterval)?
    private var lastProcessTimes: [pid_t: UInt64] = [:]
    private var lastProcessAt: TimeInterval = 0
    private var apps: [AppReading] = []
    private var volumes: [VolumeReading] = []
    private var tick = 0

    /// Rattache un processus auxiliaire (onglet Safari, par ex.) à son app, comme le Moniteur d'activité.
    private let responsiblePID: (pid_t) -> pid_t = {
        typealias Function = @convention(c) (pid_t) -> pid_t
        guard let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2),
                                 "responsibility_get_pid_responsible_for_pid") else { return { $0 } }
        let function = unsafeBitCast(symbol, to: Function.self)
        return { let pid = function($0); return pid > 0 ? pid : $0 }
    }()

    func sample() -> Snapshot {
        if tick % 2 == 0 { apps = readApps() }
        if tick % 10 == 0 { volumes = readVolumes() }
        tick += 1
        return Snapshot(cpu: readCPU(), memory: readMemory(), gpu: readGPU(), network: readNetwork(), disk: readDisk(),
                        battery: readBattery(), volumes: volumes, apps: apps,
                        thermal: ProcessInfo.processInfo.thermalState)
    }

    // MARK: Processeur

    private func readCPU() -> CPUReading {
        var count: natural_t = 0, infoCount: mach_msg_type_number_t = 0
        var info: processor_info_array_t?
        guard host_processor_info(host, PROCESSOR_CPU_LOAD_INFO, &count, &info, &infoCount) == KERN_SUCCESS,
              let info else { return CPUReading() }
        defer {
            vm_deallocate(mach_task_self_, vm_address_t(UInt(bitPattern: info)),
                          vm_size_t(infoCount) * vm_size_t(MemoryLayout<integer_t>.stride))
        }
        let states = Int(CPU_STATE_MAX)
        let ticks = (0..<Int(count)).map { core in
            (0..<states).map { UInt32(bitPattern: info[core * states + $0]) }
        }
        defer { lastTicks = ticks }
        guard lastTicks.count == ticks.count else { return CPUReading(cores: ticks.map { _ in 0 }) }

        var reading = CPUReading()
        var user = 0.0, system = 0.0, all = 0.0
        for (now, before) in zip(ticks, lastTicks) {
            let delta = zip(now, before).map { Double($0 &- $1) }
            let sum = delta.reduce(0, +)
            let coreUser = delta[Int(CPU_STATE_USER)] + delta[Int(CPU_STATE_NICE)]
            let coreSystem = delta[Int(CPU_STATE_SYSTEM)]
            reading.cores.append(sum > 0 ? (coreUser + coreSystem) / sum : 0)
            user += coreUser; system += coreSystem; all += sum
        }
        if all > 0 {
            reading.user = user / all
            reading.system = system / all
            reading.total = reading.user + reading.system
        }
        return reading
    }

    // MARK: Mémoire

    private func readMemory() -> MemoryReading {
        var stats = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &stats) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(host, HOST_VM_INFO64, $0, &count)
            }
        }
        var reading = MemoryReading(total: ProcessInfo.processInfo.physicalMemory)
        guard result == KERN_SUCCESS else { return reading }
        let page = UInt64(getpagesize())
        let anonymous = UInt64(stats.internal_page_count), purgeable = UInt64(stats.purgeable_count)
        reading.app = (anonymous > purgeable ? anonymous - purgeable : 0) * page
        reading.wired = UInt64(stats.wire_count) * page
        reading.compressed = UInt64(stats.compressor_page_count) * page
        reading.cached = (UInt64(stats.external_page_count) + purgeable) * page

        var swap = xsw_usage()
        var size = MemoryLayout<xsw_usage>.size
        if sysctlbyname("vm.swapusage", &swap, &size, nil, 0) == 0 { reading.swap = swap.xsu_used }
        reading.pressure = Int(sysctlInt32("kern.memorystatus_vm_pressure_level") ?? 1)
        return reading
    }

    // MARK: Graphismes

    private func readGPU() -> GPUReading {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOAccelerator"))
        guard service != 0 else { return GPUReading() }
        defer { IOObjectRelease(service) }
        guard let stats = property(service, "PerformanceStatistics") as? [String: Any] else { return GPUReading() }
        let usage = (stats["Device Utilization %"] as? NSNumber)?.doubleValue ?? 0
        let memory = (stats["In use system memory"] as? NSNumber)?.uint64Value ?? 0
        return GPUReading(usage: min(1, usage / 100), memory: memory)
    }

    // MARK: Réseau

    private func readNetwork() -> NetworkReading {
        guard let global = SCDynamicStoreCopyValue(nil, "State:/Network/Global/IPv4" as CFString) as? [String: Any],
              let interface = global["PrimaryInterface"] as? String else {
            lastNetwork = nil
            return NetworkReading()
        }
        var reading = NetworkReading(interface: interface)
        let known = SCNetworkInterfaceCopyAll() as? [SCNetworkInterface] ?? []
        if let match = known.first(where: { SCNetworkInterfaceGetBSDName($0) as String? == interface }) {
            reading.name = SCNetworkInterfaceGetLocalizedDisplayName(match) as String?
        }
        let ipKey = "State:/Network/Interface/\(interface)/IPv4" as CFString
        if let ip = SCDynamicStoreCopyValue(nil, ipKey) as? [String: Any] {
            reading.address = (ip["Addresses"] as? [String])?.first
        }

        let now = ProcessInfo.processInfo.systemUptime
        guard let bytes = byteCounters(for: interface) else { return reading }
        if let last = lastNetwork, last.interface == interface, now > last.at {
            let elapsed = now - last.at
            reading.down = bytes.down >= last.down ? Double(bytes.down - last.down) / elapsed : 0
            reading.up = bytes.up >= last.up ? Double(bytes.up - last.up) / elapsed : 0
        }
        lastNetwork = (interface, bytes.down, bytes.up, now)
        return reading
    }

    private func byteCounters(for interface: String) -> (down: UInt64, up: UInt64)? {
        let index = if_nametoindex(interface)
        guard index != 0 else { return nil }
        var mib: [Int32] = [CTL_NET, PF_ROUTE, 0, 0, NET_RT_IFLIST2, Int32(index)]
        var length = 0
        guard sysctl(&mib, 6, nil, &length, nil, 0) == 0, length > 0 else { return nil }
        var buffer = [UInt8](repeating: 0, count: length)
        guard sysctl(&mib, 6, &buffer, &length, nil, 0) == 0 else { return nil }
        return buffer.withUnsafeBytes { raw in
            var offset = 0
            while offset + MemoryLayout<if_msghdr>.size <= length {
                let header = raw.loadUnaligned(fromByteOffset: offset, as: if_msghdr.self)
                guard header.ifm_msglen > 0 else { break }
                if Int32(header.ifm_type) == RTM_IFINFO2, offset + MemoryLayout<if_msghdr2>.size <= length {
                    let message = raw.loadUnaligned(fromByteOffset: offset, as: if_msghdr2.self)
                    return (message.ifm_data.ifi_ibytes, message.ifm_data.ifi_obytes)
                }
                offset += Int(header.ifm_msglen)
            }
            return nil
        }
    }

    // MARK: Activité du disque

    private func readDisk() -> DiskReading {
        var iterator = io_iterator_t()
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOBlockStorageDriver"),
                                           &iterator) == KERN_SUCCESS else { return DiskReading() }
        defer { IOObjectRelease(iterator) }
        var read: UInt64 = 0, write: UInt64 = 0
        while case let driver = IOIteratorNext(iterator), driver != 0 {
            defer { IOObjectRelease(driver) }
            guard let stats = property(driver, "Statistics") as? [String: Any] else { continue }
            read += (stats["Bytes (Read)"] as? NSNumber)?.uint64Value ?? 0
            write += (stats["Bytes (Write)"] as? NSNumber)?.uint64Value ?? 0
        }
        let now = ProcessInfo.processInfo.systemUptime
        defer { lastDisk = (read, write, now) }
        guard let last = lastDisk, now > last.at, read >= last.read, write >= last.write else { return DiskReading() }
        return DiskReading(read: Double(read - last.read) / (now - last.at),
                           write: Double(write - last.write) / (now - last.at))
    }

    // MARK: Batterie

    private func readBattery() -> BatteryReading? {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] else { return nil }
        for source in list {
            guard let details = IOPSGetPowerSourceDescription(info, source)?.takeUnretainedValue() as? [String: Any],
                  details[kIOPSTypeKey] as? String == kIOPSInternalBatteryType,
                  let current = details[kIOPSCurrentCapacityKey] as? Int,
                  let maximum = details[kIOPSMaxCapacityKey] as? Int, maximum > 0 else { continue }
            var reading = BatteryReading(level: Double(current) / Double(maximum))
            reading.charging = details[kIOPSIsChargingKey] as? Bool ?? false
            reading.charged = details[kIOPSIsChargedKey] as? Bool ?? false
            reading.plugged = details[kIOPSPowerSourceStateKey] as? String == kIOPSACPowerValue
            let minutes = details[reading.charging ? kIOPSTimeToFullChargeKey : kIOPSTimeToEmptyKey] as? Int ?? -1
            if minutes > 0, reading.charging || !reading.plugged { reading.minutesLeft = minutes }

            let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSmartBattery"))
            if service != 0 {
                defer { IOObjectRelease(service) }
                reading.cycles = (property(service, "CycleCount") as? NSNumber)?.intValue
                if let telemetry = property(service, "PowerTelemetryData") as? [String: Any],
                   let load = (telemetry["SystemLoad"] as? NSNumber)?.int64Value, load > 0, load < 500_000 {
                    reading.systemWatts = Double(load) / 1000
                }
            }
            if let adapter = IOPSCopyExternalPowerAdapterDetails()?.takeRetainedValue() as? [String: Any] {
                reading.adapterWatts = adapter[kIOPSPowerAdapterWattsKey] as? Int
            }
            return reading
        }
        return nil
    }

    // MARK: Stockage

    private func readVolumes() -> [VolumeReading] {
        let keys: Set<URLResourceKey> = [.volumeLocalizedNameKey, .volumeTotalCapacityKey, .volumeAvailableCapacityKey,
                                         .volumeAvailableCapacityForImportantUsageKey, .volumeIsLocalKey,
                                         .volumeIsReadOnlyKey]
        let urls = FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: Array(keys),
                                                         options: .skipHiddenVolumes) ?? []
        return urls.compactMap { url -> VolumeReading? in
            guard let values = try? url.resourceValues(forKeys: keys),
                  let total = values.volumeTotalCapacity, total > 0 else { return nil }
            let isSystem = url.path == "/"
            // Les images disque et partages réseau ne sont pas du stockage du Mac.
            if !isSystem && (values.volumeIsLocal != true || values.volumeIsReadOnly == true) { return nil }
            var free = Int64(values.volumeAvailableCapacity ?? 0)
            if let important = values.volumeAvailableCapacityForImportantUsage, important > 0 { free = important }
            return VolumeReading(path: url.path, name: values.volumeLocalizedName ?? url.lastPathComponent,
                                 total: Int64(total), free: free, isSystem: isSystem)
        }
        .sorted { $0.isSystem && !$1.isSystem }
    }

    // MARK: Apps

    private func readApps() -> [AppReading] {
        let capacity = Int(proc_listallpids(nil, 0)) + 64
        var pids = [pid_t](repeating: 0, count: capacity)
        let count = Int(proc_listallpids(&pids, Int32(capacity * MemoryLayout<pid_t>.stride)))
        guard count > 0 else { return [] }
        let now = ProcessInfo.processInfo.systemUptime
        let elapsed = (now - lastProcessAt) * 1_000_000_000 * Double(coreCount)
        var times: [pid_t: UInt64] = [:]
        var groups: [String: AppReading] = [:]
        var bundleOfOwner: [pid_t: String?] = [:]

        for pid in pids.prefix(count) where pid > 0 {
            var usage = rusage_info_v4()
            let result = withUnsafeMutablePointer(to: &usage) {
                $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) {
                    proc_pid_rusage(pid, RUSAGE_INFO_V4, $0)
                }
            }
            guard result == 0 else { continue }
            let time = usage.ri_user_time + usage.ri_system_time
            times[pid] = time

            let owner = responsiblePID(pid)
            let bundle: String?
            if let cached = bundleOfOwner[owner] { bundle = cached } else {
                bundle = appBundle(of: owner)
                bundleOfOwner[owner] = .some(bundle)
            }
            guard let bundle else { continue }
            var group = groups[bundle] ?? AppReading(path: bundle, name: appName(bundle))
            group.memory += usage.ri_phys_footprint
            if let before = lastProcessTimes[pid], time >= before, lastProcessAt > 0, elapsed > 0 {
                group.cpu += Double(time - before) * timebase / elapsed
            }
            groups[bundle] = group
        }
        lastProcessTimes = times
        lastProcessAt = now
        return Array(groups.values)
    }

    private func appBundle(of pid: pid_t) -> String? {
        var buffer = [CChar](repeating: 0, count: 4096)
        guard proc_pidpath(pid, &buffer, UInt32(buffer.count)) > 0 else { return nil }
        let path = String(cString: buffer)
        guard let range = path.range(of: ".app/") else { return nil }
        return String(path[..<range.lowerBound]) + ".app"
    }

    private var names: [String: String] = [:]
    private func appName(_ path: String) -> String {
        if let name = names[path] { return name }
        var name = FileManager.default.displayName(atPath: path)
        if name.hasSuffix(".app") { name.removeLast(4) }
        names[path] = name
        return name
    }

    // MARK: Fiche du Mac

    static func machineInfo() -> MachineInfo {
        var info = MachineInfo()
        info.name = SCDynamicStoreCopyComputerName(nil, nil) as String? ?? Host.current().localizedName ?? "Mac"
        info.chip = sysctlString("machdep.cpu.brand_string") ?? ""
        info.model = sysctlString("hw.model") ?? "Mac"
        let product = IORegistryEntryFromPath(kIOMainPortDefault, "IODeviceTree:/product")
        if product != 0 {
            defer { IOObjectRelease(product) }
            if let name = text(property(product, "product-name")) {
                info.model = Bundle.main.preferredLocalizations.first == "fr"
                    ? name.replacingOccurrences(of: "-inch", with: " pouces") : name
            }
        }
        let version = ProcessInfo.processInfo.operatingSystemVersion
        info.os = "macOS \(version.majorVersion).\(version.minorVersion)"
            + (version.patchVersion > 0 ? ".\(version.patchVersion)" : "")

        let gpu = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOAccelerator"))
        if gpu != 0 {
            defer { IOObjectRelease(gpu) }
            info.gpuCores = (property(gpu, "gpu-core-count") as? NSNumber)?.intValue
        }

        let count = ProcessInfo.processInfo.activeProcessorCount
        let types = (0..<count).map { core -> String? in
            let entry = IORegistryEntryFromPath(kIOMainPortDefault, "IODeviceTree:/cpus/cpu\(core)")
            guard entry != 0 else { return nil }
            defer { IOObjectRelease(entry) }
            return text(property(entry, "cluster-type"))
        }
        // La famille la plus rapide présente sur cette puce ; toutes les autres vont dans le second groupe.
        let fastest = ["S", "P", "M", "E"].first { types.contains($0) }
        // Sans indication du matériel, les cœurs les plus lents viennent en premier.
        let slow = Int(sysctlInt32("hw.perflevel1.logicalcpu") ?? 0)
        for core in 0..<count {
            let isFast = types[core].map { $0 == fastest || fastest == nil } ?? (core >= slow)
            if isFast { info.performanceCores.append(core) } else { info.efficiencyCores.append(core) }
        }
        info.coreNames = (coreName(0, "Performance"), coreName(1, "Efficiency"))

        var boot = timeval()
        var size = MemoryLayout<timeval>.size
        if sysctlbyname("kern.boottime", &boot, &size, nil, 0) == 0 {
            info.boot = Date(timeIntervalSince1970: TimeInterval(boot.tv_sec))
        }
        return info
    }

    /// Nom d'une famille de cœurs, traduit quand on le connaît.
    private static func coreName(_ level: Int, _ fallback: String) -> String {
        switch sysctlString("hw.perflevel\(level).name") ?? fallback {
        case "Performance": L("Performance")
        case "Efficiency": L("Efficacité")
        case let other: other
        }
    }

    /// Vrai sur un Mac portable. Un onduleur branché à un Mac de bureau ne compte pas.
    static let hasBattery: Bool = {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] else { return false }
        return list.contains {
            let details = IOPSGetPowerSourceDescription(info, $0)?.takeUnretainedValue() as? [String: Any]
            return details?[kIOPSTypeKey] as? String == kIOPSInternalBatteryType
        }
    }()

    /// Capacité maximale telle que l'affichent les Réglages Système (lecture lente, une seule fois).
    static func batteryHealth() -> Int? {
        for item in systemProfile("SPPowerDataType") {
            if let health = item["sppower_battery_health_info"] as? [String: Any],
               let text = health["sppower_battery_health_maximum_capacity"] as? String {
                return Int(text.filter(\.isNumber))
            }
        }
        return nil
    }

    /// Appareils Bluetooth connectés, avec leur batterie quand elle est connue.
    static func accessories() -> [Accessory] {
        let levelsByAddress = hidBatteryLevels()
        let connected = systemProfile("SPBluetoothDataType").flatMap {
            $0["device_connected"] as? [[String: Any]] ?? []
        }
        return connected.flatMap { $0 }.compactMap { name, value in
            guard let details = value as? [String: Any] else { return nil }
            var accessory = Accessory(name: name, type: details["device_minorType"] as? String ?? "")
            for (key, label) in [("Main", ""), ("Left", L("G")), ("Right", L("D")), ("Case", L("Boîtier"))] {
                if let text = details["device_batteryLevel\(key)"] as? String, let level = Int(text.filter(\.isNumber)) {
                    accessory.levels.append((label, level))
                }
            }
            if accessory.levels.isEmpty, let address = details["device_address"] as? String,
               let level = levelsByAddress[normalized(address)] {
                accessory.levels = [("", level)]
            }
            return accessory
        }
        .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    private static func hidBatteryLevels() -> [String: Int] {
        var iterator = io_iterator_t(), levels: [String: Int] = [:]
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("AppleDeviceManagementHIDEventService"),
                                           &iterator) == KERN_SUCCESS else { return [:] }
        defer { IOObjectRelease(iterator) }
        while case let device = IOIteratorNext(iterator), device != 0 {
            defer { IOObjectRelease(device) }
            if let address = property(device, "DeviceAddress") as? String,
               let level = (property(device, "BatteryPercent") as? NSNumber)?.intValue {
                levels[normalized(address)] = level
            }
        }
        return levels
    }

    private static func normalized(_ address: String) -> String { address.lowercased().filter(\.isHexDigit) }

    private static func systemProfile(_ type: String) -> [[String: Any]] {
        let process = Process(), pipe = Pipe()
        process.executableURL = URL(fileURLWithPath: "/usr/sbin/system_profiler")
        process.arguments = [type, "-json"]
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        guard (try? process.run()) != nil else { return [] }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        return root?[type] as? [[String: Any]] ?? []
    }
}

// MARK: - Outils

private func property(_ entry: io_registry_entry_t, _ key: String) -> Any? {
    IORegistryEntryCreateCFProperty(entry, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue()
}

private func text(_ value: Any?) -> String? {
    guard let data = value as? Data else { return value as? String }
    return String(decoding: data.prefix { $0 != 0 }, as: UTF8.self)
}

private func sysctlString(_ name: String) -> String? {
    var size = 0
    guard sysctlbyname(name, nil, &size, nil, 0) == 0, size > 0 else { return nil }
    var buffer = [CChar](repeating: 0, count: size)
    guard sysctlbyname(name, &buffer, &size, nil, 0) == 0 else { return nil }
    return String(cString: buffer)
}

private func sysctlInt32(_ name: String) -> Int32? {
    var value: Int32 = 0
    var size = MemoryLayout<Int32>.size
    return sysctlbyname(name, &value, &size, nil, 0) == 0 ? value : nil
}
