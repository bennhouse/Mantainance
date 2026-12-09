// SPDX-License-Identifier: GPL-3.0-or-later
import SwiftUI

struct MaintenanceApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var delegate

    var body: some SwiftUI.Scene {
        Window(AppIdentity.name, id: "main") {
            ContentView()
                .environmentObject(JunkCleaner.shared)
                .environmentObject(AppUninstaller.shared)
                .environmentObject(AppCatalog.shared)
                .tint(.primary)
                .focusEffectDisabled()
        }
        .defaultSize(width: 980, height: 660)
        .windowResizability(.contentMinSize)
        .windowStyle(.hiddenTitleBar)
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
        // Single instance.
        let own = ProcessInfo.processInfo.processIdentifier
        if let other = NSRunningApplication.runningApplications(withBundleIdentifier: Bundle.main.bundleIdentifier ?? "")
            .first(where: { $0.processIdentifier != own }) {
            other.activate()
            NSApp.terminate(nil)
            return
        }
        NSApp.setActivationPolicy(.regular)
        ClickAway.install()
        if let i = args.firstIndex(of: "--snapshot"), i + 1 < args.count {
            let dir = args[i + 1]
            Task { @MainActor in await SelfTest.snapshots(to: dir) }
        }
        if args.contains("--activate") || args.contains("--snapshot-launch") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { NSApp.activate(ignoringOtherApps: true) }
        }
        if let i = args.firstIndex(of: "--snapshot-launch"), i + 1 < args.count {
            let path = args[i + 1]
            Task { @MainActor in await SelfTest.snapshotAtLaunch(to: path) }
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        MainActor.assumeIsolated {
            let cleaning = JunkCleaner.shared.phase == .cleaning
            let removing = AppUninstaller.shared.isRemoving
            guard cleaning || removing else { return .terminateNow }
            let alert = NSAlert()
            alert.alertStyle = .warning
            alert.messageText = cleaning ? "Maintenance is still cleaning files" : "Maintenance is still uninstalling an app"
            alert.informativeText = "Quitting now may leave some items only partially moved to the Trash."
            alert.addButton(withTitle: "Wait")
            alert.addButton(withTitle: "Quit Anyway")
            if alert.runModal() == .alertSecondButtonReturn {
                return .terminateNow
            }
            if !NSApp.windows.contains(where: \.isVisible) {
                NSApp.windows.first(where: { $0.canBecomeMain })?.makeKeyAndOrderFront(nil)
            }
            return .terminateCancel
        }
    }

    /// Quitting the app always releases the keyboard lock.
    func applicationWillTerminate(_ notification: Notification) {
        CleanLock.shared.forceDeactivate()
    }
}
