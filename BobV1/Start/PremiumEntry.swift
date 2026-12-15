//
//  PremiumEntry.swift
//  The way into the premium store from the coin Shop: `PremiumBanner` (a full-width plum / gold card at the very top of the Shop's scrolling content, softly glowing) and
//  `PremiumStoreHost` (an overlay at the Shop's root that plays the ~1.4 s transition from the tap point: a gold iris of light with a slight jelly wobble on its edge and gold
//  particles, then the store fades up and the pedestal light comes on last, over the WHOLE screen). Reduce Motion: a plain crossfade, no pulse, no sheen. A soft existing shimmer
//  sound plays (no new audio). The store runs on the LIVE save book, and the host puts the process-wide roster and the picker camera back whatever way the store goes away.
//  Hooks into ShopScreen: one `PremiumBanner` in the scroll content and one `PremiumStoreHost` overlay. (The Jelly Spring has no entry any more.)
//

import SwiftUI

/// The banner. It only reports where it was tapped; the host does the rest.
struct PremiumBanner: View {
    /// iPad: the Shop's scale factor for sizes and fonts (1 on iPhone).
    var sc: CGFloat = 1
    var onOpen: (CGPoint) -> Void
    /// Tucks the banner away (the small round badge on its top-right corner).
    var onClose: () -> Void = {}

    @Environment(\.accessibilityReduceMotion) private var reduce
    @State private var frame: CGRect = .zero
    private let shape = RoundedRectangle(cornerRadius: 24, style: .continuous)

    var body: some View {
        TimelineView(.animation(paused: reduce)) { ctx in
            let t = reduce ? 0 : ctx.date.timeIntervalSinceReferenceDate
            let pulse = reduce ? 0.6 : 0.5 + 0.5 * sin(t * 2 * .pi / 2.8)
            let sweep = reduce ? -1 : Lux.smooth(t.truncatingRemainder(dividingBy: 4) / 4, 0, 0.4)          // 0...1 across, then rests until the next one
            row
                .padding(16 * sc).padding(.trailing, 22 * sc)
                .frame(maxWidth: .infinity, minHeight: 76 * sc, alignment: .leading)
                .background(shape.fill(LinearGradient(colors: [Lux.plum, Lux.midnight], startPoint: .top, endPoint: .bottom)))
                .overlay { sheen(sweep).clipShape(shape).allowsHitTesting(false) }
                .overlay(shape.strokeBorder(Lux.gold.opacity(0.55 + 0.4 * pulse), lineWidth: 1))
                .shadow(color: Lux.gold.opacity(0.4 + 0.4 * pulse), radius: 6 + 8 * pulse)
        }
        .background(GeometryReader { g in Color.clear.onAppear { frame = g.frame(in: .global) }.onChange(of: g.frame(in: .global)) { _, f in frame = f } })
        .contentShape(shape)
        .onTapGesture(coordinateSpace: .global) { p in onOpen(p) }
        .accessibilityElement(children: .ignore).accessibilityLabel("Fresh fits. Premium packs. Costs real money.")
        .accessibilityAddTraits(.isButton).accessibilityIdentifier("premium-entry")
        .accessibilityAction { onOpen(CGPoint(x: frame.midX, y: frame.midY)) }
        .overlay(alignment: .topTrailing) { closeBadge.offset(x: 1 * sc, y: -1 * sc) }          // (the round badge sits wholly inside the card, 8 pt in from the top and the right edge)
        .padding(.horizontal, 16).padding(.top, 20)
    }

    /// A 26 pt cream badge inside the card's top-right corner (8 pt in from both edges), inside a 44 pt tap area.
    private var closeBadge: some View {
        Button(action: onClose) {
            Image(systemName: "xmark").font(.system(size: 11 * sc, weight: .bold)).foregroundStyle(SK.ink)
                .frame(width: 26 * sc, height: 26 * sc)
                .background(Circle().fill(SK.cream))
                .overlay(Circle().strokeBorder(Lux.gold, lineWidth: 1))
                .frame(width: 44 * sc, height: 44 * sc)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Hide this banner").accessibilityIdentifier("premium-banner-close")
    }

    private var row: some View {
        HStack(spacing: 12 * sc) {
            Image(systemName: "sparkles").font(.system(size: 20 * sc, weight: .black)).foregroundStyle(Lux.gold)
                .frame(width: 44 * sc, height: 44 * sc)
                .background(Circle().fill(LinearGradient(colors: [Lux.plum, Lux.midnight], startPoint: .top, endPoint: .bottom)))
                .overlay(Circle().strokeBorder(Lux.gold, lineWidth: 1))
            VStack(alignment: .leading, spacing: 2 * sc) {
                Text("Fresh Fits").font(Lux.font(18 * sc, .heavy)).foregroundStyle(Lux.cream)
                    .fixedSize(horizontal: false, vertical: true)
                Text("Premium Packs \u{00B7} Costs Real Money").font(Lux.font(13 * sc, .bold)).foregroundStyle(Lux.gold)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Image(systemName: "chevron.right").font(.system(size: 16 * sc, weight: .black)).foregroundStyle(Lux.gold)
        }
    }

    /// A faint diagonal band of light that crosses the card (nothing when `p` is outside 0...1).
    private func sheen(_ p: Double) -> some View {
        GeometryReader { g in
            let w = g.size.width * 0.3
            LinearGradient(colors: [.clear, Color.white.opacity(0.13), .clear], startPoint: .leading, endPoint: .trailing)
                .frame(width: w, height: g.size.height * 2.2)
                .rotationEffect(.degrees(20))
                .position(x: -w + (g.size.width + 2 * w) * p, y: g.size.height / 2)
                .opacity(p > 0 && p < 1 ? 1 : 0)
        }
    }
}

enum PremiumPhase: Equatable { case closed, opening(start: Date, origin: CGPoint), open }

struct PremiumStoreHost: View {
    /// The live save book (the Shop's `care.store`).
    let book: StoreBook
    /// The banner sets it to the tap point; the host takes it and clears it.
    @Binding var request: CGPoint?
    /// True while the store is up or opening (the Shop hides itself from VoiceOver then).
    @Binding var isOpen: Bool
    /// The Shop's own stage is paused while the store is up (and runs again on the way out).
    var stagePaused: (Bool) -> Void = { _ in }
    /// Called once the store is gone and the shared roster / orbit camera have been put back (after the fade): a screen with its own PhotoCam view (the Jelly Spring's picker) sets its camera again here.
    var onClosed: () -> Void = {}

    @Environment(\.accessibilityReduceMotion) private var reduce
    @State private var phase: PremiumPhase = .closed
    @State private var rosterAtOpen: [Int] = []
    @State private var homeIDs: [Int] = []
    /// Premium packs are for Full Game owners only: a free player who gets here by any route (a saved state, a dev argument) is shown the Full Game page instead.
    @State private var fullGameRequest = false
    @State private var fullGameOpen = false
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
                if phase != .closed { overlay(geo).transition(.opacity).zIndex(10) }
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .ignoresSafeArea()
        .allowsHitTesting(phase != .closed)
        .overlay { FullGameHost(request: $fullGameRequest, isOpen: $fullGameOpen) }
        .onChange(of: request) { _, p in
            guard let p else { return }
            request = nil
            if phase == .closed { open(at: p) }
        }
        .onChange(of: phase) { _, p in isOpen = p != .closed }
        .onDisappear { if phase != .closed { phase = .closed; restoreGlobals() } }          // (the Shop itself goes away with the store up)
        #if targetEnvironment(simulator)
        .onAppear {          // capture aid: `-PackOpen <slug>` opens the store (and that pack's page, PremiumStoreView.captureLaunch) a moment after the Shop shows
            guard UserDefaults.standard.string(forKey: "PackOpen") != nil else { return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { if phase == .closed { open(at: CGPoint(x: UIScreen.main.bounds.midX, y: UIScreen.main.bounds.midY)) } }
        }
        .onReceive(NotificationCenter.default.publisher(for: Notification.Name("PackCaptureTap"))) { n in
            guard let w = n.userInfo?["what"] as? String else { return }
            if w == "enter", phase == .closed { open(at: CGPoint(x: UIScreen.main.bounds.midX, y: UIScreen.main.bounds.midY)) }
            if w == "exit", phase == .open { closeStore() }
        }
        #endif
    }

    // MARK: the transition

    private func open(at p: CGPoint) {
        guard FullGame.unlocked else { fullGameRequest = true; return }
        rosterAtOpen = JellyRoster.current          // (the 3D preview overwrites it: this is what goes back)
        homeIDs = JellyRoster.savedIDs()          // who is at home: the Jelmiko the store dresses (what the Spring passed)
        if TipBook.shared.current == "shop" { TipBook.shared.dismiss() }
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
        Task { @MainActor in          // after the fade (the store's own onDisappear has put the roster back by then): nothing global may outlive the store
            try? await Task.sleep(nanoseconds: 700_000_000)
            if phase == .closed { restoreGlobals(); onClosed() }
        }
    }

    /// The roster as the room had it, and no orbit camera left on (the 3D preview may have engaged one).
    private func restoreGlobals() {
        if !rosterAtOpen.isEmpty { JellyRoster.current = rosterAtOpen }
        if PhotoCam.active { PhotoCam.active = false; PhotoCam.reset() }
    }

    /// One store view for the whole run (opening, open): the same identity, so the 3D preview is built once and the roster is restored once.
    @ViewBuilder private func overlay(_ geo: GeometryProxy) -> some View {
        ZStack {
            Color.black.opacity(0.001)          // (blocks the Shop underneath)
            TimelineView(.animation(paused: phase == .open)) { ctx in
                let p: Double = {
                    if case .opening(let start, _) = phase { return frozen ?? min(ctx.date.timeIntervalSince(start) / (reduce ? 0.5 : Self.duration), 1) }
                    return 1
                }()
                ZStack {
                    if !reduce, case .opening(_, let origin) = phase { LuxIris(progress: p, origin: origin, size: geo.size) }
                    PremiumStoreView(home: homeIDs, book: book, restoreRoster: rosterAtOpen, lit: reduce ? 1 : Lux.smooth(p, 0.82, 1), close: closeStore)
                        .opacity(reduce ? p : Lux.smooth(p, 0.52, 0.92))
                }
            }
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
