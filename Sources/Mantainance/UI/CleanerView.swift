// SPDX-License-Identifier: GPL-3.0-or-later
import SwiftUI

extension CleanerSupport.Category {
    var title: String {
        switch self {
        case .leftovers: return "Leftovers from Uninstalled Apps"
        case .loginItems: return "Orphaned Startup Items"
        case .caches: return "Caches"
        case .logs: return "Logs"
        case .developer: return "Developer Junk"
        case .trash: return "Trash"
        case .deviceBackups: return "iPhone and iPad Backups"
        case .screenshots: return "Forgotten Screenshots"
        }
    }

    var caption: String {
        switch self {
        case .leftovers: return "Files left by apps you removed. Found by analysis, so they start unchecked: check the path before selecting."
        case .loginItems: return "Startup entries of apps that no longer exist. The Login Items entry disappears after a restart."
        case .caches: return "Temporary files apps rebuild by themselves. Apple's caches are listed but not selected."
        case .logs: return "Old diagnostic logs and crash reports."
        case .developer: return "Xcode build products, simulator caches and device symbols. Rebuilt on the next build."
        case .trash: return "Emptying the Trash is permanent."
        case .deviceBackups: return "Old device backups. Remove only the ones you no longer need."
        case .screenshots: return "Screenshots you haven't opened in \(CleanerPolicy.defaultScreenshotAgeDays) days that still have the name macOS gave them."
        }
    }

    var symbol: String {
        switch self {
        case .leftovers: return "shippingbox"
        case .loginItems: return "power"
        case .caches: return "internaldrive"
        case .logs: return "doc.text"
        case .developer: return "hammer"
        case .trash: return "trash"
        case .deviceBackups: return "iphone"
        case .screenshots: return "camera.viewfinder"
        }
    }

    /// Una sola tinta pastello, più o meno intensa: le categorie si distinguono senza arcobaleno.
    var color: Color {
        let shades: [Double] = [1, 0.72, 0.5, 0.34, 0.24]
        return Palette.blue.opacity(shades[min(rawValue, shades.count - 1)])
    }
}

struct CleanerView: View {
    @EnvironmentObject var cleaner: JunkCleaner
    @State private var expanded: Set<Int> = []

    var body: some View {
        Group {
            switch cleaner.phase {
            case .idle:
                EmptyState(symbol: "sparkles", title: "Clean Up Your Mac",
                           message: "Looks for leftovers of uninstalled apps, caches, logs, developer junk, old device backups and the Trash. You review everything first, and what you remove goes to the Trash.") {
                    Button { cleaner.scan(attended: true) } label: { Label("Scan", systemImage: "magnifyingglass") }
                        .buttonStyle(.borderedProminent).controlSize(.large)
                }
            case .scanning:
                VStack(spacing: 14) {
                    ProgressView().controlSize(.large)
                    Text(cleaner.scanningCategory.map { "Scanning \($0.title.lowercased())…" } ?? "Scanning…")
                        .tone(.secondary)
                    if !cleaner.items.isEmpty {
                        Text("\(cleaner.items.count) items so far · \(Format.size(cleaner.totalSize))")
                            .font(.caption).monospacedDigit().tone(.tertiary)
                    }
                    Button("Cancel") { cleaner.reset() }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            case .results:
                if cleaner.items.isEmpty {
                    EmptyState(symbol: "checkmark.seal", title: "Nothing to Clean",
                               message: "Your Mac is tidy.") {
                        Button("Scan Again") { cleaner.scan(attended: true) }
                    }
                } else {
                    results
                }
            case .cleaning:
                VStack(spacing: 14) {
                    ProgressView().controlSize(.large)
                    Text("Moving to the Trash…").tone(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            case let .done(freed, failed):
                EmptyState(symbol: failed > 0 ? "exclamationmark.triangle" : "checkmark.circle",
                           title: "\(Format.size(freed)) Freed",
                           message: (failed > 0 ? "\(failed) item\(failed == 1 ? "" : "s") couldn't be removed and stayed in place. " : "")
                               + "Removed items are in the Trash and can be recovered from there.") {
                    Button("Scan Again") { cleaner.scan(attended: true) }
                }
            }
        }
    }

    private var categories: [CleanerSupport.Category] {
        CleanerSupport.Category.allCases.filter { !cleaner.items(in: $0).isEmpty }
    }

    private var results: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                summary
                ForEach(categories) { category in
                    categoryCard(category)
                }
            }
            .padding(.horizontal, Layout.gutter)
            .padding(.top, Layout.detailTop)
            .padding(.bottom, Layout.gutter)
        }
        .scrollIndicators(.never)
    }

    /// Barra della composizione: quanto pesa ogni categoria trovata.
    private var summary: some View {
        Card {
            HStack(alignment: .bottom) {
                BigValue(label: "Selected", value: Format.size(cleaner.selectedSize))
                Spacer()
                Text("\(cleaner.selectedCount) of \(cleaner.items.count) items · \(Format.size(cleaner.totalSize)) found")
                    .font(.callout).monospacedDigit().tone(.secondary)
            }
            SegmentBar(parts: categories.enumerated().map { i, c in
                .init(label: c.title, value: Double(cleaner.items(in: c).reduce(0) { $0 + $1.size }), color: shade(i))
            }, total: Double(max(cleaner.totalSize, 1)), height: 8)
            ViewThatFits {
                HStack(spacing: 10) { legend }
                VStack(alignment: .leading, spacing: 3) { legend }
            }
        }
    }

    @ViewBuilder private var legend: some View {
        ForEach(Array(categories.enumerated()), id: \.element) { i, c in
            Legend(color: shade(i), label: c.title, value: Format.size(cleaner.items(in: c).reduce(0) { $0 + $1.size }))
        }
    }

    /// Tonalità della categoria i-esima fra quelle trovate.
    private func shade(_ i: Int) -> Color {
        let shades: [Double] = [1, 0.7, 0.48, 0.32, 0.22, 0.16, 0.12, 0.1]
        return Palette.blue.opacity(shades[min(i, shades.count - 1)])
    }

    private func categoryCard(_ category: CleanerSupport.Category) -> some View {
        let items = cleaner.items(in: category)
        let included = items.filter(\.include).count
        let state = UninstallerSupport.BulkSelection(included: included, total: items.count)
        let size = items.reduce(Int64(0)) { $0 + $1.size }
        let isOpen = expanded.contains(category.rawValue)
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                TriStateCheckbox(state: state) { cleaner.setInclude(state.nextInclude, forCategory: category) }
                Image(systemName: category.symbol).tone(.secondary).frame(width: 18)
                VStack(alignment: .leading, spacing: 1) {
                    Text(category.title).font(.headline)
                    Text(category.caption).font(.caption).tone(.secondary).lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 8)
                Text(Format.size(size)).monospacedDigit().tone(.secondary)
                if category != .trash {
                    Button {
                        if isOpen { expanded.remove(category.rawValue) } else { expanded.insert(category.rawValue) }
                    } label: {
                        Image(systemName: "chevron.right").rotationEffect(.degrees(isOpen ? 90 : 0))
                            .frame(width: 16, height: 16)
                    }
                    .buttonStyle(.borderless)
                    .help(isOpen ? "Hide items" : "Show \(items.count) items")
                }
            }
            .contentShape(Rectangle())
            if isOpen, category != .trash {
                Divider()
                VStack(spacing: 2) {
                    ForEach(items) { item in
                        CleanerItemRow(item: item) { cleaner.setInclude($0, for: item.id) }
                    }
                }
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(.quaternary.opacity(0.5)))
    }
}

struct CleanerItemRow: View {
    let item: JunkCleaner.Item
    let setInclude: (Bool) -> Void

    var body: some View {
        HStack(spacing: 8) {
            Toggle("", isOn: Binding(get: { item.include }, set: setInclude)).labelsHidden()
                .toggleStyle(.checkbox)
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 6) {
                    Text(item.name).lineLimit(1).truncationMode(.middle)
                    if !item.recommended {
                        Text("Review").font(.caption2)
                            .padding(.horizontal, 5).padding(.vertical, 1)
                            .background(Capsule().fill(Palette.amber.opacity(0.22)))
                            .help("Not selected automatically: check it before removing")
                    }
                }
                Text(Format.path(item.url)).font(.caption).tone(.tertiary).lineLimit(1).truncationMode(.middle)
            }
            Spacer(minLength: 8)
            Text(Format.size(item.size)).font(.callout).monospacedDigit().tone(.secondary)
        }
        .padding(.vertical, 3)
        .contextMenu {
            Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([item.url]) }
            Button("Copy Path") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(item.url.path, forType: .string)
            }
        }
    }
}
