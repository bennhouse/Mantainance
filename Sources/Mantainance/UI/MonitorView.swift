// SPDX-License-Identifier: GPL-3.0-or-later
import SwiftUI

/// Ogni scheda è una vista a sé che legge solo i propri dati: con l'osservazione fine di
/// LiveStats, una lettura ridisegna solo le schede i cui valori sono davvero cambiati.
struct MonitorView: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .top, spacing: 14) {
                    CPUCard()
                    CoresCard()
                }
                .fixedSize(horizontal: false, vertical: true)
                MemoryCard()
                HStack(alignment: .top, spacing: 14) {
                    TopProcesses(kind: .cpu)
                    TopProcesses(kind: .memory)
                }
                .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, Layout.gutter)
            .padding(.top, Layout.detailTop)
            .padding(.bottom, Layout.gutter)
        }
        .scrollIndicators(.never)
    }
}

private struct CPUCard: View {
    private var stats: LiveStats { .shared }

    var body: some View {
        let s = stats.system
        Card("Processor", symbol: "cpu") {
            HStack(alignment: .bottom) {
                BigValue(label: "Total", value: Format.percent(s.cpu).replacingOccurrences(of: "%", with: ""),
                         unit: "%", color: loadColor(s.cpu))
                Spacer()
                VStack(alignment: .trailing, spacing: 2) {
                    Text("User \(Format.percent(s.cpuUser))")
                    Text("System \(Format.percent(s.cpuSystem))")
                }
                .font(.caption).monospacedDigit().tone(.secondary)
            }
            Sparkline(values: stats.cpuHistory.values, color: Palette.blue, label: "100%").frame(height: 64)
            HStack {
                if s.loadAverage.count == 3 {
                    Text("Load \(String(format: "%.2f  %.2f  %.2f", s.loadAverage[0], s.loadAverage[1], s.loadAverage[2]))")
                }
                Spacer()
                if let gpu = s.gpu { Text("GPU \(Format.percent(gpu))") }
            }
            .font(.caption).monospacedDigit().tone(.secondary)
        }
    }
}

/// Memoria in orizzontale: a sinistra quanta ne è usata e la pressione, al centro l'andamento,
/// a destra di cosa è fatta.
private struct MemoryCard: View {
    private var stats: LiveStats { .shared }

    var body: some View {
        let m = stats.system.memory
        Card("Memory", symbol: "memorychip",
             trailing: m.map { AnyView(PressureBadge(pressure: $0.pressure)) }) {
            HStack(alignment: .top, spacing: 20) {
                VStack(alignment: .leading, spacing: 4) {
                    BigValue(label: "Used", value: m.map { Format.memory($0.used) } ?? "—",
                             color: loadColor(m?.pressure.fraction))
                    Text("of \(m.map { Format.memory($0.total) } ?? "—")").font(.callout).tone(.secondary)
                    if let swap = m?.swapUsed {
                        Text("Swap \(Format.memory(swap))").font(.caption).monospacedDigit().tone(.tertiary)
                    }
                }
                .frame(width: 130, alignment: .leading)
                Sparkline(values: stats.memoryHistory.values, color: Palette.lavender,
                          label: m.map { Format.memory($0.total) })
                    .frame(height: 74)
                    .frame(maxWidth: .infinity)
                if let m {
                    VStack(alignment: .leading, spacing: 8) {
                        SegmentBar(parts: [
                            .init(label: "App", value: Double(m.app), color: Palette.lavender),
                            .init(label: "Wired", value: Double(m.wired), color: Palette.lavender.opacity(0.62)),
                            .init(label: "Compressed", value: Double(m.compressed), color: Palette.lavender.opacity(0.36)),
                            .init(label: "Cached", value: Double(m.cached), color: Palette.neutral),
                        ], total: Double(m.total), height: 8)
                        Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 4) {
                            GridRow {
                                Legend(color: Palette.lavender, label: "App", value: Format.memory(m.app))
                                Legend(color: Palette.lavender.opacity(0.62), label: "Wired", value: Format.memory(m.wired))
                            }
                            GridRow {
                                Legend(color: Palette.lavender.opacity(0.36), label: "Compressed", value: Format.memory(m.compressed))
                                Legend(color: Palette.neutral, label: "Cached", value: Format.memory(m.cached))
                            }
                        }
                    }
                    .frame(width: 270, alignment: .leading)
                }
            }
        }
    }
}

private struct CoresCard: View {
    private var stats: LiveStats { .shared }

    var body: some View {
        let cores = stats.system.cores
        let layout = SystemSampler.coreLayout
        Card("Cores", symbol: "square.grid.3x3",
             trailing: AnyView(Text(SystemSampler.cpuName).font(.caption).tone(.secondary).lineLimit(1))) {
            // Le barre riempiono la scheda, alta quanto quella del processore accanto.
            HStack(alignment: .bottom, spacing: 6) {
                ForEach(displayOrder(count: cores.count), id: \.self) { i in
                    let value = cores[i]
                    VStack(spacing: 4) {
                        LoadBar(value: value, color: loadTint(value) ?? Palette.blue)
                            .frame(minHeight: 54, maxHeight: .infinity)
                        Text(coreLabel(i, layout: layout)).font(.system(size: 9)).monospacedDigit().tone(.tertiary)
                    }
                    .frame(maxWidth: .infinity)
                    .help("Core \(i + 1): \(Format.percent(value))")
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            if let layout {
                Text("\(layout.performance) performance and \(layout.efficiency) efficiency cores")
                    .font(.caption).tone(.secondary)
            }
        }
    }

    /// Prima i core di prestazioni (P), poi quelli di efficienza (E); ognuno nel suo ordine.
    private func displayOrder(count: Int) -> [Int] {
        let types = SystemSampler.coreTypes
        guard types.count == count else { return Array(0..<count) }
        return (0..<count).filter { types[$0] == "P" } + (0..<count).filter { types[$0] != "P" }
    }

    /// «E» o «P» col numero del core in quel gruppo, dal tipo che il sistema dichiara per ogni
    /// core; senza (Mac Intel) solo il numero.
    private func coreLabel(_ i: Int, layout: (performance: Int, efficiency: Int)?) -> String {
        let types = SystemSampler.coreTypes
        guard i < types.count else { return "\(i + 1)" }
        let kind = types[i]
        let n = types[...i].filter { $0 == kind }.count
        return "\(kind)\(n)"
    }
}

private struct TopProcesses: View {
    enum Kind { case cpu, memory }
    let kind: Kind
    private var stats: LiveStats { .shared }

    var body: some View {
        switch kind {
        case .cpu:
            ProcessList(title: "CPU", symbol: "cpu", rows: stats.topCPU,
                        value: { String(format: "%.1f%%", $0.value) }, empty: "Measuring…")
        case .memory:
            ProcessList(title: "Memory", symbol: "memorychip", rows: stats.topMemory,
                        value: { Format.memory($0.value) }, empty: "Reading…")
        }
    }
}

struct PressureBadge: View {
    let pressure: MemoryPressure
    var body: some View {
        let color: Color = pressure == .critical ? Palette.rose : pressure == .warning ? Palette.amber : Palette.neutral
        HStack(spacing: 5) {
            Circle().fill(color).frame(width: 6, height: 6)
            Text("Pressure: \(pressure.rawValue)").tone(.secondary)
        }
        .font(.caption)
        .padding(.horizontal, 7).padding(.vertical, 2)
        .background(Capsule().fill(Color.primary.opacity(0.06)))
    }
}

/// Le app che usano di più una risorsa. Solo lettura: niente pulsanti per chiudere processi.
struct ProcessList: View {
    let title: String
    let symbol: String
    let rows: [ProcessUsage]
    let value: (ProcessUsage) -> String
    let empty: String

    var body: some View {
        Card("Top apps · \(title)", symbol: symbol) {
            if rows.isEmpty {
                Text(empty).font(.callout).tone(.secondary).frame(maxWidth: .infinity, minHeight: 60)
            } else {
                VStack(spacing: 6) {
                    ForEach(rows) { row in
                        HStack(spacing: 8) {
                            Image(nsImage: ResponsibleProcess.icon(for: row.pid))
                                .frame(width: 18, height: 18)
                            Text(row.name).lineLimit(1).truncationMode(.tail)
                            if row.processCount > 1 {
                                Text("\(row.processCount)").font(.caption2).monospacedDigit().tone(.secondary)
                                    .padding(.horizontal, 5)
                                    .background(Capsule().fill(Color.primary.opacity(0.08)))
                                    .help("\(row.processCount) processes")
                            }
                            Spacer(minLength: 6)
                            Text(value(row)).monospacedDigit().tone(.secondary)
                        }
                        .font(.callout)
                    }
                }
            }
        }
    }
}
