//
//  AppleExtrasPanel.swift
//  The small settings card for the Apple extras (opened from the HUD like the sound panel): the optional nap-card Live Activity and a Siri & Shortcuts row (the system SiriTipView for "Check on the Jelbies" and the Shortcuts app link).
//

import SwiftUI
import AppIntents

struct AppleExtrasPanel: View {
    @Bindable var live: LiveActivities
    var close: () -> Void
    @State private var tipVisible = true

    private let ink = Color(red: 0.42, green: 0.34, blue: 0.30)
    private var tint: Color { ThemeStore.shared.controlAccent }

    var body: some View {
        HUDPanelFit { panel }
            .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(Color(red: 0.97, green: 0.94, blue: 0.88)).shadow(color: .black.opacity(0.2), radius: 6, y: 3))
            .accessibilityIdentifier("extras-panel")
    }

    private var panel: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Siri & Lock Screen").jFont(17, .bold).foregroundStyle(ink)
                Spacer()
                Button(action: close) {
                    Image(systemName: "xmark").font(.system(size: 13, weight: .bold)).foregroundStyle(ink)
                        .frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain).accessibilityLabel("Close Siri and Lock Screen settings")
            }

            Text("Live Activities").jFont(12, .bold).foregroundStyle(ink.opacity(0.6))
            Toggle(isOn: $live.napOn) {
                Label { Text("Nap card at bedtime") } icon: { Image(systemName: "moon.zzz.fill") }
                    .jFont(15, .semibold).foregroundStyle(ink)
            }
            .tint(tint).accessibilityIdentifier("extras-nap-toggle")
            Text("When the Jelmiko sleep (in the evening, or “goodnight”), a quiet card on the Lock Screen says when they are up.")
                .jFont(12, .medium).fixedSize(horizontal: false, vertical: true).foregroundStyle(ink.opacity(0.65))

            Divider().overlay(ink.opacity(0.15))

            Text("Siri & Shortcuts").jFont(12, .bold).foregroundStyle(ink.opacity(0.6))
            SiriTipView(intent: CheckOnJelbiesIntent(), isVisible: $tipVisible)
                .siriTipViewStyle(.automatic)
            Text("Feed, water, goodnight and race work too.")
                .jFont(12, .medium).fixedSize(horizontal: false, vertical: true).foregroundStyle(ink.opacity(0.65))
            HStack {
                Spacer()
                GatedButton(action: { ParentGateActions.openShortcuts() }) {
                    Label("Open Shortcuts", systemImage: "square.stack.3d.up.fill").jFont(14, .semibold).foregroundStyle(ink)
                        .frame(minHeight: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain).accessibilityIdentifier("extras-open-shortcuts")
            }
        }
        .padding(16)
        .frame(width: 300)
    }
}
