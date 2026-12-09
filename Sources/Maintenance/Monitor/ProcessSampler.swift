// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint
// Adapted for Maintenance from vorssaint-utils (https://github.com/vorssaint/vorssaint-utils):
// per-process CPU time deltas, physical footprint and grouping under the responsible app.

import AppKit
import Darwin

/// Una riga dell'elenco «chi sta usando la risorsa».
struct ProcessUsage: Identifiable, Equatable {
    let pid: pid_t
    let name: String
    /// CPU: percentuale di un core (100 = un core pieno). Memoria: byte.
    let value: Double
    /// Processi raggruppati sotto questa app (aiutanti compresi).
    let processCount: Int
    var id: pid_t { pid }
}

/// Le app che usano più CPU e più memoria. Gli aiutanti (renderer, XPC…) sono sommati sotto
/// l'app responsabile, così ogni app compare una volta sola, col suo nome e la sua icona.
final class ProcessSampler: @unchecked Sendable {
    private var previous: (perPid: [pid_t: UInt64], time: TimeInterval)?
    private let timebase: mach_timebase_info_data_t = {
        var t = mach_timebase_info_data_t()
        mach_timebase_info(&t)
        return t
    }()

    /// Una passata su tutti i processi: tempo CPU cumulato e impronta di memoria.
    func sample(limit: Int) -> (cpu: [ProcessUsage], memory: [ProcessUsage], processCount: Int) {
        let now = ProcessInfo.processInfo.systemUptime
        let estimated = max(1, Int(proc_listallpids(nil, 0)))
        var pids = [pid_t](repeating: 0, count: estimated + 64)
        let count = pids.withUnsafeMutableBytes { proc_listallpids($0.baseAddress, Int32($0.count)) }
        guard count > 0 else { return ([], [], 0) }

        var cpuTimes: [pid_t: UInt64] = [:]
        var footprints: [(pid_t, Double)] = []
        cpuTimes.reserveCapacity(Int(count))
        for pid in pids.prefix(Int(count)) where pid > 0 {
            var info = rusage_info_current()
            let status = withUnsafeMutablePointer(to: &info) { pointer in
                pointer.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) {
                    proc_pid_rusage(pid, RUSAGE_INFO_CURRENT, $0)
                }
            }
            guard status == 0 else { continue }
            let ticks = info.ri_user_time &+ info.ri_system_time
            // Tick di mach → nanosecondi (su Apple Silicon numer/denom = 125/3).
            cpuTimes[pid] = UInt64(Double(ticks) * Double(timebase.numer) / Double(max(1, timebase.denom)))
            if info.ri_phys_footprint > 0 { footprints.append((pid, Double(info.ri_phys_footprint))) }
        }

        var cpuRows: [(pid_t, Double)] = []
        if let previous, now > previous.time, now - previous.time <= 15 {
            let elapsed = now - previous.time
            for (pid, total) in cpuTimes {
                guard let before = previous.perPid[pid], total >= before else { continue }
                let percent = Double(total - before) / (elapsed * 1_000_000_000) * 100
                if percent >= 0.05 { cpuRows.append((pid, percent)) }
            }
        }
        previous = (cpuTimes, now)
        return (Self.grouped(cpuRows, limit: limit), Self.grouped(footprints, limit: limit), Int(count))
    }

    func reset() { previous = nil }

    /// Somma i valori sotto il processo responsabile e tiene le `limit` righe più pesanti.
    private static func grouped(_ rows: [(pid_t, Double)], limit: Int) -> [ProcessUsage] {
        var totals: [pid_t: (value: Double, count: Int)] = [:]
        for (pid, value) in rows {
            let owner = ResponsibleProcess.owner(of: pid)
            var t = totals[owner] ?? (0, 0)
            t.value += value
            t.count += 1
            totals[owner] = t
        }
        return totals.sorted { $0.value.value > $1.value.value }.prefix(limit).map { owner, t in
            ProcessUsage(pid: owner, name: ResponsibleProcess.displayName(pid: owner), value: t.value,
                         processCount: t.count)
        }
    }
}

/// Collega i processi aiutanti all'app responsabile e dà ai processi un nome leggibile.
enum ResponsibleProcess {
    /// `responsibility_get_pid_responsible_for_pid`, esportata da libsystem e usata dal sistema
    /// per lo stesso raggruppamento; cercata a runtime, così se manca si torna alle righe per processo.
    private static let resolve: (@convention(c) (pid_t) -> pid_t)? = {
        guard let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), // RTLD_DEFAULT
                                 "responsibility_get_pid_responsible_for_pid") else { return nil }
        return unsafeBitCast(symbol, to: (@convention(c) (pid_t) -> pid_t).self)
    }()

    static func owner(of pid: pid_t) -> pid_t {
        guard let resolve else { return pid }
        let owner = resolve(pid)
        return owner > 0 ? owner : pid
    }

    private static let namesLock = NSLock()
    private static var names: [pid_t: String] = [:]

    /// Il nome, ricordato per pid: chiederlo all'elenco delle app aperte costa, e l'elenco dei
    /// processi più pesanti lo chiede a ogni lettura.
    static func displayName(pid: pid_t) -> String {
        namesLock.lock()
        if let cached = names[pid] { namesLock.unlock(); return cached }
        namesLock.unlock()
        let name = lookUpName(pid: pid)
        namesLock.lock()
        if names.count > 2000 { names.removeAll() }
        names[pid] = name
        namesLock.unlock()
        return name
    }

    /// Il nome localizzato dell'app; per i processi di sistema il nome del kernel o dell'eseguibile.
    private static func lookUpName(pid: pid_t) -> String {
        if let app = NSRunningApplication(processIdentifier: pid), let name = app.localizedName, !name.isEmpty {
            return name
        }
        var buffer = [CChar](repeating: 0, count: 256)
        if proc_name(pid, &buffer, UInt32(buffer.count)) > 0 {
            let name = String(cString: buffer)
            if !name.isEmpty { return name }
        }
        var path = [CChar](repeating: 0, count: Int(MAXPATHLEN) * 4)
        if proc_pidpath(pid, &path, UInt32(path.count)) > 0 {
            let name = (String(cString: path) as NSString).lastPathComponent
            if !name.isEmpty { return name }
        }
        return "pid \(pid)"
    }

    /// Icona piccola del processo, già ridotta (vedi IconCache).
    @MainActor static func icon(for pid: pid_t) -> NSImage {
        let name = displayName(pid: pid)
        return IconCache.thumbnail("pid:\(pid):\(name)", size: 18) {
            NSRunningApplication(processIdentifier: pid)?.icon ?? NSWorkspace.shared.icon(for: .unixExecutable)
        }
    }
}
