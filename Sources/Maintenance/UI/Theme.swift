// SPDX-License-Identifier: GPL-3.0-or-later
// Shared Reeder-style components ("Linee guida estetica - Reeder.md").
import AppKit
import SwiftUI

enum TypeScale {
    static let title: CGFloat = 21
    static let popup: CGFloat = 17
    static let large: CGFloat = 15
    static let body: CGFloat = 13
    static let small: CGFloat = 11
}

extension Color {
    static let strong = Color.primary
    static let soft = Color.primary.opacity(0.75)
    static let quiet = Color(nsColor: .secondaryLabelColor)
    /// The one colour of every hairline and edge in the app, so all rules read the same.
    static let line = Color(nsColor: .maintenanceLine)
    static let edge = Color.line
    /// Top bar and sidebar plane.
    static let window = Color(nsColor: .windowBackgroundColor)
    /// Content sheet plane: one step lighter than the window chrome.
    static let page = Color.adaptive(light: NSColor(white: 0.985, alpha: 1), dark: NSColor(white: 0.205, alpha: 1))
    /// Odd list rows and alternating bands over `page`.
    static let stripe = Color.adaptive(light: NSColor(white: 0, alpha: 0.025), dark: NSColor(white: 1, alpha: 0.025))
    /// Selected row highlight: flat, edge-to-edge, no border or shadow.
    static let selection = Color.adaptive(light: NSColor(white: 0, alpha: 0.10), dark: NSColor(white: 1, alpha: 0.12))
    /// Raised controls (buttons, search field, active segment): lighter still, with edge and soft shadow.
    static let raised = Color.adaptive(light: .white, dark: NSColor(white: 0.27, alpha: 1))
    static let shadow = Color.adaptive(light: NSColor(white: 0, alpha: 0.08), dark: NSColor(white: 0, alpha: 0.40))
    /// Edge and shadow of raised controls (fields, menus, buttons): softer than `edge`/`shadow`,
    /// which stay for sheets, panels and images (Reeder §2, §3).
    static let raisedEdge = Color.adaptive(light: NSColor(white: 0, alpha: 0.08), dark: NSColor(white: 1, alpha: 0.07))
    static let raisedShadow = Color.adaptive(light: NSColor(white: 0, alpha: 0.06), dark: NSColor(white: 0, alpha: 0.25))

    static func adaptive(light: NSColor, dark: NSColor) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light
        })
    }

    init(hex: UInt32) {
        self.init(.sRGB,
                  red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255,
                  opacity: 1)
    }
}

extension NSColor {
    static let maintenanceLine = NSColor(name: nil) {
        $0.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            ? NSColor(white: 1, alpha: 0.11)
            : NSColor(white: 0, alpha: 0.11)
    }
}

extension View {
    /// A slightly raised surface: lighter fill, hairline edge, soft shadow (§3).
    func raised<S: InsettableShape>(_ shape: S, strong: Bool = false) -> some View {
        background(
            shape.fill(Color.raised)
                .shadow(color: Color.raisedShadow, radius: strong ? 3 : 1.5, y: 1)
                .overlay(shape.strokeBorder(Color.raisedEdge, lineWidth: 1))
        )
    }
}

enum Motion {
    static let standard = Animation.timingCurve(0.3, 0, 0.2, 1, duration: 0.25)
    static let hover = Animation.easeOut(duration: 0.12)
    static let tab = Animation.timingCurve(0.3, 0, 0.2, 1, duration: 0.28)
    static let enter = Animation.timingCurve(0.2, 0.8, 0.2, 1, duration: 0.36)

    static var reduceMotion: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

    static func anim(_ normal: Animation) -> Animation {
        reduceMotion ? .easeInOut(duration: 0.18) : normal
    }
}

struct Hairline: View {
    var vertical = false
    var body: some View {
        Rectangle().fill(Color.line)
            .frame(width: vertical ? 1 : nil, height: vertical ? nil : 1)
    }
}

// MARK: - Buttons (§7)

/// Text button in the Reeder style: quiet, soft fill on hover.
struct QuietButton: View {
    let title: String
    var size: CGFloat = TypeScale.body
    let action: () -> Void
    @State private var hover = false
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: size, weight: .medium))
                .foregroundStyle(!isEnabled ? Color.primary.opacity(0.30) : (hover ? Color.strong : Color.soft))
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Color.primary.opacity(isEnabled && hover ? 0.08 : 0)))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { h in withAnimation(Motion.hover) { hover = h } }
    }
}

/// Primary neutral raised button: never system blue (§1.3, §3).
struct RaisedButton: View {
    let title: String
    var symbol: String? = nil
    var size: CGFloat = TypeScale.body
    let action: () -> Void
    @State private var hover = false
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 7, style: .continuous)
        Button(action: action) {
            HStack(spacing: 6) {
                if let symbol {
                    Image(systemName: symbol)
                        .font(.system(size: size - 1, weight: .medium))
                }
                Text(title)
                    .font(.system(size: size, weight: .medium))
            }
            .foregroundStyle(isEnabled ? Color.strong : Color.primary.opacity(0.35))
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .raised(shape, strong: isEnabled && hover)
            .overlay(shape.fill(Color.primary.opacity(isEnabled && hover ? 0.035 : 0)))
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .onHover { h in withAnimation(Motion.hover) { hover = h } }
    }
}

/// Destructive action button styled with Cardboard red paper/ink (§12).
struct DestructiveButton: View {
    let title: String
    var size: CGFloat = TypeScale.body
    let action: () -> Void
    @State private var hover = false
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 7, style: .continuous)
        Button(action: action) {
            Text(title)
                .font(.system(size: size, weight: .medium))
                .foregroundStyle(Cardboard.red.ink)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(
                    shape.fill(Cardboard.red.paper)
                        .shadow(color: Color.shadow, radius: isEnabled && hover ? 2.5 : 1.5, y: 1)
                        .overlay(shape.strokeBorder(Cardboard.red.ink.opacity(hover ? 0.34 : 0.20), lineWidth: 0.75))
                        .overlay(shape.fill(Cardboard.red.ink.opacity(isEnabled && hover ? 0.06 : 0)))
                )
                .opacity(isEnabled ? 1 : 0.45)
                .contentShape(shape)
        }
        .buttonStyle(.plain)
        .onHover { h in withAnimation(Motion.hover) { hover = h } }
    }
}

/// Round icon button for top bar (32 pt, symbol 15 medium) and inline actions (22-26 pt).
struct IconButton: View {
    let symbol: String
    var size: CGFloat = 26
    var symbolSize: CGFloat = 12
    var weight: Font.Weight = .semibold
    var rotation: Double = 0
    let label: String
    let action: () -> Void
    @State private var hover = false
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: symbolSize, weight: weight))
                .rotationEffect(.degrees(rotation))
                .foregroundStyle(!isEnabled ? Color.primary.opacity(0.28) : (hover ? Color.strong : Color.soft))
                .frame(width: size, height: size)
                .background(Circle().fill(Color.primary.opacity(isEnabled && hover ? 0.12 : 0)))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .help(label)
        .accessibilityLabel(label)
        .onHover { h in withAnimation(Motion.hover) { hover = h } }
    }
}

/// Round icon button that turns into a spinner while running, and shows stop on hover (§7).
struct WorkIconButton: View {
    let symbol: String
    let isRunning: Bool
    var size: CGFloat = 32
    var symbolSize: CGFloat = 15
    var weight: Font.Weight = .medium
    let idleLabel: String
    let runningLabel: String
    let start: () -> Void
    let stop: () -> Void
    @State private var hover = false
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        Button(action: isRunning ? stop : start) {
            ZStack {
                if isRunning {
                    if hover {
                        Image(systemName: "stop.fill")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(Color.strong)
                    } else {
                        Spinner(size: 12, color: .soft)
                    }
                } else {
                    Image(systemName: symbol)
                        .font(.system(size: symbolSize, weight: weight))
                        .foregroundStyle(!isEnabled ? Color.primary.opacity(0.28) : (hover ? Color.strong : Color.soft))
                }
            }
            .frame(width: size, height: size)
            .background(Circle().fill(Color.primary.opacity((isEnabled || isRunning) && hover ? 0.12 : 0)))
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .help(isRunning ? runningLabel : idleLabel)
        .accessibilityLabel(isRunning ? runningLabel : idleLabel)
        .onHover { h in withAnimation(Motion.hover) { hover = h } }
    }
}

/// Round icon menu matching `IconButton` (hover fill, disabled dimming, accessibility label).
struct IconMenu<Content: View>: View {
    let symbol: String
    var size: CGFloat = 32
    var symbolSize: CGFloat = 15
    var weight: Font.Weight = .medium
    let label: String
    @ViewBuilder let content: () -> Content
    @State private var hover = false
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        Menu {
            content()
        } label: {
            Image(systemName: symbol)
                .font(.system(size: symbolSize, weight: weight))
                .foregroundStyle(!isEnabled ? Color.primary.opacity(0.28) : (hover ? Color.strong : Color.soft))
                .frame(width: size, height: size)
                .background(Circle().fill(Color.primary.opacity(isEnabled && hover ? 0.12 : 0)))
                .contentShape(Circle())
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .frame(width: size, height: size)
        .help(label)
        .accessibilityLabel(label)
        .onHover { h in withAnimation(Motion.hover) { hover = h } }
    }
}

/// Small spinner in `soft` (the system one can pick up accent blue, §13).
struct Spinner: View {
    var size: CGFloat = 12
    var color: Color = .soft
    @State private var turning = false

    var body: some View {
        Circle()
            .trim(from: 0.15, to: 0.85)
            .stroke(color, style: StrokeStyle(lineWidth: 1.6, lineCap: .round))
            .frame(width: size, height: size)
            .rotationEffect(.degrees(turning ? 360 : 0))
            .onAppear {
                guard !Motion.reduceMotion else { return }
                withAnimation(.linear(duration: 0.9).repeatForever(autoreverses: false)) { turning = true }
            }
    }
}

// MARK: - Cardboard Badges (§12)

/// Muted "cartoncino" tones (§12): the only non-neutral colour in the interface.
/// Paper and ink always pair together, so they read clearly in both light and dark modes.
enum Cardboard: CaseIterable {
    case red, yellow, ochre, blue, plum, teal

    var paper: Color {
        switch self {
        case .red: Color(hex: 0xEAD3CB)
        case .yellow: Color(hex: 0xF3E39A)
        case .ochre: Color(hex: 0xEFD3BC)
        case .blue: Color(hex: 0xCFDAE3)
        case .plum: Color(hex: 0xE0D3DE)
        case .teal: Color(hex: 0xCCE0DA)
        }
    }

    var ink: Color {
        switch self {
        case .red: Color(hex: 0x8E3B2D)
        case .yellow: Color(hex: 0x6F5A0C)
        case .ochre: Color(hex: 0x8A4C22)
        case .blue: Color(hex: 0x3A5A73)
        case .plum: Color(hex: 0x6C4A68)
        case .teal: Color(hex: 0x33655B)
        }
    }
}

/// Compact cardboard pill label (ink on paper, subtle ink border).
struct CardboardPill: View {
    let text: String
    let tone: Cardboard
    var symbol: String? = nil

    var body: some View {
        let shape = Capsule(style: .continuous)
        HStack(spacing: 4) {
            if let symbol {
                Image(systemName: symbol)
                    .font(.system(size: 9, weight: .semibold))
            }
            Text(text)
                .font(.system(size: TypeScale.small, weight: .medium))
                .monospacedDigit()
        }
        .foregroundStyle(tone.ink)
        .padding(.horizontal, 7)
        .padding(.vertical, 2)
        .background(shape.fill(tone.paper))
        .overlay(shape.strokeBorder(tone.ink.opacity(0.18), lineWidth: 0.75))
        .lineLimit(1)
    }
}

/// Compact round cardboard indicator (flat inside rows, no shadow per §3).
struct CardboardDot: View {
    let symbol: String
    let tone: Cardboard
    var size: CGFloat = 18

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: size * 0.48, weight: .semibold))
            .foregroundStyle(tone.ink)
            .frame(width: size, height: size)
            .background(Circle().fill(tone.paper))
            .overlay(Circle().strokeBorder(tone.ink.opacity(0.18), lineWidth: 0.75))
    }
}

// MARK: - Neutral Controls (§1.3, §9)

/// Neutral checkbox (never system accent blue). Supports off, on, and mixed states.
struct NeutralCheckbox: View {
    enum CheckState { case off, mixed, on }
    let state: CheckState
    var accessibilityLabel: String = "Select"
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 4, style: .continuous)
        let active = state != .off
        Button(action: action) {
            ZStack {
                if active {
                    shape.fill(Color.primary.opacity(hover ? 0.82 : 0.72))
                } else {
                    shape.fill(Color.raised)
                        .overlay(shape.strokeBorder(Color.primary.opacity(hover ? 0.30 : 0.20), lineWidth: 1))
                }
                if state == .on {
                    Image(systemName: "checkmark")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(Color.page)
                } else if state == .mixed {
                    Image(systemName: "minus")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(Color.page)
                }
            }
            .frame(width: 15, height: 15)
            .contentShape(Rectangle().inset(by: -4))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(accessibilityLabel)
        .accessibilityValue(state == .on ? "Selected" : state == .mixed ? "Partially selected" : "Not selected")
        .onHover { h in withAnimation(Motion.hover) { hover = h } }
    }
}

/// Neutral toggle switch: never picks up system accent blue (§1.3).
struct NeutralSwitchStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        let on = configuration.isOn
        HStack(spacing: 10) {
            configuration.label
            Spacer(minLength: 8)
            Button {
                withAnimation(Motion.anim(Motion.hover)) { configuration.isOn.toggle() }
            } label: {
                ZStack(alignment: on ? .trailing : .leading) {
                    Capsule()
                        .fill(on ? Color.primary.opacity(0.45) : Color.primary.opacity(0.10))
                        .overlay(Capsule().strokeBorder(Color.edge, lineWidth: on ? 0 : 1))
                    Circle()
                        .fill(Color.white)
                        .shadow(color: .black.opacity(0.22), radius: 1.5, y: 0.5)
                        .frame(width: 14, height: 14)
                        .padding(2)
                }
                .frame(width: 30, height: 18)
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(.isButton)
            .accessibilityValue(on ? "On" : "Off")
        }
    }
}

/// Segmented control with the chosen segment raised (`raised`, §9).
struct RaisedSegmentedControl<Option: Hashable>: View {
    let options: [Option]
    let title: (Option) -> String
    @Binding var selection: Option
    @Namespace private var ns

    var body: some View {
        let track = RoundedRectangle(cornerRadius: 8, style: .continuous)
        let pill = RoundedRectangle(cornerRadius: 6, style: .continuous)
        HStack(spacing: 2) {
            ForEach(options, id: \.self) { opt in
                let active = selection == opt
                Button {
                    withAnimation(Motion.anim(Motion.standard)) { selection = opt }
                } label: {
                    Text(title(opt))
                        .font(.system(size: TypeScale.small, weight: active ? .medium : .regular))
                        .foregroundStyle(active ? Color.strong : Color.soft)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 4)
                        .background {
                            if active {
                                pill.fill(Color.raised)
                                    .shadow(color: Color.raisedShadow, radius: 1.5, y: 1)
                                    .overlay(pill.strokeBorder(Color.raisedEdge, lineWidth: 1))
                                    .matchedGeometryEffect(id: "segment", in: ns)
                            }
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(2)
        .background(track.fill(Color.primary.opacity(0.05)))
        .overlay(track.strokeBorder(Color.primary.opacity(0.06), lineWidth: 1))
    }
}

// MARK: - States & Popups (§13, §14)

/// Recessed empty well ("incavo vuoto", §13): 3.5% fill, 5% border, radius 10, left-aligned copy.
struct RecessedWell<Actions: View>: View {
    let symbol: String
    let title: String
    let message: String
    var active: Bool = false
    @ViewBuilder var actions: Actions

    var body: some View {
        let well = RoundedRectangle(cornerRadius: 10, style: .continuous)
        VStack(alignment: .leading, spacing: 12) {
            Image(systemName: symbol)
                .font(.system(size: 22, weight: .regular))
                .foregroundStyle(active ? Color.strong : Color.quiet)
            VStack(alignment: .leading, spacing: 5) {
                Text(title)
                    .font(.system(size: TypeScale.title, weight: .semibold))
                    .foregroundStyle(Color.strong)
                Text(message)
                    .font(.system(size: TypeScale.body))
                    .foregroundStyle(Color.soft)
                    .fixedSize(horizontal: false, vertical: true)
            }
            actions.padding(.top, 2)
        }
        .padding(24)
        .frame(maxWidth: 460, alignment: .leading)
        .background(well.fill(Color.primary.opacity(active ? 0.06 : 0.035)))
        .overlay(well.strokeBorder(Color.primary.opacity(active ? 0.24 : 0.05), lineWidth: active ? 1.5 : 1))
        .padding(28)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .animation(Motion.hover, value: active)
    }
}

/// Quiet inline notice bar at the top of a section (replaces bright yellow Banner).
struct InlineNotice: View {
    let text: String
    var tone: Cardboard = .ochre
    var buttonTitle: String? = nil
    var action: (() -> Void)? = nil

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                CardboardDot(symbol: "exclamationmark", tone: tone, size: 18)
                Text(text)
                    .font(.system(size: TypeScale.body))
                    .foregroundStyle(Color.soft)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 8)
                if let buttonTitle, let action {
                    QuietButton(title: buttonTitle, action: action)
                }
            }
            .padding(.horizontal, 28)
            .padding(.vertical, 9)
            .background(Color.page)
            Hairline()
        }
    }
}

/// Dimmed full-window backdrop + centered popup panel (§3, §14).
/// Blocks scroll events on content behind it; click outside or Esc dismisses.
struct ModalOverlay<Content: View>: View {
    let maxWidth: CGFloat
    let onDismiss: () -> Void
    @ViewBuilder let content: Content

    var body: some View {
        ZStack {
            ScrollBlocker(onClick: onDismiss)
                .background(Color.black.opacity(0.32))
                .ignoresSafeArea()
            let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
            content
                .frame(maxWidth: maxWidth)
                .background(shape.fill(Color.page))
                .clipShape(shape)
                .overlay(shape.strokeBorder(Color.edge, lineWidth: 1))
                .shadow(color: Color.black.opacity(0.28), radius: 24, y: 8)
                .padding(.horizontal, 48)
                .padding(.vertical, 32)
        }
        .onExitCommand(perform: onDismiss)
    }
}

/// Intercepts clicks, scroll wheel events, and Escape key behind a modal popup (§14).
private struct ScrollBlocker: NSViewRepresentable {
    let onClick: () -> Void

    final class View: NSView {
        var onClick: (() -> Void)?
        private var keyMonitor: Any?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            removeMonitor()
            guard window != nil else { return }
            keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                guard let self, event.window === self.window, event.keyCode == 53 else { return event }
                MainActor.assumeIsolated { self.onClick?() }
                return nil
            }
        }

        private func removeMonitor() {
            if let keyMonitor {
                NSEvent.removeMonitor(keyMonitor)
                self.keyMonitor = nil
            }
        }

        override func mouseDown(with event: NSEvent) { onClick?() }
        override func rightMouseDown(with event: NSEvent) {}
        override func scrollWheel(with event: NSEvent) {}

        deinit { removeMonitor() }
    }

    func makeNSView(context: Context) -> View {
        let v = View()
        v.onClick = onClick
        return v
    }

    func updateNSView(_ nsView: View, context: Context) {
        nsView.onClick = onClick
    }
}

// MARK: - Overlay Scroller (§16)

/// The scroll bar floats over the content as a bare knob (no track), whatever the system's
/// "show scroll bars" setting, so lists never shift width when bars appear.
struct OverlayScroller: NSViewRepresentable {
    func makeNSView(context: Context) -> Probe { Probe() }
    func updateNSView(_ v: Probe, context: Context) { v.apply() }

    final class Probe: NSView {
        private var observers: [Any] = []
        private var styleWatch: NSKeyValueObservation?
        private weak var watched: NSScrollView?

        override func viewDidMoveToSuperview() {
            super.viewDidMoveToSuperview()
            apply()
        }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            apply()
        }

        func apply() {
            guard let sv = enclosingScrollView else { return }
            if sv.scrollerStyle != .overlay { sv.scrollerStyle = .overlay }
            sv.autohidesScrollers = true
            if sv.hasHorizontalScroller { sv.hasHorizontalScroller = false }
            if sv.borderType != .noBorder { sv.borderType = .noBorder }
            guard watched !== sv else { return }
            watched = sv
            styleWatch = sv.observe(\.scrollerStyle, options: [.new]) { [weak self] sv, _ in
                guard sv.scrollerStyle != .overlay else { return }
                DispatchQueue.main.async { self?.apply() }
            }
            let nc = NotificationCenter.default
            observers.append(nc.addObserver(forName: NSScroller.preferredScrollerStyleDidChangeNotification,
                                            object: nil, queue: .main) { [weak self] _ in
                DispatchQueue.main.async { self?.apply() }
            })
            if let doc = sv.documentView {
                doc.postsFrameChangedNotifications = true
                observers.append(nc.addObserver(forName: NSView.frameDidChangeNotification, object: doc, queue: nil) { [weak sv] _ in
                    MainActor.assumeIsolated {
                        if let sv, sv.scrollerStyle != .overlay { sv.scrollerStyle = .overlay }
                    }
                })
            }
        }

        deinit { observers.forEach(NotificationCenter.default.removeObserver) }
    }
}

extension View {
    /// Put inside a ScrollView's content: see OverlayScroller.
    func overlayScroller() -> some View { background(OverlayScroller().frame(width: 0, height: 0)) }
}
