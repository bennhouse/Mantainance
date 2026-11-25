// SPDX-License-Identifier: GPL-3.0-or-later
import SwiftUI

/// Come nel Monitor, ogni scheda legge solo i propri dati e si ridisegna da sola.
struct NetworkView: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                TrafficCard()
                HStack(alignment: .top, spacing: 14) {
                    SpeedTestCard()
                    ConnectionCard()
                }
                NetworkAppsCard()
            }
            .padding(.horizontal, Layout.gutter)
            .padding(.top, Layout.detailTop)
            .padding(.bottom, Layout.gutter)
        }
        .scrollIndicators(.never)
    }
}

private struct TrafficCard: View {
    private var stats: LiveStats { .shared }

    var body: some View {
        let n = stats.network
        let top = max(stats.downHistory.values.max() ?? 0, stats.upHistory.values.max() ?? 0, 1024)
        return Card("Live Traffic", symbol: "arrow.up.arrow.down") {
            HStack(alignment: .bottom, spacing: 24) {
                BigValue(label: "Download", value: Format.rate(n.downBytesPerSec))
                BigValue(label: "Upload", value: Format.rate(n.upBytesPerSec))
                Spacer()
                VStack(alignment: .trailing, spacing: 2) {
                    // Un clic azzera i picchi; l'aspetto resta quello di una riga di testo.
                    Text("Peak ↓ \(Format.rate(stats.peakDown))  ↑ \(Format.rate(stats.peakUp))")
                        .contentShape(Rectangle())
                        .onTapGesture { stats.resetPeaks() }
                        .help("Click to reset the peak speeds")
                    Text("This session ↓ \(Format.size(Int64(clamping: n.sessionDown)))  ↑ \(Format.size(Int64(clamping: n.sessionUp)))")
                    Text("Since startup ↓ \(Format.size(Int64(clamping: n.bootDown)))  ↑ \(Format.size(Int64(clamping: n.bootUp)))")
                }
                .font(.caption).monospacedDigit().tone(.secondary)
            }
            ZStack {
                Sparkline(values: stats.downHistory.values, maxValue: top, color: Palette.blue,
                          label: "max \(Format.rate(top))")
                Sparkline(values: stats.upHistory.values, maxValue: top, color: Palette.peach, filled: false)
            }
            .frame(height: 80)
            HStack(spacing: 12) {
                Legend(color: Palette.blue, label: "Download", value: "")
                Legend(color: Palette.peach, label: "Upload", value: "")
            }
        }
    }}

private struct SpeedTestCard: View {
    private var stats: LiveStats { .shared }
    @ObservedObject var speedTest = SpeedTest.shared

    var body: some View {
        Card("Speed Test", symbol: "speedometer") {
            HStack(alignment: .top, spacing: 0) {
                testValue("Latency", speedTest.latencyMs.map { String(format: "%.0f", $0) }, "ms",
                          active: speedTest.phase == .latency)
                testValue("Download", speedTest.downloadMbps.map { Format.mbps($0) }, "Mbps",
                          active: speedTest.phase == .download)
                testValue("Upload", speedTest.uploadMbps.map { Format.mbps($0) }, "Mbps",
                          active: speedTest.phase == .upload)
            }
            HStack(spacing: 8) {
                if speedTest.isRunning {
                    Button(role: .cancel) { speedTest.cancel() } label: { Label("Stop", systemImage: "stop.fill") }
                    ProgressView().controlSize(.small)
                } else {
                    Button { speedTest.start() } label: { Label("Run Test", systemImage: "play.fill") }
                }
                Text(phaseText).font(.caption).tone(.secondary).lineLimit(2)
            }
            Text("Measures against Cloudflare (speed.cloudflare.com), about 15 seconds. The upload sends only zeros.")
                .font(.caption2).tone(.tertiary).fixedSize(horizontal: false, vertical: true)
        }
    }

    private var phaseText: String {
        switch speedTest.phase {
        case .idle: return "Ready"
        case .latency: return "Measuring latency…"
        case .download: return "Measuring download…"
        case .upload: return "Measuring upload…"
        case .done: return "Done"
        case .failed(let message): return "Failed: \(message)"
        }
    }

    private func testValue(_ label: String, _ value: String?, _ unit: String, active: Bool) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).font(.caption).tone(active ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(.secondary))
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(value ?? "—").font(.system(size: 24, weight: .semibold, design: .rounded)).monospacedDigit()
                Text(unit).font(.caption).tone(.secondary)
            }
            .opacity(active ? 0.55 : 1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }}

private struct ConnectionCard: View {
    private var stats: LiveStats { .shared }
    @ObservedObject private var wifiName = WiFiName.shared

    var body: some View {
        Card("Connection", symbol: "point.3.connected.trianglepath.dotted",
             trailing: AnyView(Button { stats.refreshInterfaces() } label: { Image(systemName: "arrow.clockwise") }
                .buttonStyle(.borderless).help("Refresh"))) {
            if stats.interfaces.isEmpty {
                Text("No active connection").font(.callout).tone(.secondary)
            }
            ForEach(stats.interfaces) { i in
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(i.displayName).font(.callout.weight(.medium))
                        Text(i.bsdName).font(.caption).tone(.tertiary)
                        if i.isPrimary {
                            Text("Primary").font(.caption2)
                                .padding(.horizontal, 5).padding(.vertical, 1)
                                .tone(.secondary)
                                .background(Capsule().fill(Color.primary.opacity(0.07)))
                        }
                    }
                    if let network = i.wifi {
                        if let network {
                            HStack(spacing: 5) {
                                Image(systemName: "wifi").font(.caption)
                                Text(network).font(.callout).textSelection(.enabled).lineLimit(1)
                            }
                            .tone(.primary)
                        } else if wifiName.state != .granted {
                            HStack(spacing: 6) {
                                Image(systemName: "wifi").font(.caption)
                                Text("Network name hidden by macOS").font(.caption)
                                Button(wifiName.state == .denied ? "Open Settings" : "Show") { wifiName.request() }
                                    .controlSize(.mini)
                                    .help("macOS treats the Wi-Fi name as location data: allow Location for Mantainance to see it.")
                            }
                            .tone(.secondary)
                        }
                    }
                    ForEach(i.addresses, id: \.self) { a in
                        Text(a).font(.caption).monospacedDigit().tone(.secondary).textSelection(.enabled)
                            .lineLimit(1).truncationMode(.middle)
                    }
                }
            }
            if stats.router != nil || !stats.dns.isEmpty { Divider() }
            if let router = stats.router { InfoRow(label: "Router", value: router) }
            if !stats.dns.isEmpty { InfoRow(label: "DNS", value: stats.dns.prefix(2).joined(separator: ", ")) }
        }
    }}

private struct NetworkAppsCard: View {
    private var stats: LiveStats { .shared }

    var body: some View {
        Card("Apps Using the Network", symbol: "app.connected.to.app.below.fill") {
            if stats.networkApps.isEmpty {
                Text("Measuring… apps appear here while they send or receive data.")
                    .font(.callout).tone(.secondary).frame(maxWidth: .infinity, minHeight: 50)
            } else {
                VStack(spacing: 6) {
                    ForEach(stats.networkApps, id: \.pid) { row in
                        HStack(spacing: 8) {
                            Image(nsImage: ResponsibleProcess.icon(for: row.pid)).frame(width: 18, height: 18)
                            Text(row.name).lineLimit(1)
                            Spacer()
                            Text("↓ \(Format.rate(row.down))").frame(width: 90, alignment: .trailing)
                            Text("↑ \(Format.rate(row.up))").frame(width: 90, alignment: .trailing)
                        }
                        .font(.callout).monospacedDigit()
                    }
                }
            }
        }
    }}

