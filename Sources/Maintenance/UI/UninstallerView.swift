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
                .frame(width: 244)
            Hairline(vertical: true)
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
            if dropTargeted && uninstaller.phase != .empty {
                let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
                shape
                    .strokeBorder(Color.primary.opacity(0.30), lineWidth: 1.5)
                    .background(shape.fill(Color.primary.opacity(0.035)))
                    .padding(8)
                    .allowsHitTesting(false)
            }
        }
        .onAppear {
            if catalog.entries.isEmpty { catalog.load() }
            finishRemovalIfDone()
        }
        .onChange(of: uninstaller.phase) { finishRemovalIfDone() }
    }

    /// Finished removal: app leaves the list smoothly and detail returns straight to empty state.
    private func finishRemovalIfDone() {
        guard case .done = uninstaller.phase else { return }
        let url = uninstaller.target?.url
        withAnimation(Motion.anim(Motion.standard)) {
            if let url, !FileManager.default.fileExists(atPath: url.path) { catalog.remove(appURL: url) }
            uninstaller.finishRemoval()
        }
    }

    // MARK: App List

    private var appList: some View {
        VStack(spacing: 0) {
            VStack(spacing: 8) {
                UninstallerSearchField(query: $query)
                RaisedSegmentedControl(
                    options: AppCatalog.Sort.allCases,
                    title: { $0.rawValue },
                    selection: $catalog.sort
                )
            }
            .padding(12)

            Hairline()

            if catalog.loading && catalog.entries.isEmpty {
                VStack(spacing: 8) {
                    Spinner(size: 12)
                    Text("Loading apps...")
                        .font(.system(size: TypeScale.small))
                        .foregroundStyle(Color.quiet)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                let rows = catalog.sorted(matching: query)
                ScrollView {
                    // VStack, not Lazy: removal transitions run reliably (about 100 rows at most).
                    VStack(spacing: 0) {
                        ForEach(Array(rows.enumerated()), id: \.element.id) { index, entry in
                            AppRow(
                                entry: entry,
                                selected: uninstaller.target?.url == entry.app.url.standardizedFileURL,
                                striped: !index.isMultiple(of: 2)
                            ) {
                                expandedGroups = []
                                uninstaller.select(appURL: entry.app.url)
                            }
                            .transition(.asymmetric(
                                insertion: .opacity,
                                removal: .opacity.combined(with: .scale(scale: 0.94, anchor: .leading))
                            ))
                            .contextMenu {
                                Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([entry.app.url]) }
                            }
                        }
                    }
                    .overlayScroller()
                }
                .scrollIndicators(.never)
            }
        }
    }

    // MARK: Detail

    @ViewBuilder private var detail: some View {
        switch uninstaller.phase {
        case .empty:
            RecessedWell(
                symbol: "xmark.bin",
                title: "Uninstall an App",
                message: uninstaller.refusal?.message
                    ?? "Pick an app on the left, or drop one here. Maintenance finds its caches, preferences, containers, logs and helpers, and you choose what goes to the Trash.",
                active: dropTargeted
            ) {
                VStack(alignment: .leading, spacing: 10) {
                    RaisedButton(title: "Choose App...", symbol: "folder") { chooseApp() }
                    if let r = uninstaller.lastRemoval, !r.failed.isEmpty {
                        Text("\(r.failed.count) item\(r.failed.count == 1 ? "" : "s") of \(r.name) stayed in place: \(r.failed.prefix(3).map(\.name).joined(separator: ", "))\(r.failed.count > 3 ? "..." : ""). Files in Containers may need Full Disk Access.")
                            .font(.system(size: TypeScale.small))
                            .foregroundStyle(Color.quiet)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        case .scanning:
            VStack(spacing: 12) {
                if let t = uninstaller.target {
                    Image(nsImage: t.icon)
                        .resizable()
                        .frame(width: 48, height: 48)
                }
                Spinner(size: 14)
                Text("Looking for \(uninstaller.target?.name ?? "the app")'s files...")
                    .font(.system(size: TypeScale.body))
                    .foregroundStyle(Color.soft)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .results:
            results
        case .removing:
            VStack(spacing: 12) {
                Spinner(size: 14)
                Text("Moving to the Trash...")
                    .font(.system(size: TypeScale.body))
                    .foregroundStyle(Color.soft)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .done:
            Color.clear
        }
    }

    private var groups: [(AppUninstaller.Category, [AppUninstaller.Leftover])] {
        AppUninstaller.Category.allCases.compactMap { c in
            let items = uninstaller.items.filter { $0.category == c }
            return items.isEmpty ? nil : (c, items)
        }
    }

    private var bulkCheckboxState: NeutralCheckbox.CheckState {
        switch uninstaller.bulkSelection {
        case .all: return .on
        case .some: return .mixed
        case .none: return .off
        }
    }

    private var results: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                if let t = uninstaller.target {
                    VStack(alignment: .leading, spacing: 14) {
                        HStack(spacing: 12) {
                            Image(nsImage: t.icon)
                                .resizable()
                                .frame(width: 44, height: 44)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(t.name)
                                    .font(.system(size: TypeScale.title, weight: .semibold))
                                    .foregroundStyle(Color.strong)
                                    .lineLimit(1)
                                if let bid = t.bundleID, !bid.isEmpty {
                                    Text(bid)
                                        .font(.system(size: TypeScale.small))
                                        .foregroundStyle(Color.quiet)
                                        .textSelection(.enabled)
                                }
                                Text(Format.path(t.url))
                                    .font(.system(size: TypeScale.small))
                                    .foregroundStyle(Color.quiet)
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                            }
                            Spacer(minLength: 10)
                            VStack(alignment: .trailing, spacing: 2) {
                                Text(Format.size(uninstaller.selectedSize))
                                    .font(.system(size: TypeScale.title, weight: .semibold))
                                    .monospacedDigit()
                                    .foregroundStyle(Color.strong)
                                Text("\(uninstaller.selectedCount) of \(uninstaller.items.count) selected")
                                    .font(.system(size: TypeScale.small))
                                    .monospacedDigit()
                                    .foregroundStyle(Color.quiet)
                            }
                        }

                        HStack(spacing: 10) {
                            NeutralCheckbox(state: bulkCheckboxState, accessibilityLabel: "Select all items") {
                                uninstaller.setAllIncluded(uninstaller.bulkSelection.nextInclude)
                            }
                            Text("Select all")
                                .font(.system(size: TypeScale.body, weight: .medium))
                                .foregroundStyle(Color.soft)
                            Spacer(minLength: 8)
                            Text("Items matched by name start unchecked: review them first.")
                                .font(.system(size: TypeScale.small))
                                .foregroundStyle(Color.quiet)
                                .lineLimit(1)
                        }
                    }
                    .padding(.horizontal, Layout.pageMargin)
                    .padding(.top, 22)
                    .padding(.bottom, 18)

                    Hairline()
                }

                ForEach(groups, id: \.0) { category, items in
                    VStack(alignment: .leading, spacing: 0) {
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Text(category.label)
                                .font(.system(size: TypeScale.large, weight: .semibold))
                                .foregroundStyle(Color.strong)
                            Text("\(items.count)")
                                .font(.system(size: TypeScale.body))
                                .monospacedDigit()
                                .foregroundStyle(Color.quiet)
                            Spacer(minLength: 8)
                            Text(Format.size(items.reduce(0) { $0 + $1.size }))
                                .font(.system(size: TypeScale.body))
                                .monospacedDigit()
                                .foregroundStyle(Color.soft)
                        }
                        .padding(.horizontal, Layout.pageMargin)
                        .padding(.top, 18)
                        .padding(.bottom, 10)

                        let open = expandedGroups.contains(category.rawValue) || items.count <= collapsedCount + 1
                        let visible = open ? items : Array(items.prefix(collapsedCount))
                        VStack(spacing: 0) {
                            ForEach(Array(visible.enumerated()), id: \.element.id) { index, item in
                                LeftoverRow(item: item, striped: !index.isMultiple(of: 2))
                            }
                        }

                        if items.count > collapsedCount + 1 {
                            QuietButton(title: open ? "Show fewer" : "Show all \(items.count)", size: TypeScale.small) {
                                withAnimation(Motion.anim(Motion.standard)) {
                                    if open { expandedGroups.remove(category.rawValue) }
                                    else { expandedGroups.insert(category.rawValue) }
                                }
                            }
                            .padding(.leading, Layout.pageMargin - 8)
                            .padding(.top, 6)
                        }

                        Hairline()
                            .padding(.top, 14)
                    }
                }
            }
            .padding(.bottom, Layout.bottomPad)
            .overlayScroller()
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

/// Isolated search field so focus changes do not re-evaluate the full app list (§8).
private struct UninstallerSearchField: View {
    @Binding var query: String
    @FocusState private var focused: Bool

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 8, style: .continuous)
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(Color.quiet)
            ZStack(alignment: .leading) {
                if query.isEmpty {
                    Text("Search apps")
                        .font(.system(size: TypeScale.body))
                        .foregroundStyle(Color.quiet)
                        .allowsHitTesting(false)
                }
                TextField("", text: $query)
                    .textFieldStyle(.plain)
                    .font(.system(size: TypeScale.body))
                    .foregroundStyle(Color.strong)
                    .focused($focused)
                    .onExitCommand { query = ""; focused = false }
            }
            if !query.isEmpty {
                Button { query = "" } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 12))
                        .foregroundStyle(Color.quiet)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Clear search")
            }
        }
        .padding(.horizontal, 9)
        .frame(height: 30)
        .raised(shape, strong: focused)
        .overlay(
            shape.strokeBorder(Color.primary.opacity(focused ? 0.14 : 0), lineWidth: 1)
        )
        .animation(Motion.hover, value: focused)
    }
}

/// Flat edge-to-edge app row in the left list (§3, §9).
struct AppRow: View {
    let entry: AppCatalog.Entry
    let selected: Bool
    let striped: Bool
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(nsImage: IconCache.app(at: entry.app.url, size: 22))
                    .frame(width: 22, height: 22)
                VStack(alignment: .leading, spacing: 1) {
                    Text(entry.app.name)
                        .font(.system(size: TypeScale.body, weight: selected ? .medium : .regular))
                        .foregroundStyle(Color.strong)
                        .lineLimit(1)
                    Text(entry.app.version.map { "Version \($0)" } ?? (entry.app.bundleID ?? ""))
                        .font(.system(size: TypeScale.small))
                        .foregroundStyle(Color.quiet)
                        .lineLimit(1)
                }
                Spacer(minLength: 4)
                Text(entry.size.map(Format.size) ?? "...")
                    .font(.system(size: TypeScale.small))
                    .monospacedDigit()
                    .foregroundStyle(Color.quiet)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                selected ? Color.selection
                    : (hover ? Color.primary.opacity(0.05) : (striped ? Color.stripe : Color.clear))
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { h in withAnimation(Motion.hover) { hover = h } }
    }
}

struct LeftoverRow: View {
    @EnvironmentObject var uninstaller: AppUninstaller
    let item: AppUninstaller.Leftover
    let striped: Bool
    @State private var hover = false

    var body: some View {
        HStack(spacing: 10) {
            NeutralCheckbox(state: item.include ? .on : .off, accessibilityLabel: item.name) {
                uninstaller.setInclude(!item.include, for: item.id)
            }
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 6) {
                    Text(item.name)
                        .font(.system(size: TypeScale.body))
                        .foregroundStyle(Color.strong)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    if item.confidence == .related {
                        CardboardPill(text: "By name", tone: .ochre)
                            .help("Matched by the app's name, not its identifier: check before removing")
                    }
                }
                Text(Format.path(item.url))
                    .font(.system(size: TypeScale.small))
                    .foregroundStyle(Color.quiet)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            Spacer(minLength: 8)
            Text(Format.size(item.size))
                .font(.system(size: TypeScale.body))
                .monospacedDigit()
                .foregroundStyle(Color.soft)
        }
        .padding(.horizontal, Layout.pageMargin)
        .padding(.vertical, 6)
        .background(hover ? Color.primary.opacity(0.05) : (striped ? Color.stripe : Color.clear))
        .onHover { h in withAnimation(Motion.hover) { hover = h } }
        .contextMenu {
            Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([item.url]) }
        }
    }
}
