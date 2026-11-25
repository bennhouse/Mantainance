// SPDX-License-Identifier: GPL-3.0-or-later
import ApplicationServices
import Carbon
import SwiftUI

/// Permessi che servono a Mantainance, chiesti tutti insieme al primo avvio (come in Scene),
/// così macOS non li chiede a metà di una pulizia o di una disinstallazione.
enum Permissions {
    enum State: Equatable { case granted, denied, notAsked, needsRelaunch }

    static let welcomeKey = "welcomeDone"
    static let desktopAskedKey = "desktopAsked"
    static let finder = "com.apple.finder"

    /// Accesso completo al disco: si concede solo dalle Impostazioni di Sistema.
    /// Va chiamata fuori dal thread principale.
    static func fullDiskAccess() -> State {
        switch FullDiskAccess.status() {
        case .granted: return .granted
        case .needsRelaunch: return .needsRelaunch
        case .off: return .notAsked
        }
    }

    /// Controllo del Finder (svuotare il Cestino, spostare file che chiedono la password).
    /// Con `ask` macOS mostra la richiesta se serve: blocca finché l'utente risponde, quindi
    /// va chiamata fuori dal thread principale.
    static func automation(ask: Bool) -> State {
        var target = AEAddressDesc()
        let bytes = Array(finder.utf8)
        guard AECreateDesc(typeApplicationBundleID, bytes, bytes.count, &target) == noErr else { return .notAsked }
        defer { AEDisposeDesc(&target) }
        switch AEDeterminePermissionToAutomateTarget(&target, typeWildCard, typeWildCard, ask) {
        case noErr: return .granted
        case OSStatus(errAEEventNotPermitted): return .denied
        default: return .notAsked
        }
    }

    /// Scrivania, dove macOS salva le istantanee: la pulizia cerca lì quelle dimenticate.
    /// La prima lettura fa comparire la richiesta di macOS.
    static func desktop(ask: Bool) -> State {
        guard ask || UserDefaults.standard.bool(forKey: desktopAskedKey) else { return .notAsked }
        UserDefaults.standard.set(true, forKey: desktopAskedKey)
        let path = NSHomeDirectory() + "/Desktop"
        return (try? FileManager.default.contentsOfDirectory(atPath: path)) != nil ? .granted : .denied
    }

    /// Accessibilità, per Clean Lock: mostra la richiesta di sistema e apre le Impostazioni.
    static func requestAccessibility() {
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
    }

    static var accessibility: State { AXIsProcessTrusted() ? .granted : .notAsked }

    static func openAutomationSettings() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation")!)
    }

    static func openFilesSettings() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_FilesAndFolders")!)
    }
}

/// Esegue `work` su una coda in sottofondo e ne restituisce il risultato.
func offMain<T: Sendable>(_ work: @escaping @Sendable () -> T) async -> T {
    await withCheckedContinuation { c in
        DispatchQueue.global(qos: .userInitiated).async { c.resume(returning: work()) }
    }
}

/// Schermata di benvenuto con l'elenco dei permessi e un pulsante per chiederli tutti.
struct WelcomeView: View {
    let onDone: () -> Void

    @State private var disk: Permissions.State = FullDiskAccess.isGranted ? .granted : .notAsked
    @State private var finder = Permissions.State.notAsked
    @State private var desktop = Permissions.State.notAsked
    @State private var accessibility = Permissions.accessibility
    @ObservedObject private var wifiName = WiFiName.shared
    @State private var asking = false
    private let timer = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 48, height: 48)
                VStack(alignment: .leading, spacing: 3) {
                    Text("Welcome to Mantainance").font(.title3.weight(.semibold))
                    Text("Monitor needs nothing. Network, Cleaner, Uninstaller and Clean Lock work better with a few permissions: allow them now, so macOS doesn't ask in the middle of a clean.")
                        .font(.callout).tone(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            VStack(spacing: 0) {
                row("internaldrive", "Full Disk Access",
                    "Read app containers and device backups, so their junk and leftovers are found too. Turn on Mantainance in the list (add it with + if it's missing).",
                    disk) { FullDiskAccess.openSettings() }
                Divider()
                row("folder", "Finder",
                    "Empty the Trash, and move files that need your administrator password to the Trash.",
                    finder) {
                    Task { asking = true; finder = await offMain { Permissions.automation(ask: true) }; asking = false }
                }
                Divider()
                row("keyboard", "Accessibility",
                    "Lock the keyboard while you clean the Mac (Clean Lock).",
                    accessibility) { Permissions.requestAccessibility() }
                Divider()
                row("menubar.dock.rectangle", "Desktop",
                    "Find screenshots you haven't opened in a month.",
                    desktop) {
                    Task { asking = true; desktop = await offMain { Permissions.desktop(ask: true) }; asking = false }
                }
                Divider()
                row("location", "Location",
                    "Show the name of the Wi-Fi network in Network: macOS treats it as location data.",
                    wifiName.state) { wifiName.request() }
            }
            .padding(.horizontal, 12)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(.quaternary.opacity(0.5)))

            Text("Everything Mantainance removes goes to the Trash. You can open this window again from the Mantainance menu.")
                .font(.caption).tone(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            HStack {
                Spacer()
                Button(allGranted ? "Done" : "Not Now") { finish() }
                    .keyboardShortcut(allGranted ? .defaultAction : .cancelAction)
                if !allGranted {
                    Button("Allow All") { Task { await allowAll() } }
                        .keyboardShortcut(.defaultAction)
                        .disabled(asking)
                }
            }
        }
        .padding(18)
        .frame(width: 480)
        .onAppear(perform: refresh)
        .onReceive(timer) { _ in refresh() }
    }

    private var allGranted: Bool {
        disk == .granted && finder == .granted && desktop == .granted && accessibility == .granted
            && wifiName.state == .granted
    }

    @ViewBuilder
    private func row(_ symbol: String, _ title: String, _ detail: String, _ state: Permissions.State,
                     action: @escaping () -> Void) -> some View {
        HStack(spacing: 12) {
            Image(systemName: symbol).font(.system(size: 15)).frame(width: 22).tone(.secondary)
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                Text(state == .denied ? "Turned off. Turn it on in System Settings › Privacy & Security."
                     : state == .needsRelaunch ? "On. macOS applies it after Mantainance reopens." : detail)
                    .font(.caption).tone(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
            switch state {
            case .granted:
                Image(systemName: "checkmark.circle.fill").foregroundStyle(Color.green.opacity(0.8)).font(.system(size: 16))
            case .needsRelaunch:
                Button("Reopen") { finish(); FullDiskAccess.relaunch() }.controlSize(.small)
            case .denied:
                Button("Open Settings") {
                    if title == "Finder" { Permissions.openAutomationSettings() }
                    else if title == "Location" { WiFiName.openSettings() }
                    else { Permissions.openFilesSettings() }
                }
                .controlSize(.small)
            case .notAsked:
                Button(title == "Full Disk Access" || title == "Accessibility" ? "Open Settings" : "Allow", action: action)
                    .controlSize(.small).disabled(asking)
            }
        }
        .padding(.vertical, 6)
    }

    @State private var ticks = 0

    private func refresh() {
        accessibility = Permissions.accessibility
        guard !asking else { return }
        ticks += 1
        // L'accesso al disco si prova con un processo a parte: ogni 3 secondi basta.
        let checkDisk = ticks % 3 == 1
        Task {
            if checkDisk { disk = await offMain { Permissions.fullDiskAccess() } }
            let f = await offMain { Permissions.automation(ask: false) }
            let d = await offMain { Permissions.desktop(ask: false) }
            // Una risposta già vista non torna indietro a «da chiedere» (il Finder chiuso non risponde).
            if finder != .granted || f == .granted { finder = f }
            if desktop != .granted || d == .granted { desktop = d }
        }
    }

    /// Chiede tutto in fila: le richieste di macOS compaiono una dopo l'altra. L'accesso al disco
    /// per ultimo, perché porta nelle Impostazioni di Sistema e la finestra passa dietro.
    private func allowAll() async {
        asking = true
        if finder != .granted { finder = await offMain { Permissions.automation(ask: true) } }
        if desktop != .granted { desktop = await offMain { Permissions.desktop(ask: true) } }
        if wifiName.state == .notAsked { wifiName.request() }
        asking = false
        // Le Impostazioni di Sistema per ultime: la finestra passa dietro.
        if accessibility != .granted { Permissions.requestAccessibility() }
        else if disk != .granted { FullDiskAccess.openSettings() }
    }

    private func finish() {
        UserDefaults.standard.set(true, forKey: Permissions.welcomeKey)
        onDone()
    }
}

extension Notification.Name {
    /// Riapre la schermata dei permessi (menu Mantainance › Permissions…).
    static let showWelcome = Notification.Name("MantainanceShowWelcome")
}
