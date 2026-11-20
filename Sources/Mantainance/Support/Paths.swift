// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit

/// Identità dell'app, in un solo posto. Il prefisso protegge i dati di Mantainance stessa:
/// né la pulizia né la disinstallazione li propongono mai.
enum AppIdentity {
    static let name = "Mantainance"
    static let bundlePrefix = "local.mantainance"
    static var bundleID: String { Bundle.main.bundleIdentifier ?? bundlePrefix + ".Mantainance" }
    static var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev"
    }
}

/// Radici dei percorsi su cui lavorano pulizia e disinstallazione.
///
/// Nell'uso normale sono la cartella Inizio e /Library. L'autotest (`--selftest`) imposta
/// `MANTAINANCE_FIXTURE_HOME` su una cartella di prova: allora tutto (Inizio, /Library, il
/// Cestino) vive dentro quella cartella e nessun file vero del Mac viene toccato.
enum Paths {
    static let fixtureRoot: String? = {
        guard let raw = ProcessInfo.processInfo.environment["MANTAINANCE_FIXTURE_HOME"], !raw.isEmpty
        else { return nil }
        return URL(fileURLWithPath: raw).resolvingSymlinksInPath().standardizedFileURL.path
    }()

    static var isFixture: Bool { fixtureRoot != nil }

    /// La cartella Inizio (o quella di prova).
    static var home: String { fixtureRoot.map { $0 + "/Home" } ?? NSHomeDirectory() }

    /// La /Library di sistema (o quella di prova).
    static var systemLibrary: String { fixtureRoot.map { $0 + "/Library" } ?? "/Library" }

    /// La Library condivisa fra gli utenti (o quella di prova).
    static var sharedLibrary: String { fixtureRoot.map { $0 + "/Shared/Library" } ?? "/Users/Shared/Library" }

    /// Le ricevute degli installer (o quelle di prova).
    static var receipts: String { fixtureRoot.map { $0 + "/receipts" } ?? "/private/var/db/receipts" }

    /// Il Cestino dell'utente (o quello di prova).
    static var trash: String { home + "/.Trash" }

    /// Sposta nel Cestino. In prova, sposta nel Cestino della cartella di prova.
    static func trashItem(at url: URL) throws {
        if isFixture {
            let fm = FileManager.default
            try fm.createDirectory(atPath: trash, withIntermediateDirectories: true)
            var dest = URL(fileURLWithPath: trash).appendingPathComponent(url.lastPathComponent)
            var n = 1
            while fm.fileExists(atPath: dest.path) {
                n += 1
                dest = URL(fileURLWithPath: trash).appendingPathComponent("\(url.lastPathComponent) \(n)")
            }
            try fm.moveItem(at: url, to: dest)
        } else {
            try FileManager.default.trashItem(at: url, resultingItemURL: nil)
        }
    }
}
