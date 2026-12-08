//
//  SupportPage.swift
//  The in-app Help & Support page (Settings > Help & Support). The same text is published from docs/SUPPORT.md (keep the two in step).
//  The address is selectable text, and a "Write to us" button opens a mailto link (behind the grown-up hold gate when `ParentGate.required`, UI/ParentGate.swift).
//

import SwiftUI

enum SupportText {
    static let email = "dione@mgsllc.io"
    static let sections: [InfoSection] = [
        InfoSection(heading: "How to play", paragraphs: [
            "Feed: tap the heart, then Feed, and pick a snack.",
            "Drink: tap the heart, then Drink.",
            "Power-ups: some foods give a boost for a while. The Shop shows which.",
            "Favourite food: every Jelmiko loves one food. Its power-up lasts twice as long.",
            "Clean: tap your Jelmiko, then Clean, to scrub, rinse and shine. Need a hand? Turn on Bath helper in Accessibility.",
            "Play: tap Play and pick a toy.",
            "Call by name: hold the mic button and say your Jelmiko's name. With Tap to talk on, tap the mic instead.",
            "Jelly Race, Jelly Show and Jelly Volleyball: go out to compete and earn JellyCoins."]),
        InfoSection(heading: "The mic is not working", paragraphs: [
            "A grown-up can turn the microphone on in your device's Settings, under Jelmiko. Turn on Microphone and Speech Recognition.",
            "The first time you use your voice, the device needs to download a small speech pack. Connect to the internet once. After that, it works offline."]),
        InfoSection(heading: "How do I start over?", paragraphs: [
            "Open Settings in the game and tap Reset save, then hold the red button. This erases your Jelmiko, JellyCoins and items for good."]),
    ]
}

struct SupportPage: View {
    let close: () -> Void
    private let ink = CloudTheme.ink
    @Environment(\.openURL) private var openURL
    var body: some View {
        InfoPage(title: "Help & Support", sections: SupportText.sections, identifier: "support-page", close: close) {
            VStack(alignment: .leading, spacing: 8) {
                Text("Email us").font(CloudTheme.font(18, .bold)).foregroundStyle(ink).accessibilityAddTraits(.isHeader)
                Text(SupportText.email).font(CloudTheme.font(16, .bold)).foregroundStyle(ink).textSelection(.enabled)
                    .accessibilityIdentifier("support-email")
                GatedButton {
                    if let url = URL(string: "mailto:\(SupportText.email)") { openURL(url) }
                } label: {
                    Text("Write to us").font(CloudTheme.font(16, .heavy)).foregroundStyle(ink)
                        .padding(.horizontal, 20).frame(minHeight: 44)
                        .background(Capsule().fill(Color.white))
                }
                .accessibilityIdentifier("support-write")
                .accessibilityHint(ParentGate.hint("Asks a grown-up first, then opens Mail", ungated: "Opens Mail"))
            }
            .padding(16).frame(maxWidth: .infinity, alignment: .leading).cloudCard(radius: 26)
        }
    }
}
