// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation

/// Testi delle misure, uguali in tutte le sezioni.
enum Format {
    /// Spazio su disco (base 1000, come il Finder).
    static func size(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }

    /// Memoria (base 1024, come Monitoraggio Attività).
    static func memory(_ bytes: UInt64) -> String {
        ByteCountFormatter.string(fromByteCount: Int64(clamping: bytes), countStyle: .memory)
    }

    static func memory(_ bytes: Double) -> String { memory(UInt64(max(0, bytes))) }

    /// Velocità di trasferimento in byte al secondo.
    static func rate(_ bytesPerSecond: Double?) -> String {
        guard let b = bytesPerSecond, b.isFinite else { return "-" }
        if b < 1000 { return String(format: "%.0f B/s", b) }
        let units = ["KB/s", "MB/s", "GB/s"]
        var value = b / 1000
        var i = 0
        while value >= 1000, i < units.count - 1 { value /= 1000; i += 1 }
        return String(format: value < 10 ? "%.1f %@" : "%.0f %@", value, units[i])
    }

    /// Megabit al secondo (come si indicano le velocità della connessione).
    static func mbps(_ value: Double?) -> String {
        guard let v = value else { return "-" }
        return v < 10 ? String(format: "%.1f", v) : String(format: "%.0f", v)
    }

    static func percent(_ fraction: Double?) -> String {
        guard let f = fraction else { return "-" }
        return String(format: "%.0f%%", f * 100)
    }

    static func duration(_ seconds: TimeInterval?) -> String {
        guard let s = seconds else { return "-" }
        let total = Int(s)
        let days = total / 86_400, hours = total % 86_400 / 3600, minutes = total % 3600 / 60
        if days > 0 { return "\(days)d \(hours)h" }
        if hours > 0 { return "\(hours)h \(minutes)m" }
        return "\(minutes)m"
    }

    /// Il percorso con ~ al posto della cartella Inizio.
    static func path(_ url: URL) -> String {
        (url.path as NSString).abbreviatingWithTildeInPath
    }
}
