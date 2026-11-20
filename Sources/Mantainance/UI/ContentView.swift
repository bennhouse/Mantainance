// SPDX-License-Identifier: GPL-3.0-or-later
import SwiftUI

struct ContentView: View {
    private var stats: LiveStats { .shared }
    @EnvironmentObject var cleaner: JunkCleaner
    @EnvironmentObject var uninstaller: AppUninstaller
    @EnvironmentObject var catalog: AppCatalog
    @ObservedObject private var speedTest = SpeedTest.shared
    @AppStorage("section") private var section: Section = .monitor
    @State private var columns: NavigationSplitViewVisibility = .all
    @State private var confirmClean = false
    @State private var confirmUninstall = false
    @State private var fullDiskAccess: FullDiskAccess.Status = FullDiskAccess.isGranted ? .granted : .off
    // Al primo avvio, salvo nelle prove da riga di comando (che fotografano la finestra).
    @State private var showWelcome = (!UserDefaults.standard.bool(forKey: Permissions.welcomeKey)
        && !CommandLine.arguments.contains { $0.hasPrefix("--snapshot") })
        || CommandLine.arguments.contains("--show-welcome")
    @FocusState private var sidebarFocused: Bool

    var body: some View {
        NavigationSplitView(columnVisibility: $columns) {
            sidebar
                .navigationSplitViewColumnWidth(min: 190, ideal: 210, max: 300)
                .toolbar(removing: .sidebarToggle)
        } detail: {
            Group {
                switch section {
                case .monitor: MonitorView()
                case .network: NetworkView()
                case .cleaner: CleanerView()
                case .uninstaller: UninstallerView()
                case .cleanLock: CleanLockView()
                }
            }
            // Misura ideale fissa: un elenco lungo (le app nel Disinstallatore) chiede come ideale
            // tutta la sua altezza, e al primo disegno la colonna lo seguiva uscendo dalla finestra
            // sopra e sotto. Così la colonna prende sempre l'altezza della finestra e l'elenco scorre.
            .frame(minWidth: 0, idealWidth: 760, maxWidth: .infinity,
                   minHeight: 0, idealHeight: 500, maxHeight: .infinity)
            // Barra in basso solo sotto la colonna di destra: la barra laterale arriva fino in fondo.
            .safeAreaInset(edge: .bottom, spacing: 0) { Footer(section: section) }
            .safeAreaInset(edge: .top, spacing: 0) {
                if section == .cleaner || section == .uninstaller {
                    switch fullDiskAccess {
                    case .granted: EmptyView()
                    case .off:
                        Banner(text: "Without Full Disk Access some folders (app containers, device backups) can't be read and are skipped.",
                               buttonTitle: "Open Settings") { FullDiskAccess.openSettings() }
                    case .needsRelaunch:
                        Banner(text: "Full Disk Access is on. macOS applies it after Mantainance reopens.",
                               buttonTitle: "Reopen") { FullDiskAccess.relaunch() }
                    }
                }
            }
            .navigationSplitViewColumnWidth(min: Layout.detailMinWidth, ideal: 760)
            .navigationTitle("")
            .toolbar { toolbar }
            .background(WindowVisibilityReader { visible in stats.windowVisible = visible })
        }
        .onChange(of: columns) { _, v in if v != .all { columns = .all } }
        // Misura minima fissa: con minimo e massimo indicati la cornice ignora la misura dei
        // contenuti, così un elenco lungo non allunga la finestra oltre lo schermo.
        .frame(minWidth: 210 + Layout.detailMinWidth, maxWidth: .infinity, minHeight: 560, maxHeight: .infinity)
        .tone(.primary)
        .onChange(of: section) { _, s in stats.section = s }
        .onAppear {
            stats.section = section
            stats.start()
            refreshDiskAccess()
        }
        // Al ritorno da Impostazioni di Sistema l'accesso al disco può essere cambiato.
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            refreshDiskAccess()
        }
        .sheet(isPresented: $showWelcome) {
            WelcomeView { showWelcome = false; refreshDiskAccess() }
        }
        .onReceive(NotificationCenter.default.publisher(for: .showWelcome)) { _ in showWelcome = true }
        .confirmationDialog(cleanTitle, isPresented: $confirmClean) {
            Button("Move to Trash", role: .destructive) { cleaner.cleanSelected(escalate: true) }
        } message: {
            Text(cleanMessage)
        }
        .confirmationDialog("Uninstall «\(uninstaller.target?.name ?? "")»?", isPresented: $confirmUninstall) {
            Button("Move to Trash", role: .destructive) { uninstaller.removeSelected() }
        } message: {
            Text("\(uninstaller.selectedCount) item\(uninstaller.selectedCount == 1 ? "" : "s") (\(Format.size(uninstaller.selectedSize))) will be moved to the Trash. If the app is open it will be quit first.")
        }
    }

    private func refreshDiskAccess() {
        Task { fullDiskAccess = await offMain { FullDiskAccess.status() } }
    }

    // MARK: Barra laterale

    private var sidebar: some View {
        ScrollView {
            VStack(spacing: 2) {
                ForEach(Section.allCases) { s in
                    SidebarRow(section: s)
                        .padding(.horizontal, 8).padding(.vertical, 4)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        // Selezione: fondo grigio tenue al posto del blu di sistema (come Scene).
                        .background(RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .fill(Color.primary.opacity(section == s ? 0.11 : 0)))
                        .contentShape(Rectangle())
                        .onTapGesture { section = s; sidebarFocused = true }
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(s.title)
                        .accessibilityAddTraits(section == s ? [.isButton, .isSelected] : .isButton)
                        .accessibilityAction { section = s }
                }
            }
            .padding(.horizontal, 10).padding(.vertical, 6)
        }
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

    // MARK: Barra degli strumenti

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .navigation) {
            HStack(spacing: 10) {
                Image(systemName: section.symbol).font(.system(size: 17)).frame(width: 22)
                Text(section.title).font(.system(size: 17, weight: .bold))
            }
            .padding(.leading, 6)
        }
        ToolbarItemGroup(placement: .primaryAction) {
            switch section {
            case .monitor:
                Button { stats.paused.toggle(); if !stats.paused { stats.tick() } } label: {
                    Label(stats.paused ? "Resume" : "Pause", systemImage: stats.paused ? "play.fill" : "pause.fill").toolbarIcon()
                }
                .help(stats.paused ? "Resume live readings" : "Pause live readings")
                Button { intervalMenu() } label: {
                    Label("Update Interval", systemImage: "timer").toolbarIcon()
                }
                .help("Update every \(Int(stats.interval)) s")
                Button { openActivityMonitor() } label: {
                    Label("Activity Monitor", systemImage: "list.bullet.rectangle").toolbarIcon()
                }
                .help("Open Activity Monitor")
            case .network:
                Button { speedTest.isRunning ? speedTest.cancel() : speedTest.start() } label: {
                    Label(speedTest.isRunning ? "Stop Test" : "Run Speed Test",
                          systemImage: speedTest.isRunning ? "stop.fill" : "speedometer").toolbarIcon()
                }
                .keyboardShortcut("t")
                .help(speedTest.isRunning ? "Stop the speed test" : "Run a speed test (⌘T)")
                Button { stats.refreshInterfaces() } label: {
                    Label("Refresh", systemImage: "arrow.clockwise").toolbarIcon()
                }
                .help("Refresh the connection details")
            case .cleaner:
                Button { cleaner.scan(attended: true) } label: {
                    Label("Scan", systemImage: "magnifyingglass").toolbarIcon()
                }
                .keyboardShortcut("r")
                .disabled(cleaner.phase == .scanning || cleaner.phase == .cleaning)
                .help("Scan for junk (⌘R)")
                Button(role: .destructive) { confirmClean = true } label: {
                    Label("Clean", systemImage: "trash").toolbarIcon()
                }
                .disabled(cleaner.phase != .results || cleaner.selectedCount == 0)
                .help("Move the selected items to the Trash")
            case .uninstaller:
                Button { if let t = uninstaller.target { NSWorkspace.shared.activateFileViewerSelecting([t.url]) } } label: {
                    Label("Show in Finder", systemImage: "folder").toolbarIcon()
                }
                .disabled(uninstaller.target == nil || uninstaller.phase != .results)
                .help("Show the app in Finder")
                Button(role: .destructive) { confirmUninstall = true } label: {
                    Label("Uninstall", systemImage: "trash").toolbarIcon()
                }
                .disabled(!uninstaller.canRemoveSelected)
                .help("Move the selected items to the Trash")
                Button { catalog.load() } label: {
                    Label("Refresh", systemImage: "arrow.clockwise").toolbarIcon()
                }
                .help("Reload the list of apps")
            case .cleanLock:
                Button { CleanLock.shared.activate() } label: {
                    Label("Lock Keyboard", systemImage: "lock").toolbarIcon()
                }
                .help("Lock the keyboard for cleaning (⌘L)")
            }
        }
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

    private func intervalMenu() {
        popUpToolbarMenu([1.0, 2.0, 5.0, 10.0].map { s in
            MenuAction("Every \(Int(s)) Second\(s == 1 ? "" : "s")", state: stats.interval == s) { stats.interval = s }.item
        })
    }

    private func openActivityMonitor() {
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.ActivityMonitor") {
            NSWorkspace.shared.openApplication(at: url, configuration: .init())
        }
    }
}

struct SidebarRow: View {
    let section: Section
    var body: some View {
        HStack(alignment: .center, spacing: 9) {
            Image(systemName: section.symbol)
                .font(.system(size: 15, weight: .medium))
                .frame(width: 22)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(section.title).font(.headline).lineLimit(1)
                    Spacer(minLength: 4)
                    SectionBadge(section: section)
                }
                Text(section.subtitle).font(.caption).tone(.secondary).lineLimit(1)
            }
        }
        .padding(.vertical, 3)
    }
}

/// Piccolo valore accanto a ogni sezione: lo stato a colpo d'occhio. Vista a sé, così a ogni
/// lettura si ridisegna solo questa etichetta e non la barra laterale intera.
private struct SectionBadge: View {
    let section: Section
    @EnvironmentObject var cleaner: JunkCleaner
    @EnvironmentObject var catalog: AppCatalog
    @ObservedObject private var speedTest = SpeedTest.shared
    private var stats: LiveStats { .shared }

    var body: some View {
        if let text {
            Text(text).font(.caption2).monospacedDigit().tone(.secondary)
                .padding(.horizontal, 5).padding(.vertical, 1)
                .background(Capsule().fill(Color.primary.opacity(0.07)))
                .lineLimit(1).fixedSize()
        }
    }

    private var text: String? {
        switch section {
        case .monitor: return stats.cpu.map { Format.percent($0) }
        case .network: return speedTest.isRunning ? "Testing" : stats.network.downBytesPerSec.map { "↓ " + Format.rate($0) }
        case .cleaner:
            switch cleaner.phase {
            case .results where !cleaner.items.isEmpty: return Format.size(cleaner.selectedSize)
            case .scanning: return "Scanning"
            default: return nil
            }
        case .uninstaller: return catalog.entries.isEmpty ? nil : "\(catalog.entries.count) apps"
        case .cleanLock: return nil
        }
    }
}

// MARK: - Barra in basso

/// A sinistra lo stato della sezione aperta; a destra lo spazio libero e la batteria (carica,
/// salute e cicli). Le due metà sono viste separate: la destra cambia ogni 30 secondi al più.
struct Footer: View {
    let section: Section

    var body: some View {
        VStack(spacing: 0) {
            Divider()
            HStack(alignment: .center, spacing: 14) {
                FooterStatus(section: section)
                    .layoutPriority(-1)
                Spacer(minLength: 8)
                FooterVitals()
            }
            .padding(.horizontal, 12)
            .frame(height: Layout.footerHeight - 1)
        }
        .background(Color(nsColor: .windowBackgroundColor))
    }
}

private struct FooterVitals: View {
    private var stats: LiveStats { .shared }

    var body: some View {
        HStack(spacing: 14) {
            if let d = stats.disk {
                FooterStat(symbol: "internaldrive", value: "\(Format.size(d.available)) free",
                           help: "\(d.name): \(Format.size(d.used)) used of \(Format.size(d.total))",
                           tint: d.usedFraction >= 0.9 ? Palette.amber : nil)
            }
            if let b = stats.battery {
                FooterStat(symbol: batterySymbol(b), value: "\(b.percent)%",
                           help: b.charging ? "Charging" : (b.onAC ? "On power adapter" : "On battery"),
                           tint: b.percent <= 20 && !b.onAC ? Palette.rose : nil)
                if let capacity = b.health?.maximumCapacity {
                    FooterStat(symbol: "heart", value: "\(Int((capacity * 100).rounded()))%",
                               help: "Battery health: maximum capacity compared with when it was new",
                               tint: capacity < 0.8 ? Palette.amber : nil)
                }
                if let cycles = b.health?.cycles {
                    FooterStat(symbol: "arrow.triangle.2.circlepath", value: "\(cycles) cycles",
                               help: b.health?.designCycles.map { "Charge cycles (designed for \($0))" } ?? "Charge cycles")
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
        Text(status).font(.callout).tone(.secondary).lineLimit(1).truncationMode(.tail)
            .help(status)
    }

    private var status: String {
        switch section {
        case .monitor:
            if stats.paused { return "Paused" }
            let up = Format.duration(stats.uptime)
            return "\(stats.processCount) processes · up \(up)"
                + (stats.system.thermal == .nominal ? "" : " · thermal \(thermalText)")
        case .network:
            if speedTest.isRunning { return "Speed test running…" }
            if let d = speedTest.downloadMbps, let u = speedTest.uploadMbps {
                return "Last test ↓ \(Format.mbps(d)) ↑ \(Format.mbps(u)) Mbps · \(speedTest.latencyMs.map { String(format: "%.0f ms", $0) } ?? "")"
            }
            let primary = stats.interfaces.first { $0.isPrimary }
            return primary.map { "Connected via \($0.displayName)" } ?? "Not connected"
        case .cleaner:
            switch cleaner.phase {
            case .idle: return "Ready to scan"
            case .scanning: return "Scanning…"
            case .results: return "\(cleaner.selectedCount) of \(cleaner.items.count) selected · \(Format.size(cleaner.selectedSize))"
            case .cleaning: return "Cleaning…"
            case let .done(freed, failed): return "Freed \(Format.size(freed))" + (failed > 0 ? " · \(failed) left in place" : "")
            }
        case .uninstaller:
            // Sempre il numero delle app e il loro peso totale; poi lo stato dell'app scelta.
            let apps = catalog.summary
            switch uninstaller.phase {
            case .empty: return apps
            case .scanning: return apps + " · scanning \(uninstaller.target?.name ?? "")…"
            case .results: return apps + " · \(uninstaller.selectedCount) of \(uninstaller.items.count) selected (\(Format.size(uninstaller.selectedSize)))"
            case .removing: return apps + " · removing…"
            case let .done(freed, failed): return apps + " · freed \(Format.size(freed))" + (failed.isEmpty ? "" : ", \(failed.count) left in place")
            }
        case .cleanLock:
            return CleanLock.hasAccessibility ? "Unlock: Escape 5 times, or click Unlock" : "Needs the Accessibility permission"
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

struct FooterStat: View {
    let symbol: String
    let value: String
    let help: String
    /// Solo per un avviso (disco quasi pieno, batteria scarica o consumata); altrimenti grigio.
    var tint: Color? = nil

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: symbol).font(.system(size: 11, weight: .medium))
                .tone(tint.map(AnyShapeStyle.init) ?? AnyShapeStyle(.secondary))
            Text(value).font(.callout).monospacedDigit().lineLimit(1).fixedSize()
        }
        .help(help)
    }
}
