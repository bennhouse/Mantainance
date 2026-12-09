// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint
// Adapted for Maintenance from vorssaint-utils (https://github.com/vorssaint/vorssaint-utils).

import AppKit
import Carbon

/// Le app installate, come le vede il disinstallatore.
enum InstalledApps {
    struct InstalledApp: Identifiable, Hashable {
        let url: URL
        let name: String
        let bundleID: String?
        let version: String?
        let isSystem: Bool
        var id: String { url.path }
    }

    /// App che appartengono al sistema ovunque si trovi il pacchetto vero.
    private static let systemPathPrefixes = ["/System/", "/Library/Apple/"]

    static func isSystemApplication(at url: URL) -> Bool {
        let path = url.resolvingSymlinksInPath().standardizedFileURL.path
        return systemPathPrefixes.contains { path.hasPrefix($0) }
    }

    /// Le app in /Applications e ~/Applications, sottocartelle comprese.
    static func installedApplications(includeSystemApplications: Bool = false) -> [InstalledApp] {
        let fm = FileManager.default
        var roots = [
            URL(fileURLWithPath: "/Applications", isDirectory: true),
            URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Applications", isDirectory: true),
        ]
        if includeSystemApplications {
            roots.append(URL(fileURLWithPath: "/System/Applications", isDirectory: true))
        }
        var seen = Set<String>()
        var apps: [InstalledApp] = []
        for root in roots where fm.fileExists(atPath: root.path) {
            guard let enumerator = fm.enumerator(at: root,
                                                includingPropertiesForKeys: [.isDirectoryKey, .isPackageKey],
                                                options: [.skipsPackageDescendants]) else { continue }
            for case let url as URL in enumerator where url.pathExtension == "app" {
                let isSystem = isSystemApplication(at: url)
                guard includeSystemApplications || !isSystem else { continue }
                guard seen.insert(url.resolvingSymlinksInPath().standardizedFileURL.path).inserted else { continue }
                let info = UninstallerSupport.infoDictionary(of: url)
                apps.append(InstalledApp(url: url,
                                         name: UninstallerSupport.appName(at: url),
                                         bundleID: info?["CFBundleIdentifier"] as? String,
                                         version: info?["CFBundleShortVersionString"] as? String,
                                         isSystem: isSystem))
            }
        }
        return apps.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }
}

/// Esegue AppleScript nel processo dell'app, così il permesso Automazione verso il Finder è
/// attribuito a Maintenance. Da chiamare fuori dal thread principale: si blocca finché il
/// Finder risponde (anche durante la richiesta della password di amministratore).
enum AppleScriptRunner {
    /// Vero se l'app può controllare `bundleID`. Se l'utente non ha ancora scelto, mostra la
    /// richiesta di sistema; se ha negato, risponde falso senza insistere.
    @discardableResult
    static func consentToAutomate(bundleID: String) -> Bool {
        var target = AEAddressDesc()
        let created = bundleID.withCString { ptr in
            AECreateDesc(typeApplicationBundleID, ptr, bundleID.utf8.count, &target)
        }
        guard created == noErr else { return false }
        defer { AEDisposeDesc(&target) }
        return AEDeterminePermissionToAutomateTarget(&target, typeWildCard, typeWildCard, true) == noErr
    }

    @discardableResult
    static func run(_ source: String) -> (ok: Bool, output: String) {
        guard let script = NSAppleScript(source: source) else { return (false, "") }
        var error: NSDictionary?
        let result = script.executeAndReturnError(&error)
        if let error { return (false, (error[NSAppleScript.errorMessage] as? String) ?? "") }
        return (true, result.stringValue ?? "")
    }

    /// Valore da inserire tra virgolette doppie in uno script, sicuro anche con caratteri di controllo.
    static func literal(_ value: String) -> String {
        let escaped = value
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
            .replacingOccurrences(of: "\r", with: "\" & return & \"")
            .replacingOccurrences(of: "\n", with: "\" & linefeed & \"")
            .replacingOccurrences(of: "\0", with: "")
        return "\"\(escaped)\""
    }
}

/// Accesso completo al disco: senza, alcune cartelle (Containers, backup dei dispositivi,
/// a volte il Cestino) non si possono leggere e la scansione le salterebbe in silenzio.
///
/// macOS applica il permesso a un processo solo dal suo avvio: se lo si attiva con l'app aperta,
/// l'app continua a vederlo spento finché non la si riapre. Per accorgersene si prova la lettura
/// anche da un processo nuovo (figlio dell'app, quindi con i suoi permessi): se lì riesce e qui no,
/// il permesso c'è e manca solo la riapertura.
enum FullDiskAccess {
    enum Status: Equatable { case granted, needsRelaunch, off }

    /// File leggibili solo con l'accesso completo; si usa il primo che esiste.
    static var probePaths: [String] { probes }

    private static let probes = [
        NSHomeDirectory() + "/Library/Application Support/com.apple.TCC/TCC.db",
        NSHomeDirectory() + "/Library/Safari/Bookmarks.plist",
        "/Library/Application Support/com.apple.TCC/TCC.db",
    ]

    /// Se questo processo può leggere i file protetti.
    static var isGranted: Bool {
        for path in probes {
            if let handle = FileHandle(forReadingAtPath: path) {
                defer { try? handle.close() }
                if (try? handle.read(upToCount: 1)) != nil { return true }
            }
        }
        return false
    }

    /// Se un processo avviato adesso potrebbe leggerli. Va chiamata fuori dal thread principale.
    static func isGrantedForNewProcesses() -> Bool {
        for path in probes {
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/usr/bin/head")
            p.arguments = ["-c", "1", path]
            p.standardOutput = FileHandle.nullDevice
            p.standardError = FileHandle.nullDevice
            guard (try? p.run()) != nil else { continue }
            p.waitUntilExit()
            if p.terminationStatus == 0 { return true }
        }
        return false
    }

    /// Lo stato completo. Va chiamata fuori dal thread principale.
    static func status() -> Status {
        if isGranted { return .granted }
        return isGrantedForNewProcesses() ? .needsRelaunch : .off
    }

    static func openSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles") {
            NSWorkspace.shared.open(url)
        }
    }

    /// Chiude Maintenance e la riapre appena è uscita (così vale il permesso appena dato).
    @MainActor static func relaunch() {
        let pid = ProcessInfo.processInfo.processIdentifier
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", "while kill -0 \"$1\" 2>/dev/null; do sleep 0.2; done; /usr/bin/open \"$2\"",
                       "_", "\(pid)", Bundle.main.bundlePath]
        try? p.run()
        quitNow()
    }
}

/// Esce subito. `NSApp.terminate` non chiude l'app mentre un foglio è aperto sulla finestra
/// (come la schermata dei permessi), e il processo che deve riaprirla aspetterebbe per sempre;
/// Maintenance non ha nulla da salvare, quindi l'uscita diretta è sicura.
@MainActor func quitNow() {
    CleanLock.shared.forceDeactivate()
    NSApp.windows.forEach { $0.attachedSheet.map { s in s.sheetParent?.endSheet(s) } }
    exit(0)
}
