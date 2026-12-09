// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint
// Adapted for Maintenance from vorssaint-utils (https://github.com/vorssaint/vorssaint-utils):
// CPU ticks, per-core load, memory composition, memory pressure and GPU utilization.

import Darwin
import Foundation
import IOKit
import IOKit.ps

/// Pressione della memoria come la riporta il kernel.
enum MemoryPressure: String {
    case normal = "Normal", warning = "Warning", critical = "Critical", unknown = "-"

    /// Su macOS la memoria quasi piena è normale (la cache la riempie): l'avviso è la pressione.
    var fraction: Double? {
        switch self {
        case .warning: return 0.8
        case .critical: return 0.95
        case .normal, .unknown: return nil
        }
    }

    init(kernelLevel: Int32) {
        switch kernelLevel {
        case 1: self = .normal
        case 2: self = .warning
        case 4: self = .critical
        default: self = .unknown
        }
    }
}

struct MemoryReading: Equatable {
    var total: UInt64
    /// Memoria usata (app + wired + compressa), come «Memoria usata» di Monitoraggio Attività.
    var used: UInt64
    var app: UInt64
    var wired: UInt64
    var compressed: UInt64
    /// File in cache che il sistema può liberare in ogni momento.
    var cached: UInt64
    var swapUsed: UInt64?
    var pressure: MemoryPressure

    var usedFraction: Double { total > 0 ? Double(used) / Double(total) : 0 }
}

struct DiskReading: Equatable {
    var total: Int64
    var available: Int64
    var name: String
    var used: Int64 { max(0, total - available) }
    var usedFraction: Double { total > 0 ? Double(used) / Double(total) : 0 }
}

struct BatteryReading: Equatable {
    var percent: Int
    var charging: Bool
    var onAC: Bool
    var health: BatteryHealth?
}

/// Salute della batteria, come la mostra macOS (Informazioni di Sistema › Alimentazione).
struct BatteryHealth: Equatable {
    /// Capacità massima rispetto a quella di progetto, 0...1.
    var maximumCapacity: Double?
    var cycles: Int?
    var designCycles: Int?
}

/// Una lettura dello stato del processore e della memoria.
struct SystemSnapshot: Equatable {
    var cpu: Double?               // 0...1
    var cpuUser: Double?
    var cpuSystem: Double?
    var cores: [Double?] = []      // 0...1 per core logico
    var gpu: Double?               // 0...1
    var memory: MemoryReading?
    var loadAverage: [Double] = [] // 1, 5, 15 minuti
    var thermal: ProcessInfo.ThermalState = .nominal
}

/// Letture di CPU, memoria, GPU, disco e batteria. Nessuna richiede permessi speciali.
/// Si usa da una sola coda seriale (vedi `MonitorModel`).
final class SystemSampler: @unchecked Sendable {
    private var previousTicks: (user: UInt64, system: UInt64, idle: UInt64, nice: UInt64, time: TimeInterval)?
    private var previousCoreTicks: (ticks: [CoreTicks], time: TimeInterval)?

    /// Le letture da fare. La CPU totale si legge sempre (la mostra la barra laterale); il resto
    /// solo con il Monitor aperto.
    struct Options {
        var details = true        // memoria, core, GPU, carico medio, stato termico
    }

    func sample(_ options: Options = Options()) -> SystemSnapshot {
        let now = ProcessInfo.processInfo.systemUptime
        var s = SystemSnapshot()
        let cpu = readCPU(now: now)
        s.cpu = cpu?.total
        s.cpuUser = cpu?.user
        s.cpuSystem = cpu?.system
        if options.details {
            s.memory = Self.readMemory()
            s.cores = readCores(now: now)
            s.gpu = Self.readGPU()
            var loads = [Double](repeating: 0, count: 3)
            if getloadavg(&loads, 3) == 3 { s.loadAverage = loads }
            s.thermal = ProcessInfo.processInfo.thermalState
        } else {
            // Senza letture per un po' la base dei core scade: alla riapertura ne serve una nuova.
            previousCoreTicks = nil
        }
        return s
    }

    // MARK: - CPU

    /// Quota di tick occupati da HOST_CPU_LOAD_INFO dall'ultima lettura. Dopo una pausa lunga
    /// i tick vecchi servono solo da base: la loro media sull'intera pausa non è una lettura attuale.
    private func readCPU(now: TimeInterval) -> (total: Double, user: Double, system: Double)? {
        var info = host_cpu_load_info()
        var count = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info>.stride / MemoryLayout<integer_t>.stride)
        // mach_host_self() restituisce un diritto da rilasciare, altrimenti ogni lettura perde una porta.
        let host = mach_host_self()
        defer { mach_port_deallocate(mach_task_self_, host) }
        let kr = withUnsafeMutablePointer(to: &info) { ptr in
            ptr.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics(host, HOST_CPU_LOAD_INFO, $0, &count)
            }
        }
        guard kr == KERN_SUCCESS else { return nil }
        let user = UInt64(info.cpu_ticks.0), system = UInt64(info.cpu_ticks.1)
        let idle = UInt64(info.cpu_ticks.2), nice = UInt64(info.cpu_ticks.3)
        defer { previousTicks = (user, system, idle, nice, now) }
        guard let p = previousTicks, now - p.time <= 12.5 else { return nil }
        let du = Double(user &- p.user), ds = Double(system &- p.system)
        let di = Double(idle &- p.idle), dn = Double(nice &- p.nice)
        let total = du + ds + di + dn
        guard total > 0 else { return nil }
        return ((du + ds + dn) / total, (du + dn) / total, ds / total)
    }

    private struct CoreTicks { let user, system, idle, nice: UInt32 }

    /// Carico di ogni core logico da PROCESSOR_CPU_LOAD_INFO.
    private func readCores(now: TimeInterval) -> [Double?] {
        var processors: natural_t = 0
        var info: processor_info_array_t?
        var count: mach_msg_type_number_t = 0
        let host = mach_host_self()
        defer { mach_port_deallocate(mach_task_self_, host) }
        guard host_processor_info(host, PROCESSOR_CPU_LOAD_INFO, &processors, &info, &count) == KERN_SUCCESS,
              let info else { return [] }
        defer {
            vm_deallocate(mach_task_self_, vm_address_t(UInt(bitPattern: info)),
                          vm_size_t(count) * vm_size_t(MemoryLayout<integer_t>.stride))
        }
        let stride = Int(CPU_STATE_MAX)
        guard processors > 0, Int(processors) <= Int(count) / stride else { return [] }
        let ticks = (0..<Int(processors)).map { i -> CoreTicks in
            let b = i * stride
            return CoreTicks(user: UInt32(bitPattern: info[b + Int(CPU_STATE_USER)]),
                             system: UInt32(bitPattern: info[b + Int(CPU_STATE_SYSTEM)]),
                             idle: UInt32(bitPattern: info[b + Int(CPU_STATE_IDLE)]),
                             nice: UInt32(bitPattern: info[b + Int(CPU_STATE_NICE)]))
        }
        defer { previousCoreTicks = (ticks, now) }
        guard let p = previousCoreTicks, p.ticks.count == ticks.count, now - p.time <= 12.5 else {
            return Array(repeating: nil, count: ticks.count)
        }
        return zip(ticks, p.ticks).map { new, old in
            let d = [new.user &- old.user, new.system &- old.system, new.idle &- old.idle, new.nice &- old.nice]
                .map(UInt64.init)
            let total = d.reduce(0, +)
            guard total > 0 else { return nil }
            return Double(total - d[2]) / Double(total)
        }
    }

    /// Numero di core per tipo (prestazioni / efficienza) sui Mac Apple Silicon.
    static let coreLayout: (performance: Int, efficiency: Int)? = {
        func value(_ name: String) -> Int? {
            var v: Int32 = 0
            var size = MemoryLayout<Int32>.size
            return sysctlbyname(name, &v, &size, nil, 0) == 0 ? Int(v) : nil
        }
        guard let levels = value("hw.nperflevels"), levels >= 2,
              let p = value("hw.perflevel0.logicalcpu"), let e = value("hw.perflevel1.logicalcpu") else { return nil }
        return (p, e)
    }()

    /// Il tipo di ogni core logico («E» efficienza, «P» prestazioni), nell'ordine di Mach, come lo
    /// dichiara il sistema (proprietà cluster-type dei core nell'IORegistry). Vuoto sui Mac Intel.
    static let coreTypes: [String] = {
        var iterator = io_iterator_t()
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOPlatformDevice"),
                                           &iterator) == kIOReturnSuccess else { return [] }
        defer { IOObjectRelease(iterator) }
        var types: [Int: String] = [:]
        while case let entry = IOIteratorNext(iterator), entry != 0 {
            defer { IOObjectRelease(entry) }
            func data(_ key: String) -> Data? {
                IORegistryEntryCreateCFProperty(entry, key as CFString, kCFAllocatorDefault, 0)?
                    .takeRetainedValue() as? Data
            }
            guard let cluster = data("cluster-type"), let first = cluster.first,
                  let idData = data("logical-cpu-id") ?? data("cpu-id"), idData.count >= 4 else { continue }
            let id = idData.prefix(4).enumerated().reduce(0) { $0 | Int($1.element) << (8 * $1.offset) }
            types[id] = String(UnicodeScalar(first))
        }
        return types.keys.sorted().map { types[$0]! }
    }()

    static let cpuName: String = {
        var size = 0
        guard sysctlbyname("machdep.cpu.brand_string", nil, &size, nil, 0) == 0, size > 0 else { return "CPU" }
        var buffer = [CChar](repeating: 0, count: size)
        guard sysctlbyname("machdep.cpu.brand_string", &buffer, &size, nil, 0) == 0 else { return "CPU" }
        return String(cString: buffer)
    }()

    // MARK: - GPU

    /// «Device Utilization %» pubblicato dall'acceleratore grafico (AGXAccelerator su Apple Silicon).
    static func readGPU() -> Double? {
        var iterator = io_iterator_t()
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOAccelerator"),
                                           &iterator) == kIOReturnSuccess else { return nil }
        defer { IOObjectRelease(iterator) }
        // L'avanzamento sta nella condizione del while: il defer rilascia solo l'elemento corrente.
        while case let entry = IOIteratorNext(iterator), entry != 0 {
            defer { IOObjectRelease(entry) }
            // Solo PerformanceStatistics, non tutto l'albero delle proprietà (molto più costoso).
            guard let ref = IORegistryEntryCreateCFProperty(entry, "PerformanceStatistics" as CFString,
                                                            kCFAllocatorDefault, 0),
                  let stats = ref.takeRetainedValue() as? [String: Any],
                  let utilization = stats["Device Utilization %"] as? Int else { continue }
            return Double(utilization) / 100
        }
        return nil
    }

    // MARK: - Memory

    /// Composizione della memoria come in Monitoraggio Attività: memoria app (pagine interne non
    /// eliminabili), wired e compressa formano la memoria usata; le pagine di file sono la cache.
    static func readMemory() -> MemoryReading? {
        var stats = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.stride / MemoryLayout<integer_t>.stride)
        let host = mach_host_self()
        defer { mach_port_deallocate(mach_task_self_, host) }
        let kr = withUnsafeMutablePointer(to: &stats) { ptr in
            ptr.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(host, HOST_VM_INFO64, $0, &count)
            }
        }
        guard kr == KERN_SUCCESS else { return nil }
        let total = ProcessInfo.processInfo.physicalMemory
        let page = UInt64(vm_kernel_page_size)
        func bytes(_ pages: UInt64) -> UInt64 { min(pages.multipliedReportingOverflow(by: page).partialValue, total) }
        let internalPages = UInt64(stats.internal_page_count)
        let purgeable = UInt64(stats.purgeable_count)
        let app = bytes(internalPages >= purgeable ? internalPages - purgeable : 0)
        let wired = bytes(UInt64(stats.wire_count))
        let compressed = bytes(UInt64(stats.compressor_page_count))
        let cached = bytes(UInt64(stats.external_page_count))
        let used = min(app + wired + compressed, total)

        var swap = xsw_usage()
        var swapSize = MemoryLayout<xsw_usage>.stride
        let swapUsed = sysctlbyname("vm.swapusage", &swap, &swapSize, nil, 0) == 0 ? swap.xsu_used : nil

        var level: Int32 = 0
        var size = MemoryLayout<Int32>.size
        let pressure = sysctlbyname("kern.memorystatus_vm_pressure_level", &level, &size, nil, 0) == 0
            ? MemoryPressure(kernelLevel: level) : .unknown
        return MemoryReading(total: total, used: used, app: app, wired: wired, compressed: compressed,
                             cached: cached, swapUsed: swapUsed, pressure: pressure)
    }

    // MARK: - Disk, battery, uptime

    static func readDisk() -> DiskReading? {
        let url = URL(fileURLWithPath: "/")
        let keys: Set<URLResourceKey> = [.volumeTotalCapacityKey, .volumeAvailableCapacityForImportantUsageKey,
                                         .volumeAvailableCapacityKey, .volumeLocalizedNameKey]
        guard let v = try? url.resourceValues(forKeys: keys),
              let total = v.volumeTotalCapacity, total > 0 else { return nil }
        let important = v.volumeAvailableCapacityForImportantUsage.flatMap { $0 > 0 ? $0 : nil }
        let basic = v.volumeAvailableCapacity.map(Int64.init)
        guard let available = important ?? basic else { return nil }
        return DiskReading(total: Int64(total), available: available, name: v.volumeLocalizedName ?? "Macintosh HD")
    }

    static func readBattery() -> BatteryReading? {
        guard let blob = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(blob)?.takeRetainedValue() as? [CFTypeRef] else { return nil }
        for source in list {
            guard let desc = IOPSGetPowerSourceDescription(blob, source)?.takeUnretainedValue() as? [String: Any],
                  (desc[kIOPSTypeKey] as? String) == kIOPSInternalBatteryType else { continue }
            let current = desc[kIOPSCurrentCapacityKey] as? Int ?? 0
            let max = desc[kIOPSMaxCapacityKey] as? Int ?? 100
            return BatteryReading(percent: max > 0 ? Int((Double(current) / Double(max) * 100).rounded()) : current,
                                  charging: desc[kIOPSIsChargingKey] as? Bool ?? false,
                                  onAC: (desc[kIOPSPowerSourceStateKey] as? String) == kIOPSACPowerValue)
        }
        return nil
    }

    /// Capacità massima e cicli di carica dal gestore della batteria (AppleSmartBattery). La
    /// capacità è quella nominale su quella di progetto, arrotondata per eccesso come fa macOS.
    static func readBatteryHealth() -> BatteryHealth? {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSmartBattery"))
        guard service != 0 else { return nil }
        defer { IOObjectRelease(service) }
        func int(_ key: String) -> Int? {
            IORegistryEntryCreateCFProperty(service, key as CFString, kCFAllocatorDefault, 0)?
                .takeRetainedValue() as? Int
        }
        var health = BatteryHealth(cycles: int("CycleCount"), designCycles: int("DesignCycleCount9C"))
        if let design = int("DesignCapacity"), design > 0,
           let nominal = int("NominalChargeCapacity") ?? int("AppleRawMaxCapacity") {
            health.maximumCapacity = min(1, (Double(nominal) / Double(design) * 100).rounded(.up) / 100)
        }
        return health
    }

    static func uptime() -> TimeInterval? {
        var boot = timeval()
        var size = MemoryLayout<timeval>.stride
        guard sysctlbyname("kern.boottime", &boot, &size, nil, 0) == 0, boot.tv_sec > 0 else { return nil }
        let bootSeconds = Double(boot.tv_sec) + Double(boot.tv_usec) / 1_000_000
        return max(0, Date().timeIntervalSince1970 - bootSeconds)
    }
}
