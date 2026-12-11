// SPDX-License-Identifier: GPL-3.0-or-later
import SwiftUI

/// Fixed Reeder layout dimensions ("Linee guida estetica - Reeder.md" §4, §6).
enum Layout {
    static let sidebarWidth: CGFloat = 220
    static let sidebarMargin: CGFloat = 14
    static let pageMargin: CGFloat = 28
    static let sectionGap: CGFloat = 28
    /// Between two blocks side by side in a Band: wider than sectionGap, since no rule separates them.
    static let columnGap: CGFloat = 44
    static let bottomPad: CGFloat = 40
    static let statusBarHeight: CGFloat = 28
    static let detailMinWidth: CGFloat = 680
}

// MARK: - Typography & Rows

/// Page title at the top of a content section (21 pt semibold, §5).
struct PageHeader<Trailing: View>: View {
    let title: String
    @ViewBuilder var trailing: Trailing

    init(_ title: String, @ViewBuilder trailing: () -> Trailing = { EmptyView() }) {
        self.title = title
        self.trailing = trailing()
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(title)
                .font(.system(size: TypeScale.title, weight: .semibold))
                .foregroundStyle(Color.strong)
            Spacer(minLength: 8)
            trailing
        }
    }
}

/// Section title directly on the page (17 pt semibold).
struct SectionHeader<Trailing: View>: View {
    let title: String
    @ViewBuilder var trailing: Trailing

    init(_ title: String, @ViewBuilder trailing: () -> Trailing = { EmptyView() }) {
        self.title = title
        self.trailing = trailing()
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(title)
                .font(.system(size: TypeScale.popup, weight: .semibold))
                .foregroundStyle(Color.strong)
            Spacer(minLength: 8)
            trailing
        }
    }
}

/// One row of blocks on Monitor and Network: full width, edge to edge, alternating with the page
/// like the rows of Tag's list (the first row and every other one after it get the faint `stripe`). The stripes alone tell the rows
/// apart: no rules between or inside them.
struct Band<Content: View>: View {
    let index: Int
    @ViewBuilder var content: Content

    init(_ index: Int, @ViewBuilder content: () -> Content) {
        self.index = index
        self.content = content()
    }

    var body: some View {
        content
            .padding(.horizontal, Layout.pageMargin)
            .padding(.vertical, 26)
            .frame(maxWidth: .infinity, alignment: .topLeading)
            .background(index.isMultiple(of: 2) ? Color.stripe : Color.clear)
    }
}

/// Primary metric figure with small label above.
struct BigValue: View {
    let label: String
    let value: String
    var unit: String? = nil
    var badge: (text: String, tone: Cardboard)? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label)
                .font(.system(size: TypeScale.small))
                .foregroundStyle(Color.quiet)
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(value)
                    .font(.system(size: 24, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(Color.strong)
                if let unit {
                    Text(unit)
                        .font(.system(size: TypeScale.body))
                        .foregroundStyle(Color.quiet)
                }
                if let badge {
                    CardboardPill(text: badge.text, tone: badge.tone)
                        .padding(.leading, 4)
                }
            }
        }
    }
}

/// Key/value pair on a single line.
struct InfoRow: View {
    let label: String
    let value: String

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(label)
                .font(.system(size: TypeScale.body))
                .foregroundStyle(Color.quiet)
            Spacer(minLength: 12)
            Text(value)
                .font(.system(size: TypeScale.body))
                .monospacedDigit()
                .foregroundStyle(Color.soft)
                .textSelection(.enabled)
                .lineLimit(1)
                .truncationMode(.middle)
        }
    }
}

// MARK: - Charts (Neutral System Tones, §1.2)

/// Live readings sparkline: neutral hairline stroke with soft area fill, single Canvas pass.
struct Sparkline: View {
    let values: [Double]
    var maxValue: Double? = 1
    var opacity: Double = 0.60
    var capacity: Int = 90
    var filled = true
    var dashed = false
    var label: String? = nil
    var reserveLabelSpace = false

    var body: some View {
        ZStack(alignment: .topTrailing) {
            Canvas { context, size in
                let top = max(maxValue ?? (values.max() ?? 1), 0.000_001)
                let step = size.width / CGFloat(max(1, capacity - 1))
                let offset = CGFloat(capacity - values.count) * step
                let inset: CGFloat = (label != nil || reserveLabelSpace) ? 15 : 1
                let h = max(1, size.height - inset - 1)
                if label != nil {
                    var guide = Path()
                    guide.move(to: CGPoint(x: 0, y: inset))
                    guide.addLine(to: CGPoint(x: size.width, y: inset))
                    context.stroke(guide, with: .color(Color.line), style: StrokeStyle(lineWidth: 1, dash: [2, 3]))
                }
                var base = Path()
                base.move(to: CGPoint(x: 0, y: size.height - 0.5))
                base.addLine(to: CGPoint(x: size.width, y: size.height - 0.5))
                context.stroke(base, with: .color(Color.line), lineWidth: 1)
                guard values.count > 1 else { return }
                var line = Path()
                for (i, v) in values.enumerated() {
                    let p = CGPoint(x: offset + CGFloat(i) * step,
                                    y: inset + h * (1 - CGFloat(min(max(v / top, 0), 1))))
                    if i == 0 { line.move(to: p) } else { line.addLine(to: p) }
                }
                if filled {
                    var area = line
                    area.addLine(to: CGPoint(x: offset + CGFloat(values.count - 1) * step, y: size.height - 0.5))
                    area.addLine(to: CGPoint(x: offset, y: size.height - 0.5))
                    area.closeSubpath()
                    context.fill(area, with: .color(Color.primary.opacity(0.065)))
                }
                let style = StrokeStyle(lineWidth: 1.35, lineCap: .round, lineJoin: .round,
                                        dash: dashed ? [3, 3] : [])
                context.stroke(line, with: .color(Color.primary.opacity(opacity)), style: style)
            }
            if let label {
                Text(label)
                    .font(.system(size: TypeScale.small))
                    .monospacedDigit()
                    .foregroundStyle(Color.quiet)
            }
        }
    }
}

/// Horizontal segmented bar in stepped neutral shades.
struct SegmentBar: View {
    struct Part: Identifiable {
        let label: String
        let value: Double
        let opacity: Double
        var id: String { label }
    }
    let parts: [Part]
    let total: Double
    var height: CGFloat = 7

    var body: some View {
        GeometryReader { geo in
            HStack(spacing: 1.5) {
                ForEach(parts) { part in
                    Rectangle()
                        .fill(Color.primary.opacity(part.opacity))
                        .frame(width: max(0, geo.size.width * CGFloat(part.value / max(total, 1)) - 1.5))
                }
                Spacer(minLength: 0)
            }
        }
        .frame(height: height)
        .background(Color.primary.opacity(0.045))
        .clipShape(Capsule())
    }
}

/// Compact legend item for SegmentBar or dual Sparkline.
struct Legend: View {
    var opacity: Double = 0.60
    var dashed: Bool = false
    let label: String
    var value: String = ""

    var body: some View {
        HStack(spacing: 5) {
            if dashed {
                Rectangle()
                    .fill(Color.primary.opacity(opacity))
                    .frame(width: 10, height: 1.5)
                    .overlay(Rectangle().fill(Color.page).frame(width: 2, height: 2))
            } else {
                Circle()
                    .fill(Color.primary.opacity(opacity))
                    .frame(width: 6, height: 6)
            }
            Text(label)
                .foregroundStyle(Color.quiet)
            if !value.isEmpty {
                Text(value)
                    .monospacedDigit()
                    .foregroundStyle(Color.soft)
            }
        }
        .font(.system(size: TypeScale.small))
    }
}

/// Vertical CPU core load bar (0...1), neutral fill that deepens under high load.
struct LoadBar: View {
    let value: Double?

    var body: some View {
        let f = min(max(value ?? 0, 0), 1)
        let fillOpacity: Double = f >= 0.90 ? 0.85 : f >= 0.75 ? 0.68 : 0.42
        GeometryReader { geo in
            ZStack(alignment: .bottom) {
                RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                    .fill(Color.primary.opacity(0.045))
                RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                    .fill(Color.primary.opacity(fillOpacity))
                    .frame(height: max(2, geo.size.height * CGFloat(f)))
            }
        }
    }
}

/// Maps a high load fraction to a Cardboard warning tone (nil when normal).
func loadBadge(_ fraction: Double?) -> (text: String, tone: Cardboard)? {
    guard let f = fraction else { return nil }
    if f >= 0.9 { return ("High", .red) }
    if f >= 0.75 { return ("Busy", .ochre) }
    return nil
}

// MARK: - Thumbnail Cache

/// Downscales app icons once to 2x bitmap thumbnails so scrolling rows stay fast.
@MainActor
enum IconCache {
    private static var images: [String: NSImage] = [:]

    static func thumbnail(_ key: String, size: CGFloat = 32, make: () -> NSImage) -> NSImage {
        let fullKey = "\(key)@\(Int(size))"
        if let cached = images[fullKey] { return cached }
        let source = make()
        let target = NSSize(width: size, height: size)
        if let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size * 2), pixelsHigh: Int(size * 2),
                                      bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                      colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) {
            rep.size = target
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
            source.draw(in: NSRect(origin: .zero, size: target))
            NSGraphicsContext.restoreGraphicsState()
            let bitmap = NSImage(size: target)
            bitmap.addRepresentation(rep)
            if images.count > 400 { images.removeAll() }
            images[fullKey] = bitmap
            return bitmap
        }
        let image = NSImage(size: target, flipped: false) { rect in
            source.draw(in: rect)
            return true
        }
        images[fullKey] = image
        return image
    }

    static func app(at url: URL, size: CGFloat = 24) -> NSImage {
        thumbnail("app:" + url.path, size: size) { NSWorkspace.shared.icon(forFile: url.path) }
    }
}

// MARK: - Window Visibility

/// Tracks whether the window is actually visible (not hidden, minimized, or fully occluded)
/// so live readings pause when nobody is looking.
struct WindowVisibilityReader: NSViewRepresentable {
    let onChange: (Bool) -> Void

    func makeNSView(context: Context) -> VisibilityView { VisibilityView(onChange: onChange) }
    func updateNSView(_ view: VisibilityView, context: Context) { view.onChange = onChange }

    final class VisibilityView: NSView {
        var onChange: (Bool) -> Void
        private var observers: [NSObjectProtocol] = []

        init(onChange: @escaping (Bool) -> Void) {
            self.onChange = onChange
            super.init(frame: .zero)
        }
        required init?(coder: NSCoder) { fatalError() }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            observers.forEach(NotificationCenter.default.removeObserver)
            observers = []
            guard let window else { return }
            let center = NotificationCenter.default
            for name in [NSWindow.didChangeOcclusionStateNotification, NSWindow.didMiniaturizeNotification,
                         NSWindow.didDeminiaturizeNotification] {
                observers.append(center.addObserver(forName: name, object: window, queue: .main) { [weak self] _ in
                    self?.report()
                })
            }
            for name in [NSApplication.didHideNotification, NSApplication.didUnhideNotification,
                         NSApplication.didChangeOcclusionStateNotification, NSWindow.didBecomeKeyNotification] {
                observers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                    self?.report()
                })
            }
            report()
        }

        private func report() {
            guard let window else { return }
            guard window.isVisible || window.isMiniaturized || NSApp.isHidden else { onChange(true); return }
            onChange(window.occlusionState.contains(.visible) && !window.isMiniaturized && !NSApp.isHidden)
        }

        deinit { observers.forEach(NotificationCenter.default.removeObserver) }
    }
}
