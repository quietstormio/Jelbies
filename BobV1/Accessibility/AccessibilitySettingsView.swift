//
//  AccessibilitySettingsView.swift
//  The in-app Accessibility sheet (gear, Settings, Accessibility). Every row is a native Toggle / Picker bound to `A11ySettings`.
//

import SwiftUI

struct AccessibilitySettingsView: View {
    @Bindable var settings: A11ySettings = .shared
    var close: () -> Void = {}
    @Environment(\.openURL) private var openURL

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    toggle("Reduce Motion in the Game", $settings.reduceMotionInApp, "a11y-reduce-motion")
                    toggle("Longer Hints", $settings.longerHints, "a11y-longer-hints")
                } header: { Text("Seeing") } footer: {
                    Text("Camera moves become fades. Jelly jiggle stays. Hints stay until you use them.")
                }
                Section {
                    toggle("Sound Captions", $settings.captions, "a11y-captions")
                    toggle("Announce Events with VoiceOver", $settings.announcements, "a11y-announce")
                } header: { Text("Hearing") } footer: {
                    Text("Captions show sounds like \"Pip chirps\" under the top bar.")
                }
                if Self.partBLanded { Section {
                    Picker("Race Controls", selection: $settings.raceAssist) {
                        ForEach(RaceAssist.allCases, id: \.self) { Text($0.title).tag($0) }
                    }
                    .accessibilityIdentifier("a11y-race-assist")
                    .listRowBackground(SK.tile)
                    toggle("Jump for Me Over Hurdles", $settings.autoJump, "a11y-auto-jump")
                    toggle("Relaxed Rhythm Timing", $settings.relaxedTiming, "a11y-relaxed-timing")
                } header: { Text("Playing") } footer: {
                    Text(Self.raceFootnote(settings.raceAssist) + " Relaxed timing widens the windows in drills, the Show dance and the trick ring. In races it gives a wider green zone.")
                } }
                Section {
                    toggle("Bath Helper", $settings.bathHelper, "a11y-bath-helper")
                } header: { Text("Bathing") } footer: {
                    Text("Shows a button that scrubs for you.")
                }
                if Self.partBLanded { Section {
                    toggle("Tap to Talk (Instead of Hold)", $settings.tapToTalk, "a11y-tap-to-talk")
                } header: { Text("Talking") } footer: {
                    Text("Tap the mic once to start and once to stop.")
                } }
                Section {
                    GatedButton(action: { ParentGateActions.openSettings() }) { Text("System Accessibility Settings") }
                    .accessibilityIdentifier("a11y-system-settings")
                    .listRowBackground(SK.tile)
                } footer: {
                    Text("Jelmiko also follows VoiceOver, Switch Control, Larger Text up to a size limit, and Reduce Motion.")
                }
            }
            .scrollContentBackground(.hidden)
            .background(SK.cream)
            // Explicit colours so the sheet reads the same under Dark Mode: ink text on light tile rows over the cream page.
            .foregroundStyle(SK.ink)
            .tint(SK.sky)
            .navigationTitle("Accessibility")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done", action: close).accessibilityIdentifier("a11y-done") } }
        }
        .preferredColorScheme(.light)
        .accessibilityIdentifier("a11y-settings")
    }

    /// The Playing and Talking rows drive code that ships in Accessibility part B; flip when B merges so no row does nothing.
    static let partBLanded = true

    static func raceFootnote(_ a: RaceAssist) -> String {
        switch a {
        case .off: return "Off: pull down and let go to hop."
        case .forgiving: return "Forgiving: a wider green zone."
        case .oneButton: return "One button: a single Hop button."
        case .auto: return "Auto run: your Jelmiko runs, you cheer. It pays half the JellyCoins."
        }
    }

    private func toggle(_ title: String, _ b: Binding<Bool>, _ id: String) -> some View {
        Toggle(title, isOn: b).accessibilityIdentifier(id).listRowBackground(SK.tile)
    }
}
