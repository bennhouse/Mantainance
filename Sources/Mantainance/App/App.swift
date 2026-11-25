// SPDX-License-Identifier: GPL-3.0-or-later
import SwiftUI

struct MantainanceApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var delegate

    init() {
        // Barra laterale stretta alla prima apertura (come Scene). Si scrive solo se manca:
        // appena l'utente la ridimensiona, SwiftUI salva la sua larghezza con la stessa chiave.
        let key = "NSSplitView Subview Frames main, SidebarNavigationSplitView"
        let d = UserDefaults.standard
        if d.persistentDomain(forName: Bundle.main.bundleIdentifier ?? "")?[key] == nil {
            d.set(["0.000000, 0.000000, 210.000000, 600.000000, NO, NO",
                   "211.000000, 0.000000, 769.000000, 600.000000, NO, NO"], forKey: key)
        }
    }

    var body: some SwiftUI.Scene {
        Window(AppIdentity.name, id: "main") {
            ContentView()
                .environmentObject(JunkCleaner.shared)
                .environmentObject(AppUninstaller.shared)
                .environmentObject(AppCatalog.shared)
                // Niente barre di scorrimento: con «Mostra sempre» toglievano spazio e gli elenchi cambiavano larghezza.
                .scrollIndicators(.never)
        }
        .defaultSize(width: 980, height: 660)
        .windowResizability(.contentMinSize)
        .windowToolbarStyle(.unified)
        .commands {
            CommandGroup(replacing: .newItem) {}
            CommandGroup(after: .appInfo) {
                Button("Permissions…") { NotificationCenter.default.post(name: .showWelcome, object: nil) }
            }
            CommandGroup(after: .sidebar) {
                ForEach(Array(Section.allCases.enumerated()), id: \.offset) { i, s in
                    Button(s.title) { UserDefaults.standard.set(s.rawValue, forKey: "section") }
                        .keyboardShortcut(KeyEquivalent(Character("\(i + 1)")), modifiers: .command)
                }
            }
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        // Una sola istanza.
        let own = ProcessInfo.processInfo.processIdentifier
        if let other = NSRunningApplication.runningApplications(withBundleIdentifier: Bundle.main.bundleIdentifier ?? "")
            .first(where: { $0.processIdentifier != own }) {
            other.activate()
            NSApp.terminate(nil)
            return
        }
        NSApp.setActivationPolicy(.regular)
        if let i = args.firstIndex(of: "--snapshot"), i + 1 < args.count {
            let dir = args[i + 1]
            Task { @MainActor in await SelfTest.snapshots(to: dir) }
        }
        // Prove: porta l'app davanti (avviata dal Terminale resterebbe dietro, coperta, e con
        // la finestra coperta le letture sono in pausa).
        if args.contains("--activate") || args.contains("--snapshot-launch") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { NSApp.activate(ignoringOtherApps: true) }
        }
        if let i = args.firstIndex(of: "--snapshot-launch"), i + 1 < args.count {
            let path = args[i + 1]
            Task { @MainActor in await SelfTest.snapshotAtLaunch(to: path) }
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    /// Chiudendo l'app la tastiera torna sempre libera.
    func applicationWillTerminate(_ notification: Notification) {
        CleanLock.shared.forceDeactivate()
    }
}
