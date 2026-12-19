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
    /// - rare colour alerts: `GameCare.rareNoticeCheck` returns early unless the Full Game is owned; it posts a message on the HOME screen only (its home only guard);
    /// - the premium pack store: its Shop entries show only to owners (`ShopUI`), `PremiumStoreHost.open` shows this page to anyone else, and `SpringStore.buy(pack:)` refuses without it.
    static let perks: [Perk] = [
        Perk(symbol: "person.3.fill", text: "Adopt Up to Three Jelmiko"),
        Perk(symbol: "paintpalette.fill", text: "Every Colour at the Jelly Spring"),
        Perk(symbol: "bell.badge.fill", text: "Rare Colour Alerts at Home"),
        Perk(symbol: "bag.fill", text: "Unlocks the Premium Kit Store"),
    ]
    static let title = "Full Game"
    static let partyLabel = "Full Game Unlocked!"
    /// Seconds the party lasts before the page fades away (the dance lets go first, then the win move is about 3 s; the confetti rain 3.2 s).
    static let partySeconds: Double = 3.4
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
    /// The hero's dance: the Ears dance's own two-step (`EarsTwoStep`, BlobBrain+Ears.swift) on a private reactor, on a fixed slow beat, in place, no music and no listening (the real `Ears.shared` is never touched). The Jelmiko step in unison.
    @MainActor static func makeDancer() -> EarsReactor {
        let r = EarsReactor(); r.store = nil; r.lineUpAfter = nil; r.twoStepOnly = true
        return r
    }
    static let heroSpecies = [17, 4, 10]
    static func heroIDs() -> [Int] { heroSpecies.enumerated().map { JellyRoster.previewID(species: $1, slot: $0) } }
    /// The type scale: 1 on a phone, 1.2 to 1.5 on an iPad (from the window's short side), so the iPad's page fills its display.
    static func scale(width: CGFloat, height: CGFloat, isPad: Bool) -> CGFloat { isPad ? min(1.5, max(1.2, min(width, height) / 700)) : (height > width ? min(1.15, max(1, height / 820)) : 1) }
}

struct FullGamePageView: View {
    var close: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduce
    @Environment(\.dynamicTypeSize) private var dts
    private let store = SpringStore.shared
    @State private var gate = false
    @State private var message: String?
    @State private var restoring = false
    @State private var restoreAsked = false          // (set when Restore Purchases is tapped; kept past the end of the restore, because the owned flag reaches the screen a moment after it)
    @State private var camera = PickerCamera()
    @State private var ready = false
    @State private var openedOwned = false
    @State private var rowSpots: [SIMD2<Float>] = GameCamera.pickRowSpots(count: 3)
    @State private var camEpoch = 0
    /// The party after a buy made on this page: the three Jelmiko cheer, confetti falls over the whole page, the button reads "Full Game Unlocked!", then the page fades away (`FullGamePageKit.partySeconds`).
    @State private var celebrating = false
    @State private var partyStart = Date()
    @State private var partyDone = false
    @State private var heroModel: MelonModel?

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
                if celebrating { PartyConfetti(start: partyStart, reduce: reduce || A11ySettings.shared.reduceMotion, size: CGSize(width: W, height: H)).allowsHitTesting(false).accessibilityHidden(true).transition(.opacity) }
                if celebrating { Color.clear.contentShape(Rectangle()).onTapGesture { endParty() }.accessibilityHidden(true) }          // (a tap anywhere skips to the fade)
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
        .onDisappear { camera.release(); heroModel = nil }
        .onChange(of: store.hasFullGame) { _, owned in
            guard owned, !openedOwned else { return }
            if restoreAsked {          // Restore Purchases is not a buy: no party, "Unlocked" shows for a moment, then the player is back where he was
                Task { @MainActor in
                    try? await Task.sleep(nanoseconds: 1_600_000_000)
                    close()
                }
            } else { startParty() }          // a buy (the sheet, an Ask to Buy approval, the test buy)
        }
        .accessibilityElement(children: .contain).accessibilityIdentifier("fullgame-page")
    }

    // MARK: layouts

    /// The hero's vertical extent as fractions of the stage square: the highest head (and ear) to the bottom of the ring's glow. The layout box is exactly this tall, so no empty band hides in the square's transparent top and bottom.
    private var heroExtent: (top: CGFloat, bottom: CGFloat) {
        let proj = GameCamera.projectRow(spots: rowSpots)
        let top = proj.map { CGFloat($0.top.y) }.min() ?? 0.3
        let ringTop = heroRing(side: 1)
        return (max(0, top - 0.04), min(1.2, ringTop.yc + ringTop.h * 0.68))
    }
    private var extentH: CGFloat { max(0.3, heroExtent.bottom - heroExtent.top) }

    private func portrait(W: CGFloat, H: CGFloat, ts baseTs: CGFloat) -> some View {
        let big = dts.isAccessibilitySize
        let compact = H < 720
        let colW = PadLayout.isPad ? W - 2 * 28 : W - 2 * Space.gutter
        let textW = PadLayout.isPad ? min(colW, 920) : colW
        // Fill: the hero is as wide as the screen lets it be (the stage square's edges are empty, so a phone's hero may use the full width); when that leaves the picture shorter than the space,
        // the words grow to take the rest (about 430 pt of words at scale 1, 330 compact), so no empty band is left over.
        let avail = H - (inset.top + (PadLayout.isPad ? 40 : 48)) - (max(inset.bottom, Space.gutter) + 8)
        let heroH = extentH * (PadLayout.isPad ? colW : W)
        let owned = store.hasFullGame          // (the owned page has no price note or Restore: less to fill, so the words get taller instead of the bands)
        let wordsH: CGFloat = (compact ? 330 : 430) - (owned ? (compact ? 70 : 90) : 0)
        let fit = big ? baseTs : (avail - heroH) / wordsH
        let ts = big ? baseTs : max(baseTs, min(fit, baseTs * (PadLayout.isPad ? 1.5 : 1.2)))
        let air = big ? 1 : max(1, min(fit / ts, 2.2))          // (what the type cannot take, the spacing does: taller rows, a taller button, roomier gaps)
        let column = VStack(spacing: 0) {
            if big { hero(side: min(W - 2 * Space.gutter, 320)).padding(.bottom, Space.row) }
            else { heroFlex(maxSide: PadLayout.isPad ? colW : W).frame(maxHeight: .infinity) }
            VStack(spacing: 0) {
                titleBlock(ts: ts, compact: compact)
                perksCard(ts: ts, compact: compact, air: air).padding(.top, (compact ? Space.row : Space.groupTight) * air)
                buyBlock(ts: ts, air: air).padding(.top, (compact ? Space.row : Space.section) * air)
            }
            .frame(width: textW)
        }
        .frame(width: colW)
        .padding(.top, inset.top + (PadLayout.isPad ? 40 : 48)).padding(.bottom, max(inset.bottom, Space.gutter) + 8)
        return Group {
            if big { ScrollView(.vertical) { column.frame(maxWidth: .infinity) }.scrollBounceBehavior(.basedOnSize) }
            else { column.frame(maxWidth: .infinity, maxHeight: .infinity) }
        }
        .frame(width: W, height: H)
    }

    private func landscape(W: CGFloat, H: CGFloat, ts: CGFloat) -> some View {
        let left = max(inset.left, 0), right = max(inset.right, 0)
        if PadLayout.isPad { return AnyView(padLandscape(W: W, H: H, ts: ts, left: left, right: right)) }
        let gap = Space.section
        let rightW = min(max(W * 0.36 - right, 300), 520)
        let lair = max(1, min((H - 40) / 330, 1.5))          // (the spare height goes into the spacing, so both halves fill the screen)
        let heroW = W - left - right - rightW - gap - 2 * Space.gutter
        return AnyView(HStack(spacing: gap) {
            GeometryReader { g in
                hero(side: max(min(heroW * 1.04, (g.size.height - 16) / extentH), 120)).frame(width: g.size.width, height: g.size.height)
            }
            .frame(width: heroW, height: H)
            ScrollView(.vertical) {
                VStack(spacing: 0) {
                    titleBlock(ts: ts, compact: true)
                    perksCard(ts: ts, compact: true, air: lair).padding(.top, Space.row * lair)
                    buyBlock(ts: ts, air: lair).padding(.top, Space.row * lair)
                }
                .frame(width: rightW)
                .padding(.vertical, 8)
                .frame(minHeight: H)
            }
            .scrollBounceBehavior(.basedOnSize)
            .frame(width: rightW)
        }
        .padding(.leading, left + Space.gutter).padding(.trailing, right + Space.gutter)
        .frame(width: W, height: H, alignment: .leading))
    }

    /// iPad sideways: the hero across the top (it takes all the height the words leave), then the title, and the list and the buy block side by side. A left / right split would leave a wide, short hero in a tall pane.
    private func padLandscape(W: CGFloat, H: CGFloat, ts: CGFloat, left: CGFloat, right: CGFloat) -> some View {
        let colW = W - left - right - 2 * 40
        let half = (min(colW, 1240) - 32) / 2
        return VStack(spacing: 0) {
            heroFlex(maxSide: colW).frame(maxHeight: .infinity)
            titleBlock(ts: ts, compact: false)
            HStack(alignment: .center, spacing: 32) {
                perksCard(ts: ts, compact: false).frame(width: half)
                buyBlock(ts: ts).frame(width: half)
            }
            .padding(.top, Space.groupTight)
        }
        .padding(.top, max(inset.top, 8) + 44).padding(.bottom, max(inset.bottom, 24) + 8)
        .padding(.leading, left + 40).padding(.trailing, right + 40)
        .frame(width: W, height: H)
    }

    // MARK: the hero

    private func heroFlex(maxSide: CGFloat) -> some View {
        GeometryReader { g in
            hero(side: max(min(maxSide, g.size.width, g.size.height / extentH), 120)).frame(width: g.size.width, height: g.size.height)
        }
    }

    /// The ring under the three bodies, as fractions of the stage square: its centre (x, y), width and height. Centred on the feet (a touch lower, so the feet stand well inside it).
    private func heroRing(side: CGFloat) -> (xc: CGFloat, yc: CGFloat, w: CGFloat, h: CGFloat) {
        let proj = GameCamera.projectRow(spots: rowSpots)
        let xs = proj.map { CGFloat($0.foot.x) }, ys = proj.map { CGFloat($0.foot.y) }
        let bw = CGFloat(proj.map(\.bodyW).max() ?? 0.3)
        let w = min(0.98, ((xs.max() ?? 0.7) - (xs.min() ?? 0.3) + bw * 1.7)), h = w * 0.2
        let yf = ys.reduce(0, +) / CGFloat(max(ys.count, 1))
        return (((xs.min() ?? 0.5) + (xs.max() ?? 0.5)) / 2 * side, (yf + h * 0.1) * side, w * side, h * side)
    }

    /// Three Jelmiko on one gold-ringed stage: the real 3D stage (the Spring's own row, `ShowcaseStage` + `PickerCamera.setRow`), the ring drawn under their feet where the camera puts them.
    /// The box is `side` wide and only as tall as the picture (`extentH`): the square stage is drawn shifted up inside it.
    private func hero(side: CGFloat) -> some View {
        _ = camEpoch
        let ext = heroExtent
        let r = heroRing(side: side)
        let xc = r.xc, yc = r.yc, ringW = r.w, ringH = r.h
        return ZStack(alignment: .topLeading) {
            Circle().fill(RadialGradient(stops: [.init(color: Lux.gold.opacity(0.26), location: 0), .init(color: Lux.gold.opacity(0.07), location: 0.66), .init(color: Lux.gold.opacity(0), location: 1)], center: .center, startRadius: 0, endRadius: side * 0.5))
                .frame(width: side, height: side).offset(x: 0, y: -side * 0.04)
            Ellipse().fill(RadialGradient(colors: [Lux.gold.opacity(0.38), Lux.gold.opacity(0)], center: .center, startRadius: 0, endRadius: ringW * 0.5))
                .frame(width: ringW * 1.15, height: ringH * 1.5).blur(radius: 6).offset(x: xc - ringW * 0.575, y: yc - ringH * 0.75)
            Ellipse().fill(RadialGradient(stops: [.init(color: Color(hex: 0x56307E), location: 0), .init(color: Color(hex: 0x33175A), location: 0.55), .init(color: Color(hex: 0x1F0D3A), location: 1)], center: UnitPoint(x: 0.5, y: 0.35), startRadius: 0, endRadius: ringW * 0.5))
                .overlay(Ellipse().strokeBorder(Lux.gold, lineWidth: 1.5))
                .shadow(color: Lux.gold.opacity(0.45), radius: 13)
                .frame(width: ringW, height: ringH).offset(x: xc - ringW / 2, y: yc - ringH / 2)
            ShowcaseStage(roster: FullGamePageKit.heroIDs(), focusFirst: true, fullScreen: false, cutout: true, onReady: { m in m.care.previewFaceCamera(); ready = true; heroModel = m; if !(reduce || A11ySettings.shared.reduceMotion) { m.heroDancer = FullGamePageKit.makeDancer() } }, plantedWave: AdoptionCenter.springPlantedWave, phoneMotionOff: true)
                .frame(width: side, height: side)
                .opacity(ready ? 1 : 0).animation(reduce ? nil : .easeInOut(duration: 0.3), value: ready)
                .allowsHitTesting(false)
        }
        .frame(width: side, height: side, alignment: .topLeading)
        .offset(y: -ext.top * side)
        .frame(width: side, height: (ext.bottom - ext.top) * side, alignment: .topLeading)
        .accessibilityElement().accessibilityLabel("Three Jelmiko together").accessibilityIdentifier("fullgame-stage")
    }

    // MARK: words

    private func titleBlock(ts: CGFloat, compact: Bool) -> some View {
        VStack(spacing: 4 * ts) {
            Text(FullGamePageKit.title).font(Lux.font((compact ? 28 : 32) * ts, .black)).foregroundStyle(Lux.cream).lineLimit(1).minimumScaleFactor(0.7).accessibilityAddTraits(.isHeader)
            Text(FullGamePageKit.oneTime).font(Lux.font(14 * ts, .bold)).foregroundStyle(Lux.gold)
        }
        .frame(maxWidth: .infinity)
    }

    private func perksCard(ts: CGFloat, compact: Bool, air: CGFloat = 1) -> some View {
        let icon: CGFloat = (compact ? 28 : 32) * ts
        let sizes: [CGFloat] = [17, 16, 15, 14, 13, 12]
        // One shared type size for all four rows: the biggest size at which the longest row fits (ViewThatFits tries them in turn).
        func rows(_ fs: CGFloat, last: Bool = false) -> some View {
            VStack(alignment: .leading, spacing: (compact ? 6 : 10) * ts * air) {
                ForEach(FullGamePageKit.perks, id: \.text) { p in
                    HStack(spacing: 12 * ts) {
                        Image(systemName: p.symbol).font(.system(size: icon * 0.47, weight: .heavy)).foregroundStyle(Lux.gold)
                            .frame(width: icon, height: icon).background(Circle().fill(Color.white.opacity(0.08))).overlay(Circle().strokeBorder(Lux.gold.opacity(0.45), lineWidth: 1))
                        Text(p.text).font(Lux.font(fs * ts, .bold)).foregroundStyle(Lux.cream).lineLimit(1).fixedSize(horizontal: !last, vertical: false)
                        if last { Spacer(minLength: 0) }
                    }
                }
            }
        }
        let fitted = ViewThatFits(in: .horizontal) {
            rows(sizes[0]); rows(sizes[1]); rows(sizes[2]); rows(sizes[3]); rows(sizes[4]); rows(sizes[5], last: true)
        }
        return HStack(spacing: 0) {
            if PadLayout.isPad { Spacer(minLength: 0) }
            fitted
            Spacer(minLength: 0)
            if PadLayout.isPad { EmptyView() }
        }
        .padding(.horizontal, (compact ? 12 : Space.card) * ts).padding(.vertical, (compact ? 12 : Space.card) * ts * air).frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: Space.cardRadius, style: .continuous).fill(Color.white.opacity(0.07))
            .overlay(RoundedRectangle(cornerRadius: Space.cardRadius, style: .continuous).strokeBorder(Lux.gold.opacity(0.35), lineWidth: 1)))
        .accessibilityElement(children: .combine).accessibilityIdentifier("fullgame-perks")
    }

    // MARK: the button

    @ViewBuilder private func buyBlock(ts: CGFloat, air: CGFloat = 1) -> some View {
        VStack(spacing: 6 * ts * air) {
            switch state {
            case .unlocked:
                Label(celebrating ? FullGamePageKit.partyLabel : "Unlocked", systemImage: "checkmark.seal.fill").font(Lux.font(18 * ts, .black)).lineLimit(1).minimumScaleFactor(0.7).foregroundStyle(Lux.gold)
                    .frame(maxWidth: .infinity, minHeight: Space.buttonH * ts * sqrt(air)).background(Capsule().fill(Lux.gold.opacity(0.12))).overlay(Capsule().strokeBorder(Lux.gold.opacity(0.5), lineWidth: 1))
                    .accessibilityIdentifier("fullgame-unlocked")
            case .offer(let label, let action):
                Button { tapBuy(action) } label: {
                    Text(label).font(Lux.font(18 * ts, .black)).foregroundStyle(Lux.ink).lineLimit(1).minimumScaleFactor(0.6)
                        .padding(.horizontal, 12).frame(maxWidth: .infinity, minHeight: Space.buttonH * ts * sqrt(air)).background(Capsule().fill(Lux.goldGradient)).opacity(action == .wait ? 0.55 : 1)
                }
                .buttonStyle(.plain).disabled(action == .wait).accessibilityIdentifier("fullgame-buy")
                .accessibilityLabel(store.fullGamePrice.map { "Unlock Full Game, \($0)." } ?? (store.isFullGamePending ? label : FullGameCTA.accessibilityRetry))
                HStack(spacing: 6) {
                    Image(systemName: "creditcard").font(.system(size: 13 * ts, weight: .bold)).foregroundStyle(Lux.gold)
                    Text("Costs Real Money").font(Lux.font(13 * ts, .bold)).foregroundStyle(Lux.cream)
                }
                .frame(minHeight: 18)
                Button {
                    AudioHub.shared.uiTap(); restoring = true; restoreAsked = true; message = nil
                    Task { let ok = await store.restore(); restoring = false; if !store.hasFullGame { restoreAsked = false }; message = ok ? nil : "Could not check right now. Please try again." }
                } label: {
                    Text(restoring ? "Restoring\u{2026}" : "Restore Purchases").font(Lux.font(15 * ts, .bold)).foregroundStyle(Lux.cream.opacity(0.8)).underline().frame(minWidth: Space.tapMin, minHeight: Space.tapMin)
                }
                .buttonStyle(.plain).disabled(restoring).accessibilityIdentifier("fullgame-restore")
                if let message { Text(message).font(Lux.font(13 * ts, .medium)).foregroundStyle(Lux.cream.opacity(0.85)).multilineTextAlignment(.center).lineLimit(nil).fixedSize(horizontal: false, vertical: true) }
            }
        }
        .frame(maxWidth: .infinity)
    }

    private func startParty() {
        guard !celebrating else { return }
        partyStart = Date(); partyDone = false
        withAnimation(.easeIn(duration: 0.15)) { celebrating = true }
        AudioHub.shared.play(.perkSparkle, volume: 0.6)
        if let m = heroModel { m.heroWon = []; m.heroCelebrate = true }          // (the stage ends the two-step and starts the win move on each Jelmiko: BlobBrain+Win.swift, with his own cheer)
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: UInt64(FullGamePageKit.partySeconds * 1_000_000_000))
            endParty()
        }
    }
    /// The end of the party (its time, or a tap): the page fades back to where the player was. Once.
    private func endParty() {
        guard celebrating, !partyDone else { return }
        partyDone = true
        close()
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
        case .failed, .unavailable: message = "That did not go through. Nothing was purchased. Please try again."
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
    @State private var focusSpotsAtOpen: [SIMD2<Float>] = []          // (the three-Jelmiko close-up sets the camera's GLOBAL focus spots: the Spring's one-Jelmiko close-up must get its own back, or he comes back small)
    @State private var focusFramedAtOpen: [SIMD2<Float>] = []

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
        focusSpotsAtOpen = GameCamera.focusSpots; focusFramedAtOpen = GameCamera.focusFramed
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
        GameCamera.focusSpots = focusSpotsAtOpen; GameCamera.focusFramed = focusFramedAtOpen
    }
}


/// The party's confetti over the whole page: the same look as the Show's and the new-Jelmiko arrival's (plain opaque rounded pieces in honey / pink / sky / mint / violet, no blur), a burst out of the stage
/// and a rain from the top (`ArrivalConfettiTuning` sizes). Reduce Motion: no motion at all, a soft gold glow fades in and out instead.
private struct PartyConfetti: View {
    let start: Date
    let reduce: Bool
    let size: CGSize
    private static let palette: [Color] = [Color(red: 1, green: 0.78, blue: 0.28), Color(red: 0.95, green: 0.42, blue: 0.62), Color(red: 0.36, green: 0.68, blue: 0.98),
                                           Color(red: 0.42, green: 0.84, blue: 0.62), Color(red: 0.62, green: 0.48, blue: 0.95)]

    var body: some View {
        if reduce {
            TimelineView(.animation(minimumInterval: 0.1)) { ctx in
                let t = ctx.date.timeIntervalSince(start)
                Rectangle().fill(RadialGradient(colors: [Lux.gold.opacity(0.28), .clear], center: .top, startRadius: 0, endRadius: max(size.width, size.height) * 0.7))
                    .opacity(max(0, min(1, t / 0.4, (FullGamePageKit.partySeconds - t) / 0.4)))
            }
            .frame(width: size.width, height: size.height).ignoresSafeArea()
        } else {
            TimelineView(.animation(minimumInterval: 1.0 / 30)) { ctx in
                let age = ctx.date.timeIntervalSince(start)
                Canvas { g, sz in
                    // burst: out of the stage (upper middle) in every direction, then pulled down
                    let cx = sz.width / 2, cy = sz.height * 0.28
                    if age < 2.2 {
                        for k in 0..<60 {
                            let f = Double(k)
                            let ang = f * 2.399963 + sin(f * 1.7) * 0.3
                            let sp = (260 + 520 * abs(sin(f * 2.3 + 0.4))) * Double(max(sz.width, sz.height) / 800 + 0.5) / 1.4
                            let t = CGFloat(age)
                            let x = cx + CGFloat(cos(ang) * sp) * t, y = cy + CGFloat(sin(ang) * sp) * t + 420 * t * t
                            g.opacity = max(0, 1 - age / 2.2)
                            piece(&g, x: x, y: y, rot: f * 1.3 + Double(t) * (3 + f.truncatingRemainder(dividingBy: 4)), color: Self.palette[k % 5])
                        }
                    }
                    // rain over the whole width, from above the top
                    g.opacity = 1
                    for k in 0..<ArrivalConfettiTuning.rain * 2 {
                        let f = Double(k)
                        let delay = (f * 0.6180339).truncatingRemainder(dividingBy: 1) * 0.9
                        let t = age - delay
                        guard t > 0 else { continue }
                        let x0 = sz.width * (0.02 + 0.96 * (f * 0.7548776).truncatingRemainder(dividingBy: 1))
                        let fall = (340 + 160 * abs(sin(f * 2.1))) * Double(max(1, sz.height / 800))
                        let x = x0 + CGFloat(sin(t * 3 + f) * 22), y = -20 + CGFloat(fall * t)
                        guard y < sz.height + 20 else { continue }
                        piece(&g, x: x, y: y, rot: f + t * (2 + f.truncatingRemainder(dividingBy: 3)), color: Self.palette[(k + 2) % 5])
                    }
                }
            }
            .frame(width: size.width, height: size.height).ignoresSafeArea()
        }
    }

    private func piece(_ ctx: inout GraphicsContext, x: CGFloat, y: CGFloat, rot: Double, color: Color) {
        var c = ctx
        c.translateBy(x: x, y: y)
        c.rotate(by: .radians(rot))
        c.fill(Path(roundedRect: CGRect(x: -4, y: -5.5, width: 8, height: 11), cornerRadius: 2), with: .color(color))
    }
}
