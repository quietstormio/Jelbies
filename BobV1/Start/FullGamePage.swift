//
//  FullGamePage.swift
//  The Full Game's own screen (Store/FullGame.swift): the one-time $3.99 unlock, shown as a special thing and NOT as a card in the premium store. Same plum / midnight room and gold button as the
//  premium store, but only the Full Game: a hero of three Jelmiko together on a gold-ringed stage (a Critter, a Gem and a Shiny, the real 3D stage in its rest pose), the title, what it unlocks, the one gold
//  button (the hold check, then the buy: exactly the old flow), "Costs real money", Restore Purchases. Owned: "Unlocked", no buy button (and after a buy the page shows it, then closes by itself).
//  Every locked screen only opens this page through `FullGameHost` (the Jelly Spring, the Town bar; a free player who somehow reaches the premium store gets this page instead of it).
//  The pure parts (what it lists, the state, the entry points) are in `FullGamePageKit`, so the tests pin them without a screen.
//

import SwiftUI
import UIKit

nonisolated enum FullGamePageKit {
    /// Every screen that sells the Full Game. Each one opens this page (never the premium store).
    enum Entry: CaseIterable { case jellySpring, townBar }
    /// What an entry's locked button does: open the page (a pending approval holds it).
    static func opensPage(entry: Entry, action: FullGameCTA) -> Bool { action != .wait }

    struct Perk: Equatable { var symbol: String; var text: String }
    /// What the Full Game unlocks. Every line is a rule in the code:
    /// - three Jelmiko: `FullGame.canAdd` (free cap 1, `StartFlow.placeNew`) with `JellyRoster.maxCount` 3;
    /// - every colour at the Jelly Spring: `AdoptionCenter.locked` swaps every adopt button for the unlock button;
    /// - rare colour notices: `GameCare.rareNoticeCheck` returns early unless the Full Game is owned.
    static let perks: [Perk] = [
        Perk(symbol: "person.3.fill", text: "Adopt up to three Jelmiko"),
        Perk(symbol: "paintpalette.fill", text: "Every colour at the Jelly Spring"),
        Perk(symbol: "sparkles", text: "Rare colour notices"),
    ]
    static let title = "Full Game"
    static let oneTime = "One-Time Purchase"          // (`JellySpring.storekit`: the product's type is NonConsumable)

    enum State: Equatable {
        case unlocked
        case offer(label: String, action: FullGameCTA)
    }
    static func state(owned: Bool, price: String?, pending: Bool, busy: Bool) -> State {
        if owned { return .unlocked }
        return .offer(label: FullGameCTA.label(price: price, pending: pending), action: FullGameCTA.action(hasPrice: price != nil, pending: pending, busy: busy))
    }
    /// The three Jelmiko of the hero: a Gem in the middle (stage slot 0), a Critter and a Shiny beside it. Species ids of the Spring's own tabs (SpringTabs.swift): 17 Ruby, 4 Teddy, 10 Goldie.
    static let heroSpecies = [17, 4, 10]
    static func heroIDs() -> [Int] { heroSpecies.enumerated().map { JellyRoster.previewID(species: $1, slot: $0) } }
    /// The type scale: 1 on a phone, 1.2 to 1.5 on an iPad (from the window's short side), so the iPad's page fills its display.
    static func scale(width: CGFloat, height: CGFloat, isPad: Bool) -> CGFloat { isPad ? min(1.5, max(1.2, min(width, height) / 700)) : 1 }
}

struct FullGamePageView: View {
    var close: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduce
    @Environment(\.dynamicTypeSize) private var dts
    private let store = SpringStore.shared
    @State private var gate = false
    @State private var message: String?
    @State private var restoring = false
    @State private var camera = PickerCamera()
    @State private var ready = false
    @State private var openedOwned = false
    @State private var rowSpots: [SIMD2<Float>] = GameCamera.pickRowSpots(count: 3)
    @State private var camEpoch = 0

    private var state: FullGamePageKit.State { FullGamePageKit.state(owned: store.hasFullGame, price: store.fullGamePrice, pending: store.isFullGamePending, busy: store.isFullGameBusy) }
    private var inset: UIEdgeInsets {
        UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap(\.windows).first { $0.isKeyWindow }?.safeAreaInsets ?? .zero
    }

    var body: some View {
        GeometryReader { geo in
            let W = geo.size.width, H = geo.size.height
            let ts = FullGamePageKit.scale(width: W, height: H, isPad: PadLayout.isPad)
            ZStack(alignment: .topTrailing) {
                if W > H { landscape(W: W, H: H, ts: ts) } else { portrait(W: W, H: H, ts: ts) }
                closeButton
            }
            .frame(width: W, height: H)
        }
        .background(LuxBackdrop(lit: 1, reduce: reduce, dust: true))
        .parentGate(isPresented: $gate, always: true) { Task { await buy() } }
        .onAppear {
            openedOwned = store.hasFullGame
            camera.reduceMotion = reduce
            camera.setRow(species: FullGamePageKit.heroSpecies[0])
            camEpoch += 1
            Task { if store.fullGameProduct == nil { await store.loadProducts() } }          // (offline at launch: ask again when the page opens)
        }
        .onDisappear { camera.release() }
        .onChange(of: store.hasFullGame) { _, owned in
            guard owned, !openedOwned else { return }
            Task { @MainActor in          // bought here: "Unlocked" shows for a moment, then the player is back where he was
                try? await Task.sleep(nanoseconds: 1_600_000_000)
                close()
            }
        }
        .accessibilityElement(children: .contain).accessibilityIdentifier("fullgame-page")
    }

    // MARK: layouts

    private func portrait(W: CGFloat, H: CGFloat, ts: CGFloat) -> some View {
        let big = dts.isAccessibilitySize
        let colW = min(W - 2 * Space.gutter, 640 * ts)
        let column = VStack(spacing: 0) {
            if big { hero(side: min(W - 2 * Space.gutter, 320)).padding(.bottom, Space.row) }
            else { heroFlex().frame(maxHeight: colW) }
            titleBlock(ts: ts)
            perksCard(ts: ts).padding(.top, Space.groupTight)
            buyBlock(ts: ts).padding(.top, Space.section)
        }
        .frame(width: colW)
        .padding(.top, inset.top + 48).padding(.bottom, max(inset.bottom, Space.gutter) + 8)
        return Group {
            if big { ScrollView(.vertical) { column.frame(maxWidth: .infinity) }.scrollBounceBehavior(.basedOnSize) }
            else { column.frame(maxWidth: .infinity, maxHeight: .infinity) }
        }
        .frame(width: W, height: H)
    }

    private func landscape(W: CGFloat, H: CGFloat, ts: CGFloat) -> some View {
        let left = max(inset.left, 0), right = max(inset.right, 0)
        let gap = Space.section
        let rightW = min(max(W * 0.42 - right, 320), 560 * ts)
        let heroW = W - left - right - rightW - gap - 2 * Space.gutter
        let side = min(heroW, H - max(inset.top, 8) - max(inset.bottom, 16) - 16)
        return HStack(spacing: gap) {
            hero(side: max(side, 120)).frame(width: heroW, height: H).padding(.leading, 0)
            ScrollView(.vertical) {
                VStack(spacing: 0) {
                    titleBlock(ts: ts)
                    perksCard(ts: ts).padding(.top, Space.groupTight)
                    buyBlock(ts: ts).padding(.top, Space.section)
                }
                .frame(width: rightW)
                .padding(.vertical, max(inset.top, 8) + 28)
                .frame(minHeight: H)
            }
            .scrollBounceBehavior(.basedOnSize)
            .frame(width: rightW)
        }
        .padding(.leading, left + Space.gutter).padding(.trailing, right + Space.gutter)
        .frame(width: W, height: H, alignment: .leading)
    }

    // MARK: the hero

    private func heroFlex() -> some View {
        GeometryReader { g in
            hero(side: max(min(g.size.width, g.size.height), 120)).frame(width: g.size.width, height: g.size.height)
        }
    }

    /// Three Jelmiko on one gold-ringed stage: the real 3D stage (the Spring's own row, `ShowcaseStage` + `PickerCamera.setRow`), the ring drawn under their feet where the camera puts them.
    private func hero(side: CGFloat) -> some View {
        _ = camEpoch
        let proj = GameCamera.projectRow(spots: rowSpots)
        let xs = proj.map { CGFloat($0.foot.x) }, ys = proj.map { CGFloat($0.foot.y) }
        let bw = CGFloat(proj.map(\.bodyW).max() ?? 0.3)
        let xc = ((xs.min() ?? 0.5) + (xs.max() ?? 0.5)) / 2 * side
        let yf = (ys.reduce(0, +) / CGFloat(max(ys.count, 1))) * side
        let ringW = min(side * 0.98, ((xs.max() ?? 0.7) - (xs.min() ?? 0.3) + bw * 1.5) * side), ringH = ringW * 0.2
        return ZStack(alignment: .topLeading) {
            Circle().fill(RadialGradient(stops: [.init(color: Lux.gold.opacity(0.26), location: 0), .init(color: Lux.gold.opacity(0.07), location: 0.66), .init(color: Lux.gold.opacity(0), location: 1)], center: .center, startRadius: 0, endRadius: side * 0.5))
                .frame(width: side, height: side).offset(x: 0, y: -side * 0.04)
            Ellipse().fill(RadialGradient(colors: [Lux.gold.opacity(0.38), Lux.gold.opacity(0)], center: .center, startRadius: 0, endRadius: ringW * 0.5))
                .frame(width: ringW * 1.15, height: ringH * 1.5).blur(radius: 6).offset(x: xc - ringW * 0.575, y: yf - ringH * 0.75 + ringH * 0.2)
            Ellipse().fill(RadialGradient(stops: [.init(color: Color(hex: 0x56307E), location: 0), .init(color: Color(hex: 0x33175A), location: 0.55), .init(color: Color(hex: 0x1F0D3A), location: 1)], center: UnitPoint(x: 0.5, y: 0.35), startRadius: 0, endRadius: ringW * 0.5))
                .overlay(Ellipse().strokeBorder(Lux.gold, lineWidth: 1.5))
                .shadow(color: Lux.gold.opacity(0.45), radius: 13)
                .frame(width: ringW, height: ringH).offset(x: xc - ringW / 2, y: yf - ringH / 2 + ringH * 0.2)
            ShowcaseStage(roster: FullGamePageKit.heroIDs(), focusFirst: true, fullScreen: false, cutout: true, onReady: { m in m.care.previewFaceCamera(); ready = true }, plantedWave: AdoptionCenter.springPlantedWave, phoneMotionOff: true)
                .frame(width: side, height: side)
                .opacity(ready ? 1 : 0).animation(reduce ? nil : .easeInOut(duration: 0.3), value: ready)
                .allowsHitTesting(false)
        }
        .frame(width: side, height: side, alignment: .topLeading)
        .accessibilityElement().accessibilityLabel("Three Jelmiko together").accessibilityIdentifier("fullgame-stage")
    }

    // MARK: words

    private func titleBlock(ts: CGFloat) -> some View {
        VStack(spacing: 4 * ts) {
            Text(FullGamePageKit.title).font(Lux.font(32 * ts, .black)).foregroundStyle(Lux.cream).lineLimit(1).minimumScaleFactor(0.7).accessibilityAddTraits(.isHeader)
            Text(FullGamePageKit.oneTime).font(Lux.font(14 * ts, .bold)).foregroundStyle(Lux.gold)
        }
        .frame(maxWidth: .infinity)
    }

    private func perksCard(ts: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 10 * ts) {
            ForEach(FullGamePageKit.perks, id: \.text) { p in
                HStack(spacing: 12 * ts) {
                    Image(systemName: p.symbol).font(.system(size: 15 * ts, weight: .heavy)).foregroundStyle(Lux.gold)
                        .frame(width: 32 * ts, height: 32 * ts).background(Circle().fill(Color.white.opacity(0.08))).overlay(Circle().strokeBorder(Lux.gold.opacity(0.45), lineWidth: 1))
                    Text(p.text).font(Lux.font(17 * ts, .bold)).foregroundStyle(Lux.cream).fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                }
            }
        }
        .padding(Space.card * ts).frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: Space.cardRadius, style: .continuous).fill(Color.white.opacity(0.07))
            .overlay(RoundedRectangle(cornerRadius: Space.cardRadius, style: .continuous).strokeBorder(Lux.gold.opacity(0.35), lineWidth: 1)))
        .accessibilityElement(children: .combine).accessibilityIdentifier("fullgame-perks")
    }

    // MARK: the button

    @ViewBuilder private func buyBlock(ts: CGFloat) -> some View {
        VStack(spacing: 6 * ts) {
            switch state {
            case .unlocked:
                Label("Unlocked", systemImage: "checkmark.seal.fill").font(Lux.font(18 * ts, .black)).foregroundStyle(Lux.gold)
                    .frame(maxWidth: .infinity, minHeight: Space.buttonH * ts).background(Capsule().fill(Lux.gold.opacity(0.12))).overlay(Capsule().strokeBorder(Lux.gold.opacity(0.5), lineWidth: 1))
                    .accessibilityIdentifier("fullgame-unlocked")
            case .offer(let label, let action):
                Button { tapBuy(action) } label: {
                    Text(label).font(Lux.font(18 * ts, .black)).foregroundStyle(Lux.ink).lineLimit(1).minimumScaleFactor(0.6)
                        .padding(.horizontal, 12).frame(maxWidth: .infinity, minHeight: Space.buttonH * ts).background(Capsule().fill(Lux.goldGradient)).opacity(action == .wait ? 0.55 : 1)
                }
                .buttonStyle(.plain).disabled(action == .wait).accessibilityIdentifier("fullgame-buy")
                .accessibilityLabel(store.fullGamePrice.map { "Unlock Full Game, \($0)." } ?? (store.isFullGamePending ? label : FullGameCTA.accessibilityRetry))
                HStack(spacing: 6) {
                    Image(systemName: "creditcard").font(.system(size: 13 * ts, weight: .bold)).foregroundStyle(Lux.gold)
                    Text("Costs real money").font(Lux.font(13 * ts, .bold)).foregroundStyle(Lux.cream)
                }
                .frame(minHeight: 18)
                Button {
                    AudioHub.shared.uiTap(); restoring = true; message = nil
                    Task { let ok = await store.restore(); restoring = false; message = ok ? nil : "Could not check right now. Please try again." }
                } label: {
                    Text(restoring ? "Restoring\u{2026}" : "Restore Purchases").font(Lux.font(15 * ts, .bold)).foregroundStyle(Lux.cream.opacity(0.8)).underline().frame(minWidth: Space.tapMin, minHeight: Space.tapMin)
                }
                .buttonStyle(.plain).disabled(restoring).accessibilityIdentifier("fullgame-restore")
                if let message { Text(message).font(Lux.font(13 * ts, .medium)).foregroundStyle(Lux.cream.opacity(0.85)).multilineTextAlignment(.center) }
            }
        }
        .frame(maxWidth: .infinity)
    }

    private func tapBuy(_ action: FullGameCTA) {
        AudioHub.shared.uiTap()
        switch action {
        case .retry: message = nil; Task { await store.loadProducts() }          // (no price yet: ask again; the button turns into the price when it answers)
        case .buy: gate = true
        case .wait: break
        }
    }
    private func buy() async {
        message = nil
        switch await store.buyFullGame() {
        case .success: AudioHub.shared.play(.sparkle, volume: 0.7)
        case .failed, .unavailable: message = "That did not go through. Nothing was bought. Please try again."
        default: break
        }
    }

    /// The premium store's close button, in the same place and style.
    private var closeButton: some View {
        Button { AudioHub.shared.uiTap(); close() } label: {
            Image(systemName: "xmark").font(.system(size: 16, weight: .black)).foregroundStyle(Lux.cream)
                .frame(width: 44, height: 44).background(Circle().fill(Color.white.opacity(0.14))).overlay(Circle().strokeBorder(Lux.gold.opacity(0.5), lineWidth: 0.75))
        }
        .buttonStyle(.plain).padding(.top, inset.top + 3).padding(.trailing, max(inset.right, 0) + 16)
        .accessibilityLabel("Close").accessibilityIdentifier("fullgame-close")
    }
}

/// An overlay for the screen that sells the Full Game: a request opens the page over the whole screen (a fade), the page's close takes it away, and the process-wide roster and the shared orbit camera are put back
/// (the 3D stage overwrites the roster, and `PhotoCam` is global). `onClosed` runs after that: the Jelly Spring sets its own camera again there.
struct FullGameHost: View {
    @Binding var request: Bool
    @Binding var isOpen: Bool
    var onClosed: () -> Void = {}

    @Environment(\.accessibilityReduceMotion) private var reduce
    @State private var open = false
    @State private var rosterAtOpen: [Int] = []

    var body: some View {
        GeometryReader { geo in
            ZStack {
                if open {
                    ZStack {
                        Color.black.opacity(0.001)          // (blocks the screen underneath)
                        FullGamePageView(close: closeNow)
                    }
                    .transition(.opacity).zIndex(10)
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .ignoresSafeArea()
        .allowsHitTesting(open)
        .onChange(of: request) { _, r in
            guard r else { return }
            request = false
            if !open { openNow() }
        }
        .onChange(of: open) { _, o in isOpen = o }
        .onDisappear { if open { open = false; restoreGlobals() } }
        #if targetEnvironment(simulator)
        .onAppear {          // capture aid: `-FullGameOpen 1` opens the page a moment after the screen shows (the owned state has no button to press)
            guard UserDefaults.standard.bool(forKey: "FullGameOpen") else { return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 3.0) { if !open { openNow() } }
        }
        #endif
    }

    private func openNow() {
        rosterAtOpen = JellyRoster.current          // (the 3D stage overwrites it: this is what goes back)
        AudioHub.shared.play(.sparkle, volume: 0.6)
        withAnimation(.easeInOut(duration: reduce ? 0.2 : 0.4)) { open = true }
    }

    private func closeNow() {
        withAnimation(.easeInOut(duration: 0.35)) { open = false }
        Task { @MainActor in          // after the fade: nothing global may outlive the page
            try? await Task.sleep(nanoseconds: 700_000_000)
            if !open { restoreGlobals(); onClosed() }
        }
    }

    private func restoreGlobals() {
        if !rosterAtOpen.isEmpty { JellyRoster.current = rosterAtOpen }
        if PhotoCam.active { PhotoCam.active = false; PhotoCam.reset() }
    }
}
