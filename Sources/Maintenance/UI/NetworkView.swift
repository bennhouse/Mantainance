// SPDX-License-Identifier: GPL-3.0-or-later
import SwiftUI

/// Each section reads only its own data and redraws independently.
struct NetworkView: View {
    private var stats: LiveStats { .shared }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                PageHeader("Network")
                    .padding(.horizontal, Layout.pageMargin)
                    .padding(.top, 22)
                    .padding(.bottom, 22)

                Band(0) {
                    TrafficSection()
                }

                Band(1) {
                    HStack(alignment: .top, spacing: Layout.columnGap) {
                        SpeedTestSection()
                            .frame(maxWidth: .infinity, alignment: .topLeading)
                        ConnectionSection()
                            .frame(maxWidth: .infinity, alignment: .topLeading)
                    }
                }

                Band(2) {
                    NetworkAppsSection()
                }
            }
            .padding(.bottom, Layout.bottomPad)
            .overlayScroller()
            // The connection details decide the page's height: until they arrive (only if the app
            // opens straight on Network, otherwise they're read at launch) show the page whole, not growing.
            .opacity(stats.interfacesLoaded ? 1 : 0)
            .animation(Motion.anim(Motion.standard), value: stats.interfacesLoaded)
        }
        .scrollIndicators(.never)
    }
}

private struct TrafficSection: View {
    private var stats: LiveStats { .shared }
    @State private var peakHover = false

    var body: some View {
        let n = stats.network
        let top = max(stats.downHistory.values.max() ?? 0, stats.upHistory.values.max() ?? 0, 1024)
        VStack(alignment: .leading, spacing: 14) {
            SectionHeader("Live Traffic")
            HStack(alignment: .bottom, spacing: 28) {
                BigValue(label: "Download", value: Format.rate(n.downBytesPerSec))
                BigValue(label: "Upload", value: Format.rate(n.upBytesPerSec))
                Spacer()
                VStack(alignment: .trailing, spacing: 3) {
                    Button { stats.resetPeaks() } label: {
                        Text("Peak ↓ \(Format.rate(stats.peakDown))  ↑ \(Format.rate(stats.peakUp))")
                            .foregroundStyle(peakHover ? Color.strong : Color.quiet)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(RoundedRectangle(cornerRadius: 4).fill(Color.primary.opacity(peakHover ? 0.08 : 0)))
                    }
                    .buttonStyle(.plain)
                    .onHover { h in withAnimation(Motion.hover) { peakHover = h } }
                    .help("Click to reset peak speeds")

                    Text("This session ↓ \(Format.size(Int64(clamping: n.sessionDown)))  ↑ \(Format.size(Int64(clamping: n.sessionUp)))")
                        .foregroundStyle(Color.quiet)
                        .padding(.horizontal, 5)
                    Text("Since startup ↓ \(Format.size(Int64(clamping: n.bootDown)))  ↑ \(Format.size(Int64(clamping: n.bootUp)))")
                        .foregroundStyle(Color.quiet)
                        .padding(.horizontal, 5)
                }
                .font(.system(size: TypeScale.small))
                .monospacedDigit()
            }

            ZStack {
                Sparkline(values: stats.downHistory.values, maxValue: top, opacity: 0.62,
                          label: "max \(Format.rate(top))")
                Sparkline(values: stats.upHistory.values, maxValue: top, opacity: 0.34,
                          filled: false, dashed: true, reserveLabelSpace: true)
            }
            .frame(height: 82)

            HStack(spacing: 14) {
                Legend(opacity: 0.62, label: "Download")
                Legend(opacity: 0.40, dashed: true, label: "Upload")
            }
        }
    }
}

private struct SpeedTestSection: View {
    @ObservedObject var speedTest = SpeedTest.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            SectionHeader("Speed Test")
            HStack(alignment: .top, spacing: 0) {
                testValue("Latency", speedTest.latencyMs.map { String(format: "%.0f", $0) }, "ms",
                          active: speedTest.phase == .latency)
                testValue("Download", speedTest.downloadMbps.map { Format.mbps($0) }, "Mbps",
                          active: speedTest.phase == .download)
                testValue("Upload", speedTest.uploadMbps.map { Format.mbps($0) }, "Mbps",
                          active: speedTest.phase == .upload)
            }
            HStack(spacing: 10) {
                if speedTest.isRunning {
                    QuietButton(title: "Stop") { speedTest.cancel() }
                        .keyboardShortcut("t")
                    Spinner(size: 12)
                } else {
                    RaisedButton(title: "Run Test", symbol: "play.fill") { speedTest.start() }
                        .keyboardShortcut("t")
                        .help("Run Speed Test (⌘T)")
                }
                Text(phaseText)
                    .font(.system(size: TypeScale.small))
                    .foregroundStyle(Color.quiet)
                    .lineLimit(2)
            }
            Text("Measures against Cloudflare (speed.cloudflare.com), about 15 seconds. The upload sends only zeros.")
                .font(.system(size: TypeScale.small))
                .foregroundStyle(Color.quiet)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var phaseText: String {
        switch speedTest.phase {
        case .idle: return "Ready"
        case .latency: return "Measuring latency..."
        case .download: return "Measuring download..."
        case .upload: return "Measuring upload..."
        case .done: return "Done"
        case .failed(let message): return "Failed: \(message)"
        }
    }

    private func testValue(_ label: String, _ value: String?, _ unit: String, active: Bool) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label)
                .font(.system(size: TypeScale.small, weight: active ? .medium : .regular))
                .foregroundStyle(active ? Color.strong : Color.quiet)
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(value ?? "-")
                    .font(.system(size: 22, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(Color.strong)
                Text(unit)
                    .font(.system(size: TypeScale.small))
                    .foregroundStyle(Color.quiet)
            }
            .opacity(active ? 0.50 : 1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct ConnectionSection: View {
    private var stats: LiveStats { .shared }
    @ObservedObject private var wifiName = WiFiName.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            // The button floats over the title row, so the title sits exactly where Speed Test's does.
            SectionHeader("Connection")
                .overlay(alignment: .topTrailing) {
                    IconButton(symbol: "arrow.clockwise", size: 24, symbolSize: 11, weight: .medium,
                               label: "Refresh connection details") {
                        stats.refreshInterfaces()
                    }
                    .offset(y: -1)
                }
            if stats.interfaces.isEmpty {
                Text("No active connection")
                    .font(.system(size: TypeScale.body))
                    .foregroundStyle(Color.quiet)
            }
            ForEach(stats.interfaces) { i in
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        Text(i.displayName)
                            .font(.system(size: TypeScale.body, weight: .medium))
                            .foregroundStyle(Color.strong)
                        Text(i.bsdName)
                            .font(.system(size: TypeScale.small))
                            .foregroundStyle(Color.quiet)
                        if i.isPrimary {
                            Text("Primary")
                                .font(.system(size: TypeScale.small, weight: .medium))
                                .foregroundStyle(Color.soft)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 1)
                                .background(Capsule().fill(Color.primary.opacity(0.07)))
                        }
                    }
                    if let network = i.wifi {
                        if let network {
                            HStack(spacing: 5) {
                                Image(systemName: "wifi")
                                    .font(.system(size: 11))
                                    .foregroundStyle(Color.quiet)
                                Text(network)
                                    .font(.system(size: TypeScale.body))
                                    .foregroundStyle(Color.strong)
                                    .textSelection(.enabled)
                                    .lineLimit(1)
                            }
                        } else if wifiName.state != .granted {
                            HStack(spacing: 6) {
                                Image(systemName: "wifi")
                                    .font(.system(size: 11))
                                    .foregroundStyle(Color.quiet)
                                Text("Network name hidden by macOS")
                                    .font(.system(size: TypeScale.small))
                                    .foregroundStyle(Color.quiet)
                                QuietButton(title: wifiName.state == .denied ? "Open Settings" : "Show",
                                            size: TypeScale.small) {
                                    wifiName.request()
                                }
                                .help("macOS treats the Wi-Fi name as location data: allow Location for Maintenance to see it.")
                            }
                        }
                    }
                    ForEach(i.addresses, id: \.self) { a in
                        Text(a)
                            .font(.system(size: TypeScale.small))
                            .monospacedDigit()
                            .foregroundStyle(Color.quiet)
                            .textSelection(.enabled)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                }
            }
            if stats.router != nil || !stats.dns.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    if let router = stats.router { InfoRow(label: "Router", value: router) }
                    if !stats.dns.isEmpty { InfoRow(label: "DNS", value: stats.dns.prefix(2).joined(separator: ", ")) }
                }
                .padding(.top, 6)
            }
        }
    }
}

private struct NetworkAppsSection: View {
    private var stats: LiveStats { .shared }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeader("Apps Using the Network")
            if stats.networkApps.isEmpty {
                Text("Measuring... apps appear here while they send or receive data.")
                    .font(.system(size: TypeScale.body))
                    .foregroundStyle(Color.quiet)
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(stats.networkApps.enumerated()), id: \.element.pid) { index, row in
                        HStack(spacing: 8) {
                            Image(nsImage: ResponsibleProcess.icon(for: row.pid))
                                .resizable()
                                .frame(width: 16, height: 16)
                            Text(row.name)
                                .font(.system(size: TypeScale.body))
                                .foregroundStyle(Color.strong)
                                .lineLimit(1)
                                .truncationMode(.tail)
                            Spacer()
                            Text("↓ \(Format.rate(row.down))")
                                .font(.system(size: TypeScale.body))
                                .monospacedDigit()
                                .foregroundStyle(Color.soft)
                                .frame(width: 96, alignment: .trailing)
                            Text("↑ \(Format.rate(row.up))")
                                .font(.system(size: TypeScale.body))
                                .monospacedDigit()
                                .foregroundStyle(Color.quiet)
                                .frame(width: 96, alignment: .trailing)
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
