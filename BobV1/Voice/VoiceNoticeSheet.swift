//
//  VoiceNoticeSheet.swift
//  The card about the microphone: the first-press explainer (shown before the system permission alert) and the reasons the mic cannot be
//  used (denied, needs the internet once, not available), with an Open Settings button where Settings can fix it. Scrolls, so it fits landscape.
//

import SwiftUI
import UIKit

enum VoiceNoticeText {
    static func title(_ n: VoiceNotice) -> String {
        switch n {
        case .explainer: return "Talk to your Jelmiko"
        case .denied: return "The microphone is off"
        case .needsInternet: return "Voice needs the internet once to get ready"
        case .unavailable: return "Voice isn't ready"
        }
    }
    static func body(_ n: VoiceNotice) -> String {
        switch n {
        case .explainer:
            return "Jelmiko can listen for their names and tricks when you hold the mic. Nothing leaves your device. Your device will ask to use the microphone next. Say yes so they can hear you."
        case .denied:
            return "Jelmiko can't hear you because the microphone is turned off for this app. You can turn it on in Settings, or type a command in the trick book."
        case .needsInternet:
            return "Connect to Wi-Fi or mobile data, then tap the mic again. After that, voice works without the internet."
        case .unavailable:
            return "Voice can't start on this device right now. Tap the mic to try again, or type a command in the trick book."
        }
    }
    static func openSettings() {
        if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
    }
}

struct VoiceNoticeSheet: View {
    let notice: VoiceNotice
    var primary: () -> Void
    var openBook: () -> Void
    var close: () -> Void
    @State private var gateSettings = false

    @Environment(\.verticalSizeClass) private var vsc
    @State private var contentHeight: CGFloat = 0

    /// The sheet fits its content: iPhone upright = a height detent (the measured content height, which already has its own 20 pt padding top and bottom; no blank band); iPad = a centred card (`.fitted`) around the helper-scaled content;
    /// iPhone sideways keeps the full-height sheet (the content scrolls).
    var body: some View {
        Group {
            if HUDLayout.isPad {
                PadScaled(scale: HUDLayout.padCardScale(size: HUDLayout.padSize)) { content }
                    .accessibilityElement(children: .contain).accessibilityIdentifier("voice-notice")
                    .presentationSizing(.fitted)
            } else {
                ScrollView { content.frame(maxWidth: .infinity) }
                    .scrollBounceBehavior(.basedOnSize)
                    .accessibilityIdentifier("voice-notice")
                    .presentationDetents(vsc == .compact ? [.large] : (contentHeight > 0 ? [.height(contentHeight)] : [.medium]))
            }
        }
        .background(FocusStyle.cream.ignoresSafeArea())
        .parentGate(isPresented: $gateSettings) { VoiceNoticeText.openSettings() }
    }

    private var content: some View {
        VStack(spacing: 14) {
            Image(systemName: notice == .denied ? "mic.slash.fill" : (notice == .needsInternet ? "wifi" : "mic.fill"))
                .font(.system(size: 34, weight: .semibold)).foregroundStyle(SK.pinkStrong)
                .accessibilityHidden(true)
            Text(VoiceNoticeText.title(notice))
                .jFont(21, .bold).foregroundStyle(FocusStyle.brown).multilineTextAlignment(.center)
                .accessibilityAddTraits(.isHeader)
            Text(VoiceNoticeText.body(notice))
                .jFont(16, .medium).foregroundStyle(FocusStyle.brown).multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            if notice == .explainer {
                button("Turn on the mic", id: "voice-notice-continue", filled: true) { primary() }
                button("Not now", id: "voice-notice-close", filled: false) { close() }
            } else {
                if notice == .denied { button("Open Settings", id: "voice-notice-settings", filled: true) { gateSettings = true } }
                button("Open tricks", id: "voice-notice-book", filled: notice != .denied) { openBook() }
                button("Close", id: "voice-notice-close", filled: false) { close() }
            }
        }
        .padding(20).frame(maxWidth: 480)
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { contentHeight = $0 }
    }

    private func button(_ title: String, id: String, filled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).jFont(17, .bold)
                .foregroundStyle(filled ? Color.white : FocusStyle.brown)
                .frame(maxWidth: .infinity, minHeight: 48)
                .background(Capsule().fill(filled ? SK.pinkStrong : Color.white.opacity(0.75)))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(id)
    }
}

/// The trick book sheet's size (replaces `.padSheetSizing()` on it): iPhone untouched (`.automatic`); iPad = page card, except a small iPad (< 1200 pt wide) sideways, where the page covers the
/// coin pill and the left pills, so it gets the centred form card.
struct TrickBookSheetSizing: ViewModifier {
    func body(content: Content) -> some View {
        if !HUDLayout.isPad { content.presentationSizing(.automatic) } else {
            let s = HUDLayout.padSize
            if s.width > s.height && s.width < 1200 { content.presentationSizing(.form) } else { content.presentationSizing(.page) }
        }
    }
}
extension View { func trickBookSheetSizing() -> some View { modifier(TrickBookSheetSizing()) } }
