//
//  SpringMoneyViews.swift
//  The money half of the Jelly Spring's look, drawn in the Spring's own style (cream and ink, honey accents, the dark pill with the darker lip).
//  Pure views: AdoptionCenter owns the state and passes the words and the actions in. Prices are always the App Store's text, never typed here.
//

import SwiftUI

/// A small pill that sits under the Spring's room line: "Rare find" or "Yours".
struct SpringTag: View {
    enum Kind: Equatable { case rareFind, yours }
    let kind: Kind
    /// The canvas scale the chip is drawn at (1 = a phone at design size): the words stay at least 11 pt and the touch area 44 pt on screen.
    var u: CGFloat = 1

    var body: some View {
        switch kind {
        case .rareFind: chip("sparkles", "Rare find", fill: SK.honey, id: "spring-tag-rare", small: true)
        case .yours: chip("checkmark.seal.fill", "Yours", fill: SK.mint, id: "spring-tag-yours", small: true)
        }
    }

    /// `fixed`: a font size, the text is then measured at its full width (never scaled or cut: the caller offers a smaller variant instead); nil = the old shrink-to-fit.
    private func chip(_ symbol: String, _ text: String, fill: Color, id: String, fixed: CGFloat? = nil, tap: Bool = false, small: Bool = false) -> some View {
        let f: CGFloat? = fixed.map { max($0, 11.5 / max(u, 0.1)) } ?? (small ? max(13, 11.5 / max(u, 0.1)) : nil)          // (a 13 pt design size on a 0.7 canvas is 9 pt on screen)
        let grow = tap ? max(0, (44 / max(u, 0.1) - 28) / 2) : 0
        return HStack(spacing: 5) {
            Image(systemName: symbol).font(.system(size: f.map { $0 - 1 } ?? 12, weight: .bold))
            if fixed != nil { Text(text).lineLimit(1).fixedSize(horizontal: true, vertical: false) } else { Text(text).lineLimit(1).minimumScaleFactor(0.8) }
        }
        .font(SK.font(f ?? 13, .heavy)).foregroundStyle(SK.ink)
        .padding(.horizontal, 12).frame(minHeight: 28)
        .background(Capsule().fill(fill).shadow(color: SK.ink.opacity(0.12), radius: 3, y: 1))
        .padding(.vertical, grow).contentShape(Rectangle()).padding(.vertical, -grow)          // (the look stays; the touch area is 44 pt on screen)
        .accessibilityIdentifier(id)
    }
}

/// The page dot of a species whose rare colour is on offer: a soft warm-gold halo that breathes (about 2.4 s a breath), a thin gold-to-rainbow ring and one tiny sparkle that twinkles.
/// It sits inside the dot's 26 pt cell (nothing reaches up into the epithet line) and is readable on every page colour: the halo is gold, the ring saturated, the dot keeps its white backing.
/// Reduce Motion: the same glow, held still at mid strength.
struct RareDotGlow: View {
    let reduce: Bool
    var phase: Double = 0
    var current: Bool = false

    var body: some View {
        if reduce { glow(breath: 0.55, twinkle: 0.8) }
        else {
            TimelineView(.animation) { ctx in
                let t = ctx.date.timeIntervalSinceReferenceDate
                glow(breath: 0.5 + 0.5 * sin(t * 2 * .pi / 2.4 + phase * 0.5), twinkle: 0.5 + 0.5 * sin(t * 2 * .pi / 1.7 + phase))
            }
        }
    }

    private func glow(breath: Double, twinkle: Double) -> some View {
        let gold = Color(hex: 0xFFC83D)
        let ring: CGFloat = current ? 26 : 21
        return ZStack {
            Circle().fill(RadialGradient(colors: [gold, gold.opacity(0.6), gold.opacity(0)], center: .center, startRadius: 5, endRadius: 18))
                .frame(width: 36, height: 36).scaleEffect(0.86 + 0.16 * breath).opacity(0.55 + 0.45 * breath)
            Circle().strokeBorder(AngularGradient(colors: [gold, Color(hex: 0xFF8FB8), Color(hex: 0xB89BFF), Color(hex: 0x6FD6C0), gold], center: .center), lineWidth: 2.5)
                .frame(width: ring, height: ring).opacity(0.7 + 0.3 * breath)
            Image(systemName: "sparkle").font(.system(size: 11, weight: .black)).foregroundStyle(Color.white)
                .shadow(color: gold, radius: 2)
                .scaleEffect(0.55 + 0.6 * twinkle).opacity(0.35 + 0.65 * twinkle)
                .offset(x: 8, y: -8)
        }
        .frame(width: 26, height: 26)
        .allowsHitTesting(false)
    }
}

/// REMOVE BEFORE APP STORE (layout preview, only with the phone test unlock and no App Store products): the stand-in for Apple's payment sheet.
struct SpringPreviewPaymentCard: ViewModifier {
    let store: SpringStore
    var enabled = true
    func body(content: Content) -> some View {
        content.overlay {
            if enabled, let req = store.previewRequest {
                ZStack {
                    Color.black.opacity(0.45).ignoresSafeArea()
                    VStack(spacing: 14) {
                        Text("Apple\u{2019}s payment sheet opens here").font(SK.font(20, .black)).foregroundStyle(SK.ink).multilineTextAlignment(.center)
                            .fixedSize(horizontal: false, vertical: true)
                        VStack(spacing: 2) {
                            Text(req.name).font(SK.font(18, .heavy)).foregroundStyle(SK.ink)
                            Text(req.price).font(SK.font(30, .black)).foregroundStyle(SK.ink)
                        }
                        Text("Test build: nothing is charged").font(SK.font(14, .semibold)).foregroundStyle(SK.ink.opacity(0.7))
                        Button { AudioHub.shared.uiTap(); store.answerPreview(paid: true) } label: {
                            Text("Pretend it\u{2019}s paid").font(SK.font(20, .black)).foregroundStyle(SK.ink)
                                .frame(maxWidth: .infinity, minHeight: 56).background(Capsule().fill(SK.honeyDeep))
                        }.buttonStyle(.plain).accessibilityIdentifier("preview-pay")
                        Button { AudioHub.shared.uiTap(); store.answerPreview(paid: false) } label: {
                            Text("Cancel").font(SK.font(17, .bold)).foregroundStyle(SK.ink.opacity(0.75)).underline().frame(minWidth: 44, minHeight: 44)
                        }.buttonStyle(.plain).accessibilityIdentifier("preview-cancel")
                    }
                    .padding(22).frame(maxWidth: 340)
                    .background(RoundedRectangle(cornerRadius: 26).fill(SK.cream).shadow(color: .black.opacity(0.25), radius: 12, y: 4))
                    .padding(24)
                }
                .accessibilityIdentifier("preview-payment-card")
            }
        }
    }
}
