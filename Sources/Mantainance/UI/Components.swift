// SPDX-License-Identifier: GPL-3.0-or-later
import SwiftUI

/// Misure fisse della finestra (come in Scene).
enum Layout {
    static let footerHeight: CGFloat = 37
    static let detailMinWidth: CGFloat = 640
    static let detailTop: CGFloat = 15.5
    static let gutter: CGFloat = 20
}

// MARK: - Colori dei testi (da Scene)

/// Colore di testi e simboli. Con la finestra attiva usa lo stile indicato; con la finestra
/// non attiva tutti diventano dello stesso grigio, come nel Finder.
struct Tone: ViewModifier {
    @Environment(\.controlActiveState) private var state
    @Environment(\.isEnabled) private var isEnabled
    let style: AnyShapeStyle

    static let inactive = Color(nsColor: .secondaryLabelColor)
    static let disabled = Color(nsColor: .tertiaryLabelColor)

    func body(content: Content) -> some View {
        if !isEnabled { return content.foregroundStyle(AnyShapeStyle(Self.disabled)) }
        return content.foregroundStyle(state == .inactive ? AnyShapeStyle(Self.inactive) : style)
    }
}

extension View {
    func tone<S: ShapeStyle>(_ style: S) -> some View { modifier(Tone(style: AnyShapeStyle(style))) }

    /// Icone della barra un po' più grandi del default.
    func toolbarIcon() -> some View {
        self.font(.system(size: 17, weight: .regular)).imageScale(.large).modifier(ToolbarDim())
    }
}

/// Icone dei pulsanti della barra: accese quando si possono usare, grigio chiaro quando no.
struct ToolbarDim: ViewModifier {
    @Environment(\.controlActiveState) private var state
    @Environment(\.isEnabled) private var isEnabled
    func body(content: Content) -> some View {
        let color: Color = !isEnabled ? Tone.disabled : (state == .inactive ? Tone.inactive : Color(nsColor: .labelColor))
        return content.foregroundStyle(color)
    }
}

// MARK: - Schede

/// Riquadro tenue che raggruppa un argomento (come i gruppi di finestre di Scene).
struct Card<Content: View>: View {
    var title: String?
    var symbol: String?
    var trailing: AnyView?
    @ViewBuilder var content: Content

    init(_ title: String? = nil, symbol: String? = nil, trailing: AnyView? = nil,
         @ViewBuilder content: () -> Content) {
        self.title = title
        self.symbol = symbol
        self.trailing = trailing
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let title {
                HStack(alignment: .firstTextBaseline) {
                    if let symbol { Label(title, systemImage: symbol).font(.headline) }
                    else { Text(title).font(.headline) }
                    Spacer(minLength: 8)
                    if let trailing { trailing }
                }
            }
            content
        }
        .padding(12)
        // Anche in altezza: due schede affiancate in una riga hanno la stessa altezza.
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(.quaternary.opacity(0.5)))
    }
}

/// Valore grande con etichetta piccola sopra.
struct BigValue: View {
    let label: String
    let value: String
    var unit: String?
    var color: Color = .primary

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).font(.caption).tone(.secondary)
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(value).font(.system(size: 26, weight: .semibold, design: .rounded)).monospacedDigit()
                    .tone(color)
                if let unit { Text(unit).font(.callout).tone(.secondary) }
            }
        }
    }
}

/// Coppia etichetta / valore su una riga.
struct InfoRow: View {
    let label: String
    let value: String
    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(label).tone(.secondary)
            Spacer(minLength: 12)
            Text(value).monospacedDigit().textSelection(.enabled).lineLimit(1).truncationMode(.middle)
        }
        .font(.callout)
    }
}

// MARK: - Grafici

/// Colori pastello, usati solo dove servono: per distinguere le serie dei grafici e per gli avvisi.
/// Tutto il resto (valori, icone, etichette) resta nei grigi del sistema.
enum Palette {
    static let blue = Color(red: 0.56, green: 0.70, blue: 0.90)
    static let lavender = Color(red: 0.69, green: 0.63, blue: 0.88)
    static let peach = Color(red: 0.95, green: 0.71, blue: 0.56)
    static let amber = Color(red: 0.93, green: 0.73, blue: 0.40)
    static let rose = Color(red: 0.91, green: 0.53, blue: 0.56)
    static let neutral = Color.primary.opacity(0.18)
}

/// Grafico delle letture recenti: una linea sottile con un velo sotto, senza griglia.
/// L'etichetta in alto a destra dice a cosa corrisponde il bordo superiore (es. «max 17 KB/s»).
/// Disegnato con Canvas: un solo passaggio di disegno, nessuna gerarchia di viste da confrontare.
struct Sparkline: View {
    let values: [Double]
    var maxValue: Double? = 1
    var color: Color = Palette.blue
    var capacity: Int = 90
    var filled = true
    var label: String?

    var body: some View {
        ZStack(alignment: .topTrailing) {
            Canvas { context, size in
                let top = max(maxValue ?? (values.max() ?? 1), 0.000_001)
                let step = size.width / CGFloat(max(1, capacity - 1))
                let offset = CGFloat(capacity - values.count) * step
                // Con l'etichetta, una fascia in alto resta libera: la linea non ci passa mai sopra.
                let inset: CGFloat = label == nil ? 1 : 15
                let h = size.height - inset - 1
                if label != nil {
                    var guide = Path()
                    guide.move(to: CGPoint(x: 0, y: inset)); guide.addLine(to: CGPoint(x: size.width, y: inset))
                    context.stroke(guide, with: .color(.primary.opacity(0.07)), style: StrokeStyle(lineWidth: 1, dash: [2, 3]))
                }
                var base = Path()
                base.move(to: CGPoint(x: 0, y: size.height - 0.5)); base.addLine(to: CGPoint(x: size.width, y: size.height - 0.5))
                context.stroke(base, with: .color(.primary.opacity(0.08)), lineWidth: 1)
                guard values.count > 1 else { return }
                var line = Path()
                for (i, v) in values.enumerated() {
                    let p = CGPoint(x: offset + CGFloat(i) * step,
                                    y: inset + h * (1 - CGFloat(min(max(v / top, 0), 1))))
                    if i == 0 { line.move(to: p) } else { line.addLine(to: p) }
                }
                if filled {
                    var area = line
                    area.addLine(to: CGPoint(x: offset + CGFloat(values.count - 1) * step, y: size.height))
                    area.addLine(to: CGPoint(x: offset, y: size.height))
                    area.closeSubpath()
                    context.fill(area, with: .color(color.opacity(0.16)))
                }
                context.stroke(line, with: .color(color), style: StrokeStyle(lineWidth: 1.4, lineCap: .round, lineJoin: .round))
            }
            if let label {
                Text(label).font(.caption2).monospacedDigit().tone(.tertiary)
            }
        }
    }
}

/// Miniature delle icone: un'icona di app è un'immagine fino a 1024 px, e ridimensionarla a
/// ogni disegno di una riga costa. Si rimpicciolisce una volta sola e si tiene in memoria.
@MainActor
enum IconCache {
    private static var images: [String: NSImage] = [:]

    static func thumbnail(_ key: String, size: CGFloat = 32, make: () -> NSImage) -> NSImage {
        if let cached = images[key] { return cached }
        let source = make()
        let target = NSSize(width: size, height: size)
        let image = NSImage(size: target, flipped: false) { rect in
            source.draw(in: rect)
            return true
        }
        // Disegnata subito in bitmap (2x), così il blocco sopra non si ripete a ogni disegno.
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
            images[key] = bitmap
            return bitmap
        }
        images[key] = image
        return image
    }

    static func app(at url: URL) -> NSImage {
        thumbnail("app:" + url.path) { NSWorkspace.shared.icon(forFile: url.path) }
    }
}

/// Barra orizzontale divisa in parti colorate (composizione della memoria, del disco…).
struct SegmentBar: View {
    struct Part: Identifiable {
        let label: String
        let value: Double
        let color: Color
        var id: String { label }
    }
    let parts: [Part]
    let total: Double
    var height: CGFloat = 10

    var body: some View {
        GeometryReader { geo in
            HStack(spacing: 1) {
                ForEach(parts) { part in
                    Rectangle().fill(part.color)
                        .frame(width: max(0, geo.size.width * CGFloat(part.value / max(total, 1)) - 1))
                }
                Spacer(minLength: 0)
            }
        }
        .frame(height: height)
        .background(Color.primary.opacity(0.06))
        .clipShape(Capsule())
    }
}

/// Legenda di una SegmentBar.
struct Legend: View {
    let color: Color
    let label: String
    let value: String
    var body: some View {
        HStack(spacing: 5) {
            Circle().fill(color).frame(width: 6, height: 6)
            Text(label).tone(.secondary)
            Text(value).monospacedDigit()
        }
        .font(.caption)
    }
}

/// Barra di carico (0...1) verticale, per i core della CPU.
struct LoadBar: View {
    let value: Double?
    var color: Color = Palette.blue
    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .bottom) {
                RoundedRectangle(cornerRadius: 3, style: .continuous).fill(Color.primary.opacity(0.07))
                RoundedRectangle(cornerRadius: 3, style: .continuous).fill(color)
                    .frame(height: max(2, geo.size.height * CGFloat(min(max(value ?? 0, 0), 1))))
            }
        }
    }
}

/// Tinta d'avviso per un carico: nessuna finché è normale, poi ambra, poi rosa.
func loadTint(_ fraction: Double?) -> Color? {
    guard let f = fraction else { return nil }
    if f >= 0.9 { return Palette.rose }
    if f >= 0.75 { return Palette.amber }
    return nil
}

/// Colore di un valore di carico: quello del testo, o la tinta d'avviso.
func loadColor(_ fraction: Double?) -> Color { loadTint(fraction) ?? .primary }

// MARK: - Stati vuoti e avvisi

/// Schermata vuota centrata con icona, titolo, testo e un pulsante.
struct EmptyState<Actions: View>: View {
    let symbol: String
    let title: String
    let message: String
    @ViewBuilder var actions: Actions

    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: symbol).font(.system(size: 40, weight: .light)).tone(.secondary)
            Text(title).font(.title3.weight(.semibold))
            Text(message).multilineTextAlignment(.center).tone(.secondary)
                .frame(maxWidth: 380).fixedSize(horizontal: false, vertical: true)
            actions.padding(.top, 4)
        }
        .padding(30)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// Fascia gialla in cima al contenuto (come in Scene).
struct Banner: View {
    let text: String
    var buttonTitle: String?
    var action: (() -> Void)?

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill").tone(.yellow)
            Text(text).multilineTextAlignment(.center).lineLimit(3)
            if let buttonTitle, let action { Button(buttonTitle, action: action) }
        }
        .font(.callout)
        .padding(10)
        .frame(maxWidth: .infinity)
        .background(Color.yellow.opacity(0.15))
    }
}

/// Casella a tre stati (nessuno, alcuni, tutti) per selezionare un gruppo: la stessa casella di
/// sistema delle singole voci (`.toggleStyle(.checkbox)`), con in più lo stato misto.
struct TriStateCheckbox: NSViewRepresentable {
    let state: UninstallerSupport.BulkSelection
    let action: () -> Void

    func makeNSView(context: Context) -> NSButton {
        let b = NSButton(checkboxWithTitle: "", target: context.coordinator, action: #selector(Coordinator.clicked))
        b.allowsMixedState = true
        b.setContentHuggingPriority(.required, for: .horizontal)
        return b
    }

    func updateNSView(_ b: NSButton, context: Context) {
        context.coordinator.action = action
        b.state = state == .all ? .on : state == .some ? .mixed : .off
    }

    func makeCoordinator() -> Coordinator { Coordinator(action: action) }

    final class Coordinator: NSObject {
        var action: () -> Void
        init(action: @escaping () -> Void) { self.action = action }
        @objc func clicked() { action() }
    }
}

/// Voce di NSMenu che esegue una chiusura (da Scene).
final class MenuAction: NSObject {
    let item: NSMenuItem
    private let action: () -> Void

    init(_ title: String, enabled: Bool = true, state: Bool = false, action: @escaping () -> Void) {
        self.action = action
        item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        super.init()
        item.target = self
        item.action = enabled ? #selector(run) : nil
        item.state = state ? .on : .off
        item.representedObject = self
    }

    @objc private func run() { action() }
}

/// Apre un menu sotto il punto della barra dove si è cliccato (come il menu Esporta di Scene).
@MainActor
func popUpToolbarMenu(_ items: [NSMenuItem]) {
    guard let window = NSApp.keyWindow ?? NSApp.mainWindow, let content = window.contentView else { return }
    let menu = NSMenu()
    items.forEach(menu.addItem)
    let click = NSApp.currentEvent?.locationInWindow ?? NSPoint(x: window.frame.width - 100, y: 0)
    let point = NSPoint(x: click.x - 18, y: window.contentLayoutRect.maxY - 4)
    menu.popUp(positioning: nil, at: content.convert(point, from: nil), in: content)
}

// MARK: - Visibilità della finestra

/// Segue se la finestra si vede davvero (non minimizzata, non nascosta, non coperta del tutto
/// da altre finestre) e lo comunica, così le letture dal vivo si fermano quando nessuno le guarda.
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
            // Appena creata la finestra non è ancora sullo schermo e macOS la dice «coperta»: se
            // si fermassero lì, le letture non ripartirebbero più. Finché non è stata mostrata
            // conta come visibile; da lì in poi decide lo stato di copertura.
            guard window.isVisible || window.isMiniaturized || NSApp.isHidden else { onChange(true); return }
            onChange(window.occlusionState.contains(.visible) && !window.isMiniaturized && !NSApp.isHidden)
        }

        deinit { observers.forEach(NotificationCenter.default.removeObserver) }
    }
}
