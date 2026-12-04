//
//  PremiumEntry.swift
//  The way into the premium store from the Jelmiko Spring: a softly glowing, gently pulsing card that sits on the page and never blocks adopting (it is small, and only the card
//  itself takes touches). Tapping it plays a ~1.4 s transition from the tap point: a gold iris of light with a slight jelly wobble on its edge and gold particles, then the store
//  fades up and the pedestal light comes on last. Reduce Motion: a plain crossfade. A soft existing shimmer sound plays (no new audio).
//  Hook into AdoptionCenter: one `PremiumEntryHost(...)` overlay. Everything else is here, so the Spring's coming tabs rework merges without touching it.
//

import SwiftUI

struct PremiumEntryHost: View {
    /// Who is at home (the Jelmiko the store dresses).
    let home: [Int]
    /// Where the card sits (the Spring page decides; the default is the bottom edge).
    @Binding var isOpen: Bool
    var alignment: Alignment = .topLeading
    /// The Spring's own stage is paused while the store is up (and runs again on the way out).
    var stagePaused: (Bool) -> Void = { _ in }

    @Environment(\.accessibilityReduceMotion) private var reduce
    private enum Phase: Equatable { case closed, opening(start: Date, origin: CGPoint), open }
    @State private var phase: Phase = .closed
    @State private var cardFrame: CGRect = .zero
    static let duration: Double = 1.4

    private var frozen: Double? {
        #if targetEnvironment(simulator)
        UserDefaults.standard.object(forKey: "PackTransitionFreeze") as? Double
        #else
        nil
        #endif
    }

    var body: some View {
        GeometryReader { geo in
            ZStack {
                entryCard.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: alignment)          // (stays mounted under the store so closing is a fade back to it)
                    .padding(.top, 100).padding(.leading, 14)          // (under the close button, left of the title: clear of the pick button and the card)
                if phase != .closed { overlay(geo) }
            }
        }
        .ignoresSafeArea()
        .onChange(of: phase) { _, p in isOpen = p != .closed }
        #if targetEnvironment(simulator)
        .onReceive(NotificationCenter.default.publisher(for: Notification.Name("PackCaptureTap"))) { n in
            guard let w = n.userInfo?["what"] as? String else { return }
            if w == "enter", phase == .closed { open(at: CGPoint(x: UIScreen.main.bounds.midX, y: UIScreen.main.bounds.maxY - 60)) }
            if w == "exit", phase == .open { closeStore() }
        }
        #endif
    }

    // MARK: the card

    private var entryCard: some View {
        TimelineView(.animation(paused: reduce)) { ctx in
            let t = reduce ? 0 : ctx.date.timeIntervalSinceReferenceDate
            let pulse = reduce ? 0.6 : 0.5 + 0.5 * sin(t * 2 * .pi / 2.8)
            VStack(spacing: 4) {
                Image(systemName: "sparkles").font(.system(size: 20, weight: .black)).foregroundStyle(Lux.gold)
                    .frame(width: 52, height: 52)
                    .background(Circle().fill(LinearGradient(colors: [Lux.plum, Lux.midnight], startPoint: .top, endPoint: .bottom)))
                    .overlay(Circle().strokeBorder(Lux.gold.opacity(0.55 + 0.4 * pulse), lineWidth: 1.2))
                    .shadow(color: Lux.gold.opacity(0.4 + 0.4 * pulse), radius: 6 + 9 * pulse)
                Text("Premium").font(Lux.font(11, .black)).multilineTextAlignment(.center).foregroundStyle(Color(hex: 0x5A3A12))
            }
            .frame(minWidth: 64, minHeight: 60)
            .background(GeometryReader { g in Color.clear.onAppear { cardFrame = g.frame(in: .global) }.onChange(of: g.frame(in: .global)) { _, f in cardFrame = f } })
            .contentShape(Rectangle())
            .onTapGesture(coordinateSpace: .global) { p in if phase == .closed { open(at: p) } }
            .scaleEffect(reduce ? 1 : 1 + 0.012 * pulse)
        }
        .frame(minHeight: 48)
        .accessibilityElement(children: .ignore).accessibilityLabel("Premium packs. Clothes and tricks that cost real money.")
        .accessibilityAddTraits(.isButton).accessibilityIdentifier("premium-entry")
        .accessibilityAction { if phase == .closed { open(at: CGPoint(x: cardFrame.midX, y: cardFrame.midY)) } }
        .allowsHitTesting(phase == .closed)
    }

    // MARK: the transition

    private func open(at p: CGPoint) {
        stagePaused(true)
        AudioHub.shared.play(.sparkle, volume: 0.6)
        phase = .opening(start: Date(), origin: p)
        if frozen == nil {
            DispatchQueue.main.asyncAfter(deadline: .now() + (reduce ? 0.5 : Self.duration)) { if case .opening = phase { phase = .open } }
        }
    }

    private func closeStore() {
        withAnimation(.easeInOut(duration: 0.35)) { phase = .closed }
        stagePaused(false)
    }

    @ViewBuilder private func overlay(_ geo: GeometryProxy) -> some View {
        switch phase {
        case .closed: EmptyView()
        case .open:
            PremiumStoreView(home: home, lit: 1, close: closeStore).transition(.opacity).zIndex(10)
        case .opening(let start, let origin):
            TimelineView(.animation) { ctx in
                let p = frozen ?? min(ctx.date.timeIntervalSince(start) / (reduce ? 0.5 : Self.duration), 1)
                ZStack {
                    if !reduce { LuxIris(progress: p, origin: origin, size: geo.size) }
                    PremiumStoreView(home: home, lit: reduce ? 1 : Lux.smooth(p, 0.82, 1), close: closeStore)
                        .opacity(reduce ? p : Lux.smooth(p, 0.52, 0.92))
                }
            }
            .zIndex(10)
        }
    }
}

/// The gold iris: a disc of plum / midnight grows from the tap point with a wobbling jelly edge, a gold ring and a flash at the start, and gold particles thrown off the edge.
struct LuxIris: View {
    let progress: Double
    let origin: CGPoint
    let size: CGSize

    var body: some View {
        Canvas { g, sz in
            let maxR = hypot(max(origin.x, sz.width - origin.x), max(origin.y, sz.height - origin.y)) * 1.05
            let grow = Lux.smooth(progress, 0, 0.72)
            let r = maxR * grow
            let calm = 1 - Lux.smooth(progress, 0.5, 0.78)
            let wob = 0.035 * calm * sin(.pi * min(grow * 1.4, 1))
            func edge(_ extra: CGFloat) -> Path {
                var path = Path()
                let n = 96
                for i in 0...n {
                    let a = Double(i) / Double(n) * 2 * .pi
                    let w = 1 + wob * (sin(5 * a + progress * 12) + 0.6 * sin(9 * a - progress * 17))
                    let rr = max(r * w + extra, 0)
                    let pt = CGPoint(x: origin.x + rr * cos(a), y: origin.y + rr * sin(a))
                    if i == 0 { path.move(to: pt) } else { path.addLine(to: pt) }
                }
                path.closeSubpath(); return path
            }
            if grow > 0 {
                let disc = edge(0)
                g.fill(disc, with: .radialGradient(Gradient(colors: [Lux.plum, Lux.midnight]), center: origin, startRadius: 0, endRadius: max(r, 1)))
                let ringA = (1 - Lux.smooth(progress, 0.6, 0.78)) * 0.95
                g.stroke(edge(0), with: .color(Lux.gold.opacity(ringA)), lineWidth: 5 * (1 - grow) + 1.5)
                g.drawLayer { l in
                    l.addFilter(.blur(radius: 10))
                    l.stroke(edge(-3), with: .color(Lux.gold.opacity(ringA * 0.8)), lineWidth: 14)
                }
            }
            let flash = 1 - Lux.smooth(progress, 0, 0.3)
            if flash > 0 {
                g.fill(Path(ellipseIn: CGRect(x: origin.x - 160, y: origin.y - 160, width: 320, height: 320)),
                       with: .radialGradient(Gradient(colors: [Color(hex: 0xFFF0B8).opacity(0.9 * flash), Lux.gold.opacity(0.4 * flash), .clear]), center: origin, startRadius: 0, endRadius: 160))
            }
            for i in 0..<44 {
                let a = Double(i) * 2.399963, sp = 0.55 + 0.45 * abs(sin(Double(i) * 1.7))
                let life = min(max((progress - 0.02 * Double(i % 7)) / 0.8, 0), 1)
                guard life > 0, life < 1 else { continue }
                let rr = r * (0.55 + 0.5 * sp * life) + 14 * sp
                let x = origin.x + rr * cos(a), y = origin.y + rr * sin(a) - 24 * life * life
                let s = (1 - life) * (2 + 3 * sp)
                g.fill(Path(ellipseIn: CGRect(x: x - s, y: y - s, width: s * 2, height: s * 2)), with: .color(Lux.gold.opacity((1 - life) * 0.9)))
            }
        }
        .allowsHitTesting(false).ignoresSafeArea()
    }
}
