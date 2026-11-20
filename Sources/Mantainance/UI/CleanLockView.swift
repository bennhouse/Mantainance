// SPDX-License-Identifier: GPL-3.0-or-later
import SwiftUI

/// La sezione Clean Lock: cosa fa, come si sblocca, e il pulsante per bloccare.
struct CleanLockView: View {
    @ObservedObject private var lock = CleanLock.shared
    @AppStorage(CleanLock.keepScreenVisibleKey) private var keepScreenVisible = false
    @State private var trusted = CleanLock.hasAccessibility
    private let timer = Timer.publish(every: 2, on: .main, in: .common).autoconnect()

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Card {
                    HStack(alignment: .top, spacing: 16) {
                        Image(systemName: "keyboard").font(.system(size: 34, weight: .light)).tone(.secondary)
                            .frame(width: 48)
                        VStack(alignment: .leading, spacing: 6) {
                            Text("Lock the keyboard to clean your Mac").font(.title3.weight(.semibold))
                            Text("Keys, scrolling and trackpad gestures stop working, so you can wipe the keyboard and the trackpad without typing or clicking anything by accident. The pointer and clicks keep working.")
                                .tone(.secondary).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    HStack {
                        Spacer()
                        Button { lock.activate() } label: {
                            Label("Lock Keyboard", systemImage: "lock.fill").padding(.horizontal, 8)
                        }
                        .controlSize(.large)
                        .keyboardShortcut("l")
                        .disabled(!trusted)
                        Spacer()
                    }
                    .padding(.top, 6)
                }
                HStack(alignment: .top, spacing: 14) {
                    Card("How to Unlock", symbol: "lock.open") {
                        VStack(alignment: .leading, spacing: 8) {
                            step("escape", "Press Escape 5 times in a row. Any other key starts the count again, so wiping the keyboard can't unlock it.")
                            step("cursorarrow.click", "Or click Unlock on the screen: the mouse and the trackpad are never locked.")
                            step("power", "Quitting Mantainance, or switching user, always unlocks.")
                        }
                    }
                    Card("While Locked", symbol: "display") {
                        Toggle("Keep screen visible", isOn: $keepScreenVisible)
                        Text(keepScreenVisible
                             ? "A small indicator stays in the corner of the screen and you see your windows."
                             : "The screen goes black, which also shows dust and streaks better.")
                            .font(.caption).tone(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, Layout.gutter)
            .padding(.top, Layout.detailTop)
            .padding(.bottom, Layout.gutter)
        }
        .scrollIndicators(.never)
        .safeAreaInset(edge: .top, spacing: 0) {
            if !trusted {
                Banner(text: "Clean Lock needs the Accessibility permission to lock the keyboard safely.",
                       buttonTitle: "Open Settings") { Permissions.requestAccessibility() }
            }
        }
        .onReceive(timer) { _ in trusted = CleanLock.hasAccessibility }
    }

    private func step(_ symbol: String, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: symbol).tone(.secondary).frame(width: 18)
            Text(text).font(.callout).fixedSize(horizontal: false, vertical: true)
        }
    }
}
