//
//  ParkGiftCard.swift
//  The gift reveal: a "Gift from <friend>!" card that springs in over the park with the item's art on a glowing backdrop (slow rays, a confetti burst),
//  the item name and "Added to your bag". About 3.6 s, a tap closes it. Reduce Motion: a plain fade-in card, no rays, no confetti, no spring.
//

import SwiftUI

struct ParkGiftCard: View {
    let friend: String
    let item: StoreItem
    /// The free band the card stands in: the park's top row above it and the bottom row (Play, Go home) below it, in points from the screen's top / bottom edge. The card is laid out
    /// inside this band (its art shrinks on a short phone sideways) so it never covers a pill or a button.
    var top: CGFloat = 60
    var bottom: CGFloat = 86
    let close: () -> Void
    @State private var shown = false
    @State private var born = Date()
    private var calm: Bool { A11ySettings.shared.reduceMotion }

    var body: some View {
        ZStack {
            Color.black.opacity(0.12).ignoresSafeArea().onTapGesture { close() }.accessibilityHidden(true)
            if !calm { Confetti(born: born).allowsHitTesting(false).ignoresSafeArea() }
            GeometryReader { g in
                let art = min(170, max(76, g.size.height - top - bottom - 140))          // (the glow + item art: 170 pt when there is room, smaller in a short band; the rest of the card is text)
                let k = art / 170
                VStack(spacing: 0) {
                    Spacer(minLength: 0)
                    VStack(spacing: 10) {
                        Text("Gift from \(friend)!").font(SK.font(20, .black)).foregroundStyle(SK.ink)
                        ZStack {
                            if !calm { Rays(born: born).scaleEffect(k) }
                            Circle().fill(RadialGradient(colors: [SK.honey.opacity(0.9), SK.honey.opacity(0)], center: .center, startRadius: 4 * k, endRadius: 80 * k)).frame(width: art, height: art)
                            ItemArt(item: item, size: 104 * k).shadow(color: SK.shadow.opacity(0.25), radius: 6, y: 3)
                        }
                        .frame(width: art, height: art)
                        Text(item.name).font(SK.font(18, .heavy)).foregroundStyle(SK.ink)
                        HStack(spacing: 6) { Image(systemName: "gift.fill"); Text("Added to your bag") }
                            .font(SK.font(14, .bold)).foregroundStyle(SK.ink.opacity(0.7))
                    }
                    .padding(.horizontal, 26).padding(.vertical, 18)
                    .background(RoundedRectangle(cornerRadius: 28, style: .continuous).fill(SK.cream).shadow(color: SK.shadow.opacity(0.3), radius: 6, y: 3))
                    .overlay(RoundedRectangle(cornerRadius: 28, style: .continuous).strokeBorder(Color.white.opacity(0.6), lineWidth: 1.5))
                    .scaleEffect(calm ? 1 : (shown ? 1 : 0.4)).opacity(shown ? 1 : 0)
                    .onTapGesture { close() }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("Gift from \(friend): \(item.name). Added to your bag.")
                    .accessibilityAddTraits(.isButton).accessibilityHint("Closes the gift")
                    .accessibilityIdentifier("park-gift")
                    Spacer(minLength: 0)
                }
                .padding(.top, top).padding(.bottom, bottom)
                .frame(width: g.size.width, height: g.size.height)
            }
        }
        .onAppear {
            born = Date()
            if calm { withAnimation(.easeIn(duration: 0.25)) { shown = true } }
            else { withAnimation(.spring(response: 0.45, dampingFraction: 0.55)) { shown = true } }
        }
    }

    /// Slow spinning rays behind the item.
    private struct Rays: View {
        let born: Date
        var body: some View {
            TimelineView(.animation(minimumInterval: 1.0 / 30)) { t in
                let a = t.date.timeIntervalSince(born) * 25
                ZStack {
                    ForEach(0..<10, id: \.self) { k in
                        Capsule().fill(SK.honey.opacity(0.55)).frame(width: 14, height: 70).offset(y: -62).rotationEffect(.degrees(Double(k) * 36 + a))
                    }
                }
            }
        }
    }

    /// A short burst of confetti from the middle (fixed pseudo-random pieces; no state).
    private struct Confetti: View {
        let born: Date
        var body: some View {
            TimelineView(.animation(minimumInterval: 1.0 / 30)) { t in
                Canvas { ctx, size in
                    let age = t.date.timeIntervalSince(born)
                    guard age < 2.2 else { return }
                    let palette: [Color] = [SK.honey, SK.pink, SK.sky, SK.mint]
                    for k in 0..<36 {
                        let f = Double(k)
                        let ang = f * 2.399 + sin(f * 7.1) * 0.4
                        let speed = 150 + 130 * abs(sin(f * 3.7))
                        let x = size.width / 2 + cos(ang) * speed * age
                        let y = size.height / 2 - 60 + sin(ang) * speed * age * 0.8 + 260 * age * age
                        let r = CGRect(x: x - 4, y: y - 3, width: 8, height: 6)
                        ctx.opacity = max(0, 1 - age / 2.2)
                        ctx.fill(Path(roundedRect: r, cornerRadius: 2), with: .color(palette[k % palette.count]))
                    }
                }
            }
        }
    }
}
