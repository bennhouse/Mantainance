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
}

struct CleanerView: View {
    @EnvironmentObject var cleaner: JunkCleaner
    @State private var expanded: Set<Int> = []
    @State private var rowsBlocked = false
    @State private var unblockTask: Task<Void, Never>?

    var body: some View {
        ZStack {
            switch cleaner.phase {
            case .idle:
                RecessedWell(
                    symbol: "sparkles",
                    title: "Clean Up Your Mac",
                    message: "Looks for leftovers of uninstalled apps, caches, logs, developer junk, old device backups and the Trash. You review everything first, and what you remove goes to the Trash."
                ) {
                    RaisedButton(title: "Scan", symbol: "magnifyingglass") {
                        cleaner.scan(attended: true)
                    }
                }
            case .scanning:
                VStack(spacing: 12) {
                    Spinner(size: 14)
                    Text(cleaner.scanningCategory.map { "Scanning \($0.title.lowercased())..." } ?? "Scanning...")
                        .font(.system(size: TypeScale.body))
                        .foregroundStyle(Color.soft)
                    if !cleaner.items.isEmpty {
                        Text("\(cleaner.items.count) items so far - \(Format.size(cleaner.totalSize))")
                            .font(.system(size: TypeScale.small))
                            .monospacedDigit()
                            .foregroundStyle(Color.quiet)
                    }
                    QuietButton(title: "Cancel") { cleaner.reset() }
                        .padding(.top, 2)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            case .results:
                if cleaner.items.isEmpty {
                    RecessedWell(
                        symbol: "checkmark.seal",
                        title: "Nothing to Clean",
                        message: "Your Mac is tidy."
                    ) {
                        RaisedButton(title: "Scan Again") { cleaner.scan(attended: true) }
                    }
                } else {
                    results
                }
            case .cleaning:
                VStack(spacing: 12) {
                    Spinner(size: 14)
                    Text("Moving to the Trash...")
                        .font(.system(size: TypeScale.body))
                        .foregroundStyle(Color.soft)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            case let .done(freed, failed):
                RecessedWell(
                    symbol: failed > 0 ? "exclamationmark.triangle" : "checkmark.circle",
                    title: "\(Format.size(freed)) Freed",
                    message: (failed > 0 ? "\(failed) item\(failed == 1 ? "" : "s") couldn't be removed and stayed in place. " : "")
                        + "Removed items are in the Trash and can be recovered from there."
                ) {
                    RaisedButton(title: "Scan Again") { cleaner.scan(attended: true) }
                }
            }
        }
        .onDisappear { unblockTask?.cancel() }
    }

    private var groupedCategories: [(category: CleanerSupport.Category, items: [JunkCleaner.Item], size: Int64)] {
        let grouped = Dictionary(grouping: cleaner.items, by: \.category)
        return CleanerSupport.Category.allCases.compactMap { category in
            guard let items = grouped[category], !items.isEmpty else { return nil }
            return (category, items, items.reduce(0) { $0 + $1.size })
        }
    }

    private var results: some View {
        let groups = groupedCategories
        return ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                summary(groups: groups)
                    .padding(.horizontal, Layout.pageMargin)
                    .padding(.top, 22)
                    .padding(.bottom, 22)

                Hairline()

                ForEach(groups, id: \.category) { group in
                    CategorySection(
                        category: group.category,
                        items: group.items,
                        totalSize: group.size,
                        isOpen: expanded.contains(group.category.rawValue),
                        rowsBlocked: rowsBlocked,
                        toggleOpen: { toggleCategory(group.category) },
                        setCategoryInclude: { cleaner.setInclude($0, forCategory: group.category) },
                        setItemInclude: { cleaner.setInclude($1, for: $0) }
                    )
                    Hairline()
                }
            }
            .padding(.bottom, Layout.bottomPad)
            .overlayScroller()
        }
        .scrollIndicators(.never)
    }

    private func toggleCategory(_ category: CleanerSupport.Category) {
        rowsBlocked = true
        unblockTask?.cancel()
        withAnimation(Motion.anim(Motion.standard)) {
            if expanded.contains(category.rawValue) {
                expanded.remove(category.rawValue)
            } else {
                expanded.insert(category.rawValue)
            }
        }
        // Release row hit-testing after ~0.45 s so rows sliding under the pointer don't react (§9).
        unblockTask = Task {
            try? await Task.sleep(for: .milliseconds(450))
            if !Task.isCancelled { rowsBlocked = false }
        }
    }

    private func summary(groups: [(category: CleanerSupport.Category, items: [JunkCleaner.Item], size: Int64)]) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(Format.size(cleaner.selectedSize))
                        .font(.system(size: TypeScale.title, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(Color.strong)
                    Text("selected")
                        .font(.system(size: TypeScale.body))
                        .foregroundStyle(Color.quiet)
                }
                Spacer()
                Text("\(cleaner.selectedCount) of \(cleaner.items.count) items - \(Format.size(cleaner.totalSize)) found")
                    .font(.system(size: TypeScale.body))
                    .monospacedDigit()
                    .foregroundStyle(Color.quiet)
            }
            SegmentBar(parts: groups.enumerated().map { i, g in
                .init(label: g.category.title, value: Double(g.size), opacity: shade(i))
            }, total: Double(max(cleaner.totalSize, 1)), height: 7)
            ViewThatFits {
                HStack(spacing: 12) { legend(groups: groups) }
                VStack(alignment: .leading, spacing: 4) { legend(groups: groups) }
            }
        }
    }

    @ViewBuilder private func legend(groups: [(category: CleanerSupport.Category, items: [JunkCleaner.Item], size: Int64)]) -> some View {
        ForEach(Array(groups.enumerated()), id: \.element.category) { i, g in
            Legend(opacity: shade(i), label: g.category.title, value: Format.size(g.size))
        }
    }

    private func shade(_ i: Int) -> Double {
        let shades: [Double] = [0.65, 0.48, 0.34, 0.24, 0.17, 0.13, 0.10, 0.08]
        return shades[min(i, shades.count - 1)]
    }
}

/// Collapsible category directly on the page (§9).
private struct CategorySection: View {
    let category: CleanerSupport.Category
    let items: [JunkCleaner.Item]
    let totalSize: Int64
    let isOpen: Bool
    let rowsBlocked: Bool
    let toggleOpen: () -> Void
    let setCategoryInclude: (Bool) -> Void
    let setItemInclude: (UUID, Bool) -> Void
    @State private var headerHover = false

    private var bulkState: UninstallerSupport.BulkSelection {
        UninstallerSupport.BulkSelection(included: items.filter(\.include).count, total: items.count)
    }

    private var checkboxState: NeutralCheckbox.CheckState {
        switch bulkState {
        case .all: return .on
        case .some: return .mixed
        case .none: return .off
        }
    }

    var body: some View {
        let size = totalSize
        let expandable = category != .trash
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .center, spacing: 10) {
                NeutralCheckbox(state: checkboxState, accessibilityLabel: "Select \(category.title)") {
                    setCategoryInclude(bulkState.nextInclude)
                }
                Button {
                    if expandable { toggleOpen() }
                } label: {
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(alignment: .center, spacing: 7) {
                            if expandable {
                                Image(systemName: "chevron.right")
                                    .font(.system(size: 9, weight: .bold))
                                    .foregroundStyle(Color.quiet)
                                    .rotationEffect(.degrees(isOpen ? 90 : 0))
                                    .frame(width: 12)
                            }
                            Text(category.title)
                                .font(.system(size: TypeScale.large, weight: .semibold))
                                .foregroundStyle(headerHover && expandable ? Color.strong : Color.soft)
                            Text("\(items.count)")
                                .font(.system(size: TypeScale.body))
                                .monospacedDigit()
                                .foregroundStyle(Color.quiet)
                            Spacer(minLength: 8)
                            Text(Format.size(size))
                                .font(.system(size: TypeScale.body))
                                .monospacedDigit()
                                .foregroundStyle(Color.soft)
                        }
                        if isOpen || headerHover || !expandable {
                            Text(category.caption)
                                .font(.system(size: TypeScale.small))
                                .foregroundStyle(Color.quiet)
                                .lineLimit(2)
                                .fixedSize(horizontal: false, vertical: true)
                                .padding(.leading, expandable ? 19 : 0)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, Layout.pageMargin)
            .padding(.vertical, 14)
            .onHover { h in withAnimation(Motion.hover) { headerHover = h } }

            if isOpen, expandable {
                VStack(spacing: 0) {
                    ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                        CleanerItemRow(item: item, striped: !index.isMultiple(of: 2)) {
                            setItemInclude(item.id, $0)
                        }
                    }
                }
                .allowsHitTesting(!rowsBlocked)
                .padding(.bottom, 10)
                .transition(.opacity)
            }
        }
    }
}

struct CleanerItemRow: View {
    let item: JunkCleaner.Item
    let striped: Bool
    let setInclude: (Bool) -> Void
    @State private var hover = false

    var body: some View {
        HStack(spacing: 10) {
            NeutralCheckbox(state: item.include ? .on : .off, accessibilityLabel: item.name) {
                setInclude(!item.include)
            }
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 6) {
                    Text(item.name)
                        .font(.system(size: TypeScale.body))
                        .foregroundStyle(Color.strong)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    if !item.recommended {
                        CardboardPill(text: "Review", tone: .ochre)
                            .help("Not selected automatically: check it before removing")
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
        .padding(.leading, Layout.pageMargin + 22)
        .padding(.trailing, Layout.pageMargin)
        .padding(.vertical, 6)
        .background(hover ? Color.primary.opacity(0.05) : (striped ? Color.stripe : Color.clear))
        .onHover { h in withAnimation(Motion.hover) { hover = h } }
        .contextMenu {
            Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([item.url]) }
            Button("Copy Path") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(item.url.path, forType: .string)
            }
        }
    }
}
