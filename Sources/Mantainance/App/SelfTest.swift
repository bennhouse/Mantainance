// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit
import SwiftUI

/// Verifiche da riga di comando. Nessuna tocca file veri del Mac: `--selftest` legge soltanto,
/// `--fixture-test` rimuove solo dentro la cartella di prova indicata da MANTAINANCE_FIXTURE_HOME.
@MainActor
enum SelfTest {
    private static var failures: [String] = []

    private static func check(_ ok: Bool, _ message: String) {
        print((ok ? "  ok   " : "  FAIL ") + message)
        if !ok { failures.append(message) }
    }

    /// Fa girare il run loop finché `done` è vero (le scansioni consegnano sul thread principale).
    private static func wait(timeout: TimeInterval, until done: () -> Bool) -> Bool {
        let end = Date().addingTimeInterval(timeout)
        while !done() && Date() < end {
            RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        }
        return done()
    }

    private static func finish() -> Never {
        print(failures.isEmpty ? "SELFTEST OK" : "SELFTEST FAILED (\(failures.count)):\n - " + failures.joined(separator: "\n - "))
        exit(failures.isEmpty ? 0 : 1)
    }

    // MARK: - Solo lettura

    static func runReadOnly() {
        print("== Monitor")
        let sampler = SystemSampler()
        _ = sampler.sample()
        Thread.sleep(forTimeInterval: 1)
        let s = sampler.sample()
        check(s.cpu.map { (0...1).contains($0) } ?? false, "CPU \(Format.percent(s.cpu)) (user \(Format.percent(s.cpuUser)), system \(Format.percent(s.cpuSystem)))")
        check(!s.cores.isEmpty && s.cores.allSatisfy { $0 != nil }, "\(s.cores.count) cores: " + s.cores.map { Format.percent($0) }.joined(separator: " "))
        if let m = s.memory {
            check(m.used > 0 && m.used <= m.total, "memory \(Format.memory(m.used)) / \(Format.memory(m.total)), app \(Format.memory(m.app)), wired \(Format.memory(m.wired)), compressed \(Format.memory(m.compressed)), cached \(Format.memory(m.cached)), swap \(m.swapUsed.map(Format.memory) ?? "—"), pressure \(m.pressure.rawValue)")
        } else { check(false, "memory reading") }
        print("  info GPU \(Format.percent(s.gpu)) · \(SystemSampler.cpuName) · layout \(SystemSampler.coreLayout.map { "\($0.performance)P+\($0.efficiency)E" } ?? "—") · core types \(SystemSampler.coreTypes.joined())")
        let disk = SystemSampler.readDisk()
        check(disk != nil, "disk \(disk.map { "\($0.name): \(Format.size($0.available)) free of \(Format.size($0.total))" } ?? "—")")
        let health = SystemSampler.readBatteryHealth()
        print("  info battery \(SystemSampler.readBattery().map { "\($0.percent)% charging=\($0.charging) ac=\($0.onAC)" } ?? "none") · health \(health?.maximumCapacity.map { Format.percent($0) } ?? "—") · cycles \(health?.cycles.map(String.init) ?? "—") · uptime \(Format.duration(SystemSampler.uptime()))")

        let processes = ProcessSampler()
        _ = processes.sample(limit: 5)
        Thread.sleep(forTimeInterval: 1)
        let top = processes.sample(limit: 5)
        check(top.processCount > 50, "\(top.processCount) processes")
        check(!top.memory.isEmpty, "top memory: " + top.memory.prefix(4).map { "\($0.name) \(Format.memory($0.value))" }.joined(separator: ", "))
        print("  info top CPU: " + top.cpu.prefix(4).map { "\($0.name) \(String(format: "%.1f%%", $0.value))" }.joined(separator: ", "))

        print("== Network")
        let net = NetworkSampler()
        _ = net.sample()
        Thread.sleep(forTimeInterval: 1)
        let n = net.sample()
        check(n.downBytesPerSec != nil, "down \(Format.rate(n.downBytesPerSec)), up \(Format.rate(n.upBytesPerSec)), since boot ↓\(Format.size(Int64(clamping: n.bootDown))) ↑\(Format.size(Int64(clamping: n.bootUp)))")
        let interfaces = NetworkSampler.interfaces()
        check(!interfaces.isEmpty, "interfaces: " + interfaces.map { "\($0.displayName) (\($0.bsdName)\($0.isPrimary ? ", primary" : "")) \($0.addresses.joined(separator: " "))" }.joined(separator: "; "))
        print("  info router \(NetworkSampler.router() ?? "—") · DNS \(NetworkSampler.dnsServers().joined(separator: ", "))")
        let parsed = NetworkProcessSampler.parse("time,,bytes_in,bytes_out,\n00:23:26.774111,mDNSResponder.509,2517891,935129,\n")
        check(parsed.count == 1 && parsed[0].pid == 509 && parsed[0].name == "mDNSResponder" && parsed[0].bytesIn == 2517891,
              "nettop parser")
        let raw = NetworkProcessSampler.runNettop() ?? ""
        check(!NetworkProcessSampler.parse(raw).isEmpty, "nettop returned \(NetworkProcessSampler.parse(raw).count) processes")
        let apps = NetworkProcessSampler()
        _ = apps.sample(limit: 5)
        Thread.sleep(forTimeInterval: 2)
        print("  info apps on network: " + apps.sample(limit: 5).map { "\($0.name) ↓\(Format.rate($0.down))" }.joined(separator: ", "))

        if args.contains("--speedtest") {
            print("== Speed test")
            let test = SpeedTest.shared
            test.start()
            _ = wait(timeout: 60) { if case .done = test.phase { return true }; if case .failed = test.phase { return true }; return false }
            check(test.phase == .done, "speed test \(test.phase): latency \(test.latencyMs.map { String(format: "%.0f ms", $0) } ?? "—"), down \(Format.mbps(test.downloadMbps)) Mbps, up \(Format.mbps(test.uploadMbps)) Mbps")
        }

        print("== Cleaner (scan only, nothing removed)")
        let cleaner = JunkCleaner.shared
        let started = Date()
        cleaner.scan(attended: false)
        check(wait(timeout: 300) { cleaner.phase == .results }, "scan finished in \(String(format: "%.1f", Date().timeIntervalSince(started))) s")
        for c in CleanerSupport.Category.allCases {
            let items = cleaner.items(in: c)
            guard !items.isEmpty else { continue }
            print("  info \(c.title): \(items.count) items, \(Format.size(items.reduce(0) { $0 + $1.size })), \(items.filter(\.include).count) preselected")
        }
        // Nessun elemento proposto appartiene a Mantainance o ad Apple fra gli avanzi.
        check(!cleaner.items.contains { $0.category == .leftovers && CleanerSupport.isProtectedBundleID($0.detail) },
              "no protected identifier among leftovers")
        check(!cleaner.items.contains { $0.url.path.lowercased().contains(AppIdentity.bundlePrefix) },
              "Mantainance's own data is never offered")

        print("== Clean Lock (logic only: the keyboard is never locked here)")
        var counter = CleanLockUnlockCounter(requiredKeyCode: 53, threshold: 5, pressWindow: 6)
        var unlocked = false
        for t in 0..<4 { unlocked = counter.registerKeyDown(code: 53, time: Double(t), isRepeat: false) }
        check(!unlocked && counter.progress == 4, "4 Escapes: not yet")
        _ = counter.registerKeyDown(code: 53, time: 4.5, isRepeat: true)
        check(counter.progress == 4, "auto-repeat doesn't count")
        check(counter.registerKeyDown(code: 53, time: 5, isRepeat: false), "5th Escape unlocks")
        counter.reset()
        for t in 0..<3 { _ = counter.registerKeyDown(code: 53, time: Double(t), isRepeat: false) }
        _ = counter.registerKeyDown(code: 56, time: 3, isRepeat: false)
        check(counter.progress == 0, "another key (Shift) resets the count")
        _ = counter.registerKeyDown(code: 53, time: 4, isRepeat: false)
        _ = counter.registerKeyDown(code: 53, time: 11, isRepeat: false)
        check(counter.progress == 1, "a pause over 6 s starts again")
        var gate = CleanLockMouseReleaseGate()
        gate.buttonDown(0)
        check(!gate.requestDeactivation(), "unlock waits for a click in progress")
        check(gate.buttonUp(0), "the real release completes the unlock")
        if let dir = args.firstIndex(of: "--render").map({ args[$0 + 1] }) {
            for visible in [false, true] {
                UserDefaults.standard.set(visible, forKey: CleanLock.keepScreenVisibleKey)
                let renderer = ImageRenderer(content: CleanLockOverlayView().frame(width: 900, height: 560)
                    .background(visible ? Color.gray.opacity(0.4) : Color.clear))
                renderer.scale = 1
                if let image = renderer.nsImage, let tiff = image.tiffRepresentation,
                   let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) {
                    try? png.write(to: URL(fileURLWithPath: "\(dir)/cleanlock-\(visible ? "hud" : "black").png"))
                }
            }
            UserDefaults.standard.removeObject(forKey: CleanLock.keepScreenVisibleKey)
        }

        print("== Uninstaller (scan only, nothing removed)")
        let catalog = InstalledApps.installedApplications().filter { UninstallerSupport.selection(for: $0.url) != nil }
        check(!catalog.isEmpty, "\(catalog.count) apps offered")
        check(UninstallerSupport.selection(for: URL(fileURLWithPath: "/System/Applications/Calculator.app")) == nil,
              "system apps are refused")
        let preferred = ["Visual Studio Code", "Google Chrome", "Firefox", "Slack", "Spotify"]
        if let app = catalog.first(where: { preferred.contains($0.name) }) ?? catalog.first,
           let selection = UninstallerSupport.selection(for: app.url) {
            let found = AppUninstaller.scan(selection: selection, home: URL(fileURLWithPath: NSHomeDirectory()),
                                            cancellation: .init())
            check(found.contains { $0.category == .app }, "\(app.name): \(found.count) items, \(Format.size(found.reduce(0) { $0 + $1.size }))")
            for item in found.prefix(12) {
                print("        [\(item.include ? "x" : " ")] \(item.category.label) · \(Format.path(item.url)) · \(Format.size(item.size)) · \(item.confidence)")
            }
        }
        finish()
    }

    // MARK: - Cartella di prova

    static func runFixture() {
        guard let root = Paths.fixtureRoot else {
            print("MANTAINANCE_FIXTURE_HOME is not set: refusing to run the removal test.")
            exit(2)
        }
        // Rete di sicurezza: la cartella di prova non può essere la cartella Inizio o una sua parte vitale.
        let realHome = NSHomeDirectory()
        guard root != "/", root != realHome, !realHome.hasPrefix(root + "/"),
              !root.hasPrefix(realHome + "/Library"), root.split(separator: "/").count >= 3 else {
            print("Unsafe fixture root \(root)")
            exit(2)
        }
        print("== Fixture at \(root)")
        let fm = FileManager.default
        try? fm.removeItem(atPath: root)
        let home = Paths.home
        func file(_ path: String, bytes: Int = 50_000) {
            let url = URL(fileURLWithPath: path)
            try? fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            fm.createFile(atPath: path, contents: Data(repeating: 7, count: bytes))
        }
        func plist(_ path: String, _ dict: [String: Any]) {
            try? fm.createDirectory(atPath: (path as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
            (dict as NSDictionary).write(toFile: path, atomically: true)
        }
        // Spazzatura generica.
        file(home + "/Library/Caches/com.example.junkapp/data.bin")
        file(home + "/Library/Caches/com.apple.Safari/cache.db")             // di Apple: mai preselezionata
        file(home + "/Library/Logs/OldTool/old.log")
        file(home + "/Library/Application Support/com.ghostvendor.goneapp/state.db") // avanzo di un'app sparita
        file(home + "/Library/Developer/Xcode/DerivedData/Proj-abc/build.o")
        file(home + "/.Trash/old download.zip")
        // Un link verso un file "fuori": non va mai seguito né rimosso il bersaglio.
        file(root + "/Outside/precious.txt")
        try? fm.createSymbolicLink(atPath: home + "/Library/Caches/com.example.linked",
                                   withDestinationPath: root + "/Outside")
        // Un agente di avvio orfano.
        plist(home + "/Library/LaunchAgents/com.ghostvendor.helper.plist",
              ["Label": "com.ghostvendor.helper", "ProgramArguments": [root + "/Missing/helper"]])
        // Un'app installata con i suoi file.
        let appURL = URL(fileURLWithPath: home + "/Applications/Fixture App.app")
        plist(appURL.path + "/Contents/Info.plist",
              ["CFBundleIdentifier": "com.fixturevendor.fixtureapp", "CFBundleName": "Fixture App",
               "CFBundleExecutable": "FixtureApp", "CFBundlePackageType": "APPL"])
        file(appURL.path + "/Contents/MacOS/FixtureApp", bytes: 120_000)
        plist(home + "/Library/Preferences/com.fixturevendor.fixtureapp.plist", ["k": 1])
        file(home + "/Library/Caches/com.fixturevendor.fixtureapp/c.bin")
        file(home + "/Library/Application Support/Fixture App/db.sqlite")
        file(home + "/Library/Saved Application State/com.fixturevendor.fixtureapp.savedState/w.data")
        file(home + "/Library/Logs/Fixture App/run.log")
        // Un file di un'altra app con un nome simile: non deve essere preso.
        plist(home + "/Library/Preferences/com.othervendor.fixture.plist", ["k": 2])

        print("== Cleaner")
        let cleaner = JunkCleaner.shared
        cleaner.scan(attended: false)
        check(wait(timeout: 120) { cleaner.phase == .results }, "scan finished")
        for item in cleaner.items {
            print("        [\(item.include ? "x" : " ")] \(item.category.title) · \(item.url.path.replacingOccurrences(of: root, with: "")) · \(item.detail)")
        }
        // URL standardizzati come quelli di pulizia e disinstallazione (/private/tmp diventa /tmp).
        func std(_ path: String) -> String { URL(fileURLWithPath: path).standardizedFileURL.path }
        let paths = Set(cleaner.items.map { $0.url.standardizedFileURL.path })
        check(paths.contains(std(home + "/Library/Application Support/com.ghostvendor.goneapp")), "leftover of a removed app found")
        check(cleaner.items.first { $0.url.path.hasSuffix("com.ghostvendor.goneapp") }?.include == false, "leftovers start unchecked")
        check(paths.contains(std(home + "/Library/LaunchAgents/com.ghostvendor.helper.plist")), "orphaned launch agent found")
        check(cleaner.items.first { $0.url.path.hasSuffix("com.apple.Safari") }?.include == false, "Apple caches are not preselected")
        // Le cache di un'app installata si possono pulire (si ricreano), ma i suoi dati non sono avanzi.
        check(!cleaner.items.contains { $0.category == .leftovers && $0.url.path.contains("fixturevendor") },
              "the installed app's data is not a leftover")
        check(!paths.contains(std(home + "/Library/Caches/com.example.linked")), "symbolic links are skipped")

        for c in CleanerSupport.Category.allCases { cleaner.setInclude(true, forCategory: c) }
        // Resta fuori quello che serve dopo alla prova del disinstallatore.
        for item in cleaner.items where item.url.path.contains("fixturevendor") || item.url.path.contains("othervendor")
            || item.url.lastPathComponent == "Fixture App" {
            cleaner.setInclude(false, for: item.id)
        }
        cleaner.cleanSelected(escalate: false)
        check(wait(timeout: 60) { if case .done = cleaner.phase { return true }; return false }, "clean finished: \(cleaner.phase)")
        check(!fm.fileExists(atPath: home + "/Library/Caches/com.example.junkapp"), "cache moved out")
        check(!fm.fileExists(atPath: home + "/Library/Application Support/com.ghostvendor.goneapp"), "leftover moved out")
        check(fm.fileExists(atPath: Paths.trash + "/com.example.junkapp"), "cache is in the (fixture) Trash")
        check(!fm.fileExists(atPath: Paths.trash + "/old download.zip"), "Trash emptied before the moves")
        check(fm.fileExists(atPath: root + "/Outside/precious.txt"), "link target untouched")
        check(fm.fileExists(atPath: home + "/Library/Preferences/com.fixturevendor.fixtureapp.plist"), "installed app's preferences untouched")

        print("== Uninstaller")
        let uninstaller = AppUninstaller.shared
        check(uninstaller.select(appURL: appURL), "fixture app accepted")
        check(wait(timeout: 60) { uninstaller.phase == .results }, "scan finished")
        for item in uninstaller.items {
            print("        [\(item.include ? "x" : " ")] \(item.category.label) · \(item.url.path.replacingOccurrences(of: root, with: "")) · \(item.confidence)")
        }
        let found = Set(uninstaller.items.map { $0.url.standardizedFileURL.path })
        check(found.contains(std(appURL.path)), "app bundle listed")
        check(found.contains(std(home + "/Library/Preferences/com.fixturevendor.fixtureapp.plist")), "preferences found")
        check(found.contains(std(home + "/Library/Caches/com.fixturevendor.fixtureapp")), "caches found")
        check(found.contains(std(home + "/Library/Saved Application State/com.fixturevendor.fixtureapp.savedState")), "saved state found")
        check(found.contains(std(home + "/Library/Application Support/Fixture App")), "support folder found by name")
        check(!found.contains(std(home + "/Library/Preferences/com.othervendor.fixture.plist")), "another vendor's file is not claimed")
        uninstaller.setAllIncluded(true)
        uninstaller.removeSelected(escalate: false)
        check(wait(timeout: 60) { if case .done = uninstaller.phase { return true }; return false }, "removal finished")
        if case let .done(freed, failed) = uninstaller.phase {
            check(failed.isEmpty, "nothing left behind (\(Format.size(freed)) freed)\(failed.isEmpty ? "" : ": " + failed.map(\.name).joined(separator: ", "))")
        }
        check(!fm.fileExists(atPath: appURL.path), "app moved to the (fixture) Trash")
        check(!fm.fileExists(atPath: home + "/Library/Caches/com.fixturevendor.fixtureapp"), "app caches moved")
        check(fm.fileExists(atPath: home + "/Library/Preferences/com.othervendor.fixture.plist"), "other vendor's file still there")

        // Rifiuti del disinstallatore.
        check(UninstallerSupport.selection(for: URL(fileURLWithPath: "/System/Applications/Calculator.app")) == nil, "system app refused")
        check(UninstallerSupport.selection(for: Bundle.main.bundleURL) == nil || Bundle.main.bundleURL.pathExtension != "app",
              "Mantainance refuses itself")
        finish()
    }

    // MARK: - Immagini delle sezioni

    /// Fotografa la finestra in ogni sezione (disegnata dalla finestra stessa: non serve il
    /// permesso di registrazione schermo). Le scansioni fatte qui leggono soltanto.
    static func snapshots(to dir: String) async {
        if args.contains("--dark") { NSApp.appearance = NSAppearance(named: .darkAqua) }
        if args.contains("--light") { NSApp.appearance = NSAppearance(named: .aqua) }
        try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        try? await Task.sleep(nanoseconds: 1_500_000_000)
        NSApp.activate(ignoringOtherApps: true)
        let suffix = args.contains("--dark") ? "-dark" : ""
        for section in Section.allCases {
            UserDefaults.standard.set(section.rawValue, forKey: "section")
            switch section {
            case .monitor, .network:
                try? await Task.sleep(nanoseconds: 6_500_000_000)
            case .cleanLock:
                try? await Task.sleep(nanoseconds: 1_000_000_000)
            case .cleaner:
                JunkCleaner.shared.scan(attended: false)
                while JunkCleaner.shared.phase == .scanning { try? await Task.sleep(nanoseconds: 300_000_000) }
                try? await Task.sleep(nanoseconds: 800_000_000)
            case .uninstaller:
                try? await Task.sleep(nanoseconds: 2_500_000_000)
                if let app = AppCatalog.shared.entries.first(where: { $0.app.name == "Google Chrome" || $0.app.name == "Visual Studio Code" })
                    ?? AppCatalog.shared.entries.first {
                    AppUninstaller.shared.select(appURL: app.app.url)
                    while AppUninstaller.shared.phase == .scanning { try? await Task.sleep(nanoseconds: 300_000_000) }
                }
                try? await Task.sleep(nanoseconds: 2_000_000_000)
            }
            capture(to: "\(dir)/\(section.rawValue)\(suffix).png")
        }
        NSApp.terminate(nil)
    }

    /// Fotografa la finestra così come si apre, senza toccare nulla (per i problemi all'avvio).
    static func snapshotAtLaunch(to path: String) async {
        try? await Task.sleep(nanoseconds: 3_000_000_000)
        capture(to: path)
        quitNow()
    }

    static func capture(to path: String) {
        guard let w = NSApp.windows.first(where: { $0.isVisible && $0.canBecomeMain }),
              let frameView = w.contentView?.superview,
              let rep = frameView.bitmapImageRepForCachingDisplay(in: frameView.bounds) else {
            print("no window for \(path)")
            return
        }
        frameView.cacheDisplay(in: frameView.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
        print("wrote \(path)")
        // Anche il foglio aperto sopra la finestra (la schermata dei permessi).
        if let sheet = w.attachedSheet, let v = sheet.contentView?.superview,
           let r = v.bitmapImageRepForCachingDisplay(in: v.bounds) {
            v.cacheDisplay(in: v.bounds, to: r)
            let sheetPath = path.replacingOccurrences(of: ".png", with: "-sheet.png")
            try? r.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: sheetPath))
            print("wrote \(sheetPath)")
        }
    }
}
