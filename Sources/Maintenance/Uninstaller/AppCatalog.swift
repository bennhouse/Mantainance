// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit
import Combine

/// L'elenco delle app che il disinstallatore accetta, con la dimensione calcolata in sottofondo.
@MainActor
final class AppCatalog: ObservableObject {
    static let shared = AppCatalog()

    enum Sort: String, CaseIterable { case name = "Name", size = "Size", recent = "Recent" }

    struct Entry: Identifiable, Equatable {
        let app: InstalledApps.InstalledApp
        var size: Int64?
        var lastUsed: Date?
        var id: String { app.id }
    }

    @Published private(set) var entries: [Entry] = []
    @Published private(set) var loading = false
    @Published var sort: Sort = .name

    private var generation = 0

    func load() {
        loading = true
        generation += 1
        let generation = generation
        DispatchQueue.global(qos: .userInitiated).async {
            // Solo quelle che la selezione accetterebbe: nessuna app offerta e poi rifiutata.
            let apps = InstalledApps.installedApplications()
                .filter { !$0.isSystem && UninstallerSupport.selection(for: $0.url) != nil }
            let entries = apps.map { app -> Entry in
                let used = try? app.url.resourceValues(forKeys: [.contentAccessDateKey]).contentAccessDate
                return Entry(app: app, size: nil, lastUsed: used)
            }
            Task { @MainActor in
                guard self.generation == generation else { return }
                self.entries = entries
                self.loading = false
                self.measure(generation: generation)
            }
        }
    }

    /// Le dimensioni, in sottofondo. Si pubblicano a gruppi di 10: una alla volta l'elenco si
    /// ridisegnava 70 volte di fila.
    private func measure(generation: Int) {
        let urls = entries.map(\.app.url)
        DispatchQueue.global(qos: .utility).async {
            var batch: [URL: Int64] = [:]
            func publish(_ sizes: [URL: Int64]) {
                Task { @MainActor in
                    guard self.generation == generation else { return }
                    var updated = self.entries
                    for i in updated.indices { if let s = sizes[updated[i].app.url] { updated[i].size = s } }
                    self.entries = updated
                }
            }
            for (n, url) in urls.enumerated() {
                batch[url] = AppUninstaller.directorySize(of: url, fm: FileManager())
                if batch.count == 10 || n == urls.count - 1 {
                    publish(batch)
                    batch = [:]
                }
            }
        }
    }

    /// Drops an app that was just uninstalled (the caller animates it).
    func remove(appURL: URL) {
        let key = appURL.resolvingSymlinksInPath().standardizedFileURL
        entries.removeAll { $0.app.url.resolvingSymlinksInPath().standardizedFileURL == key }
    }

    func sorted(matching query: String) -> [Entry] {
        let q = query.trimmingCharacters(in: .whitespaces)
        let filtered = q.isEmpty ? entries : entries.filter {
            $0.app.name.localizedCaseInsensitiveContains(q) || ($0.app.bundleID ?? "").localizedCaseInsensitiveContains(q)
        }
        switch sort {
        case .name: return filtered
        case .size: return filtered.sorted { ($0.size ?? -1) > ($1.size ?? -1) }
        case .recent: return filtered.sorted { ($0.lastUsed ?? .distantPast) > ($1.lastUsed ?? .distantPast) }
        }
    }

    var totalSize: Int64 { entries.compactMap(\.size).reduce(0, +) }

    /// Le dimensioni non sono ancora state misurate tutte.
    var measuring: Bool { entries.contains { $0.size == nil } }

    /// «70 apps · 36,4 GB in total»: quante sono e quanto pesano tutte insieme.
    var summary: String {
        if loading && entries.isEmpty { return "Loading apps..." }
        let count = "\(entries.count) app\(entries.count == 1 ? "" : "s")"
        return measuring ? "\(count) - measuring sizes..." : "\(count) - \(Format.size(totalSize)) in total"
    }
}
