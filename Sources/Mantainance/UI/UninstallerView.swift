// SPDX-License-Identifier: GPL-3.0-or-later
import SwiftUI
import UniformTypeIdentifiers

struct UninstallerView: View {
    @EnvironmentObject var uninstaller: AppUninstaller
    @EnvironmentObject var catalog: AppCatalog
    @State private var query = ""
    @State private var dropTargeted = false
    @State private var expandedGroups: Set<Int> = []
    private let collapsedCount = 6

    var body: some View {
        HStack(spacing: 0) {
            appList
                .frame(width: 250)
            Divider()
            detail
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .onDrop(of: [.fileURL], isTargeted: $dropTargeted) { providers in
            guard let provider = providers.first else { return false }
            _ = provider.loadObject(ofClass: URL.self) { url, _ in
                guard let url else { return }
                Task { @MainActor in uninstaller.select(appURL: url) }
            }
            return true
        }
        .overlay {
            if dropTargeted {
                RoundedRectangle(cornerRadius: 12).strokeBorder(Color.accentColor, style: StrokeStyle(lineWidth: 2, dash: [6]))
                    .padding(6).allowsHitTesting(false)
            }
        }
        .onAppear {
            if catalog.entries.isEmpty { catalog.load() }
            finishRemovalIfDone()   // a removal that ended while another section was showing
        }
        .onChange(of: uninstaller.phase) { finishRemovalIfDone() }
    }

    /// A finished removal: no "Done" screen. The app leaves the list with an animation and the
    /// view goes straight back to "no app selected".
    private func finishRemovalIfDone() {
        guard case .done = uninstaller.phase else { return }
        let url = uninstaller.target?.url
        withAnimation(.smooth(duration: 0.4)) {
            if let url, !FileManager.default.fileExists(atPath: url.path) { catalog.remove(appURL: url) }
            uninstaller.finishRemoval()
        }
    }

    // MARK: Elenco delle app

    private var appList: some View {
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass").tone(.secondary)
                TextField("Search apps", text: $query).textFieldStyle(.plain)
                if !query.isEmpty {
                    Button { query = "" } label: { Image(systemName: "xmark.circle.fill") }
                        .buttonStyle(.plain).tone(.tertiary)
                }
            }
            .padding(.horizontal, 8).padding(.vertical, 6)
            .background(RoundedRectangle(cornerRadius: 7).fill(Color.primary.opacity(0.06)))
            .padding(.horizontal, 10).padding(.top, 10).padding(.bottom, 6)
            Picker("Sort", selection: $catalog.sort) {
                ForEach(AppCatalog.Sort.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented).labelsHidden().controlSize(.small)
            .padding(.horizontal, 10).padding(.bottom, 6)
            if catalog.loading && catalog.entries.isEmpty {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    // VStack, not Lazy: removal transitions run reliably (about 100 rows at most).
                    VStack(spacing: 2) {
                        ForEach(catalog.sorted(matching: query)) { entry in
                            AppRow(entry: entry, selected: uninstaller.target?.url == entry.app.url.standardizedFileURL)
                                .contentShape(Rectangle())
                                .transition(.asymmetric(insertion: .opacity,
                                                        removal: .opacity.combined(with: .scale(scale: 0.92, anchor: .leading))))
                                .onTapGesture { expandedGroups = []; uninstaller.select(appURL: entry.app.url) }
                                .contextMenu {
                                    Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([entry.app.url]) }
                                }
                        }
                    }
                    .padding(.horizontal, 8).padding(.bottom, 8)
                }
                .scrollIndicators(.never)
            }
        }
    }

    // MARK: Dettaglio

    @ViewBuilder private var detail: some View {
        switch uninstaller.phase {
        case .empty:
            EmptyState(symbol: "xmark.bin", title: "Uninstall an App",
                       message: uninstaller.refusal?.message
                           ?? "Pick an app on the left, or drop one here. Mantainance finds its caches, preferences, containers, logs and helpers, and you choose what goes to the Trash.") {
                VStack(spacing: 10) {
                    Button { chooseApp() } label: { Label("Choose App…", systemImage: "folder") }
                    if let r = uninstaller.lastRemoval, !r.failed.isEmpty {
                        Text("\(r.failed.count) item\(r.failed.count == 1 ? "" : "s") of \(r.name) stayed in place: \(r.failed.prefix(3).map(\.name).joined(separator: ", "))\(r.failed.count > 3 ? "…" : ""). Files in Containers may need Full Disk Access.")
                            .font(.caption).tone(.secondary).multilineTextAlignment(.center)
                            .frame(maxWidth: 380).fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        case .scanning:
            VStack(spacing: 14) {
                if let t = uninstaller.target { Image(nsImage: t.icon).resizable().frame(width: 64, height: 64) }
                ProgressView().controlSize(.small)
                Text("Looking for \(uninstaller.target?.name ?? "the app")'s files…").tone(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .results:
            results
        case .removing:
            VStack(spacing: 14) {
                ProgressView().controlSize(.large)
                Text("Moving to the Trash…").tone(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .done:
            Color.clear   // only for a moment: the view goes back to the empty state at once
        }
    }

    private var groups: [(AppUninstaller.Category, [AppUninstaller.Leftover])] {
        AppUninstaller.Category.allCases.compactMap { c in
            let items = uninstaller.items.filter { $0.category == c }
            return items.isEmpty ? nil : (c, items)
        }
    }

    private var results: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if let t = uninstaller.target {
                    Card {
                        HStack(spacing: 12) {
                            Image(nsImage: t.icon).resizable().frame(width: 52, height: 52)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(t.name).font(.title3.weight(.semibold))
                                Text(t.bundleID ?? "").font(.caption).tone(.secondary).textSelection(.enabled)
                                Text(Format.path(t.url)).font(.caption).tone(.tertiary).lineLimit(1).truncationMode(.middle)
                            }
                            Spacer()
                            VStack(alignment: .trailing, spacing: 2) {
                                Text(Format.size(uninstaller.selectedSize))
                                    .font(.system(size: 22, weight: .semibold, design: .rounded)).monospacedDigit()
                                Text("\(uninstaller.selectedCount) of \(uninstaller.items.count) items selected")
                                    .font(.caption).tone(.secondary)
                            }
                        }
                        HStack(spacing: 8) {
                            TriStateCheckbox(state: uninstaller.bulkSelection) {
                                uninstaller.setAllIncluded(uninstaller.bulkSelection.nextInclude)
                            }
                            Text("Select all").font(.callout)
                            Spacer()
                            Text("Items matched by name start unchecked: review them first.")
                                .font(.caption).tone(.tertiary)
                        }
                    }
                }
                ForEach(groups, id: \.0) { category, items in
                    Card(category.label,
                         trailing: AnyView(Text(Format.size(items.reduce(0) { $0 + $1.size }))
                            .font(.callout).monospacedDigit().tone(.secondary))) {
                        let open = expandedGroups.contains(category.rawValue) || items.count <= collapsedCount + 1
                        VStack(spacing: 2) {
                            ForEach(open ? items : Array(items.prefix(collapsedCount))) { item in LeftoverRow(item: item) }
                        }
                        if items.count > collapsedCount + 1 {
                            Button(open ? "Show fewer" : "Show all \(items.count)") {
                                if open { expandedGroups.remove(category.rawValue) } else { expandedGroups.insert(category.rawValue) }
                            }
                            .buttonStyle(.link).font(.caption)
                        }
                    }
                }
            }
            .padding(.horizontal, Layout.gutter)
            .padding(.top, Layout.detailTop)
            .padding(.bottom, Layout.gutter)
        }
        .scrollIndicators(.never)
    }

    private func chooseApp() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.applicationBundle]
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.treatsFilePackagesAsDirectories = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        uninstaller.select(appURL: url)
    }
}

struct AppRow: View {
    let entry: AppCatalog.Entry
    let selected: Bool
    var body: some View {
        HStack(spacing: 8) {
            Image(nsImage: IconCache.thumbnail("app:" + entry.app.url.path, size: 24) { NSWorkspace.shared.icon(forFile: entry.app.url.path) })
                .frame(width: 24, height: 24)
            VStack(alignment: .leading, spacing: 1) {
                Text(entry.app.name).lineLimit(1)
                Text(entry.app.version.map { "Version \($0)" } ?? (entry.app.bundleID ?? ""))
                    .font(.caption).tone(.secondary).lineLimit(1)
            }
            Spacer(minLength: 4)
            Text(entry.size.map(Format.size) ?? "…").font(.caption).monospacedDigit().tone(.tertiary)
        }
        .padding(.horizontal, 8).padding(.vertical, 5)
        .background(RoundedRectangle(cornerRadius: 7, style: .continuous)
            .fill(Color.primary.opacity(selected ? 0.11 : 0)))
    }
}

struct LeftoverRow: View {
    @EnvironmentObject var uninstaller: AppUninstaller
    let item: AppUninstaller.Leftover

    var body: some View {
        HStack(spacing: 8) {
            Toggle("", isOn: Binding(get: { item.include }, set: { uninstaller.setInclude($0, for: item.id) }))
                .labelsHidden().toggleStyle(.checkbox)
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 6) {
                    Text(item.name).lineLimit(1).truncationMode(.middle)
                    if item.confidence == .related {
                        Text("By name").font(.caption2)
                            .padding(.horizontal, 5).padding(.vertical, 1)
                            .background(Capsule().fill(Palette.amber.opacity(0.22)))
                            .help("Matched by the app's name, not its identifier: check before removing")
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
        }
    }
}
