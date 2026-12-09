// SPDX-License-Identifier: GPL-3.0-or-later
import SwiftUI

/// Clean Lock section directly on the page (no Cards, neutral switch, §1.3, §1.5).
struct CleanLockView: View {
    @Binding var trusted: Bool
    @ObservedObject private var lock = CleanLock.shared
    @AppStorage(CleanLock.keepScreenVisibleKey) private var keepScreenVisible = false
    private let timer = Timer.publish(every: 2, on: .main, in: .common).autoconnect()

    var body: some View {
        VStack(spacing: 0) {
            if !trusted {
                InlineNotice(
                    text: "Clean Lock needs the Accessibility permission to lock the keyboard safely.",
                    tone: .ochre,
                    buttonTitle: "Open Settings"
                ) { Permissions.requestAccessibility() }
            }
            ScrollView {
                VStack(alignment: .leading, spacing: Layout.sectionGap) {
                    PageHeader("Clean Lock")

                    VStack(alignment: .leading, spacing: 14) {
                        Text("Lock the keyboard to clean your Mac")
                            .font(.system(size: TypeScale.large, weight: .semibold))
                            .foregroundStyle(Color.strong)
                        Text("Keys, scrolling and trackpad gestures stop working, so you can wipe the keyboard and trackpad without typing or clicking anything by accident. The pointer and clicks keep working.")
                            .font(.system(size: TypeScale.body))
                            .foregroundStyle(Color.soft)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: 560, alignment: .leading)
                        RaisedButton(title: "Lock Keyboard", symbol: "lock.fill") {
                            lock.activate()
                        }
                        .disabled(!trusted)
                        .padding(.top, 2)
                    }

                    Hairline()

                    HStack(alignment: .top, spacing: Layout.sectionGap) {
                        VStack(alignment: .leading, spacing: 12) {
                            SectionHeader("How to Unlock")
                            VStack(alignment: .leading, spacing: 10) {
                                step("escape", "Press Escape 5 times in a row. Any other key resets the count, so wiping the keyboard can't unlock it.")
                                step("cursorarrow.click", "Or click Unlock on the screen: the mouse and trackpad are never locked.")
                                step("power", "Quitting Maintenance, or switching user, always unlocks.")
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .topLeading)

                        VStack(alignment: .leading, spacing: 12) {
                            SectionHeader("While Locked")
                            Toggle(isOn: $keepScreenVisible) {
                                Text("Keep screen visible")
                                    .font(.system(size: TypeScale.body))
                                    .foregroundStyle(Color.strong)
                            }
                            .toggleStyle(NeutralSwitchStyle())
                            Text(keepScreenVisible
                                 ? "A small indicator stays in the corner of the screen and you see your windows."
                                 : "The screen goes black, which also shows dust and streaks better.")
                                .font(.system(size: TypeScale.small))
                                .foregroundStyle(Color.quiet)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .frame(maxWidth: .infinity, alignment: .topLeading)
                    }
                }
                .padding(.horizontal, Layout.pageMargin)
                .padding(.top, 22)
                .padding(.bottom, Layout.bottomPad)
                .overlayScroller()
            }
            .scrollIndicators(.never)
        }
        .onAppear { trusted = CleanLock.hasAccessibility }
        .onReceive(timer) { _ in
            guard !trusted, NSApp.isActive else { return }
            trusted = CleanLock.hasAccessibility
        }
    }

    private func step(_ symbol: String, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: symbol)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(Color.quiet)
                .frame(width: 18)
            Text(text)
                .font(.system(size: TypeScale.body))
                .foregroundStyle(Color.soft)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
