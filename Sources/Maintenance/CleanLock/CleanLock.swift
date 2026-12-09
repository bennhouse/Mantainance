// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint
// Adapted for Maintenance from vorssaint-utils (https://github.com/vorssaint/vorssaint-utils):
// Cleaning Mode, its unlock gesture, the mouse release gate and the overlay.

import AppKit
import ApplicationServices
import Combine
import CoreGraphics
import SwiftUI

/// Clean Lock blocca per un po' tastiera, scorrimento e gesti del trackpad, così si può pulire
/// il Mac senza scrivere nulla; puntatore e clic restano liberi. Il blocco è un event tap a
/// livello HID che inghiotte gli eventi prima del sistema, compresi i tasti di sistema
/// (luminosità, volume, media). Lo stesso tap osserva il gesto di sblocco, quindi c'è sempre
/// una via d'uscita:
///   1. premere Esc cinque volte di fila;
///   2. fare clic su «Unlock» sopra lo schermo (puntatore e clic non sono mai bloccati).
/// Se Maintenance si chiude, il blocco si toglie (e se il processo finisce, il tap finisce con lui).
///
/// Richiede il permesso Accessibilità: senza, il tap non si può creare, e quindi non si blocca
/// mai la tastiera senza un modo di sbloccarla.
final class CleanLock: ObservableObject {
    static let shared = CleanLock()

    static let keepScreenVisibleKey = "cleanLockKeepScreenVisible"

    private static let systemDefinedEventType = CGEventType(rawValue: CleanLockSystemKeyEvent.systemDefinedEventTypeRawValue)!
    private static let gestureEventType = CGEventType(rawValue: UInt32(NSEvent.EventType.gesture.rawValue))!
    private static let escapeKeyCode: Int64 = 53
    private static let eventMask: CGEventMask = [
        CGEventType.keyDown, .keyUp, .flagsChanged, .scrollWheel,
        .leftMouseDown, .leftMouseUp, .rightMouseDown, .rightMouseUp, .otherMouseDown, .otherMouseUp,
        systemDefinedEventType, gestureEventType,
    ].reduce(CGEventMask(0)) { mask, type in mask | (CGEventMask(1) << type.rawValue) }

    @Published private(set) var isActive = false
    /// Pressioni consecutive di Esc finora (0...unlockThreshold): l'overlay le mostra.
    @Published private(set) var unlockProgress = 0

    /// Pressioni di Esc necessarie. Ogni altro tasto azzera il conteggio, così pulendo la
    /// tastiera non si completa il gesto per sbaglio.
    let unlockThreshold = 5

    private var tap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?
    private var overlays: [NSPanel] = []
    private var screenObserver: NSObjectProtocol?
    private var sessionObservers: [NSObjectProtocol] = []
    private var sessionActive = true
    // I clic passano sempre. Si ricorda solo l'inizio e la fine di ogni pressione, così lo
    // sblocco non taglia mai a metà un clic.
    private var mouseReleaseGate = CleanLockMouseReleaseGate()
    /// Chiude l'attesa di un rilascio che il tap non vedrà mai.
    private var releaseDeadline: DispatchWorkItem?

    /// La finestra di 6 s perdona pressioni lente ma volute; ogni altro tasto (modificatori
    /// compresi) azzera il conteggio e la ripetizione automatica non conta.
    private lazy var unlock = CleanLockUnlockCounter(requiredKeyCode: Self.escapeKeyCode,
                                                     threshold: unlockThreshold,
                                                     pressWindow: 6.0)

    private init() {
        // Una sessione utente lasciata (cambio utente rapido) non può tenere un tap nella catena
        // degli eventi: uscire dalla sessione toglie il blocco.
        let center = NSWorkspace.shared.notificationCenter
        sessionObservers = [
            center.addObserver(forName: NSWorkspace.sessionDidResignActiveNotification, object: nil, queue: .main) { [weak self] _ in
                self?.sessionActive = false
                self?.forceDeactivate()
            },
            center.addObserver(forName: NSWorkspace.sessionDidBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
                self?.sessionActive = true
            },
        ]
    }

    static var hasAccessibility: Bool { AXIsProcessTrusted() }

    func toggle() { isActive ? deactivate() : activate() }

    /// Avvia il blocco. Senza Accessibilità non fa nulla e guida l'utente: senza tap non
    /// ci sarebbe modo di sbloccare la tastiera.
    func activate() {
        guard !isActive else { return }
        guard Self.hasAccessibility else {
            promptForAccessibility()
            return
        }
        mouseReleaseGate.reset()
        guard installTap() else { return }
        unlock.reset()
        unlockProgress = 0
        isActive = true
        installScreenObserver()
        showOverlays()
    }

    /// Sblocco chiesto dall'utente (Esc ×5 o «Unlock»). Se un clic è iniziato mentre l'overlay
    /// era su, tap e overlay restano finché arriva il suo rilascio vero (al più 5 s).
    func deactivate() {
        guard isActive else { return }
        armReleaseDeadline()
        guard mouseReleaseGate.requestDeactivation() else { return }
        scheduleUserDeactivation()
    }

    /// Chiusura dell'app, cambio di sessione, tap perso: si toglie subito, senza attese.
    func forceDeactivate() {
        finishDeactivation()
    }

    private func armReleaseDeadline() {
        guard releaseDeadline == nil else { return }
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.releaseDeadline = nil
            guard self.isActive, self.mouseReleaseGate.releaseWaitExpired() else { return }
            self.scheduleUserDeactivation()
        }
        releaseDeadline = work
        DispatchQueue.main.asyncAfter(deadline: .now() + CleanLockMouseReleaseGate.releaseWaitLimit, execute: work)
    }

    private func scheduleUserDeactivation() {
        // Anche senza pulsanti premuti, si esce prima dall'azione del controllo AppKit e poi si
        // toglie il pannello. Una nuova pressione può arrivare nel frattempo: la richiesta resta.
        DispatchQueue.main.async { [weak self] in
            guard let self, self.isActive, self.mouseReleaseGate.deactivationPending,
                  self.mouseReleaseGate.pressedButtons.isEmpty else { return }
            self.finishDeactivation()
        }
    }

    private func finishDeactivation() {
        guard isActive else { return }
        releaseDeadline?.cancel()
        releaseDeadline = nil
        mouseReleaseGate.reset()
        removeTap()
        removeScreenObserver()
        hideOverlays()
        unlock.reset()
        unlockProgress = 0
        isActive = false
    }

    // MARK: - Event tap

    private func installTap() -> Bool {
        guard let tap = CGEvent.tapCreate(
            tap: .cghidEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: Self.eventMask,
            callback: { _, type, event, userInfo in
                guard let userInfo else { return Unmanaged.passUnretained(event) }
                let lock = Unmanaged<CleanLock>.fromOpaque(userInfo).takeUnretainedValue()
                return lock.handle(type: type, event: event)
            },
            userInfo: Unmanaged.passUnretained(self).toOpaque()
        ) else { return false }
        self.tap = tap
        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        runLoopSource = source
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        return true
    }

    private func removeTap() {
        if let tap { CGEvent.tapEnable(tap: tap, enable: false) }
        if let runLoopSource { CFRunLoopRemoveSource(CFRunLoopGetMain(), runLoopSource, .commonModes) }
        if let tap { CFMachPortInvalidate(tap) }
        tap = nil
        runLoopSource = nil
    }

    /// Il callback del tap: la sua sorgente vive sul run loop principale, quindi gira sul thread
    /// principale e può toccare lo stato pubblicato e AppKit.
    private func handle(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        // Il sistema disattiva i tap lenti o a sessione bloccata: si riarma, così la tastiera resta
        // bloccata invece di tornare libera di nascosto.
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if sessionActive, AXIsProcessTrusted(), let tap {
                // Durante la pausa un rilascio può essere sfuggito: si dimenticano le pressioni
                // in corso, così nessuno sblocco aspetta per sempre.
                let pending = mouseReleaseGate.deactivationPending
                mouseReleaseGate.invalidateTrackedPresses()
                CGEvent.tapEnable(tap: tap, enable: true)
                if pending { scheduleUserDeactivation() }
                return nil
            }
            DispatchQueue.main.async { [weak self] in self?.forceDeactivate() }
            return Unmanaged.passUnretained(event)
        }

        // I clic non si bloccano mai: se ne osservano solo i limiti.
        if handleMouseButton(type: type, event: event) {
            return Unmanaged.passUnretained(event)
        }

        if type == .keyDown {
            let code = event.getIntegerValueField(.keyboardEventKeycode)
            let isRepeat = event.getIntegerValueField(.keyboardEventAutorepeat) != 0
            registerUnlockKeyDown(code: code, isRepeat: isRepeat)
        } else if type == .flagsChanged {
            // Maiusc, Ctrl, Opzione, Comando, fn e Bloc Maiusc arrivano qui: sono i tasti vicini
            // a Esc, e un panno appoggiato su di loro deve azzerare il conteggio.
            registerUnlockKeyDown(code: event.getIntegerValueField(.keyboardEventKeycode), isRepeat: false)
        } else if type == Self.systemDefinedEventType,
                  let systemKey = systemKeyEvent(from: event), systemKey.isKeyDown {
            registerUnlockKeyDown(code: systemKey.code, isRepeat: systemKey.isRepeat)
        }

        // Tasti, scorrimento e gesti si inghiottono.
        return nil
    }

    private func handleMouseButton(type: CGEventType, event: CGEvent) -> Bool {
        let button: Int64
        let isDown: Bool
        switch type {
        case .leftMouseDown: (button, isDown) = (0, true)
        case .leftMouseUp: (button, isDown) = (0, false)
        case .rightMouseDown: (button, isDown) = (1, true)
        case .rightMouseUp: (button, isDown) = (1, false)
        case .otherMouseDown: (button, isDown) = (event.getIntegerValueField(.mouseEventButtonNumber), true)
        case .otherMouseUp: (button, isDown) = (event.getIntegerValueField(.mouseEventButtonNumber), false)
        default: return false
        }
        if isDown {
            mouseReleaseGate.buttonDown(button)
        } else if mouseReleaseGate.buttonUp(button) {
            // Non si toglie il tap dal suo stesso callback: si finisce al giro dopo.
            scheduleUserDeactivation()
        }
        return true
    }

    private func systemKeyEvent(from event: CGEvent) -> CleanLockSystemKeyEvent? {
        guard let nsEvent = NSEvent(cgEvent: event) else { return nil }
        return CleanLockSystemKeyEvent.decode(subtype: Int(nsEvent.subtype.rawValue), data1: nsEvent.data1)
    }

    private func registerUnlockKeyDown(code: Int64, isRepeat: Bool) {
        let unlocked = unlock.registerKeyDown(code: code, time: ProcessInfo.processInfo.systemUptime,
                                              isRepeat: isRepeat)
        unlockProgress = unlock.progress
        if unlocked { deactivate() }
    }

    // MARK: - Overlay

    private func showOverlays() {
        let frames = NSScreen.screens.map(\.frame)
        let targetFrames = frames.isEmpty ? [NSRect(x: 0, y: 0, width: 800, height: 600)] : frames
        // Le notifiche degli schermi arrivano a raffiche anche a misure invariate: si riusano i
        // pannelli, così l'overlay non lampeggia e non perde un clic.
        var reusable = overlays
        overlays = targetFrames.map { frame in
            if let index = reusable.firstIndex(where: { $0.frame == frame }) { return reusable.remove(at: index) }
            return makeOverlay(frame: frame)
        }
        reusable.forEach { $0.orderOut(nil) }
    }

    private func makeOverlay(frame: NSRect) -> NSPanel {
        let panel = CleanLockPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel],
                                   backing: .buffered, defer: false)
        panel.isFloatingPanel = true
        // Sopra la barra dei menu e le app a tutto schermo: il livello dei blocchi di sistema.
        panel.level = NSWindow.Level(rawValue: Int(CGShieldingWindowLevel()))
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        // Il primo clic arriva al pulsante «Unlock» anche se il pannello non diventa mai attivo.
        let host = OverlayHostingView(rootView: CleanLockOverlayView())
        host.frame = NSRect(origin: .zero, size: frame.size)
        host.autoresizingMask = [.width, .height]
        panel.contentView = host
        panel.orderFrontRegardless()
        return panel
    }

    private func hideOverlays() {
        overlays.forEach { $0.orderOut(nil) }
        overlays = []
    }

    private func installScreenObserver() {
        guard screenObserver == nil else { return }
        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in
            guard self?.isActive == true else { return }
            self?.showOverlays()
        }
    }

    private func removeScreenObserver() {
        if let screenObserver { NotificationCenter.default.removeObserver(screenObserver) }
        screenObserver = nil
    }

    private final class OverlayHostingView: NSHostingView<CleanLockOverlayView> {
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    }

    private func promptForAccessibility() {
        let alert = NSAlert()
        alert.messageText = "Accessibility needed"
        alert.informativeText = "To lock the keyboard safely, Maintenance needs the Accessibility permission. Grant it in System Settings and try again."
        alert.addButton(withTitle: "Open Settings")
        alert.addButton(withTitle: "Cancel")
        NSApp.activate(ignoringOtherApps: true)
        if alert.runModal() == .alertFirstButtonReturn { Permissions.requestAccessibility() }
    }
}

/// Pannello sopra le altre finestre, che i gestori di finestre ignorano (non è un dialogo).
final class CleanLockPanel: NSPanel {
    override func accessibilitySubrole() -> NSAccessibility.Subrole? { .unknown }
}

/// Macchina a stati del gesto di sblocco: conta le pressioni volute di un tasto. Gli altri tasti
/// azzerano, la ripetizione automatica non conta, una pausa lunga ricomincia da capo.
struct CleanLockUnlockCounter {
    let requiredKeyCode: Int64
    let threshold: Int
    let pressWindow: TimeInterval

    private(set) var progress = 0
    private var lastKeyTime: TimeInterval = -.greatestFiniteMagnitude

    init(requiredKeyCode: Int64, threshold: Int, pressWindow: TimeInterval) {
        self.requiredKeyCode = requiredKeyCode
        self.threshold = threshold
        self.pressWindow = pressWindow
    }

    /// Vero quando il conteggio arriva alla soglia: allora si sblocca.
    mutating func registerKeyDown(code: Int64, time: TimeInterval, isRepeat: Bool) -> Bool {
        guard !isRepeat else { return false }
        guard code == requiredKeyCode else {
            progress = 0
            lastKeyTime = -.greatestFiniteMagnitude
            return false
        }
        progress = time - lastKeyTime <= pressWindow ? progress + 1 : 1
        lastKeyTime = time
        return progress >= threshold
    }

    mutating func reset() {
        progress = 0
        lastKeyTime = -.greatestFiniteMagnitude
    }
}

/// Tasti di sistema (luminosità, volume, media, accensione) come codici sintetici.
struct CleanLockSystemKeyEvent: Equatable {
    static let systemDefinedEventTypeRawValue: UInt32 = 14
    static let powerKeySubtype = 1
    static let auxiliaryControlButtonsSubtype = 8
    static let keyDownState = 10
    static let keyUpState = 11
    private static let syntheticKeyCodeBase: Int64 = 10_000

    let code: Int64
    let isKeyDown: Bool
    let isRepeat: Bool

    static func decode(subtype: Int, data1: Int) -> CleanLockSystemKeyEvent? {
        switch subtype {
        case auxiliaryControlButtonsSubtype:
            let raw = UInt32(truncatingIfNeeded: data1)
            let keyCode = Int64((raw >> 16) & 0xffff)
            let state = Int((raw >> 8) & 0xff)
            guard state == keyDownState || state == keyUpState else { return nil }
            return CleanLockSystemKeyEvent(code: syntheticKeyCodeBase + keyCode,
                                           isKeyDown: state == keyDownState, isRepeat: (raw & 0x1) != 0)
        case powerKeySubtype:
            return CleanLockSystemKeyEvent(code: syntheticKeyCodeBase + Int64(powerKeySubtype),
                                           isKeyDown: true, isRepeat: false)
        default:
            return nil
        }
    }
}

/// Segue le pressioni del mouse iniziate a blocco attivo. Non legge lo stato globale dei
/// pulsanti e non inventa mai eventi: uno sblocco chiesto aspetta il rilascio vero.
struct CleanLockMouseReleaseGate {
    /// L'attesa massima di un rilascio (un mouse staccato a metà clic non deve tenere bloccato).
    static let releaseWaitLimit: TimeInterval = 5

    private(set) var pressedButtons: Set<Int64> = []
    private(set) var deactivationPending = false

    mutating func buttonDown(_ button: Int64) { pressedButtons.insert(button) }

    /// Vero quando questo rilascio completa uno sblocco in attesa.
    @discardableResult
    mutating func buttonUp(_ button: Int64) -> Bool {
        let wasTracked = pressedButtons.remove(button) != nil
        return wasTracked && deactivationPending && pressedButtons.isEmpty
    }

    /// Vero quando si può sbloccare subito.
    mutating func requestDeactivation() -> Bool {
        deactivationPending = true
        return pressedButtons.isEmpty
    }

    mutating func invalidateTrackedPresses() { pressedButtons.removeAll() }

    mutating func releaseWaitExpired() -> Bool {
        guard deactivationPending else { return false }
        pressedButtons.removeAll()
        return true
    }

    mutating func reset() {
        pressedButtons.removeAll()
        deactivationPending = false
    }
}

/// Overlay a tutto schermo mentre la tastiera è bloccata: rende chiaro lo stato, mostra quanto
/// manca allo sblocco e offre un pulsante «Unlock» cliccabile.
struct CleanLockOverlayView: View {
    @ObservedObject private var lock = CleanLock.shared
    @AppStorage(CleanLock.keepScreenVisibleKey) private var keepScreenVisible = false

    var body: some View {
        ZStack {
            if keepScreenVisible {
                Color.clear.ignoresSafeArea()
                cornerHUD
            } else {
                Color.black.ignoresSafeArea()
                blackout
            }
        }
    }

    private var blackout: some View {
        VStack(spacing: 18) {
            Image(systemName: "keyboard").font(.system(size: 48)).foregroundStyle(.white)
            Text("Keyboard locked for cleaning").font(.system(size: 23, weight: .semibold)).foregroundStyle(.white)
            Text("Press Escape 5 times to unlock").font(.system(size: 15)).foregroundStyle(.white.opacity(0.75))
            dots(size: 12, spacing: 11, on: .white, off: .white.opacity(0.22)).padding(.top, 2)
            Button(action: { lock.deactivate() }) {
                Text("Unlock")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.black)
                    .frame(minWidth: 130)
                    .padding(.vertical, 10).padding(.horizontal, 18)
                    .background(Capsule(style: .continuous).fill(Color.white))
            }
            .buttonStyle(.plain)
            .padding(.top, 6)
            Text("Your mouse and trackpad still work").font(.system(size: 12)).foregroundStyle(.white.opacity(0.5))
        }
        .padding(44)
        .frame(maxWidth: 460)
    }

    private var cornerHUD: some View {
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        return HStack(spacing: 12) {
            Image(systemName: "keyboard")
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(Color.soft)
                .frame(width: 28, height: 28)
                .background(Circle().fill(Color.primary.opacity(0.06)))
            VStack(alignment: .leading, spacing: 3) {
                Text("Keyboard locked for cleaning")
                    .font(.system(size: TypeScale.body, weight: .semibold))
                    .foregroundStyle(Color.strong)
                HStack(spacing: 8) {
                    Text("Press Escape 5 times to unlock")
                        .font(.system(size: TypeScale.small))
                        .foregroundStyle(Color.quiet)
                    dots(size: 6, spacing: 4, on: Color.strong, off: Color.primary.opacity(0.18))
                }
            }
            RaisedButton(title: "Unlock", size: TypeScale.small) { lock.deactivate() }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(shape.fill(Color.page))
        .overlay(shape.strokeBorder(Color.edge, lineWidth: 1))
        .shadow(color: .black.opacity(0.28), radius: 20, x: 0, y: 8)
        .padding(.top, 40)
        .padding(.trailing, 24)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
        .tint(.primary)
    }

    private func dots(size: CGFloat, spacing: CGFloat, on: Color, off: Color) -> some View {
        HStack(spacing: spacing) {
            ForEach(0..<lock.unlockThreshold, id: \.self) { i in
                Circle().fill(i < lock.unlockProgress ? on : off).frame(width: size, height: size)
            }
        }
        .animation(.easeOut(duration: 0.15), value: lock.unlockProgress)
    }
}
