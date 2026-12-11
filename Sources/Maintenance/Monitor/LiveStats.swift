// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation
import Observation

/// Le sezioni della barra laterale.
enum Section: String, CaseIterable, Identifiable {
    // Ordine della barra laterale, dall'alto.
    case uninstaller, monitor, network, cleaner, cleanLock
    var id: String { rawValue }

    var title: String {
        switch self {
        case .monitor: return "Monitor"
        case .network: return "Network"
        case .cleaner: return "Cleaner"
        case .uninstaller: return "Uninstaller"
        case .cleanLock: return "Clean Lock"
        }
    }

    var subtitle: String {
        switch self {
        case .monitor: return "CPU, memory and apps"
        case .network: return "Traffic and speed test"
        case .cleaner: return "Caches, logs and leftovers"
        case .uninstaller: return "Apps and their files"
        case .cleanLock: return "Lock keys to wipe the Mac"
        }
    }

    var symbol: String {
        switch self {
        case .monitor: return "gauge.with.dots.needle.67percent"
        case .network: return "network"
        case .cleaner: return "sparkles"
        case .uninstaller: return "xmark.bin"
        case .cleanLock: return "keyboard.badge.ellipsis"
        }
    }
}

/// Anello di letture recenti (dalla più vecchia alla più nuova) per i grafici.
struct History: Equatable {
    let capacity: Int
    private(set) var values: [Double] = []

    init(capacity: Int) { self.capacity = capacity }

    mutating func push(_ value: Double) {
        values.append(value)
        if values.count > capacity { values.removeFirst(values.count - capacity) }
    }
}

/// Una riga dell'elenco delle app che usano la rete.
struct NetworkAppUsage: Equatable {
    let pid: pid_t
    let name: String
    let down: Double
    let up: Double
}

/// Letture dal vivo, condivise dalle sezioni, dalla barra laterale e da quella in basso.
///
/// Si legge solo ciò che si vede:
/// - sempre (barra laterale): CPU totale e contatori di rete, due chiamate di sistema;
/// - ogni 30 s (barra in basso): spazio libero e batteria; salute e cicli ogni 5 minuti;
/// - solo col Monitor aperto: memoria, core, GPU, carico medio, elenco delle app;
/// - solo con la Rete aperta: `nettop` (ogni 4 s) e i dettagli delle interfacce;
/// - con la finestra nascosta, minimizzata o coperta: niente.
///
/// È `@Observable`: ogni vista si ridisegna solo quando cambiano le proprietà che legge, e i
/// valori si assegnano solo se cambiano, così la barra in basso e gli elenchi restano fermi
/// mentre la CPU della barra laterale si aggiorna.
@MainActor
@Observable
final class LiveStats {
    static let shared = LiveStats()

    private(set) var cpu: Double?
    private(set) var system = SystemSnapshot()
    private(set) var network = NetworkReading(sessionDown: 0, sessionUp: 0, bootDown: 0, bootUp: 0)
    private(set) var disk: DiskReading?
    private(set) var battery: BatteryReading?
    private(set) var uptime: TimeInterval?
    private(set) var cpuHistory = History(capacity: 90)
    private(set) var memoryHistory = History(capacity: 90)
    private(set) var downHistory = History(capacity: 90)
    private(set) var upHistory = History(capacity: 90)
    private(set) var topCPU: [ProcessUsage] = []
    private(set) var topMemory: [ProcessUsage] = []
    private(set) var processCount = 0
    private(set) var networkApps: [NetworkAppUsage] = []
    private(set) var interfaces: [NetworkInterfaceInfo] = []
    private(set) var router: String?
    private(set) var dns: [String] = []
    /// The interface details have been read at least once (the Network page waits for them).
    private(set) var interfacesLoaded = false
    /// Picchi della sessione, per la sezione Rete.
    private(set) var peakDown: Double = 0
    private(set) var peakUp: Double = 0

    /// Pausa scelta dall'utente (pulsante nel Monitor).
    var paused = false {
        didSet { syncTimer() }
    }
    var interval: Double = 2 {
        didSet { syncTimer(restart: true) }
    }

    /// Se la finestra si vede. Nascosta, minimizzata o coperta del tutto: nessuna lettura.
    @ObservationIgnored var windowVisible = true {
        didSet {
            guard windowVisible != oldValue else { return }
            syncTimer()
            if windowVisible, section == .network { refreshInterfaces() }
        }
    }

    /// La sezione visibile: decide quali letture costose fare. Le altre sono in pausa.
    @ObservationIgnored var section: Section = .monitor {
        didSet {
            guard section != oldValue else { return }
            if section == .network { refreshInterfaces() }
            syncTimer()
        }
    }

    /// Le sezioni che mostrano le letture. Nelle altre non si legge nulla (non si vede, non si aggiorna).
    private var sectionShowsStats: Bool { section == .monitor || section == .network }

    @ObservationIgnored private let queue = DispatchQueue(label: "local.maintenance.sampler", qos: .utility)
    @ObservationIgnored private let nettopQueue = DispatchQueue(label: "local.maintenance.nettop", qos: .utility)
    @ObservationIgnored private let systemSampler = SystemSampler()
    @ObservationIgnored private let networkSampler = NetworkSampler()
    @ObservationIgnored private let processSampler = ProcessSampler()
    @ObservationIgnored private let networkProcessSampler = NetworkProcessSampler()
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var started = false
    @ObservationIgnored private var busy = false
    @ObservationIgnored private var nettopBusy = false
    @ObservationIgnored private var tickCount = 0
    @ObservationIgnored private var lastSlowRead: TimeInterval = -.infinity
    @ObservationIgnored private var lastHealthRead: TimeInterval = -.infinity
    @ObservationIgnored private var health: BatteryHealth?
    private static let slowInterval: TimeInterval = 30
    private static let healthInterval: TimeInterval = 300

    private init() {}

    func start() {
        started = true
        // Read once up front (a few system calls, off the main thread), so the Network page has its
        // connection details the first time it opens instead of growing when they arrive.
        if !interfacesLoaded { refreshInterfaces() }
        syncTimer()
    }

    /// Il timer gira solo se la finestra si vede, mostra il Monitor o la Rete, e l'utente non ha
    /// messo in pausa.
    private func syncTimer(restart: Bool = false) {
        let shouldRun = started && windowVisible && !paused && sectionShowsStats
        if !shouldRun || restart {
            timer?.invalidate()
            timer = nil
        }
        guard shouldRun, timer == nil else { return }
        tick()
        timer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        // Tolleranza larga: il sistema può accorpare il risveglio con altri timer.
        timer?.tolerance = interval * 0.25
    }

    func refreshInterfaces() {
        queue.async {
            let list = NetworkSampler.interfaces()
            let router = NetworkSampler.router()
            let dns = NetworkSampler.dnsServers()
            Task { @MainActor in
                if self.interfaces != list { self.interfaces = list }
                if self.router != router { self.router = router }
                if self.dns != dns { self.dns = dns }
                if !self.interfacesLoaded { self.interfacesLoaded = true }
            }
        }
    }

    /// Una lettura (vedi la descrizione della classe per cosa si legge e quando).
    func tick() {
        guard started, windowVisible, !paused, sectionShowsStats, !busy else { return }
        busy = true
        tickCount += 1
        let monitorOpen = section == .monitor
        let now = ProcessInfo.processInfo.systemUptime
        let slow = now - lastSlowRead >= Self.slowInterval
        if slow { lastSlowRead = now }
        let readHealth = now - lastHealthRead >= Self.healthInterval
        if readHealth { lastHealthRead = now }
        let options = SystemSampler.Options(details: monitorOpen)
        // L'elenco delle app più pesanti passa su tutti i processi (~500): ogni 4 secondi basta,
        // come Monitoraggio Attività, mentre gli indicatori restano a ogni lettura.
        let wantsProcesses = monitorOpen && (tickCount % 2 == 1 || topMemory.isEmpty)
        queue.async { [systemSampler, networkSampler, processSampler] in
            let snapshot = systemSampler.sample(options)
            let net = networkSampler.sample()
            let processes = wantsProcesses ? processSampler.sample(limit: 8) : nil
            if !monitorOpen { processSampler.reset() }
            let disk = slow ? SystemSampler.readDisk() : nil
            let battery = slow ? SystemSampler.readBattery() : nil
            let uptime = slow || monitorOpen ? SystemSampler.uptime() : nil
            let health = readHealth ? SystemSampler.readBatteryHealth() : nil
            Task { @MainActor in self.apply(snapshot, net, processes, slow: slow, disk: disk,
                                             battery: battery, uptime: uptime, health: health) }
        }
        if section == .network {
            if tickCount % 2 == 1 { sampleNetworkApps() }
        } else if !nettopBusy {
            let sampler = networkProcessSampler
            nettopQueue.async { sampler.reset() }
        }
    }

    private func apply(_ snapshot: SystemSnapshot, _ net: NetworkReading,
                       _ processes: (cpu: [ProcessUsage], memory: [ProcessUsage], processCount: Int)?,
                       slow: Bool, disk: DiskReading?, battery: BatteryReading?,
                       uptime: TimeInterval?, health: BatteryHealth?) {
        busy = false
        if cpu != snapshot.cpu { cpu = snapshot.cpu }
        if let c = snapshot.cpu { cpuHistory.push(c) }
        // Il resto della lettura c'è solo col Monitor aperto: altrimenti resta l'ultimo visto.
        if let m = snapshot.memory {
            if system != snapshot { system = snapshot }
            memoryHistory.push(m.usedFraction)
        }
        if network != net { network = net }
        if let d = net.downBytesPerSec {
            downHistory.push(d)
            if d > peakDown { peakDown = d }
        }
        if let u = net.upBytesPerSec {
            upHistory.push(u)
            if u > peakUp { peakUp = u }
        }
        if let processes {
            if topCPU != processes.cpu { topCPU = processes.cpu }
            if topMemory != processes.memory { topMemory = processes.memory }
            if processCount != processes.processCount { processCount = processes.processCount }
        }
        if let health { self.health = health }
        if slow {
            if self.disk != disk { self.disk = disk }
            var b = battery
            b?.health = self.health
            if self.battery != b { self.battery = b }
        }
        if let uptime, self.uptime.map({ Int($0 / 60) }) != Int(uptime / 60) { self.uptime = uptime }
    }

    /// `nettop` su una coda a parte: se impiega più dell'intervallo non ferma le altre letture.
    private func sampleNetworkApps() {
        guard !nettopBusy else { return }
        nettopBusy = true
        let sampler = networkProcessSampler
        nettopQueue.async {
            let rows = sampler.sample(limit: 8).map { NetworkAppUsage(pid: $0.pid, name: $0.name, down: $0.down, up: $0.up) }
            Task { @MainActor in
                self.nettopBusy = false
                if self.networkApps != rows { self.networkApps = rows }
            }
        }
    }

    func resetPeaks() {
        peakDown = 0
        peakUp = 0
    }
}
