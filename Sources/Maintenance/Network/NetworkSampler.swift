// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint
// Adapted for Maintenance from vorssaint-utils (https://github.com/vorssaint/vorssaint-utils):
// 64-bit interface counters, interface filtering, local addresses and nettop parsing.

import Darwin
import Foundation
import SystemConfiguration

struct NetworkCounters: Equatable {
    var received: UInt64 = 0
    var sent: UInt64 = 0
    var interfaces: Set<String> = []
}

struct NetworkReading: Equatable {
    var downBytesPerSec: Double?
    var upBytesPerSec: Double?
    /// Byte scambiati da quando Maintenance è aperta.
    var sessionDown: UInt64
    var sessionUp: UInt64
    /// Byte scambiati dall'avvio del Mac sulle interfacce contate.
    var bootDown: UInt64
    var bootUp: UInt64
}

struct NetworkInterfaceInfo: Equatable, Identifiable {
    let bsdName: String
    let displayName: String
    let addresses: [String]
    let isPrimary: Bool
    /// Wi-Fi only: the network joined (nil inside: the name can't be read without Location).
    var wifi: String?? = nil
    var id: String { bsdName }
}

/// Velocità istantanea e totali dai contatori delle interfacce fisiche.
final class NetworkSampler: @unchecked Sendable {
    private var previous: (counters: NetworkCounters, time: TimeInterval)?
    private var sessionDown: UInt64 = 0
    private var sessionUp: UInt64 = 0

    /// Dopo una pausa più lunga di così la lettura precedente diventa solo una nuova base,
    /// invece di produrre un picco fasullo.
    private static let maxGap: TimeInterval = 10

    func sample() -> NetworkReading {
        let now = ProcessInfo.processInfo.systemUptime
        guard let counters = Self.readCounters() else {
            return NetworkReading(sessionDown: sessionDown, sessionUp: sessionUp, bootDown: 0, bootUp: 0)
        }
        defer { previous = (counters, now) }
        var reading = NetworkReading(sessionDown: sessionDown, sessionUp: sessionUp,
                                     bootDown: counters.received, bootUp: counters.sent)
        guard let p = previous, now > p.time, now - p.time <= Self.maxGap,
              p.counters.interfaces == counters.interfaces else { return reading }
        let elapsed = now - p.time
        let down = counters.received >= p.counters.received ? counters.received - p.counters.received : 0
        let up = counters.sent >= p.counters.sent ? counters.sent - p.counters.sent : 0
        sessionDown &+= down
        sessionUp &+= up
        reading.sessionDown = sessionDown
        reading.sessionUp = sessionUp
        reading.downBytesPerSec = Double(down) / elapsed
        reading.upBytesPerSec = Double(up) / elapsed
        return reading
    }

    /// Byte ricevuti/inviati sulle interfacce fisiche, letti dal routing socket (`NET_RT_IFLIST2`),
    /// che dà contatori a 64 bit in `if_data64`; quelli di `getifaddrs` sono a 32 bit e si azzerano.
    static func readCounters() -> NetworkCounters? {
        var mib: [Int32] = [CTL_NET, PF_ROUTE, 0, 0, NET_RT_IFLIST2, 0]
        var length = 0
        guard sysctl(&mib, 6, nil, &length, nil, 0) == 0, length > 0 else { return nil }
        var buffer = [UInt8](repeating: 0, count: length)
        guard sysctl(&mib, 6, &buffer, &length, nil, 0) == 0 else { return nil }

        var perInterface: [String: (received: UInt64, sent: UInt64)] = [:]
        buffer.withUnsafeBytes { raw in
            guard let base = raw.baseAddress else { return }
            var offset = 0
            let headerSize = MemoryLayout<if_msghdr>.size
            while offset + headerSize <= length {
                let header = base.advanced(by: offset).assumingMemoryBound(to: if_msghdr.self).pointee
                let messageLength = Int(header.ifm_msglen)
                guard messageLength > 0, offset + messageLength <= length else { break }
                if Int32(header.ifm_type) == RTM_IFINFO2, offset + MemoryLayout<if_msghdr2>.size <= length {
                    let info = base.advanced(by: offset).assumingMemoryBound(to: if_msghdr2.self).pointee
                    var nameBuffer = [CChar](repeating: 0, count: Int(IFNAMSIZ))
                    if if_indextoname(UInt32(info.ifm_index), &nameBuffer) != nil {
                        perInterface[String(cString: nameBuffer)] = (info.ifm_data.ifi_ibytes, info.ifm_data.ifi_obytes)
                    }
                }
                offset += messageLength
            }
        }
        var result = NetworkCounters()
        result.interfaces = countedInterfaces(Array(perInterface.keys), primaries: primaryInterfaces())
        for name in result.interfaces {
            guard let c = perInterface[name] else { continue }
            result.received &+= c.received
            result.sent &+= c.sent
        }
        return result
    }

    /// Interfacce virtuali o di servizio che non sono la connessione vera.
    static func includeInterface(_ name: String) -> Bool {
        guard !name.isEmpty else { return false }
        let excluded = ["lo", "gif", "stf", "awdl", "llw", "nan", "utun", "bridge",
                        "ap", "anpi", "p2p", "XHC", "vmenet", "tap", "tun", "feth"]
        return !excluded.contains { name.hasPrefix($0) }
    }

    /// Un bridge su cui il sistema instrada tutto (una rete virtuale) è la connessione stessa:
    /// allora si contano le interfacce primarie, per non contare due volte lo stesso traffico.
    static func countedInterfaces(_ names: [String], primaries: [String]) -> Set<String> {
        let available = Set(names)
        let routed = primaries.filter { available.contains($0) }
        guard routed.contains(where: { $0.hasPrefix("bridge") }) else {
            return available.filter(includeInterface)
        }
        return Set(routed.filter { $0.hasPrefix("bridge") || includeInterface($0) })
    }

    private static let store = SCDynamicStoreCreate(nil, "local.maintenance.network-sampler" as CFString, nil, nil)
    private static let primariesLock = NSLock()
    private static var cachedPrimaries: (names: [String], at: TimeInterval)?

    /// Le interfacce su cui il sistema instrada IPv4 e IPv6. Chiederle a configd a ogni lettura
    /// costa una chiamata fra processi: si ricordano per 15 secondi (un cambio di rete azzera le
    /// velocità per una lettura, poi riparte).
    static func primaryInterfaces() -> [String] {
        let now = ProcessInfo.processInfo.systemUptime
        primariesLock.lock()
        if let cached = cachedPrimaries, now - cached.at < 15 {
            primariesLock.unlock()
            return cached.names
        }
        primariesLock.unlock()
        let names = readPrimaryInterfaces()
        primariesLock.lock()
        cachedPrimaries = (names, now)
        primariesLock.unlock()
        return names
    }

    private static func readPrimaryInterfaces() -> [String] {
        guard let store else { return [] }
        return ["State:/Network/Global/IPv4", "State:/Network/Global/IPv6"].compactMap { key in
            (SCDynamicStoreCopyValue(store, key as CFString) as? [String: Any])?["PrimaryInterface"] as? String
        }
    }

    /// Il router dell'interfaccia primaria (IPv4).
    static func router() -> String? {
        guard let store else { return nil }
        return (SCDynamicStoreCopyValue(store, "State:/Network/Global/IPv4" as CFString) as? [String: Any])?["Router"] as? String
    }

    /// I server DNS in uso.
    static func dnsServers() -> [String] {
        guard let store else { return [] }
        return (SCDynamicStoreCopyValue(store, "State:/Network/Global/DNS" as CFString) as? [String: Any])?["ServerAddresses"] as? [String] ?? []
    }

    /// Interfacce attive con i loro indirizzi locali (IPv4 e IPv6 non link-local). Tutto letto
    /// dall'elenco locale delle interfacce: nessuna richiesta lascia il Mac.
    static func interfaces() -> [NetworkInterfaceInfo] {
        var names: [String: String] = [:]
        for interface in SCNetworkInterfaceCopyAll() as? [SCNetworkInterface] ?? [] {
            guard let bsd = SCNetworkInterfaceGetBSDName(interface) as String?,
                  let display = SCNetworkInterfaceGetLocalizedDisplayName(interface) as String? else { continue }
            names[bsd] = display
        }
        let primaries = Set(primaryInterfaces())
        let wifi = WiFiName.networks()
        var first: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&first) == 0 else { return [] }
        defer { freeifaddrs(first) }
        var addresses: [String: [String]] = [:]
        var current = first
        while let entry = current?.pointee {
            defer { current = entry.ifa_next }
            guard let address = entry.ifa_addr else { continue }
            let name = String(cString: entry.ifa_name)
            let family = Int32(address.pointee.sa_family)
            let flags = UInt32(entry.ifa_flags)
            guard family == AF_INET || family == AF_INET6,
                  flags & UInt32(IFF_UP | IFF_RUNNING) == UInt32(IFF_UP | IFF_RUNNING),
                  includeInterface(name) else { continue }
            var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            guard getnameinfo(address, socklen_t(address.pointee.sa_len), &host, socklen_t(host.count),
                              nil, 0, NI_NUMERICHOST) == 0 else { continue }
            let ip = String(cString: host)
            if family == AF_INET6, ip.lowercased().hasPrefix("fe80") { continue }
            addresses[name, default: []].append(ip)
        }
        return addresses.keys.sorted { a, b in
            if primaries.contains(a) != primaries.contains(b) { return primaries.contains(a) }
            return a < b
        }.map { bsd in
            let list = addresses[bsd, default: []].sorted { ($0.contains(":") ? 1 : 0) < ($1.contains(":") ? 1 : 0) }
            return NetworkInterfaceInfo(bsdName: bsd, displayName: names[bsd] ?? bsd, addresses: list,
                                        isPrimary: primaries.contains(bsd), wifi: wifi[bsd])
        }
    }
}

/// Traffico per app da `nettop`. È costoso (un processo esterno a ogni lettura), quindi
/// gira solo mentre la sezione Rete è visibile.
final class NetworkProcessSampler: @unchecked Sendable {
    private struct Sample { let pid: pid_t; let name: String; let bytesIn: Double; let bytesOut: Double }
    private var previous: (perPid: [pid_t: (Double, Double)], time: TimeInterval)?

    /// Una riga per app: byte/s ricevuti e inviati dall'ultima lettura.
    func sample(limit: Int) -> [(pid: pid_t, name: String, down: Double, up: Double)] {
        let now = ProcessInfo.processInfo.systemUptime
        guard let output = Self.runNettop() else { return [] }
        let samples = Self.parseSamples(output)
        var current: [pid_t: (Double, Double)] = [:]
        var names: [pid_t: String] = [:]
        for s in samples {
            let c = current[s.pid] ?? (0, 0)
            current[s.pid] = (c.0 + s.bytesIn, c.1 + s.bytesOut)
            names[s.pid] = s.name
        }
        defer { previous = (current, now) }
        guard let p = previous, now > p.time, now - p.time <= 15 else { return [] }
        let elapsed = now - p.time
        var totals: [pid_t: (down: Double, up: Double, name: String)] = [:]
        for (pid, value) in current {
            guard let before = p.perPid[pid] else { continue }
            let down = max(0, value.0 - before.0) / elapsed
            let up = max(0, value.1 - before.1) / elapsed
            guard down + up > 0 else { continue }
            let owner = ResponsibleProcess.owner(of: pid)
            var t = totals[owner] ?? (0, 0, names[pid] ?? "")
            t.down += down
            t.up += up
            totals[owner] = t
        }
        return totals.sorted { $0.value.down + $0.value.up > $1.value.down + $1.value.up }
            .prefix(limit)
            .map { ($0.key, ResponsibleProcess.displayName(pid: $0.key), $0.value.down, $0.value.up) }
    }

    func reset() { previous = nil }

    /// `nettop -P -L 1 -x -J bytes_in,bytes_out`: una sola istantanea cumulativa per processo, in CSV.
    static func runNettop() -> String? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/nettop")
        process.arguments = ["-P", "-x", "-J", "bytes_in,bytes_out", "-L", "1"]
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        do { try process.run() } catch { return nil }
        // Tempo massimo: nettop non deve mai bloccare la coda del campionamento.
        let deadline = DispatchTime.now() + 4
        let group = DispatchGroup()
        group.enter()
        var data = Data()
        DispatchQueue.global().async {
            data = pipe.fileHandleForReading.readDataToEndOfFile()
            group.leave()
        }
        if group.wait(timeout: deadline) == .timedOut {
            process.terminate()
            return nil
        }
        process.waitUntilExit()
        return String(decoding: data, as: UTF8.self)
    }

    /// Righe come «00:23:26.774111,mDNSResponder.509,2517891,935129,»: ora, processo.pid, byte.
    static func parse(_ output: String) -> [(pid: pid_t, name: String, bytesIn: Double, bytesOut: Double)] {
        parseSamples(output).map { ($0.pid, $0.name, $0.bytesIn, $0.bytesOut) }
    }

    private static func parseSamples(_ output: String) -> [Sample] {
        var result: [Sample] = []
        for line in output.split(separator: "\n") {
            let columns = line.split(separator: ",", omittingEmptySubsequences: false).map(String.init)
            // La prima colonna è l'ora (anch'essa con un punto: non va confusa col processo).
            guard columns.count >= 4,
                  let bytesIn = Double(columns[2]),
                  let bytesOut = Double(columns[3]) else { continue }
            let raw = columns[1]
            guard let dot = raw.lastIndex(of: "."), let pid = pid_t(raw[raw.index(after: dot)...]) else { continue }
            result.append(Sample(pid: pid, name: String(raw[..<dot]), bytesIn: bytesIn, bytesOut: bytesOut))
        }
        return result
    }
}
