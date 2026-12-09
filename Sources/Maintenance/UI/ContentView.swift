// SPDX-License-Identifier: GPL-3.0-or-later
import SwiftUI

/// Maintenance's window in the Reeder style ("Linee guida estetica - Reeder.md"):
/// a 40 pt top bar and fixed sidebar on `window`, with the main section living on a raised `page`
/// sheet (rounded top-left corner, 1 pt edge, soft shadow) and a thin bottom status bar.
struct ContentView: View {
    private var stats: LiveStats { .shared }
    @EnvironmentObject var cleaner: JunkCleaner
    @EnvironmentObject var uninstaller: AppUninstaller
    @EnvironmentObject var catalog: AppCatalog
    @AppStorage("section") private var section: Section = .uninstaller
    @State private var fullScreen = false
    @State private var confirmClean = false
    @State private var confirmUninstall = false
    @State private var accessibilityTrusted = CleanLock.hasAccessibility
    @State private var fullDiskAccess: FullDiskAccess.Status = FullDiskAccess.isGranted ? .granted : .off
    @State private var showWelcome = (!UserDefaults.standard.bool(forKey: Permissions.welcomeKey)
        && !CommandLine.arguments.contains { $0.hasPrefix("--snapshot") })
        || CommandLine.arguments.contains("--show-welcome")
    @FocusState private var sidebarFocused: Bool

    private let sheet = UnevenRoundedRectangle(topLeadingRadius: 10, style: .continuous)
    private var modalOpen: Bool { showWelcome || confirmClean || confirmUninstall }

    var body: some View {
        ZStack {
            VStack(spacing: 0) {
                TopBar(section: section, fullScreen: fullScreen,
                       accessibilityTrusted: accessibilityTrusted,
                       confirmClean: $confirmClean, confirmUninstall: $confirmUninstall)
                    .disabled(modalOpen)
                HStack(spacing: 0) {
                    sidebar
                        .frame(width: Layout.sidebarWidth)
                    contentSheet
                }
            }
            .ignoresSafeArea(.container, edges: .top)
            .background(Color.window)

            if showWelcome {
                ModalOverlay(maxWidth: 500, onDismiss: { dismissWelcome() }) {
                    WelcomeView { dismissWelcome() }
                }
                .transition(.opacity)
            }

            if confirmClean {
                ModalOverlay(maxWidth: 420, onDismiss: { confirmClean = false }) {
                    ConfirmDialog(
                        title: cleanTitle,
                        message: cleanMessage,
                        actionTitle: "Move to Trash",
                        onCancel: { confirmClean = false },
                        onConfirm: {
                            confirmClean = false
                            cleaner.cleanSelected(escalate: true)
                        }
                    )
                }
                .transition(.opacity)
            }

            if confirmUninstall {
                ModalOverlay(maxWidth: 420, onDismiss: { confirmUninstall = false }) {
                    ConfirmDialog(
                        title: "Uninstall \"\(uninstaller.target?.name ?? "")\"?",
                        message: "\(uninstaller.selectedCount) item\(uninstaller.selectedCount == 1 ? "" : "s") (\(Format.size(uninstaller.selectedSize))) will be moved to the Trash. If the app is open it will be quit first.",
                        actionTitle: "Move to Trash",
                        onCancel: { confirmUninstall = false },
                        onConfirm: {
                            confirmUninstall = false
                            uninstaller.removeSelected()
                        }
                    )
                }
                .transition(.opacity)
            }
        }
        .animation(Motion.anim(Motion.standard), value: showWelcome)
        .animation(Motion.anim(Motion.standard), value: confirmClean)
        .animation(Motion.anim(Motion.standard), value: confirmUninstall)
        .background(WindowHook(onWindow: { WindowChrome.configure($0) }, onFullScreen: { fs in
            withAnimation(Motion.anim(Motion.standard)) { fullScreen = fs }
        }))
        .background(WindowVisibilityReader { visible in
            if !CommandLine.arguments.contains("--snapshot") {
                stats.windowVisible = visible
            }
        })
        .frame(minWidth: Layout.sidebarWidth + Layout.detailMinWidth, maxWidth: .infinity,
               minHeight: 560, maxHeight: .infinity)
        .tint(.primary)
        .focusEffectDisabled()
        .onChange(of: section) { _, s in stats.section = s }
        .onAppear {
            stats.section = section
            stats.start()
            refreshDiskAccess()
            if !showWelcome, WiFiName.shared.state == .notAsked { WiFiName.shared.request() }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            refreshDiskAccess()
            accessibilityTrusted = CleanLock.hasAccessibility
        }
        .onReceive(NotificationCenter.default.publisher(for: .showWelcome)) { _ in showWelcome = true }
    }

    private func dismissWelcome() {
        UserDefaults.standard.set(true, forKey: Permissions.welcomeKey)
        showWelcome = false
        refreshDiskAccess()
        accessibilityTrusted = CleanLock.hasAccessibility
    }

    private func refreshDiskAccess() {
        Task { fullDiskAccess = await offMain { FullDiskAccess.status() } }
    }

    // MARK: Content Sheet (§3)

    private var contentSheet: some View {
        VStack(spacing: 0) {
            if section == .cleaner || section == .uninstaller {
                switch fullDiskAccess {
                case .granted: EmptyView()
                case .off:
                    InlineNotice(
                        text: "Without Full Disk Access some folders (app containers, device backups) can't be read and are skipped.",
                        tone: .ochre,
                        buttonTitle: "Open Settings"
                    ) { FullDiskAccess.openSettings() }
                case .needsRelaunch:
                    InlineNotice(
                        text: "Full Disk Access is on. macOS applies it after Maintenance reopens.",
                        tone: .yellow,
                        buttonTitle: "Reopen"
                    ) { FullDiskAccess.relaunch() }
                }
            }
            Group {
                switch section {
                case .monitor: MonitorView()
                case .network: NetworkView()
                case .cleaner: CleanerView()
                case .uninstaller: UninstallerView()
                case .cleanLock: CleanLockView(trusted: $accessibilityTrusted)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            Footer(section: section)
        }
        .background(Color.page)
        .clipShape(sheet)
        .overlay(sheet.strokeBorder(Color.edge, lineWidth: 1))
        .background(sheet.fill(Color.page).shadow(color: Color.shadow, radius: 6, x: -1, y: 1))
    }

    // MARK: Sidebar (§6)

    private var sidebar: some View {
        ScrollView {
            VStack(spacing: 2) {
                ForEach(Section.allCases) { s in
                    SidebarRow(section: s, selected: section == s) {
                        section = s
                        sidebarFocused = true
                    }
                }
            }
            .padding(.horizontal, Layout.sidebarMargin)
            .padding(.top, 4)
            .padding(.bottom, Layout.sidebarMargin)
            .overlayScroller()
        }
        .scrollIndicators(.never)
        .focusable()
        .focusEffectDisabled()
        .focused($sidebarFocused)
        .onKeyPress(.upArrow) { move(-1); return .handled }
        .onKeyPress(.downArrow) { move(1); return .handled }
    }

    private func move(_ step: Int) {
        let all = Section.allCases
        guard let i = all.firstIndex(of: section) else { return }
        section = all[min(max(i + step, 0), all.count - 1)]
    }

    private var cleanTitle: String {
        "Move \(cleaner.selectedCount) item\(cleaner.selectedCount == 1 ? "" : "s") (\(Format.size(cleaner.selectedSize))) to the Trash?"
    }

    private var cleanMessage: String {
        let emptiesTrash = cleaner.items.contains { $0.category == .trash && $0.include }
        return "You can put them back from the Trash."
            + (emptiesTrash ? " The Trash is emptied first: that part can't be undone." : "")
            + " Files owned by the system may ask for your administrator password."
    }
}

// MARK: - Top Bar (§4)

/// 40 pt bar in place of the title bar: traffic lights on the left, section commands on the right
/// (32 pt round icon buttons, 15 pt medium symbols, 4 pt spacing), empty middle drags the window.
private struct TopBar: View {
    let section: Section
    let fullScreen: Bool
    let accessibilityTrusted: Bool
    @Binding var confirmClean: Bool
    @Binding var confirmUninstall: Bool
    private var stats: LiveStats { .shared }
    @EnvironmentObject var cleaner: JunkCleaner
    @EnvironmentObject var uninstaller: AppUninstaller
    @EnvironmentObject var catalog: AppCatalog
    @ObservedObject private var speedTest = SpeedTest.shared

    var body: some View {
        HStack(spacing: 4) {
            DragArea().frame(maxWidth: .infinity, maxHeight: .infinity)
            switch section {
            case .monitor:
                IconButton(
                    symbol: stats.paused ? "play.fill" : "pause.fill",
                    size: 32, symbolSize: 15, weight: .medium,
                    label: stats.paused ? "Resume live readings" : "Pause live readings"
                ) {
                    stats.paused.toggle()
                    if !stats.paused { stats.tick() }
                }
                IconMenu(symbol: "timer", size: 32, symbolSize: 15, weight: .medium,
                         label: "Update every \(Int(stats.interval)) s") {
                    ForEach([1.0, 2.0, 5.0, 10.0], id: \.self) { s in
                        Button {
                            stats.interval = s
                        } label: {
                            HStack {
                                Text("Every \(Int(s)) Second\(s == 1 ? "" : "s")")
                                if stats.interval == s { Image(systemName: "checkmark") }
                            }
                        }
                    }
                }
                IconButton(
                    symbol: "list.bullet.rectangle",
                    size: 32, symbolSize: 15, weight: .medium,
                    label: "Open Activity Monitor"
                ) { openActivityMonitor() }
            case .network:
                WorkIconButton(
                    symbol: "speedometer",
                    isRunning: speedTest.isRunning,
                    size: 32, symbolSize: 15, weight: .medium,
                    idleLabel: "Run Speed Test (⌘T)",
                    runningLabel: "Stop Speed Test (⌘T)",
                    start: { speedTest.start() },
                    stop: { speedTest.cancel() }
                )
                .keyboardShortcut("t")
                IconButton(
                    symbol: "arrow.clockwise",
                    size: 32, symbolSize: 15, weight: .medium,
                    label: "Refresh connection details"
                ) { stats.refreshInterfaces() }
            case .cleaner:
                WorkIconButton(
                    symbol: "magnifyingglass",
                    isRunning: cleaner.phase == .scanning,
                    size: 32, symbolSize: 15, weight: .medium,
                    idleLabel: "Scan for junk (⌘R)",
                    runningLabel: "Stop scan",
                    start: { cleaner.scan(attended: true) },
                    stop: { cleaner.reset() }
                )
                .keyboardShortcut("r")
                .disabled(cleaner.phase == .cleaning)
                IconButton(
                    symbol: "trash",
                    size: 32, symbolSize: 15, weight: .medium,
                    label: "Move selected items to Trash"
                ) { confirmClean = true }
                .disabled(cleaner.phase != .results || cleaner.selectedCount == 0)
            case .uninstaller:
                IconButton(
                    symbol: "folder",
                    size: 32, symbolSize: 15, weight: .medium,
                    label: "Show app in Finder"
                ) {
                    if let t = uninstaller.target { NSWorkspace.shared.activateFileViewerSelecting([t.url]) }
                }
                .disabled(uninstaller.target == nil || uninstaller.phase != .results)
                IconButton(
                    symbol: "trash",
                    size: 32, symbolSize: 15, weight: .medium,
                    label: "Move selected items to Trash"
                ) { confirmUninstall = true }
                .disabled(!uninstaller.canRemoveSelected)
                IconButton(
                    symbol: "arrow.clockwise",
                    size: 32, symbolSize: 15, weight: .medium,
                    label: "Reload list of apps"
                ) { catalog.load() }
            case .cleanLock:
                IconButton(
                    symbol: "lock",
                    size: 32, symbolSize: 15, weight: .medium,
                    label: "Lock keyboard for cleaning (⌘L)"
                ) { CleanLock.shared.activate() }
                .keyboardShortcut("l")
                .disabled(!accessibilityTrusted)
            }
        }
        .padding(.leading, fullScreen ? WindowChrome.fullScreenInset : WindowChrome.lightsWidth)
        .padding(.trailing, 10)
        .frame(height: WindowChrome.barHeight)
        .background(DragArea())
    }

    private func openActivityMonitor() {
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.ActivityMonitor") {
            NSWorkspace.shared.openApplication(at: url, configuration: .init())
        }
    }
}

// MARK: - Sidebar Row

private struct SidebarRow: View {
    let section: Section
    let selected: Bool
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            HStack(alignment: .center, spacing: 10) {
                Image(systemName: section.symbol)
                    .font(.system(size: 14, weight: selected ? .medium : .regular))
                    .foregroundStyle(selected ? Color.strong : Color.soft)
                    .frame(width: 20)
                VStack(alignment: .leading, spacing: 1) {
                    Text(section.title)
                        .font(.system(size: TypeScale.body, weight: selected ? .medium : .regular))
                        .foregroundStyle(selected ? Color.strong : Color.soft)
                        .lineLimit(1)
                    Text(section.subtitle)
                        .font(.system(size: TypeScale.small))
                        .foregroundStyle(Color.quiet)
                        .lineLimit(1)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(selected ? Color.selection : Color.primary.opacity(hover ? 0.05 : 0))
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { h in withAnimation(Motion.hover) { hover = h } }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(section.title)
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
    }
}

// MARK: - Confirmation Dialog (§14)

private struct ConfirmDialog: View {
    let title: String
    let message: String
    let actionTitle: String
    let onCancel: () -> Void
    let onConfirm: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                IconButton(symbol: "xmark", size: 26, symbolSize: 11, weight: .bold, label: "Close", action: onCancel)
                Text(title)
                    .font(.system(size: TypeScale.popup, weight: .semibold))
                    .foregroundStyle(Color.strong)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Text(message)
                .font(.system(size: TypeScale.body))
                .foregroundStyle(Color.soft)
                .fixedSize(horizontal: false, vertical: true)
            Hairline()
            HStack(spacing: 8) {
                Spacer()
                QuietButton(title: "Cancel", action: onCancel)
                    .keyboardShortcut(.cancelAction)
                DestructiveButton(title: actionTitle, action: onConfirm)
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(.horizontal, 22)
        .padding(.top, 16)
        .padding(.bottom, 14)
    }
}

// MARK: - Status Bar

/// Thin status bar at the bottom of the content sheet: section status left, disk and battery right.
struct Footer: View {
    let section: Section

    var body: some View {
        VStack(spacing: 0) {
            Hairline()
            HStack(alignment: .center, spacing: 14) {
                FooterStatus(section: section)
                    .layoutPriority(-1)
                Spacer(minLength: 8)
                FooterVitals()
            }
            .padding(.horizontal, 14)
            .frame(height: Layout.statusBarHeight)
        }
        .background(Color.page)
    }
}

private struct FooterVitals: View {
    private var stats: LiveStats { .shared }

    var body: some View {
        HStack(spacing: 12) {
            if let d = stats.disk {
                FooterStat(
                    symbol: "internaldrive",
                    value: "\(Format.size(d.available)) free",
                    help: "\(d.name): \(Format.size(d.used)) used of \(Format.size(d.total))",
                    alertTone: d.usedFraction >= 0.9 ? .ochre : nil
                )
            }
            if let b = stats.battery {
                FooterStat(
                    symbol: batterySymbol(b),
                    value: "\(b.percent)%",
                    help: b.charging ? "Charging" : (b.onAC ? "On power adapter" : "On battery"),
                    alertTone: b.percent <= 20 && !b.onAC ? .red : nil
                )
                if let capacity = b.health?.maximumCapacity {
                    FooterStat(
                        symbol: "heart",
                        value: "\(Int((capacity * 100).rounded()))%",
                        help: "Battery health: maximum capacity compared with when it was new",
                        alertTone: capacity < 0.8 ? .ochre : nil
                    )
                }
                if let cycles = b.health?.cycles {
                    FooterStat(
                        symbol: "arrow.triangle.2.circlepath",
                        value: "\(cycles) cycles",
                        help: b.health?.designCycles.map { "Charge cycles (designed for \($0))" } ?? "Charge cycles"
                    )
                }
            }
        }
    }

    private func batterySymbol(_ b: BatteryReading) -> String {
        if b.charging { return "battery.100.bolt" }
        switch b.percent {
        case ..<13: return "battery.0"
        case ..<38: return "battery.25"
        case ..<63: return "battery.50"
        case ..<88: return "battery.75"
        default: return "battery.100"
        }
    }
}

private struct FooterStatus: View {
    let section: Section
    @EnvironmentObject var cleaner: JunkCleaner
    @EnvironmentObject var uninstaller: AppUninstaller
    @EnvironmentObject var catalog: AppCatalog
    @ObservedObject private var speedTest = SpeedTest.shared
    private var stats: LiveStats { .shared }

    var body: some View {
        let status = self.status
        Text(status)
            .font(.system(size: TypeScale.small))
            .foregroundStyle(Color.quiet)
            .monospacedDigit()
            .lineLimit(1)
            .truncationMode(.tail)
            .help(status)
    }

    private var status: String {
        switch section {
        case .monitor:
            if stats.paused { return "Paused" }
            let up = Format.duration(stats.uptime)
            return "\(stats.processCount) processes - up \(up)"
                + (stats.system.thermal == .nominal ? "" : " - thermal \(thermalText)")
        case .network:
            if speedTest.isRunning { return "Speed test running..." }
            if let d = speedTest.downloadMbps, let u = speedTest.uploadMbps {
                let lat = speedTest.latencyMs.map { String(format: " - %.0f ms", $0) } ?? ""
                return "Last test ↓ \(Format.mbps(d)) ↑ \(Format.mbps(u)) Mbps\(lat)"
            }
            let primary = stats.interfaces.first { $0.isPrimary }
            return primary.map { "Connected via \($0.displayName)" } ?? "Not connected"
        case .cleaner:
            switch cleaner.phase {
            case .idle: return "Ready to scan"
            case .scanning: return "Scanning..."
            case .results: return "\(cleaner.selectedCount) of \(cleaner.items.count) selected - \(Format.size(cleaner.selectedSize))"
            case .cleaning: return "Cleaning..."
            case let .done(freed, failed): return "Freed \(Format.size(freed))" + (failed > 0 ? " - \(failed) left in place" : "")
            }
        case .uninstaller:
            let apps = catalog.summary
            switch uninstaller.phase {
            case .empty:
                guard let r = uninstaller.lastRemoval else { return apps }
                return apps + " - \(r.name) removed, freed \(Format.size(r.freed))" + (r.failed.isEmpty ? "" : ", \(r.failed.count) left in place")
            case .scanning: return apps + " - scanning \(uninstaller.target?.name ?? "")..."
            case .results: return apps + " - \(uninstaller.selectedCount) of \(uninstaller.items.count) selected (\(Format.size(uninstaller.selectedSize)))"
            case .removing: return apps + " - removing..."
            case let .done(freed, failed): return apps + " - freed \(Format.size(freed))" + (failed.isEmpty ? "" : ", \(failed.count) left in place")
            }
        case .cleanLock:
            return CleanLock.hasAccessibility ? "Unlock: Escape 5 times, or click Unlock" : "Needs Accessibility permission"
        }
    }

    private var thermalText: String {
        switch stats.system.thermal {
        case .fair: return "fair"
        case .serious: return "serious"
        case .critical: return "critical"
        default: return "nominal"
        }
    }
}

private struct FooterStat: View {
    let symbol: String
    let value: String
    let help: String
    var alertTone: Cardboard? = nil

    var body: some View {
        Group {
            if let tone = alertTone {
                CardboardPill(text: value, tone: tone, symbol: symbol)
            } else {
                HStack(spacing: 4) {
                    Image(systemName: symbol)
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(Color.quiet)
                    Text(value)
                        .font(.system(size: TypeScale.small))
                        .foregroundStyle(Color.quiet)
                        .monospacedDigit()
                        .lineLimit(1)
                        .fixedSize()
                }
            }
        }
        .help(help)
    }
}
