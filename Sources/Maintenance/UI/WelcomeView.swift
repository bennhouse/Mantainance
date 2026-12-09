// SPDX-License-Identifier: GPL-3.0-or-later
import ApplicationServices
import Carbon
import SwiftUI

/// Permissions Maintenance uses, requested up front on first launch so macOS doesn't interrupt
/// mid-clean or mid-uninstall.
enum Permissions {
    enum State: Equatable { case granted, denied, notAsked, needsRelaunch }

    static let welcomeKey = "welcomeDone"
    static let desktopAskedKey = "desktopAsked"
    static let finder = "com.apple.finder"

    /// Full Disk Access: granted only in System Settings. Call off main thread.
    static func fullDiskAccess() -> State {
        switch FullDiskAccess.status() {
        case .granted: return .granted
        case .needsRelaunch: return .needsRelaunch
        case .off: return .notAsked
        }
    }

    /// Finder Automation (emptying Trash, moving admin-owned files). Call off main thread.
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

    /// Desktop access for forgotten screenshots.
    static func desktop(ask: Bool) -> State {
        guard ask || UserDefaults.standard.bool(forKey: desktopAskedKey) else { return .notAsked }
        UserDefaults.standard.set(true, forKey: desktopAskedKey)
        let path = NSHomeDirectory() + "/Desktop"
        return (try? FileManager.default.contentsOfDirectory(atPath: path)) != nil ? .granted : .denied
    }

    /// Accessibility for Clean Lock.
    static func requestAccessibility() {
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    static var accessibility: State { AXIsProcessTrusted() ? .granted : .notAsked }

    static func openAutomationSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation") {
            NSWorkspace.shared.open(url)
        }
    }

    static func openFilesSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_FilesAndFolders") {
            NSWorkspace.shared.open(url)
        }
    }
}

/// Runs `work` on a background queue and returns the result.
func offMain<T: Sendable>(_ work: @escaping @Sendable () -> T) async -> T {
    await withCheckedContinuation { c in
        DispatchQueue.global(qos: .userInitiated).async { c.resume(returning: work()) }
    }
}

/// Permissions panel in the Reeder popup style (§14): lives inside `ModalOverlay`.
struct WelcomeView: View {
    let onDone: () -> Void

    @State private var disk: Permissions.State = FullDiskAccess.isGranted ? .granted : .notAsked
    @State private var finder = Permissions.State.notAsked
    @State private var desktop = Permissions.State.notAsked
    @State private var accessibility = Permissions.accessibility
    @ObservedObject private var wifiName = WiFiName.shared
    @State private var asking = false
    @State private var ticks = 0
    private let timer = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                IconButton(symbol: "xmark", size: 26, symbolSize: 11, weight: .bold, label: "Close") {
                    finish()
                }
                Text("Permissions")
                    .font(.system(size: TypeScale.popup, weight: .semibold))
                    .foregroundStyle(Color.strong)
            }

            Text("Monitor needs nothing. Network, Cleaner, Uninstaller and Clean Lock work better with a few permissions: allow them now, so macOS doesn't ask in the middle of a clean.")
                .font(.system(size: TypeScale.body))
                .foregroundStyle(Color.soft)
                .fixedSize(horizontal: false, vertical: true)

            Hairline()

            VStack(spacing: 0) {
                row("internaldrive", "Full Disk Access",
                    "Read app containers and device backups so their junk and leftovers are found. Turn on Maintenance in the list (add it with + if missing).",
                    disk) { FullDiskAccess.openSettings() }
                Hairline()
                row("folder", "Finder",
                    "Empty the Trash and move files that need your administrator password to the Trash.",
                    finder) {
                    Task { asking = true; finder = await offMain { Permissions.automation(ask: true) }; asking = false }
                }
                Hairline()
                row("keyboard", "Accessibility",
                    "Lock the keyboard while you clean the Mac (Clean Lock).",
                    accessibility) { Permissions.requestAccessibility() }
                Hairline()
                row("menubar.dock.rectangle", "Desktop",
                    "Find screenshots you haven't opened in a month.",
                    desktop) {
                    Task { asking = true; desktop = await offMain { Permissions.desktop(ask: true) }; asking = false }
                }
                Hairline()
                row("location", "Location",
                    "Show the Wi-Fi network name in Network: macOS treats it as location data.",
                    wifiName.state) { wifiName.request() }
            }

            Hairline()

            Text("Everything Maintenance removes goes to the Trash. You can reopen this panel from the Maintenance menu.")
                .font(.system(size: TypeScale.small))
                .foregroundStyle(Color.quiet)
                .fixedSize(horizontal: false, vertical: true)

            HStack(spacing: 8) {
                Spacer()
                if allGranted {
                    RaisedButton(title: "Done") { finish() }
                        .keyboardShortcut(.defaultAction)
                } else {
                    QuietButton(title: "Not Now") { finish() }
                        .keyboardShortcut(.cancelAction)
                    RaisedButton(title: "Allow All") { Task { await allowAll() } }
                        .keyboardShortcut(.defaultAction)
                        .disabled(asking)
                }
            }
        }
        .padding(.horizontal, 22)
        .padding(.top, 16)
        .padding(.bottom, 14)
        .onAppear(perform: refresh)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            refresh()
        }
        .onReceive(timer) { _ in
            guard !allGranted, NSApp.isActive else { return }
            refresh()
        }
    }

    private var allGranted: Bool {
        disk == .granted && finder == .granted && desktop == .granted && accessibility == .granted
            && wifiName.state == .granted
    }

    @ViewBuilder
    private func row(_ symbol: String, _ title: String, _ detail: String, _ state: Permissions.State,
                     action: @escaping () -> Void) -> some View {
        HStack(spacing: 12) {
            Image(systemName: symbol)
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(Color.quiet)
                .frame(width: 20)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: TypeScale.body, weight: .medium))
                    .foregroundStyle(Color.strong)
                Text(state == .denied ? "Turned off. Turn it on in System Settings > Privacy & Security."
                     : state == .needsRelaunch ? "On. macOS applies it after Maintenance reopens." : detail)
                    .font(.system(size: TypeScale.small))
                    .foregroundStyle(Color.quiet)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            switch state {
            case .granted:
                CardboardDot(symbol: "checkmark", tone: .teal, size: 18)
                    .accessibilityLabel("Allowed")
            case .needsRelaunch:
                QuietButton(title: "Reopen", size: TypeScale.small) {
                    finish()
                    FullDiskAccess.relaunch()
                }
            case .denied:
                QuietButton(title: "Open Settings", size: TypeScale.small) {
                    if title == "Finder" { Permissions.openAutomationSettings() }
                    else if title == "Location" { WiFiName.openSettings() }
                    else { Permissions.openFilesSettings() }
                }
            case .notAsked:
                QuietButton(
                    title: title == "Full Disk Access" || title == "Accessibility" ? "Open Settings" : "Allow",
                    size: TypeScale.small,
                    action: action
                )
                .disabled(asking)
            }
        }
        .padding(.vertical, 8)
    }

    private func refresh() {
        accessibility = Permissions.accessibility
        guard !asking else { return }
        ticks += 1
        let checkDisk = ticks % 3 == 1
        Task {
            if checkDisk { disk = await offMain { Permissions.fullDiskAccess() } }
            let f = await offMain { Permissions.automation(ask: false) }
            let d = await offMain { Permissions.desktop(ask: false) }
            if finder != .granted || f == .granted { finder = f }
            if desktop != .granted || d == .granted { desktop = d }
        }
    }

    private func allowAll() async {
        asking = true
        if finder != .granted { finder = await offMain { Permissions.automation(ask: true) } }
        if desktop != .granted { desktop = await offMain { Permissions.desktop(ask: true) } }
        if wifiName.state == .notAsked { wifiName.request() }
        asking = false
        if accessibility != .granted { Permissions.requestAccessibility() }
        else if disk != .granted { FullDiskAccess.openSettings() }
    }

    private func finish() {
        UserDefaults.standard.set(true, forKey: Permissions.welcomeKey)
        onDone()
    }
}

extension Notification.Name {
    /// Reopens the permissions panel (Maintenance > Permissions...).
    static let showWelcome = Notification.Name("MaintenanceShowWelcome")
}
