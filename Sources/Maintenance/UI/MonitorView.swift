// SPDX-License-Identifier: GPL-3.0-or-later
import SwiftUI

/// Each section reads only its own properties from `LiveStats`, so a tick redraws only the
/// sections whose values actually changed.
struct MonitorView: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                PageHeader("Monitor") {
                    Text(SystemSampler.cpuName)
                        .font(.system(size: TypeScale.small))
                        .foregroundStyle(Color.quiet)
                        .lineLimit(1)
                }
                .padding(.horizontal, Layout.pageMargin)
                .padding(.top, 22)
                .padding(.bottom, 22)

                Band(0) {
                    HStack(alignment: .top, spacing: Layout.columnGap) {
                        CPUSection()
                            .frame(maxWidth: .infinity, alignment: .topLeading)
                        CoresSection()
                            .frame(maxWidth: .infinity, alignment: .topLeading)
                    }
                    .fixedSize(horizontal: false, vertical: true)
                }

                Band(1) {
                    MemorySection()
                }

                Band(2) {
                    HStack(alignment: .top, spacing: Layout.columnGap) {
                        TopProcesses(kind: .cpu)
                            .frame(maxWidth: .infinity, alignment: .topLeading)
                        TopProcesses(kind: .memory)
                            .frame(maxWidth: .infinity, alignment: .topLeading)
                    }
                }
            }
            .padding(.bottom, Layout.bottomPad)
            .overlayScroller()
        }
        .scrollIndicators(.never)
    }
}

private struct CPUSection: View {
    private var stats: LiveStats { .shared }

    var body: some View {
        let s = stats.system
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader("Processor") {
                HStack(spacing: 10) {
                    Text("User \(Format.percent(s.cpuUser))")
                    Text("System \(Format.percent(s.cpuSystem))")
                }
                .font(.system(size: TypeScale.small))
                .monospacedDigit()
                .foregroundStyle(Color.quiet)
            }
            BigValue(
                label: "Total",
                value: Format.percent(s.cpu).replacingOccurrences(of: "%", with: ""),
                unit: "%",
                badge: loadBadge(s.cpu)
            )
            Sparkline(values: stats.cpuHistory.values, opacity: 0.60, label: "100%")
                .frame(height: 68)
            // Always one line, also before the first reading, so nothing below moves when it arrives.
            HStack {
                Text(s.loadAverage.count == 3
                     ? "Load \(String(format: "%.2f  %.2f  %.2f", s.loadAverage[0], s.loadAverage[1], s.loadAverage[2]))"
                     : "Load -")
                Spacer()
                if let gpu = s.gpu {
                    Text("GPU \(Format.percent(gpu))")
                }
            }
            .font(.system(size: TypeScale.small))
            .monospacedDigit()
            .foregroundStyle(Color.quiet)
        }
        .frame(maxHeight: .infinity, alignment: .topLeading)
    }
}

private struct CoresSection: View {
    private var stats: LiveStats { .shared }

    var body: some View {
        let layout = SystemSampler.coreLayout
        let expectedCount = layout.map { $0.performance + $0.efficiency } ?? ProcessInfo.processInfo.processorCount
        let cores: [Double?] = stats.system.cores.isEmpty ? Array(repeating: nil, count: expectedCount) : stats.system.cores
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader("Cores")
            HStack(alignment: .bottom, spacing: 6) {
                ForEach(displayOrder(count: cores.count), id: \.self) { i in
                    let value = cores[i]
                    VStack(spacing: 4) {
                        LoadBar(value: value)
                            .frame(minHeight: 74, maxHeight: .infinity)
                        Text(coreLabel(i))
                            .font(.system(size: 10))
                            .monospacedDigit()
                            .foregroundStyle(Color.quiet)
                    }
                    .frame(maxWidth: .infinity)
                    .help("Core \(i + 1): \(Format.percent(value))")
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            if let layout {
                Text("\(layout.performance) performance and \(layout.efficiency) efficiency cores")
                    .font(.system(size: TypeScale.small))
                    .foregroundStyle(Color.quiet)
            }
        }
        .frame(maxHeight: .infinity, alignment: .topLeading)
    }

    private func displayOrder(count: Int) -> [Int] {
        let types = SystemSampler.coreTypes
        guard types.count == count else { return Array(0..<count) }
        return (0..<count).filter { types[$0] == "P" } + (0..<count).filter { types[$0] != "P" }
    }

    private func coreLabel(_ i: Int) -> String {
        let types = SystemSampler.coreTypes
        guard i < types.count else { return "\(i + 1)" }
        let kind = types[i]
        let n = types[...i].filter { $0 == kind }.count
        return "\(kind)\(n)"
    }
}

private struct MemorySection: View {
    private var stats: LiveStats { .shared }

    var body: some View {
        let m = stats.system.memory
        VStack(alignment: .leading, spacing: 14) {
            SectionHeader("Memory") {
                PressureBadge(pressure: m?.pressure ?? .unknown)
            }
            HStack(alignment: .top, spacing: 24) {
                VStack(alignment: .leading, spacing: 3) {
                    BigValue(
                        label: "Used",
                        value: m.map { Format.memory($0.used) } ?? "-"
                    )
                    Text("of \(m.map { Format.memory($0.total) } ?? "-")")
                        .font(.system(size: TypeScale.body))
                        .monospacedDigit()
                        .foregroundStyle(Color.quiet)
                    // Reserved before the first reading (m == nil) so the section keeps its height.
                    if m == nil || m?.swapUsed != nil {
                        Text("Swap \(m?.swapUsed.map { Format.memory($0) } ?? "-")")
                            .font(.system(size: TypeScale.small))
                            .monospacedDigit()
                            .foregroundStyle(Color.quiet)
                    }
                }
                .frame(width: 132, alignment: .leading)

                Sparkline(
                    values: stats.memoryHistory.values,
                    opacity: 0.55,
                    label: m.map { Format.memory($0.total) }
                )
                .frame(height: 76)
                .frame(maxWidth: .infinity)

                if let m {
                    VStack(alignment: .leading, spacing: 10) {
                        SegmentBar(parts: [
                            .init(label: "App", value: Double(m.app), opacity: 0.62),
                            .init(label: "Wired", value: Double(m.wired), opacity: 0.40),
                            .init(label: "Compressed", value: Double(m.compressed), opacity: 0.24),
                            .init(label: "Cached", value: Double(m.cached), opacity: 0.11),
                        ], total: Double(m.total), height: 7)
                        Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 5) {
                            GridRow {
                                Legend(opacity: 0.62, label: "App", value: Format.memory(m.app))
                                Legend(opacity: 0.40, label: "Wired", value: Format.memory(m.wired))
                            }
                            GridRow {
                                Legend(opacity: 0.24, label: "Compressed", value: Format.memory(m.compressed))
                                Legend(opacity: 0.11, label: "Cached", value: Format.memory(m.cached))
                            }
                        }
                    }
                    .frame(width: 260, alignment: .leading)
                } else {
                    // Same width before the first reading, so the graph doesn't narrow when it arrives.
                    Color.clear.frame(width: 260, height: 1)
                }
            }
        }
    }
}

private struct TopProcesses: View {
    enum Kind { case cpu, memory }
    let kind: Kind
    private var stats: LiveStats { .shared }

    var body: some View {
        switch kind {
        case .cpu:
            ProcessList(title: "Top Apps - CPU", rows: stats.topCPU,
                        value: { String(format: "%.1f%%", $0.value) }, empty: "Measuring...")
        case .memory:
            ProcessList(title: "Top Apps - Memory", rows: stats.topMemory,
                        value: { Format.memory($0.value) }, empty: "Reading...")
        }
    }
}

struct PressureBadge: View {
    let pressure: MemoryPressure

    var body: some View {
        switch pressure {
        case .critical:
            CardboardPill(text: "Pressure: \(pressure.rawValue)", tone: .red)
        case .warning:
            CardboardPill(text: "Pressure: \(pressure.rawValue)", tone: .ochre)
        case .normal, .unknown:
            Text("Pressure: \(pressure.rawValue)")
                .font(.system(size: TypeScale.small))
                .foregroundStyle(Color.quiet)
        }
    }
}

/// Top resource-using apps. Read-only striped list directly on the page (§9).
struct ProcessList: View {
    let title: String
    let rows: [ProcessUsage]
    let value: (ProcessUsage) -> String
    let empty: String

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeader(title)
            if rows.isEmpty {
                Text(empty)
                    .font(.system(size: TypeScale.body))
                    .foregroundStyle(Color.quiet)
                    .frame(maxWidth: .infinity, minHeight: 56, alignment: .leading)
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                        HStack(spacing: 8) {
                            Image(nsImage: ResponsibleProcess.icon(for: row.pid))
                                .resizable()
                                .frame(width: 16, height: 16)
                            Text(row.name)
                                .font(.system(size: TypeScale.body))
                                .foregroundStyle(Color.strong)
                                .lineLimit(1)
                                .truncationMode(.tail)
                            if row.processCount > 1 {
                                Text("\(row.processCount)")
                                    .font(.system(size: TypeScale.small))
                                    .monospacedDigit()
                                    .foregroundStyle(Color.quiet)
                                    .padding(.horizontal, 5)
                                    .padding(.vertical, 1)
                                    .background(Capsule().fill(Color.primary.opacity(0.06)))
                                    .help("\(row.processCount) processes")
                            }
                            Spacer(minLength: 6)
                            Text(value(row))
                                .font(.system(size: TypeScale.body))
                                .monospacedDigit()
                                .foregroundStyle(Color.soft)
                        }
                        .padding(.horizontal, 8)
                        .frame(height: 26)
                        .background(index.isMultiple(of: 2) ? Color.clear : Color.stripe)
                    }
                }
            }
        }
    }
}
