//
//  TownUI.swift
//  Places to go: the "Go Out" pill, the Town ("Where To?": a little map, the destinations; the player goes alone, the Jellies stay home), the Track panel (Waddle / Focus, prizes,
//  Go race; Train comes next), the Bag sheet (snacks / wear / care with a pink action each, the room-space meter) and the HUD buttons
//  (Drops pill, Bag, Go out, the boost badge).
//

import SwiftUI

// MARK: - HUD pieces of the living room

/// The round "Go Out" button (left rail, a cream 48 pt circle like the book, bag and mic): it opens the Town ("Where To?").
struct GoOutButton: View {
    var action: () -> Void
    var body: some View {
        Button {
            UIImpactFeedbackGenerator(style: .soft).impactOccurred(); AudioHub.shared.uiTap(); action()
        } label: {
            Image(systemName: "door.left.hand.open").font(.system(size: 22, weight: .semibold))
                .foregroundStyle(CareMenu.brown).frame(width: HUDTuning.railWidth, height: HUDTuning.railRow).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Go Out").accessibilityIdentifier("go-out")
        .accessibilityHint("Opens the Town: Jelly Race, Shop, Jelly Show, Jelly Volleyball")
        .accessibilityShowsLargeContentViewer { Label("Go Out", systemImage: "door.left.hand.open") }
        .keyboardShortcut("o", modifiers: .command)
    }
}

struct BagButton: View {
    let store: StoreBook
    var action: () -> Void
    var body: some View {
        Button { UIImpactFeedbackGenerator(style: .soft).impactOccurred(); AudioHub.shared.uiTap(); action() } label: {
            Image(systemName: "bag.fill").font(.system(size: 22, weight: .semibold)).foregroundStyle(CareMenu.brown)
                .frame(width: HUDTuning.railWidth, height: HUDTuning.railRow).contentShape(Rectangle())
                .overlay(alignment: .topTrailing) {
                    if store.newCount > 0 {
                        Text("\(store.newCount)").font(SK.font(11, .black)).foregroundStyle(.white)
                            .frame(minWidth: 20, minHeight: 20).background(Circle().fill(SK.pinkStrong))
                            .overlay(Circle().strokeBorder(SK.cream, lineWidth: 2)).offset(x: -6, y: 8)
                    }
                }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(store.newCount > 0 ? "Bag, \(store.newCount) new" : "Bag").accessibilityIdentifier("bag-button")
        .accessibilityShowsLargeContentViewer { Label("Bag", systemImage: "bag.fill") }
        .keyboardShortcut("b", modifiers: .command)
    }
}

/// Tiny badges for the boosts a Jelly has on (under the top bar).
struct PerkBadgeRow: View {
    let care: GameCare
    var body: some View {
        let j = care.jelly(care.targetJelly) ?? care.jelly(0)
        let list = j?.perks.active ?? []
        HStack(spacing: 5) {
            if !list.isEmpty, let j {
                Text(j.name).font(SK.font(11, .heavy)).foregroundStyle(SK.ink.opacity(0.85))
                ForEach(list, id: \.rawValue) { k in
                    Image(systemName: k.symbol).font(.system(size: 11, weight: .heavy)).foregroundStyle(SK.ink)
                        .frame(width: 24, height: 24).background(Circle().fill(SK.honey))
                        .accessibilityLabel("\(k.title) \(SK.timeLeft(j.perks.remaining(k))) left")
                }
            }
        }
        .padding(.horizontal, list.isEmpty ? 0 : 8).padding(.vertical, list.isEmpty ? 0 : 3)
        .background(Capsule().fill(SK.cream.opacity(list.isEmpty ? 0 : 0.92)))
        .accessibilityIdentifier("perk-badges")
    }
}

// MARK: - Town

enum TownScreen: Equatable { case town, shop, track, studio, condition, friends, volley }

struct TownFlow: View {
    let care: GameCare
    @Binding var screen: TownScreen?
    @State var who: Int
    var goHome: () -> Void
    /// The Café: closes the Town and starts the café trip (the trip itself starts in the game, not on a Town screen).
    var cafe: () -> Void = {}
    /// The Park: closes the Town and opens the picker of who comes along (Park/ParkChrome.swift).
    var park: () -> Void = {}
    /// The Groomer: closes the Town and opens the tier menu (Groomer/GroomChrome.swift).
    var groom: () -> Void = {}
    /// Feed: closes the Town and opens the normal Feed picker in the room (the Condition screen's jar card button).
    var feed: () -> Void = {}
    var drink: () -> Void = {}
    /// The Jelly Spring (the adoption screen): leaves the room for the adoption screen (StartFlow).
    var adopt: () -> Void = { StartFlow.shared.openAdoption() }
    /// The screen the flow opened on: its back button leaves the flow (the Go out button opens the Town, so Track / Store go back to it).
    @State private var root: TownScreen
    /// Where the Shop's back arrow goes when the Shop was opened from a lobby's own button (Dress up's "Go to the Shop"): there, not the Town or the room.
    @State private var shopReturn: TownScreen?

    init(care: GameCare, screen: Binding<TownScreen?>, who: Int, cafe: @escaping () -> Void = {}, park: @escaping () -> Void = {}, groom: @escaping () -> Void = {}, feed: @escaping () -> Void = {}, drink: @escaping () -> Void = {}, goHome: @escaping () -> Void) {
        self.care = care; self._screen = screen; self._who = State(initialValue: who); self.goHome = goHome; self.cafe = cafe; self.park = park; self.groom = groom; self.feed = feed; self.drink = drink
        self._root = State(initialValue: screen.wrappedValue ?? .town)
    }
    /// Back from the current screen: out of the flow when it is the root, else to `target`.
    private func up(_ target: TownScreen) { if (screen ?? .town) == root { goHome() } else { screen = target } }

    /// The Profile's back button leaves the flow (to the room as it was) when it came from the close-up or from the room; from the Jelly Show lobby it goes back there.
    static func profileBackLeaves(focusActive: Bool, root: TownScreen) -> Bool { focusActive || root == .condition }

    var currentScreen: TownScreen { screen ?? .town }
    func chooseCafe() { goHome(); cafe() }
    func choosePark() { goHome(); park() }
    func chooseGroom() { goHome(); groom() }
    func chooseFeed() { goHome(); feed() }
    func chooseDrink() { goHome(); drink() }
    func chooseCamp() { goHome(); care.requestCamp() }

    var body: some View {
        ZStack {
            switch screen ?? .town {
            case .town: TownView(care: care, go: { screen = $0 }, cafe: chooseCafe, park: choosePark, groom: chooseGroom, adopt: adopt, camp: chooseCamp, home: goHome).tipScreen("town")
            case .shop: ShopScreen(care: care, who: who, back: { if let r = shopReturn { shopReturn = nil; screen = r } else { up(.town) } }, goHome: goHome).tipScreen("shop")
            case .track: TrackPanel(care: care, who: $who, back: { up(.town) }, shop: { screen = .shop }, race: { goHome(); care.startRace(jelly: who) })
            case .studio: StudioScreen(care: care, who: $who, back: { up(.town) }, card: { screen = .condition }, show: { goHome(); care.startShow(jelly: who, rank: care.show.progress.chosen) }, shop: { ShopTab.pending = .wear; shopReturn = .studio; screen = .shop }).tipScreen("show")
            // Back: from the close-up (focus) or from the room (roster card / name header: the flow's root is .condition) it leaves the flow and the room is as it was; from the Jelly Show lobby it goes back there.
            case .condition: ProfileScreen(care: care, who: $who, back: { if TownFlow.profileBackLeaves(focusActive: care.focus.isActive, root: root) { goHome() } else { up(.studio) } }, show: { screen = .studio }, bath: { goHome(); care.requestClean(jelly: who) }, feed: chooseFeed, drink: chooseDrink).tipScreen("trophies")
            case .volley: VolleyLobby(care: care, who: $who, back: { up(.town) }, park: choosePark, shop: { screen = .shop }, play: { t in goHome(); care.volley.book.chosen = t; care.startVolley(jelly: who, mode: .match(t)) }).tipScreen("volley")
            case .friends: FriendsScreen(care: care, back: { up(.town) }, goHome: goHome)
            }
        }
        .transition(.opacity)
        .accessibilityAddTraits(.isModal)          // VoiceOver stays inside the Town: the HUD and the Jelbies behind it are not reachable
        .showWardrobeGuard(care: care, screen: screen, who: who, holding: shopReturn != nil)          // show-wardrobe-r1: Dress up is a show outfit; the everyday one comes back on every way out
        .onAppear { HeadPortraitCache.shared.prewarm(care: care) }          // the stage is paused behind the Town: draw every lobby picture now (one at a time, see prewarm)
        .onDisappear { HeadPortraitCache.shared.cancelPrewarm() }
        .simultaneousGesture(TapGesture().onEnded { HeadPortraitCache.shared.cancelPrewarm() })          // a tap: the player is busy, no more hitches from the warm-up
    }
}

struct WhoRow: View {
    let care: GameCare
    @Binding var who: Int
    /// The Profile: each pill carries the Jelmiko's small head picture instead of the plain colour dot.
    var heads = false
    var body: some View {
        HStack(spacing: 8) {
            ForEach(care.jellies, id: \.id) { j in
                let t = JellyRoster.tint(j.character)
                Button { AudioHub.shared.uiTap(); who = j.id } label: {
                    HStack(spacing: 7) {
                        if heads {
                            JelbiePortrait(care: care, who: j.id, size: 30, head: true, frameless: true).accessibilityHidden(true)
                        } else {
                            Circle().fill(Color(red: Double(t.x), green: Double(t.y), blue: Double(t.z))).frame(width: 22, height: 22)
                                .overlay(Circle().strokeBorder(Color.white.opacity(0.7), lineWidth: 1.5))
                        }
                        Text(j.name).font(SK.font(15, .heavy)).foregroundStyle(SK.ink)
                    }
                    .padding(.horizontal, 12).frame(minHeight: 44)
                    .background(Capsule().fill(who == j.id ? SK.honey : Color.white.opacity(0.8)))
                    .overlay(Capsule().strokeBorder(who == j.id ? SK.honeyDeep : .clear, lineWidth: 2))
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("who-\(j.id)").accessibilityLabel(j.name).accessibilityAddTraits(who == j.id ? .isSelected : [])
            }
            Spacer(minLength: 0)
        }
    }
}

struct TownView: View {
    let care: GameCare
    var go: (TownScreen) -> Void
    var cafe: () -> Void = {}
    var park: () -> Void = {}
    var groom: () -> Void = {}
    var adopt: () -> Void = {}
    var camp: () -> Void = {}
    var home: () -> Void
    @Environment(\.verticalSizeClass) private var vsc
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.scenePhase) private var townScenePhase
    /// The "Where To?" filter: never saved. Every time the Town opens (or comes back from a place, or from the background) it starts on All.
    @State private var categoryRaw = TownCategory.all.rawValue
    private let spring = SpringStore.shared
    @State private var fullGameRequest = false
    @State private var fullGameOpen = false
    @State private var premiumRequest: CGPoint?          // the premium bar's tap point (the store host takes it and opens the store from there)
    @State private var premiumOpen = false
    /// The header's two ends (the Home pill and the coin pill): the title stands on the screen's centre line with room for the wider of them on both sides.
    @State private var homeW: CGFloat = 0
    @State private var coinsW: CGFloat = 0

    enum TownCategory: String, CaseIterable {
        case all = "All", play = "Play", shops = "Shops", friends = "Friends"
    }

    private struct Place: Identifiable {
        let id: String, title: String, sub: String, symbol: String, color: Color
        let cats: Set<TownCategory>
        var enabled = true
        var tag: String? = nil          // a small pill above the title (the Spring's "Mutation Available")
        let action: () -> Void
    }

    private var category: TownCategory { TownCategory(rawValue: categoryRaw) ?? .all }

    private var places: [Place] {
        let visit = care.guestStatusText() ?? "Invite a Friend Over"
        let atHome = JellyRoster.savedIDs().count
        let campCount = JellyCamp.saved().count
        let open = SpringStates.townEnabled(home: atHome, camp: campCount)          // closed only when home AND Jelmiko Camp are full
        return [
            Place(id: "town-shop", title: "Shop", sub: "Food, Shoes, Tricks", symbol: "bag.fill", color: SK.pink, cats: [.shops]) { go(.shop) },
            Place(id: "town-track", title: "Jelly Race", sub: "Race for JellyCoins", symbol: "flag.checkered", color: SK.sky, cats: [.play]) { go(.track) },
            Place(id: "town-studio", title: "Jelly Show", sub: "Dress Up and Dance", symbol: "sparkles", color: SK.honey, cats: [.play]) { go(.studio) },
            Place(id: "town-cafe", title: "Café", sub: care.isBedtimeHours ? TownRefusals.closedSub : care.cafeNobodyHungry ? "Nobody's Hungry \u{00B7} Drinks Only" : "Treats with the Gang", symbol: "cup.and.saucer.fill", color: SK.mint, cats: [.shops]) { cafe() },
            Place(id: "town-park", title: "Park", sub: care.isBedtimeHours ? TownRefusals.closedSub : "Play with Visitors", symbol: "tree.fill", color: SK.sky, cats: [.play, .friends]) { park() },
            Place(id: "town-groom", title: "Jelly Spa", sub: care.groomGuestBlocker ?? (care.isBedtimeHours ? TownRefusals.closedSub : "Bubbles and Clean-Up"), symbol: "bubbles.and.sparkles.fill", color: SK.pink, cats: [.shops], enabled: care.groomGuestBlocker == nil) {
                if let why = care.groomGuestBlocker { AudioHub.shared.play(.notEnough); GameMessageCenter.shared.refuse(why) } else { groom() }          // a friend is coming or here: the Jelly Wash stays closed (the tile says why)
            },
            Place(id: "town-friends", title: "Friends", sub: visit, symbol: "person.2.fill", color: SK.mint, cats: [.friends]) { go(.friends) },
            Place(id: "town-beach", title: "Jelly Volleyball", sub: "Bump and Spike", symbol: UIImage(systemName: "figure.volleyball") != nil ? "figure.volleyball" : "sportscourt.fill", color: SK.honey, cats: [.play]) { go(.volley) },
            Place(id: "town-camp", title: "Jelmiko Camp", sub: CampUI.townSub(count: campCount), symbol: "tent.fill", color: SK.mint, cats: [.friends]) { camp() },
            Place(id: "town-adopt", title: "Jelly Spring", sub: SpringStates.townSub(home: atHome, camp: campCount), symbol: "drop.fill", color: SK.sky, cats: [.friends], enabled: open,
                  tag: TownTag.mutationAvailable(day: JellyVariantBook.dayKey(), home: atHome, camp: campCount, rareNow: RareOffers.anyOnOffer()) ? "Rare Colour Today" : nil) { if !open { AudioHub.shared.play(.notEnough); GameMessageCenter.shared.refuse(TownRefusals.springFull) } else { adopt() } },
        ]
    }

    /// The island node's place (same destination and filter categories as its tile), nil when the chip filter hides it.
    private func island(_ node: String) -> Place? {
        let id = ["shop": "town-shop", "track": "town-track", "studio": "town-studio", "cafe": "town-cafe", "park": "town-park", "groom": "town-groom"][node]
        return shown.first { $0.id == id }
    }

    /// The first-day tour's town card stands in the right pane of a phone held sideways (`TourLayout`): the map takes the room left of it (left-aligned, 12 pt clear of the card), so every label is whole. nil: the usual 520 pt, centred.
    private var tourMapWidth: CGFloat? {
        guard !PadLayout.isPad, Tutorial.shared.shownStep?.id == "out.town",
              let w = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).flatMap(\.windows).first(where: { $0.isKeyWindow }),
              TourLayout.isLandscape(w.bounds.size) else { return nil }
        let safe = TipWindowHost.safeInsets
        return min(520, max(0, TourLayout.townMapRight(size: w.bounds.size, safe: safe) - (safe.left + 16)))
    }

    @State private var mapBottomInContent: CGFloat = 0
    @State private var scrollTop: CGFloat = 0
    @State private var tourCardBottom: CGFloat = 0

    /// Extra space under the map while the tour map is active: the tile block starts 12 pt under the card's real bottom edge (0 when it is already clear, e.g. the Pro Max).
    private var tourTileClear: CGFloat {
        guard tourCardBottom > 0 else { return 0 }
        let tilesTop = scrollTop + mapBottomInContent + (52 + 12) + 12          // (where the tiles start with no spacer; a spacer of height h moves them by h + 12, so h = card bottom - tilesTop)
        return TourLayout.townTileClear(cardBottom: tourCardBottom, tilesTop: tilesTop)
    }

    /// The tour card's frame is set by the overlay after this screen appears and is not observable: read it while the tour map is up.
    private func trackTourCard() async {
        guard tourMapWidth != nil else { tourCardBottom = 0; return }
        while !Task.isCancelled {
            let b = Tutorial.shared.shownStep?.id == "out.town" ? Tutorial.shared.cardFrame.maxY : 0
            if abs(b - tourCardBottom) > 0.5 { tourCardBottom = b }
            try? await Task.sleep(nanoseconds: 250_000_000)
        }
    }

    private var shown: [Place] { category == .all ? places : places.filter { $0.cats.contains(category) } }

    var body: some View {
        townBody
            .onAppear {
                categoryRaw = TownCategory.all.rawValue
                #if targetEnvironment(simulator)
                if let c = UserDefaults.standard.string(forKey: "townCategory") { categoryRaw = c }          // capture aid: `-townCategory <tab>` seeds the filter for a picture
                #endif
            }
            .onDisappear { categoryRaw = TownCategory.all.rawValue }
            .onChange(of: townScenePhase) { _, p in if p == .background { categoryRaw = TownCategory.all.rawValue } }
            .accessibilityHidden(fullGameOpen || premiumOpen)
            .overlay { PremiumStoreHost(book: care.store, request: $premiumRequest, isOpen: $premiumOpen) }          // the premium store over the whole screen, opened by the owner's Premium Packs bar
            .overlay { FullGameHost(request: $fullGameRequest, isOpen: $fullGameOpen) }          // the Full Game page over the whole screen, opened by the Unlock Full Game bar
            #if targetEnvironment(simulator)
            .task {          // capture aid: `-TownPremiumTap <s>` taps the Premium Packs bar's place <s> seconds after the Town shows; `-TownPremiumBack <s>` closes the store <s> seconds after that
                let d = UserDefaults.standard
                guard DevArgs.enabled, d.double(forKey: "TownPremiumTap") > 0 else { return }
                try? await Task.sleep(nanoseconds: UInt64(d.double(forKey: "TownPremiumTap") * 1_000_000_000))
                let b = UIScreen.main.bounds
                premiumRequest = CGPoint(x: b.midX, y: b.height * 0.42)
                guard d.double(forKey: "TownPremiumBack") > 0 else { return }
                try? await Task.sleep(nanoseconds: UInt64(d.double(forKey: "TownPremiumBack") * 1_000_000_000))
                NotificationCenter.default.post(name: Notification.Name("PackCaptureTap"), object: nil, userInfo: ["what": "exit"])
            }
            #endif
            .task { if !spring.hasFullGame, spring.fullGameProduct == nil { await spring.loadProducts() } }          // (offline at launch: ask again when the Town opens, so the bar can say the price)
    }

    @ViewBuilder private var townBody: some View {
        if PadLayout.isPad {
            // iPad: the column is centred in the real window width and sits below the status bar (the window's own top inset, in case the host ignores it)
            GeometryReader { geo in
                let top = max(geo.safeAreaInsets.top, Self.windowTopInset)
                let pad = HUDLayout.padCardScale(size: geo.size)          // the tile grid and its caps grow with the window so the page fills (1.25 on the mini, 1.5 on the 13-inch)
                content(pad: pad).frame(maxWidth: 900 * pad)
                    .padding(.horizontal, Space.gutter * pad).padding(.top, 8 * pad + top)          // (margins grow with the screen: gutter x card scale)
                    .frame(width: geo.size.width, height: geo.size.height, alignment: .top)
                    .background(SK.cream.ignoresSafeArea())
            }
            .ignoresSafeArea()
            .accessibilityElement(children: .contain).accessibilityIdentifier("town-screen")
        } else {
            content(pad: 1).padding(.horizontal, 16).padding(.top, 8)
                .background(SK.cream.ignoresSafeArea())
                .accessibilityElement(children: .contain).accessibilityIdentifier("town-screen")
        }
    }

    private static var windowTopInset: CGFloat {
        let w = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap(\.windows).first { $0.isKeyWindow }
        return w?.safeAreaInsets.top ?? 0
    }

    /// Capture aid (simulator, dev arguments only): `-TownScroll bottom` scrolls the Town to its last row so the lower tiles can be photographed.
    private func devScrollBottom(_ proxy: ScrollViewProxy) async {
        #if targetEnvironment(simulator)
        guard DevArgs.enabled, UserDefaults.standard.string(forKey: "TownScroll") == "bottom" else { return }
        try? await Task.sleep(nanoseconds: 600_000_000)
        proxy.scrollTo("town-bottom", anchor: .bottom)
        #endif
    }

    private func content(pad: CGFloat) -> some View {
        let compact = vsc == .compact
        return VStack(spacing: PadLayout.isPad ? Space.row * pad : (compact ? 6 : 10)) {
            ZStack {
                HStack(spacing: 10) {
                    Button { AudioHub.shared.uiTap(); home() } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "house.fill").font(.system(size: 15, weight: .heavy))
                            Text("Home").font(SK.font(15, .heavy))
                        }
                        .foregroundStyle(SK.ink).padding(.horizontal, 14).frame(minHeight: 44).background(Capsule().fill(Color.white.opacity(0.85)))
                    }
                    .buttonStyle(.plain).accessibilityIdentifier("town-home")
                    .onGeometryChange(for: CGFloat.self, of: { $0.size.width }, action: { homeW = $0 })
                    Spacer(minLength: 0)
                    DropsPill(wallet: care.bath.wallet)
                        .onGeometryChange(for: CGFloat.self, of: { $0.size.width }, action: { coinsW = $0 })
                }
                // the title stands on the screen's centre line: the same room is kept free on both sides (the wider of the two pills + 10 pt); too long for it, it shrinks, never moves off centre
                Text("Where To?").font(SK.font(compact ? 24 : 28, .black)).foregroundStyle(SK.ink).lineLimit(1).minimumScaleFactor(0.5)
                    .padding(.horizontal, max(homeW, coinsW) + 10).frame(maxWidth: .infinity)
                    .accessibilityAddTraits(.isHeader)
            }
            chips
            if PadLayout.isPad {
                // iPad: the map and the tiles are laid out from the FREE size (below the header and the tabs) so the All page fits and fills with no scrolling
                GeometryReader { g in padPage(size: CGSize(width: g.size.width, height: max(0, g.size.height - Space.gutter * pad)), pad: pad) }
            } else {
            ScrollViewReader { proxy in
            ScrollView {
                VStack(spacing: 12) {
                    AroundTownIsland(active: { island($0) != nil }, go: { island($0)?.action() }, home: home)
                        .frame(maxWidth: tourMapWidth ?? 520)
                        .frame(maxWidth: .infinity, alignment: tourMapWidth == nil ? .center : .leading)
                        .onGeometryChange(for: CGFloat.self, of: { $0.frame(in: .named("townContent")).maxY }, action: { mapBottomInContent = $0 })
                    bottomBar(h: 52)          // (the same slot for everyone: free players the Unlock Full Game bar, owners the Premium Packs bar)
                        .frame(maxWidth: tourMapWidth ?? 520)
                        .frame(maxWidth: .infinity, alignment: tourMapWidth == nil ? .center : .leading)
                    if tourMapWidth != nil, tourTileClear > 0 { Color.clear.frame(height: tourTileClear) }          // (the tour card stands in the right pane: the tile block starts 12 pt under its bottom edge)
                    LazyVGrid(columns: gridColumns(compact: compact), spacing: 12) {
                        ForEach(shown) { p in tile(p, compact: compact) }
                    }
                    Color.clear.frame(height: 1).id("town-bottom")
                }
                .padding(.bottom, 16)
                .coordinateSpace(name: "townContent")
            }
            .scrollBounceBehavior(.basedOnSize)
            .onGeometryChange(for: CGFloat.self, of: { $0.frame(in: .global).minY }, action: { scrollTop = $0 })
            .task(id: tourMapWidth != nil) { await trackTourCard() }
            .task { await devScrollBottom(proxy) }
            }
            }
        }
    }

    /// iPad page: the map and the tiles at the sizes `TownPadLayout` works out for the free area; the scroll view is only a safety net (big text) and does not move when everything fits.
    private func padPage(size: CGSize, pad: CGFloat) -> some View {
        let locked = true          // (the bar slot is always there: Unlock Full Game for free players, Premium Packs for owners)
        let barH = 56 * pad, extra = locked ? barH + Space.row * pad : 0          // the Unlock Full Game bar under the map (upright: the tiles move down by it; sideways: the map is that much shorter)
        let sz = (locked && size.width <= size.height) ? CGSize(width: size.width, height: max(0, size.height - extra)) : size
        let all0 = TownPadLayout.make(size: sz, pad: pad, count: 10)
        var L = shown.count == 10 ? all0 : TownPadLayout.make(size: sz, pad: pad, count: shown.count, basedOn: all0)
        if locked { if L.landscape { L.mapH = max(0, L.mapH - extra) } else { L.blockY += extra; L.usedHeight += extra } }
        let m = TownTileMetrics(tileW: L.tileW, tileH: L.tileH)
        return ScrollView(.vertical, showsIndicators: false) {
            ZStack(alignment: .topLeading) {
                AroundTownIsland(active: { island($0) != nil }, go: { island($0)?.action() }, home: home, fillHeight: L.landscape)
                    .frame(width: L.mapW, height: L.mapH)
                    .offset(x: L.mapX, y: L.mapY)
                if locked { bottomBar(h: barH).frame(width: L.mapW).offset(x: L.mapX, y: L.mapY + L.mapH + L.gap) }
                ForEach(Array(shown.enumerated()), id: \.element.id) { i, p in
                    let rem = shown.count % L.cols, lastRow = i / L.cols == (shown.count - 1) / L.cols
                    let centre: CGFloat = (rem > 0 && shown.count > L.cols && lastRow) ? CGFloat(L.cols - rem) * (L.tileW + L.gap) / 2 : 0          // a partly filled last row stands in the middle, not against the left edge
                    tile(p, compact: false, metrics: m)
                        .frame(width: L.tileW, height: L.tileH)
                        .offset(x: L.blockX + centre + CGFloat(i % L.cols) * (L.tileW + L.gap), y: L.blockY + CGFloat(i / L.cols) * (L.tileH + L.gap))
                }
            }
            .frame(width: size.width, height: max(size.height, L.usedHeight), alignment: .topLeading)
        }
        .scrollBounceBehavior(.basedOnSize)
    }

    /// The slot under the map: the Unlock Full Game bar for a free player, the Premium Packs bar for a Full Game owner (same height, width and place).
    @ViewBuilder private func bottomBar(h: CGFloat) -> some View {
        if spring.hasFullGame { premiumBar(h: h) } else { unlockBar(h: h) }
    }

    /// Owners only: the way into the premium pack store from the Town (plum and gold like the Shop's banner); the store opens from the tap point.
    private func premiumBar(h: CGFloat) -> some View {
        GeometryReader { g in
            HStack(spacing: 8) {
                Image(systemName: "sparkles").font(.system(size: h * 0.36, weight: .black)).foregroundStyle(Lux.gold)
                VStack(alignment: .leading, spacing: 0) {
                    Text("Premium Packs").font(Lux.font(h * 0.34, .heavy)).foregroundStyle(Lux.cream).lineLimit(1).minimumScaleFactor(0.6)
                    Text("Costs Real Money").font(Lux.font(h * 0.22, .bold)).foregroundStyle(Lux.gold).lineLimit(1).minimumScaleFactor(0.6)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.system(size: h * 0.3, weight: .black)).foregroundStyle(Lux.gold)
            }
            .padding(.horizontal, 20).frame(width: g.size.width, height: g.size.height)
            .background(Capsule().fill(LinearGradient(colors: [Lux.plum, Lux.midnight], startPoint: .top, endPoint: .bottom)))
            .overlay(Capsule().strokeBorder(Lux.gold.opacity(0.8), lineWidth: 1))
            .shadow(color: Lux.gold.opacity(0.3), radius: 6)
            .contentShape(Capsule())
            .onTapGesture(coordinateSpace: .global) { p in AudioHub.shared.uiTap(); premiumRequest = p }
        }
        .frame(height: h)
        .accessibilityElement(children: .ignore).accessibilityLabel("Premium packs. Costs real money.")
        .accessibilityAddTraits(.isButton).accessibilityIdentifier("town-premium-bar")
        .accessibilityAction { premiumRequest = CGPoint(x: UIScreen.main.bounds.midX, y: UIScreen.main.bounds.midY) }
    }

    /// The persistent "Unlock Full Game" bar under the map (only while the Full Game is not owned): the gold of the Full Game page, the price once it has loaded; it always opens the Full Game page (which asks the App Store again when there is no price).
    private func unlockBar(h: CGFloat) -> some View {
        let price = spring.fullGamePrice
        let words = FullGameCTA.label(price: price, pending: false)
        let button = Button {
            AudioHub.shared.uiTap()
            fullGameRequest = true
        } label: {
            HStack(spacing: 8) {
                Image(systemName: "sparkles").font(.system(size: h * 0.36, weight: .black))
                Text(words).font(Lux.font(h * 0.36, .black)).lineLimit(1).minimumScaleFactor(0.6)
            }
            .foregroundStyle(Lux.ink).padding(.horizontal, 16).frame(maxWidth: .infinity, minHeight: h, maxHeight: h)
            .background(Capsule().fill(Lux.goldGradient))
            .overlay(Capsule().strokeBorder(Color.white.opacity(0.5), lineWidth: 1))
            .shadow(color: SK.shadow.opacity(0.10), radius: 5, y: 2)
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(price.map { "Unlock Full Game, \($0)." } ?? FullGameCTA.accessibilityNoPrice)
        .accessibilityHint("Opens the Full Game page")
        .accessibilityIdentifier("town-unlock")
        return TimelineView(.animation(paused: reduceMotion)) { ctx in          // a soft warm glow that breathes (about 2 s in, 2 s out); Reduce Motion: steady, no pulse. A shadow only: nothing moves in the layout.
            let k = reduceMotion ? 0.5 : 0.5 + 0.5 * sin(ctx.date.timeIntervalSinceReferenceDate * 2 * .pi / 4)
            button.shadow(color: Lux.gold.opacity(0.22 + 0.2 * k), radius: 6 + 8 * k)
        }
    }

    /// iPhone: 4 columns on its side, else 2 (as before).
    private func gridColumns(compact: Bool) -> [GridItem] {
        return Array(repeating: GridItem(.flexible(), spacing: 12), count: compact ? 4 : 2)
    }

    private var chips: some View {
        HStack(spacing: 6) {
            ForEach(TownCategory.allCases, id: \.self) { c in
                let on = category == c
                Button {
                    AudioHub.shared.uiTap()
                    if reduceMotion { categoryRaw = c.rawValue } else { withAnimation(.easeInOut(duration: 0.25)) { categoryRaw = c.rawValue } }
                } label: {
                    Text(c.rawValue).font(SK.font(15, .heavy)).foregroundStyle(SK.ink).lineLimit(1).minimumScaleFactor(0.7)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background(Capsule().fill(on ? SK.honey : Color.clear))
                        .overlay(Capsule().strokeBorder(on ? SK.honeyDeep : .clear, lineWidth: 2))
                }
                .buttonStyle(.plain).accessibilityIdentifier("town-chip-\(c.rawValue.lowercased())")
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(3).background(Capsule().fill(Color.white.opacity(0.8)))
        .tutorialTarget("town-tabs", shape: .capsule)
    }

    private func tile(_ p: Place, compact: Bool, metrics m: TownTileMetrics? = nil) -> some View {
        let shape = RoundedRectangle(cornerRadius: 24, style: .continuous)
        return Button { AudioHub.shared.uiTap(); p.action() } label: {
            Color.clear.modifier(SquareOnPhone(square: m == nil))
                .overlay {
                    ZStack(alignment: .topLeading) {
                        SK.card
                        if !reduceTransparency {
                            // a sneak peek of the place: low-opacity picture under a cream wash (decorative)
                            Image("town_preview_" + p.id.replacingOccurrences(of: "town-", with: ""))
                                .resizable().scaledToFill().frame(width: m?.tileW, height: m?.tileH).clipped().opacity(0.4).accessibilityHidden(true)
                            LinearGradient(stops: [.init(color: SK.cream.opacity(0.15), location: 0), .init(color: SK.cream.opacity(0.35), location: 0.5), .init(color: SK.cream.opacity(0.92), location: 0.78), .init(color: SK.cream.opacity(0.95), location: 1)], startPoint: .top, endPoint: .bottom)
                        }
                        VStack(alignment: .leading, spacing: 0) {
                            let icon = m?.icon(hasTag: p.tag != nil) ?? 46
                            Image(systemName: p.symbol).font(.system(size: icon * 22 / 46, weight: .heavy)).foregroundStyle(SK.ink)
                                .frame(width: icon, height: icon).background(Circle().fill(p.color.opacity(0.9)))
                            Spacer(minLength: 4)
                            if let tag = p.tag {
                                if let m {          // iPad: 13 pt text, never cut: one line when the tile is wide enough, else the same text on two lines in a taller pill
                                    Group { if m.tagOneLine { MutationPill(text: tag) } else { PadMutationPill(text: tag) } }.padding(.bottom, 5).accessibilityIdentifier("town-mutation-tag")
                                } else { MutationPill(text: tag).padding(.bottom, 5).accessibilityIdentifier("town-mutation-tag") }
                            }
                            Text(p.title).font(SK.font(m?.title ?? (compact ? 16 : 20), .black)).foregroundStyle(SK.ink).lineLimit(1).minimumScaleFactor(m == nil ? 0.7 : 0.8)
                            Text(p.sub).font(SK.font(m?.sub ?? (compact ? 11 : 13), .bold)).foregroundStyle(SK.ink.opacity(0.85)).lineLimit(2).minimumScaleFactor(m == nil ? 0.8 : 0.9)
                                .multilineTextAlignment(.leading)
                        }
                        .padding(m?.inset ?? 12).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    }
                }
                .clipShape(shape)
                .background(shape.fill(SK.card).shadow(color: SK.shadow.opacity(0.10), radius: 5, y: 2))
                .contentShape(shape)
        }
        .buttonStyle(TownTilePress())
        .accessibilityElement(children: .ignore).accessibilityLabel("\(p.title), \(p.sub)").accessibilityAddTraits(.isButton).accessibilityHint(p.enabled ? "" : "Closed for Now")
        .opacity(p.enabled ? 1 : 0.55)
        .accessibilityIdentifier(p.id)
    }
}

/// When the Jelly Spring's Where-to card carries the "Mutation Available" pill: a rare colour is on offer today (`JellyVariantBook.rareOnOffer`, the same answer the pick page's "Rare" tag comes from) and the Spring can sell (home OR Jelmiko Camp has room: `SpringStates.townEnabled`).
/// The Town's closed-door lines (the tile says it before the tap; the tap says why on the message bar).
enum TownRefusals {
    /// The small line under a place's name while the game already knows it is closed (the Spa, the Café and the Park close at night).
    static let closedSub = "Closed Until Morning"
    static let springFull = "The Jelly Spring has no room right now. Home and Camp are full."
}

nonisolated enum TownTag {
    static func mutationAvailable(day: Int, home: Int, camp: Int, rareNow: Bool? = nil) -> Bool { SpringStates.townEnabled(home: home, camp: camp) && (rareNow ?? JellyVariantBook.rareOnOffer(dayKey: day)) }
}

/// iPad version of the pill for tiles narrower than the phone pill (166 pt): 13 pt text on two lines, whole words, never scaled down.
private struct PadMutationPill: View {
    let text: String
    var body: some View {
        HStack(spacing: 4) {
            Text("\u{2726}").font(SK.font(13, .black))
            Text(text).font(SK.font(13, .black)).lineLimit(2).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
        }
        .foregroundStyle(Color(hex: 0x4D331F))
        .padding(.horizontal, 9).padding(.vertical, 4).frame(minHeight: 26)
        .background(Capsule().fill(Color(hex: 0xFFD65C)))
        .overlay(Capsule().strokeBorder(Color.white.opacity(0.85), lineWidth: 1.5))
    }
}

/// "✦ Mutation Available": a honey pill, 26 pt high, white 1.5 pt border (the owner's design A).
private struct MutationPill: View {
    let text: String
    var body: some View {
        HStack(spacing: 6) {
            Text("\u{2726}").font(SK.font(13, .black))
            Text(text).font(SK.font(14, .black)).lineLimit(1).minimumScaleFactor(0.7)
        }
        .foregroundStyle(Color(hex: 0x4D331F))
        .padding(.horizontal, 11).frame(height: 26)
        .background(Capsule().fill(Color(hex: 0xFFD65C)))
        .overlay(Capsule().strokeBorder(Color.white.opacity(0.85), lineWidth: 1.5))
    }
}

private struct TownTilePress: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.scaleEffect(configuration.isPressed ? 0.95 : 1).opacity(configuration.isPressed ? 0.85 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

/// A small illustrated map: sky, hills, a path, the shop, the track and home. (UI art only.)
struct MapStrip: View {
    var body: some View {
        GeometryReader { g in
            let w = g.size.width, h = g.size.height
            ZStack {
                LinearGradient(colors: [SK.sky.opacity(0.75), Color(hex: 0xCFE8F2)], startPoint: .top, endPoint: .bottom)
                Ellipse().fill(SK.mint).frame(width: w * 0.9, height: h * 0.9).offset(x: -w * 0.25, y: h * 0.45)
                Ellipse().fill(Color(hex: 0x86C99B)).frame(width: w * 0.8, height: h * 0.8).offset(x: w * 0.3, y: h * 0.5)
                Path { p in
                    p.move(to: CGPoint(x: w * 0.14, y: h * 0.82))
                    p.addCurve(to: CGPoint(x: w * 0.5, y: h * 0.74), control1: CGPoint(x: w * 0.25, y: h * 0.62), control2: CGPoint(x: w * 0.38, y: h * 0.9))
                    p.addCurve(to: CGPoint(x: w * 0.86, y: h * 0.78), control1: CGPoint(x: w * 0.62, y: h * 0.6), control2: CGPoint(x: w * 0.74, y: h * 0.95))
                }
                .stroke(Color(hex: 0xF3DDB0), style: StrokeStyle(lineWidth: 9, lineCap: .round, dash: [1, 12]))
                place("house.fill", "Home", SK.honeyDeep, x: w * 0.14, y: h * 0.52)
                place("bag.fill", "Shop", SK.pink, x: w * 0.5, y: h * 0.46)
                place("flag.checkered", "Jelly Race", SK.cream, x: w * 0.86, y: h * 0.52)
                place("sparkles", "Jelly Show", SK.honey, x: w * 0.68, y: h * 0.30)
            }
            .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        }
        .accessibilityHidden(true)
    }
    private func place(_ symbol: String, _ label: String, _ color: Color, x: CGFloat, y: CGFloat) -> some View {
        VStack(spacing: 2) {
            Image(systemName: symbol).font(.system(size: 17, weight: .heavy)).foregroundStyle(SK.ink)
                .frame(width: 44, height: 44).background(Circle().fill(color)).overlay(Circle().strokeBorder(.white, lineWidth: 2))
            Text(label).font(SK.font(11, .black)).foregroundStyle(SK.ink)
        }
        .position(x: x, y: y)
    }
}

// MARK: - Track

/// The Track lobby, to the lobby mockups: the five courses in a carousel, the Runner card (pick the runner, Waddle and Focus), and a pinned Train / Go race bar.
/// The pieces are in Lobby/LobbyKit.swift; the course cards in Race/CoursePicker.swift.
struct TrackPanel: View {
    let care: GameCare
    @Binding var who: Int
    var back: () -> Void
    /// To the Shop (the Upgrade sheet's "Shop ›").
    var shop: (() -> Void)? = nil
    var race: () -> Void
    /// The course picked for the next race (Race/CoursePicker.swift sets it through GameCare.chooseCourse).
    var courseTier: CourseTier { care.race.courseTier }
    @Environment(\.verticalSizeClass) private var vsc
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var howOpen = false
    @State private var upgradeOpen = false
    @State private var hint = LobbyHint()
    /// The crown / trophy explainer that is open (a tap on a runner tile's badge).
    @State private var badge: LobbyBadgeTap?

    private var compact: Bool { vsc == .compact }
    private var blocker: String? { care.raceBlocker(jelly: who) }

    var body: some View {
        let prof = care.jelly(who)
        ZStack {
            LobbyScreen(header: AnyView(LobbyHeader(title: "Jelly Race", wallet: care.bath.wallet, backID: "track-back", helpID: "track-help", back: back, help: { setHow(true) })),
                        why: blocker, whyID: "track-why") {
                CoursePicker(care: care, runner: prof?.character ?? who, bleed: !compact && !PadLayout.isPad, hint: hint)
            } right: {
                runnerCard(prof).padding(.top, compact ? 0 : 12)
            } bar: {
                LobbyBottomBar(playID: "track-race", playTitle: "Go Race", playIcon: .flag, blocked: blocker != nil, why: blocker, upgradeID: "track-upgrade",
                               upgradePoints: prof.map { care.upgrades.points(.race, character: $0.character) } ?? 0, upgrade: { setUpgrade(true) }, play: race)
            }.grid(3)          // (iPad sideways: the six courses as 3 x 2 when that fits)
            .accessibilityHidden(howOpen || upgradeOpen || badge != nil)
            if let b = badge {
                LobbyBadgeExplainer(tap: b, course: courseTier.title, dismiss: { withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) { badge = nil } })
                    .zIndex(2).transition(.opacity)
            }
            if upgradeOpen, let p = prof {
                UpgradeSheet(care: care, who: p.id, config: upgradeConfig(p), buy: { buySkill($0, p) }, pick: { pickPower($0, p) },
                             shop: shop.map { go in { setUpgrade(false); go() } }, done: { setUpgrade(false) })
                    .environment(\.lobbyTheme, .cream)
                    .zIndex(1)
            }
            if howOpen {
                LobbyHowSheet(rows: RaceHelp.rows, close: { setHow(false) })
                .zIndex(1)
            }
        }
        .accessibilityElement(children: .contain).accessibilityIdentifier("track-screen")
        .onAppear {          // capture aids: -LobbyAuto trackHow / trackUpgrade
            let a = UserDefaults.standard.string(forKey: "LobbyAuto")
            if a == "trackHow" { howOpen = true } else if a == "trackUpgrade" { upgradeOpen = true }
        }
    }

    /// 3 -> "three" (the How to play copy).
    static func words(_ n: Int) -> String {
        let f = NumberFormatter(); f.numberStyle = .spellOut; f.locale = Locale(identifier: "en_US")
        return f.string(from: NSNumber(value: n)) ?? "\(n)"
    }

    private func setUpgrade(_ on: Bool) { withAnimation(reduceMotion ? nil : .easeOut(duration: 0.28)) { upgradeOpen = on } }

    // MARK: Upgrade (Upgrade/UpgradeSheet.swift)

    private func upgradeConfig(_ p: JellyProfile) -> UpgradeConfig {
        let book = care.upgrades
        _ = book.revision          // (the sheet redraws when points or the choice change)
        let skills = RaceSkill.allCases.map { s -> UpgradeSkillInfo in
            let lv = book.level(s, stats: p.stats)
            return UpgradeSkillInfo(id: s.rawValue, title: s.title, blurb: s.blurb, symbols: s == .speed ? ["shoe.fill", "shoeprints.fill", "figure.run"] : ["scope", "target"],
                                    tint: s == .speed ? SK.pink.opacity(0.4) : SK.sky.opacity(0.4), level: lv, cost: UpgradeTuning.cost(level: lv))
        }
        return UpgradeConfig(gameWord: "Jelly Race", heroName: p.name, winLine: "Win = \(UpgradeTuning.racePoints(place: 1)) points", points: book.points(.race, character: p.character),
                             backdrop: Color(hex: 0xBFE3B4), podium: Color(hex: 0x8FC47F), skills: skills, tiles: powerTiles(), selectedTile: chosenTile(p))
    }

    /// The race-boost foods the Bag has (the Shop's 3D picture, with how many); with none, Donut and Sandwich greyed.
    private func powerTiles() -> [UpgradePowerTile] {
        func tile(_ item: StoreItem, _ n: Int) -> UpgradePowerTile {
            UpgradePowerTile(id: item.id, name: item.name, tag: n > 0 ? "\(item.perk == .zoomies ? "Faster" : "Steadier") \u{00B7} \u{00D7}\(n)" : "Get in Shop", item: item, count: n)
        }
        let owned = StoreCatalog.items.filter { $0.food != nil && ($0.perk == .zoomies || $0.perk == .focus) && care.store.count($0.id) > 0 }
        let foods = owned.isEmpty ? ["donut", "sandwich"].compactMap { StoreCatalog.item($0) }.map { tile($0, 0) } : owned.map { tile($0, care.store.count($0.id)) }
        return [UpgradePowerTile(id: UpgradePowerTile.noneID, name: "None", tag: "No Boost", item: nil, count: 0)] + foods
    }

    private func chosenTile(_ p: JellyProfile) -> String {
        if let c = care.upgrades.chosen(.race, character: p.character), care.store.count(c) > 0 { return c }
        return UpgradePowerTile.noneID
    }

    private func buySkill(_ id: String, _ p: JellyProfile) -> Bool {
        guard let s = RaceSkill(rawValue: id) else { return false }
        return care.upgrades.buy(s, stats: p.stats, character: p.character)
    }

    /// True when a food (not None) is now chosen.
    private func pickPower(_ id: String, _ p: JellyProfile) -> Bool {
        if id == UpgradePowerTile.noneID { care.upgrades.choose(nil, .race, character: p.character); return false }
        care.upgrades.choose(id, .race, character: p.character)
        return true
    }

    private func setHow(_ on: Bool) { withAnimation(reduceMotion ? nil : .easeOut(duration: 0.28)) { howOpen = on } }

    /// The shared picker row and stats card: pick the runner, then his Waddle and Focus.
    private func runnerCard(_ prof: JellyProfile?) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            LobbyJelbiePicker(care: care, title: "Runner", selected: [who], selectCount: 1, id: "track-picker",
                              wonCount: { care.race.trophies.shelf(character: $0.character).raceRibbons(care.race.courseTier)[0] },
                              grandChampion: { care.race.trophies.shelf(character: $0.character).wonEveryCourse },
                              onBadge: { badge = $0 }) { who = $0 }
                .padding(.bottom, 6)
            LobbyStatsCard(title: "Jelly Race Stats", groups: [LobbyStatGroup(id: "track-stats", rows: [
                LobbyStatRow(label: "Speed", value: prof?.stats.waddle ?? 0, color: SK.pink),
                LobbyStatRow(label: "Focus", value: prof?.stats.focus ?? 0, color: SK.sky),
            ])], id: "track-runner", trailing: {
                HStack(spacing: 6) {
                    if let p = prof, care.race.trophies.shelf(character: p.character).wonEveryCourse { GrandChampionPill() }
                    Text(prof?.name ?? "").font(SK.font(14, .heavy)).foregroundStyle(SK.muted).lineLimit(1)
                }
            }, footer: {
                if let p = prof, !p.perks.raceBoost.isNone {
                    FlowLayout(spacing: 6) {
                        ForEach(p.perks.active.filter(\.raceOnly), id: \.rawValue) { PerkChip(kind: $0, left: p.perks.remaining($0), lobby: true) }
                        Text("for the next race").font(SK.font(PadLayout.min13(11), .bold)).foregroundStyle(SK.muted)
                    }
                }
            })
        }
    }
}

// MARK: - Bag

struct BagSheet: View {
    let care: GameCare
    @Environment(\.dynamicTypeSize) private var typeSize
    @State var who: Int
    var contentHeight: ((CGFloat) -> Void)? = nil          // iPad side panel: the content's height, so the panel can end under it
    var close: () -> Void
    @Environment(\.verticalSizeClass) private var vsc
    @State private var tab: BagTab
    /// What the last Wear did when it had to move a copy from another Jelmiko.
    @State private var wearNote: String?
    /// The item the Sell card is asking about (nil = no card).
    @State private var sellAsk: StoreItem?

    /// `tab`: the tab to open on (Dress / Play / Decor from the HUD); nil = the `-StoreTab` capture arg, else Food.
    init(care: GameCare, who: Int, tab: BagTab? = nil, contentHeight: ((CGFloat) -> Void)? = nil, close: @escaping () -> Void) {
        self.contentHeight = contentHeight; self.care = care; self._who = State(initialValue: who); self.close = close; self.fromHUD = tab != nil
        let asked: BagTab = tab ?? BagTab(rawValue: { let n = (UserDefaults.standard.string(forKey: "StoreTab") ?? "").capitalized; return n == "Decor" ? "Furniture" : n }()) ?? .food          // (-StoreTab decor: capture aid)
        // 2026-11-15 (the user's ask: "Remove Furniture Section"): the Shop sells no furniture, so the Furniture tab exists only while the player owns a piece.
        // A Bag asked to open on it (the HUD's Decor button) opens on Toys when there is none.
        let ownsFurniture = StoreCatalog.decorItems(.furniture).contains { care.store.count($0.id) > 0 }
        self._tab = State(initialValue: asked == .furniture && !ownsFurniture ? .toys : asked)
    }

    enum BagTab: String, CaseIterable, Identifiable { case food = "Food", wear = "Wear", furniture = "Furniture", toys = "Toys", care = "Care", rooms = "Rooms"; var id: String { rawValue }; var isDecor: Bool { self == .furniture || self == .toys } }
    private var book: StoreBook { care.store }

    /// The tabs listed: Furniture only while the player owns a piece (the Shop no longer sells any, 2026-11-15).
    private var tabs: [BagTab] { Self.visibleTabs(book: book) }
    static func visibleTabs(book: StoreBook) -> [BagTab] { BagTab.allCases.filter { $0 != .furniture || !StoreCatalog.decorItems(.furniture).filter { book.count($0.id) > 0 }.isEmpty } }
    /// The "Arrange the Room" button (move or put away placed pieces) shows on the Furniture and Toys tabs while anything is placed. Reached from the suitcase Bag, not from the paw menu.
    static func offersArrange(tab: BagTab, book: StoreBook) -> Bool { tab.isDecor && !book.placedDecor.isEmpty }
    private func entries(_ t: BagTab) -> [StoreItem] {
        switch t {
        case .food: return StoreCatalog.items.filter { $0.food != nil && book.count($0.id) > 0 }
        case .wear: return StoreCatalog.items.filter { item in item.isWearable && book.owns(item) && (item.wear.map { wearFilter.includes($0) } ?? false) }
        case .furniture: return StoreCatalog.decorItems(.furniture).filter { book.count($0.id) > 0 }
        case .toys: return StoreCatalog.decorItems(.toys).filter { book.count($0.id) > 0 }
        case .care: return StoreCatalog.items(.supply).filter { book.count($0.id) > 0 }
        case .rooms: return []
        }
    }
    /// The Wear tab's filter chip, and whether its closed "More" fold is open (wardrobe-redesign-r1).
    @State private var wearFilter: WardrobeFilter = .all
    @State private var wearMoreOpen = false
    private var ownedRooms: [RoomDef] { RoomCatalog.all.filter { book.ownsRoom($0.id) || care.roomID == $0.id } }
    @State private var roomRefusal: String?
    private func count(_ t: BagTab) -> Int { t == .rooms ? ownedRooms.count : t == .wear ? StoreCatalog.items.filter { $0.isWearable && book.owns($0) }.count : entries(t).reduce(0) { $0 + book.count($1.id) } }

    /// Opened by the HUD's Dress / Decor rows (a tab was asked for): the first-time tip for that tab.
    private let fromHUD: Bool
    var body: some View {
        ScrollViewReader { proxy in
        ScrollView {
            VStack(alignment: .leading, spacing: HUDLayout.isShortPhone ? 8 : 14) {
                HStack {
                    Text("Bag").font(SK.font(30, .black)).foregroundStyle(SK.ink)
                    Spacer()
                    DropsPill(wallet: care.bath.wallet)
                    Button { close() } label: {
                        Image(systemName: "xmark").font(.system(size: 15, weight: .black)).foregroundStyle(SK.ink).frame(width: 44, height: 44).background(Circle().fill(Color.white.opacity(0.85)))
                    }.buttonStyle(.plain).accessibilityLabel("Close Bag").accessibilityIdentifier("bag-close")
                }
                .background { if fromHUD, tab == .wear { TipAnchor("dress", delay: 0.4) } }
                LobbyJelbiePicker(care: care, title: "Who Is It For?", selected: [who], emptyLabel: "Empty Slot", portraitCap: HUDLayout.isShortPhone ? 52 : vsc == .compact ? 84 : 140, sideBySide: vsc == .compact || HUDLayout.isShortPhone, showNote: false, pick: { who = $0 })
                if HUDLayout.isPad, typeSize < .xxxLarge {          // iPad (larger type falls back to the scrolling row below so labels never truncate): all six tabs share the card's width (no clipped "Ro" at the edge); the label shrinks a touch if it must
                    HStack(spacing: 6) {
                        ForEach(tabs) { t in
                            Button { AudioHub.shared.play(.pageTurn); tab = t } label: {
                                Text("\(t.rawValue) \(count(t))").font(SK.font(14, .heavy)).foregroundStyle(SK.ink).lineLimit(1).minimumScaleFactor(0.6)
                                    .padding(.horizontal, 6).frame(maxWidth: .infinity, minHeight: 44).background(Capsule().fill(t == tab ? SK.honey : Color.white.opacity(0.8)))
                            }.buttonStyle(.plain).accessibilityIdentifier("bag-tab-\(t.rawValue.lowercased())")
                        }
                    }
                } else {
                    ScrollViewReader { proxy in ScrollView(.horizontal, showsIndicators: false) { HStack(spacing: 8) {
                    ForEach(tabs) { t in
                        Button { AudioHub.shared.play(.pageTurn); tab = t } label: {
                            Text("\(t.rawValue) \(count(t))").font(SK.font(14, .heavy)).foregroundStyle(SK.ink).lineLimit(1).fixedSize()
                                .padding(.horizontal, 12).frame(minHeight: 44).background(Capsule().fill(t == tab ? SK.honey : Color.white.opacity(0.8)))
                        }.buttonStyle(.plain).accessibilityIdentifier("bag-tab-\(t.rawValue.lowercased())").id(t)
                    }
                }.onAppear { proxy.scrollTo(tab, anchor: .center) } }.scrollEdgeFade() }
                }
                let list = entries(tab)
                if tab == .wear { wearTab }
                if Self.offersArrange(tab: tab, book: book) {
                    Button { AudioHub.shared.uiTap(); close(); care.beginArrange() } label: {
                        HStack(spacing: 8) { Image(systemName: "arrow.up.and.down.and.arrow.left.and.right").font(.system(size: 15, weight: .heavy)); Text("Arrange the Room").font(SK.font(15, .black)) }
                            .foregroundStyle(SK.ink).frame(maxWidth: .infinity, minHeight: 48).background(Capsule().fill(SK.honey))
                    }.buttonStyle(.plain).accessibilityIdentifier("bag-arrange")
                }
                if list.isEmpty, tab != .rooms, tab != .wear {
                    Text(tab == .food ? "No food yet. The Shop has plenty." : tab == .furniture ? "No furniture here." : tab == .toys ? "No toys yet. Balls, drums and more are in the Shop." : "Nothing here yet.").font(SK.font(14, .bold)).foregroundStyle(SK.muted)
                        .frame(maxWidth: .infinity, minHeight: 80)
                }
                if tab == .rooms { roomsList } else if tab == .wear { roomMeter } else {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10, alignment: .top), count: vsc == .compact ? 2 : 1), spacing: 10) {
                        ForEach(list) { row($0) }
                    }
                    roomMeter
                }
            }
            .padding(16)
            .onGeometryChange(for: CGFloat.self, of: { $0.size.height }) { contentHeight?($0) }
        }
        .scrollBounceBehavior(.basedOnSize)
        .background(SK.cream.ignoresSafeArea())
        .accessibilityIdentifier("bag-sheet")
        .overlay { sellCard }
        .onAppear {
            book.markSeen()
            if DevArgs.enabled, UserDefaults.standard.string(forKey: "BagScroll") == "frames" {          // (capture aid: -BagScroll frames)
                Task { try? await Task.sleep(nanoseconds: 600_000_000); withAnimation { proxy.scrollTo("bag-frames", anchor: .top) } }
            }
        }
        }
    }

    /// The rooms the player owns (the home room and the bought ones): choosing one moves the Jelbies in (the same `care.switchRoom` the old picker used).
    private var roomsList: some View {
        VStack(spacing: 10) {
            if let roomRefusal {
                Text(roomRefusal).font(SK.font(14, .heavy)).foregroundStyle(SK.ink)
                    .padding(.horizontal, 14).padding(.vertical, 8).background(Capsule().fill(SK.honey.opacity(0.9)))
                    .accessibilityIdentifier("bag-room-refusal")
            }
            ForEach(ownedRooms, id: \.id) { d in
                let here = care.roomID == d.id
                HStack(spacing: 12) {
                    Image(systemName: "house.fill").font(.system(size: 24, weight: .heavy)).foregroundStyle(SK.ink.opacity(0.85))
                        .frame(width: 64, height: 64).background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(SK.honey.opacity(0.3)))
                    VStack(alignment: .leading, spacing: 3) {
                        Text(d.title).font(SK.font(16, .black)).foregroundStyle(SK.ink)
                        Text(d.blurb).font(SK.font(12, .semibold)).foregroundStyle(SK.muted).fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 0)
                    if here {
                        Text("Home Now").font(SK.font(14, .heavy)).foregroundStyle(SK.ink).padding(.horizontal, 14).frame(minHeight: 44)
                            .background(Capsule().fill(SK.mint.opacity(0.85))).accessibilityIdentifier("bag-room-here-\(d.id.rawValue)")
                    } else {
                        pink("Move In", enabled: true) {
                            if let why = care.switchRoom(d.id) { roomRefusal = why.message } else { close() }
                        }.accessibilityLabel("Move in to \(d.title)").accessibilityIdentifier("bag-room-movein-\(d.id.rawValue)")
                    }
                }
                .padding(10)
                .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(SK.card))
                .accessibilityIdentifier("bag-room-\(d.id.rawValue)")
            }
            framesList
        }
    }

    /// The picture frames the player owns (bought in the Shop's Rooms tab): "Hang a Picture" opens the album to pick the photo, then the wall editor.
    @ViewBuilder private var framesList: some View {
        let owned = book.ownedWallFrames
        if !owned.isEmpty {
            Text("Picture Frames").font(SK.font(18, .black)).foregroundStyle(SK.ink).frame(maxWidth: .infinity, alignment: .leading).padding(.top, 6)
                .accessibilityAddTraits(.isHeader).id("bag-frames").accessibilityIdentifier("bag-frames-header")
            ForEach(owned, id: \.self) { f in
                if let item = StoreCatalog.item("frame-\(f.rawValue)") {
                    let hang = pink("Hang a Picture", enabled: true) {
                        close()
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { care.wallAlbumOpen = true }
                    }.accessibilityLabel("Hang a picture in the \(item.name) frame").accessibilityHint("Opens your album to pick a photo, then the wall editor.")
                    .accessibilityIdentifier("bag-hang-\(f.rawValue)")
                    let info = HStack(spacing: 12) {
                        ItemArt(item: item, size: 64)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(item.name).font(SK.font(16, .black)).foregroundStyle(SK.ink)
                            Text(book.wallPicture?.frame == f ? "On the Wall" : "Owned").font(SK.font(12, .heavy)).foregroundStyle(SK.muted)
                        }
                        Spacer(minLength: 0)
                    }
                    Group {
                        if typeSize.isAccessibilitySize { VStack(alignment: .leading, spacing: 10) { info; hang.frame(maxWidth: .infinity) } }
                        else { HStack(spacing: 12) { info; hang } }
                    }
                    .padding(10)
                    .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(SK.card))
                    .accessibilityElement(children: .contain)
                    .accessibilityIdentifier("bag-frame-\(f.rawValue)")
                }
            }
        }
    }

    /// The Wear tab (wardrobe-redesign-r1): filter chips, the saved looks, then rows (New / Worn lately, one per style, a closed "More"). A piece is in one row; Wear and Sell are on its tile.
    private var wearOwned: [WearLook] { StoreCatalog.items.filter { $0.isWearable && book.owns($0) }.compactMap(\.wear) }
    @ViewBuilder private var wearTab: some View {
        let owned = wearOwned
        let layout = WardrobeLayout.sections(owned: owned, filter: wearFilter, theme: nil, history: book.wardrobeHistory(), now: Date().timeIntervalSince1970)
        VStack(alignment: .leading, spacing: Space.groupTight) {
            if owned.isEmpty {
                Text("Nothing here yet.").font(SK.font(14, .bold)).foregroundStyle(SK.muted).frame(maxWidth: .infinity, minHeight: 80)
            } else {
                WardrobeFilterBar(filter: $wearFilter, available: WardrobeFilter.available(owned: owned), idPrefix: "bag-slot-")
                if let note = wearNote {
                    Text(note).font(SK.font(13, .heavy)).foregroundStyle(SK.ink).padding(.horizontal, 14).padding(.vertical, 8).frame(maxWidth: .infinity, alignment: .leading)
                        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(SK.honey.opacity(0.9))).accessibilityIdentifier("bag-wear-note")
                }
                SavedLooksRow(care: care, who: who, headingColor: SK.ink, idPrefix: "bag-", compactRow: HUDLayout.isShortPhone) { wearNote = nil }
                WardrobeRows(sections: layout.rows, more: layout.more, moreOpen: $wearMoreOpen, headingColor: SK.ink, idPrefix: "bag-wear-") { look in
                    if let item = StoreCatalog.item(wearing: look) { wearTile(item) }
                }
            }
        }
        .onChange(of: who) { _, _ in wearNote = nil }
    }
    private func wearTile(_ item: StoreItem) -> some View {
        VStack(spacing: 6) {
            ItemArt(item: item, size: 64)
            Text(item.name).font(SK.font(14, .black)).foregroundStyle(SK.ink).multilineTextAlignment(.center).lineLimit(2, reservesSpace: true).minimumScaleFactor(0.85)
            if let w = item.wear { Text(wearStatus(w)).font(SK.font(11, .bold)).foregroundStyle(SK.muted).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true).accessibilityIdentifier("bag-wear-status-\(item.id)") }
            Spacer(minLength: 0)
            actionButton(item)
            sellButton(item)
        }
        .padding(10).frame(width: 148).frame(maxHeight: .infinity, alignment: .top)
        .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(SK.card))
        .accessibilityIdentifier("bag-row-\(item.id)")
    }

    /// The Wear row's second line: wearing it, a free copy ("Owned", with "x2" when there are several), or who has every copy.
    private func wearStatus(_ w: WearLook) -> String {
        let n = book.copies(w), x = n > 1 ? " \u{00B7} x\(n)" : ""
        if book.worn(who, w.slot) == w { return "Wearing" + x }
        if book.freeCopies(w) > 0 { return "Owned" + x }
        let names = book.wearerCharacters(w).map { c in care.jellies.first { $0.character == c }?.name ?? JellyRoster.nameOf(c) }
        return names.isEmpty ? "Owned" + x : "Worn by \(names.joined(separator: " and "))" + x + " \u{00B7} Wear moves it"
    }

    private func row(_ item: StoreItem) -> some View {
        HStack(spacing: 12) {
            ItemArt(item: item, size: 64)
            VStack(alignment: .leading, spacing: 3) {
                Text(item.name).font(SK.font(16, .black)).foregroundStyle(SK.ink)
                if let w = item.wear { Text(wearStatus(w)).font(SK.font(12, .bold)).foregroundStyle(SK.muted).fixedSize(horizontal: false, vertical: true).accessibilityIdentifier("bag-wear-status-\(item.id)") }
                else if item.kind == .decor, item.decor?.isPlayOnly == true { Text("x\(book.count(item.id))").font(SK.font(13, .heavy)).foregroundStyle(SK.muted) }          // (the soccer net: owned, comes out in Play, nothing to place)
                else if item.kind == .decor {
                    let placed = book.placedCount(item.id)
                    Text("x\(book.count(item.id))" + (placed > 0 ? " \u{00B7} \(placed) in the room" : "") + " \u{00B7} \(item.roomUnits) spot\(item.roomUnits == 1 ? "" : "s")").font(SK.font(12, .heavy)).foregroundStyle(SK.muted)
                    if let why = book.placeBlocker(item), book.unplaced(item.id) > 0 { Text(why).font(SK.font(11, .bold)).foregroundStyle(SK.muted).fixedSize(horizontal: false, vertical: true) }
                }
                else { Text("x\(book.count(item.id))").font(SK.font(13, .heavy)).foregroundStyle(SK.muted) }
                if let p = item.perk { PerkChip(kind: p) }
                if let f = item.food, let j = care.jelly(who), j.traits?.snack == f {          // the picked favourite snack of the Jelbie it is for (a small heart; an extra heart when he eats it)
                    HStack(spacing: 4) {
                        Image(systemName: "heart.fill").font(.system(size: 11, weight: .heavy)).foregroundStyle(SK.pink)
                        Text("\(j.name)'s favourite").font(SK.font(12, .heavy)).foregroundStyle(SK.ink.opacity(0.75))
                    }
                    .accessibilityElement(children: .combine).accessibilityIdentifier("bag-favourite-\(item.id)")
                }
            }
            Spacer(minLength: 0)
            VStack(spacing: 6) {
                actionButton(item)
                sellButton(item)
            }
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(SK.card))
        .accessibilityIdentifier("bag-row-\(item.id)")
    }

    @ViewBuilder
    private func actionButton(_ item: StoreItem) -> some View {
        switch item.kind {
        case .food, .treat, .drink:
            pink(item.kind == .drink ? "Give" : "Feed", item, enabled: !care.trayOut && !care.bath.active && !care.race.active) {
                close(); care.feedSnack(item.id, jelly: who)
            }
        case .shoes, .wear:
            let slot = item.wear?.slot ?? .feet
            let wearing = book.worn(who, slot) == item.wear
            pink(wearing ? "Take Off" : "Wear", item, enabled: true) {
                if wearing { book.takeOff(slot, from: who); wearNote = nil }
                else if let w = item.wear {
                    // every copy is on someone: the copy worn longest moves here, and the note says so
                    let from = book.wearVictim(w, for: who).map { c in care.jellies.first { $0.character == c }?.name ?? JellyRoster.nameOf(c) }
                    if book.wear(w, on: who) {
                        wearNote = from.map { "\(book.copies(w) > 1 ? "All \(book.copies(w)) \(item.name) were" : "The \(item.name) was") worn, so \($0)'s moved to \(care.jelly(who)?.name ?? "this Jelmiko"). Buy another in the Shop for both." }
                        AudioHub.shared.play(.shoeOn); care.jelly(who)?.stats.nudge([.cool: 0.02])
                    }
                }
            }
        case .supply:
            pink("Use", item, enabled: care.canClean(jelly: who)) { close(); care.useSupply(item.id, on: who) }
        case .decor where item.decor?.isPlayOnly == true:
            EmptyView()
        case .decor:
            VStack(spacing: 6) {
                pink("Place", item, enabled: book.canPlace(item)) { close(); care.placeDecor(item.id) }
                if book.placedCount(item.id) > 0 {
                    Button {
                        AudioHub.shared.uiTap()
                        if let p = book.placedDecor.last(where: { $0.kind.storeID == item.id }) { care.putAwayDecor(p.uid) }
                    } label: {
                        Text("Put Away").font(SK.font(14, .heavy)).foregroundStyle(SK.ink).padding(.horizontal, 14).frame(minWidth: 84, minHeight: 44)
                            .background(Capsule().fill(Color.white.opacity(0.9)))
                    }.buttonStyle(.plain).accessibilityLabel("Put away \(item.name)").accessibilityIdentifier("bag-action-put-away-\(item.id)")
                }
            }
        default:
            EmptyView()
        }
    }

    /// The Sell button under the row's main action ("Sell +9"), or a disabled "Worn" / "In the Room".
    @ViewBuilder
    private func sellButton(_ item: StoreItem) -> some View {
        switch book.sellState(item) {
        case .sellable(let pay):
            Button { AudioHub.shared.uiTap(); sellAsk = item } label: {
                Text("Sell +\(pay)").font(SK.font(14, .heavy)).foregroundStyle(SK.ink).lineLimit(1).fixedSize()
                    .padding(.horizontal, 14).frame(minWidth: 84, minHeight: 44).background(Capsule().fill(Color.white.opacity(0.9)))
            }.buttonStyle(.plain).accessibilityLabel("Sell \(item.name) for \(pay) JellyCoins").accessibilityIdentifier("bag-sell-\(item.id)")
        case .worn:
            disabledSell("Worn", item)
        case .inRoom:
            disabledSell("In the Room", item)
        case .no:
            EmptyView()
        }
    }
    private func disabledSell(_ text: String, _ item: StoreItem) -> some View {
        Text(text).font(SK.font(14, .heavy)).foregroundStyle(SK.muted).lineLimit(1).fixedSize()
            .padding(.horizontal, 14).frame(minWidth: 84, minHeight: 44).background(Capsule().fill(SK.muted.opacity(0.15)))
            .accessibilityLabel(text == "Worn" ? "\(item.name) is worn, so it cannot be sold" : "\(item.name) is in the room, so it cannot be sold").accessibilityAddTraits(.isStaticText)
            .accessibilityIdentifier("bag-sell-blocked-\(item.id)")
    }

    /// "Sell Sushi roll?" over a dimmed Bag; a tap outside is Keep.
    @ViewBuilder
    private var sellCard: some View {
        if let item = sellAsk {
            let pay = StoreBook.sellPrice(item)
            ZStack {
                PopupScrim(catchesTouches: true).contentShape(Rectangle())
                    .onTapGesture { AudioHub.shared.uiTap(); sellAsk = nil }
                VStack(spacing: 14) {
                    Text("Sell \(item.name)?").font(SK.font(22, .black)).foregroundStyle(SK.ink).multilineTextAlignment(.center).accessibilityAddTraits(.isHeader)
                    Text("You get \(pay) JellyCoin\(pay == 1 ? "" : "s").").font(SK.font(16, .semibold)).foregroundStyle(SK.ink.opacity(0.8)).multilineTextAlignment(.center)
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 10) { keepButton; sellConfirm(item) }
                        VStack(spacing: 10) { sellConfirm(item); keepButton }
                    }
                }
                .padding(20).frame(maxWidth: 340)
                .background(
                    RoundedRectangle(cornerRadius: 24, style: .continuous).fill(Color(hex: 0xFFFDF8))
                        .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).strokeBorder(Color(hex: 0x4D331F).opacity(0.10), lineWidth: 1))
                        .shadow(color: Color(hex: 0x5A3A2A).opacity(0.3), radius: 10, y: 4)
                )
                .popupGlow(cornerRadius: 24)
                .padding(24)
                .accessibilityElement(children: .contain).accessibilityIdentifier("sell-card")
            }
            .transition(.opacity)
        }
    }
    private var keepButton: some View {
        Button { AudioHub.shared.uiTap(); sellAsk = nil } label: {
            Text("Keep").font(SK.font(17, .heavy)).foregroundStyle(SK.ink).lineLimit(1).fixedSize(horizontal: true, vertical: false)
                .padding(.horizontal, 22).frame(minWidth: 96, minHeight: 44).background(Capsule().fill(SK.honey)).contentShape(Capsule())
        }.buttonStyle(.plain).accessibilityIdentifier("sell-keep")
    }
    private func sellConfirm(_ item: StoreItem) -> some View {
        Button {
            UIImpactFeedbackGenerator(style: .soft).impactOccurred()
            withAnimation(.snappy) { _ = book.sell(item.id); sellAsk = nil }
        } label: {
            Text("Sell").font(SK.font(17, .black)).foregroundStyle(.white).lineLimit(1).fixedSize(horizontal: true, vertical: false)
                .padding(.horizontal, 22).frame(minWidth: 96, minHeight: 44).background(Capsule().fill(SK.pinkStrong)).contentShape(Capsule())
        }.buttonStyle(.plain).accessibilityLabel("Sell \(item.name)").accessibilityIdentifier("sell-confirm")
    }

    private func pink(_ title: String, _ item: StoreItem? = nil, enabled: Bool, _ action: @escaping () -> Void) -> some View {
        let who = care.jelly(who)?.name
        let spoken: String = {
            guard let item else { return title }
            switch title {
            case "Feed": return who.map { "Feed \(item.name) to \($0)" } ?? "Feed \(item.name)"
            case "Wear": return who.map { "Wear \(item.name) on \($0)" } ?? "Wear \(item.name)"
            case "Take Off": return who.map { "Take \(item.name) off \($0)" } ?? "Take off \(item.name)"
            case "Use": return who.map { "Use \(item.name) on \($0)" } ?? "Use \(item.name)"
            default: return "\(title) \(item.name)"
            }
        }()
        return Button { UIImpactFeedbackGenerator(style: .soft).impactOccurred(); action() } label: {
            Text(title).font(SK.font(16, .black)).foregroundStyle(.white).padding(.horizontal, 18).frame(minWidth: 84, minHeight: 46)
                .background(Capsule().fill(enabled ? SK.pinkStrong : SK.muted.opacity(0.45)))
        }
        .buttonStyle(.plain).disabled(!enabled).accessibilityLabel(spoken).accessibilityIdentifier("bag-action-\(title.lowercased())")
    }

    private var roomMeter: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Room Space").font(SK.font(14, .black)).foregroundStyle(SK.ink)
                Spacer()
                Text("\(book.roomUnitsUsed) of \(StoreTuning.roomCapacity) spots").font(SK.font(13, .heavy)).foregroundStyle(SK.muted)
            }
            HStack(spacing: 4) {
                ForEach(0..<StoreTuning.roomCapacity, id: \.self) { i in
                    RoundedRectangle(cornerRadius: 4).fill(i < book.roomUnitsUsed ? SK.pink : SK.ink.opacity(0.12)).frame(height: 10)
                }
            }
            Text(book.beanbagPlaced ? "Big things take 2 spots. Beanbag on: love drains 15% slower." : "Big things take 2 spots").font(SK.font(11, .bold)).foregroundStyle(SK.muted)
        }
        .padding(14).background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(SK.card))
        .accessibilityElement(children: .combine).accessibilityIdentifier("bag-room-meter")
    }
}

struct FlowLayout: Layout {
    var spacing: CGFloat = 6
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let w = proposal.width ?? 300
        var x: CGFloat = 0, y: CGFloat = 0, rowH: CGFloat = 0, maxX: CGFloat = 0
        for s in subviews {
            let sz = s.sizeThatFits(.unspecified)
            if x + sz.width > w, x > 0 { x = 0; y += rowH + spacing; rowH = 0 }
            x += sz.width + spacing; rowH = max(rowH, sz.height); maxX = max(maxX, x)
        }
        return CGSize(width: min(maxX, w), height: y + rowH)
    }
    func placeSubviews(in r: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = r.minX, y = r.minY, rowH: CGFloat = 0
        for s in subviews {
            let sz = s.sizeThatFits(.unspecified)
            if x + sz.width > r.maxX, x > r.minX { x = r.minX; y += rowH + spacing; rowH = 0 }
            s.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(sz))
            x += sz.width + spacing; rowH = max(rowH, sz.height)
        }
    }
}

/// Sub-filter chips by wear slot (the Shop's and the Bag's Wear tab): "All" plus one chip per slot that has goods.
struct SlotChips: View {
    @Binding var slot: WearSlot?
    var slots: [WearSlot]
    var idPrefix: String
    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                chip("All", symbol: "square.grid.2x2.fill", on: slot == nil, id: "all") { slot = nil }
                ForEach(slots, id: \.rawValue) { s in chip(s.title, symbol: s.symbol, on: slot == s, id: s.rawValue) { slot = s } }
            }
            .padding(.horizontal, 2)
        }
        .accessibilityIdentifier("\(idPrefix)chips")
    }
    private func chip(_ title: String, symbol: String, on: Bool, id: String, _ action: @escaping () -> Void) -> some View {
        Button { AudioHub.shared.uiTap(); withAnimation(.easeInOut(duration: 0.12)) { action() } } label: {
            HStack(spacing: 5) {
                Image(systemName: symbol).font(.system(size: 12, weight: .heavy))
                Text(title).font(SK.font(13, .heavy))
            }
            .foregroundStyle(SK.ink).padding(.horizontal, 12).frame(minHeight: 44)
            .background(Capsule().fill(on ? SK.honey : Color.white.opacity(0.8)))
        }
        .buttonStyle(.plain).accessibilityIdentifier("\(idPrefix)\(id)").accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// show-wardrobe-r1: the Jelly Show lobby's wardrobe rule. Opening the Studio (or picking another Jelmiko in it) remembers the everyday outfit before Dress up can change it;
/// leaving the Studio for anywhere but the Show-ready card (its Profile), picking someone else, or closing the Town gives it back. Enter Jelly Show keeps it until he is home.
private struct ShowWardrobeGuard: ViewModifier {
    let care: GameCare
    let screen: TownScreen?
    let who: Int
    /// The Shop was opened from Dress up: the show outfit stays on while the player shops (back returns to the lobby).
    var holding = false
    func body(content: Content) -> some View {
        content
            .onAppear { if screen == .studio { care.showWardrobeReady(who) } }
            .onChange(of: screen) { _, now in
                if now == .studio { care.showWardrobeReady(who) } else if now != .condition, !(now == .shop && holding) { care.showWardrobeLeaveLobby() }
            }
            .onChange(of: who) { _, now in
                care.showWardrobeLeaveLobby()
                if screen == .studio { care.showWardrobeReady(now) }
            }
            .onDisappear { care.showWardrobeLeaveLobby() }
    }
}
extension View {
    func showWardrobeGuard(care: GameCare, screen: TownScreen?, who: Int, holding: Bool = false) -> some View { modifier(ShowWardrobeGuard(care: care, screen: screen, who: who, holding: holding)) }
}


/// Text and icon sizes inside an iPad Town tile, from the tile's own size (labels stay whole: title at least 14 pt, sub line at least 13 pt).
struct TownTileMetrics {
    let tileW: CGFloat, tileH: CGFloat
    var title: CGFloat { min(max(tileW * 0.10, 14), 24) }
    var sub: CGFloat { min(max(tileW * 0.07, 13), 17) }
    var inset: CGFloat { min(max(tileW * 0.07, 9), 16) }
    /// The phone pill fits as is when the tile's inner width is at least 166 pt, else it wraps to two lines (about 40 pt high).
    var tagOneLine: Bool { tileW - 2 * inset >= 166 }
    /// The round icon takes what the tile has left under the two text lines (a Mutation pill above the title takes its own height more; a tile with the pill has a one-line subtitle).
    func icon(hasTag: Bool) -> CGFloat {
        let text = title * 1.25 + sub * (hasTag ? 1.25 : 2.5) + 4 + (hasTag ? 5 + (tagOneLine ? 26 : 40) : 0)
        return min(max(tileH - 2 * inset - text, 24), min(max(tileH * 0.27, 32), 60))
    }
}

/// Geometry of the iPad Town page for the free area below the header and tabs (everything is in points of that area, origin top-left). `count` = tiles shown; the All tab (10) is the reference:
/// upright = map across the top (full width), tiles under it in 5, 4 or 3 columns, whichever gives the most square tiles for the free height; sideways = map on the left, tiles 3 x 4 on the right
/// (2 x 5 is tried too and loses on tile shape). Other tabs keep the All tab's tile width and grow a tile's height at most 1.5 x, block top-aligned.
struct TownPadLayout {
    var landscape = false, cols = 4, rows = 3
    var gap: CGFloat = 12
    var mapW: CGFloat = 0, mapH: CGFloat = 0, mapX: CGFloat = 0, mapY: CGFloat = 0
    var tileW: CGFloat = 0, tileH: CGFloat = 0, blockX: CGFloat = 0, blockY: CGFloat = 0
    var usedHeight: CGFloat = 0

    static func make(size: CGSize, pad: CGFloat, count: Int, basedOn ref: TownPadLayout? = nil) -> TownPadLayout {
        let W = size.width, F = size.height, gap = Space.row * pad, n = 10
        var r = ref ?? TownPadLayout()
        r.gap = gap
        if W <= F {
            r.landscape = false
            if ref == nil {
                let mapH0 = W / 2
                var best: (c: Int, th: CGFloat, score: CGFloat)?
                for c in [3, 4, 5] {
                    let rows = (n + c - 1) / c
                    let tw = (W - CGFloat(c - 1) * gap) / CGFloat(c)
                    let th = (F - mapH0 - gap - CGFloat(rows - 1) * gap) / CGFloat(rows)
                    let ratio = th / tw
                    guard ratio >= 0.7 else { continue }
                    let score = abs(log(ratio))
                    if best == nil || score < best!.score { best = (c, th, score) }
                }
                if let b = best {
                    r.cols = b.c; r.rows = (n + b.c - 1) / b.c
                    r.tileW = (W - CGFloat(b.c - 1) * gap) / CGFloat(b.c)
                    r.tileH = min(b.th, 1.25 * r.tileW)
                    r.mapW = W; r.mapH = W / 2
                } else {          // nothing fits at full map width: 5 columns, tiles 0.7 as tall as wide, the map takes the rest (narrower, centred)
                    r.cols = 5; r.rows = 2
                    r.tileW = (W - 4 * gap) / 5; r.tileH = 0.7 * r.tileW
                    r.mapH = max(0, F - gap - 2 * r.tileH - gap); r.mapW = min(W, r.mapH * 2)
                }
                r.mapX = (W - r.mapW) / 2; r.mapY = 0
                r.blockX = 0; r.blockY = r.mapH + gap
                r.usedHeight = r.blockY + CGFloat(r.rows) * r.tileH + CGFloat(r.rows - 1) * gap
            }
            let rows = (count + r.cols - 1) / max(r.cols, 1)
            if ref != nil, rows > 0 {
                let room = (F - r.mapH - gap - CGFloat(rows - 1) * gap) / CGFloat(rows)
                r.tileH = max(ref!.tileH, min(1.5 * ref!.tileH, room))
                r.rows = rows
                r.usedHeight = r.blockY + CGFloat(rows) * r.tileH + CGFloat(rows - 1) * gap
            }
            return r
        }
        r.landscape = true
        if ref == nil {          // sideways: the sky card (left, 60 % of the width) and the 3 x 4 tile block (right) both take the whole free height
            let pane = Space.gutter * pad          // one scaled gutter between the two panes
            let tbw = W - pane - 0.6 * W
            r.cols = 3; r.rows = 4
            r.mapW = 0.6 * W; r.mapH = F
            r.tileW = (tbw - 2 * gap) / 3
            r.tileH = (F - 3 * gap) / 4
            r.blockX = r.mapW + pane
        }
        let rows = (count + r.cols - 1) / max(r.cols, 1)
        if ref != nil, rows > 0 {          // other tabs: the All tab's tile width, a tile at most 1.5 x as tall, block top-aligned
            r.tileH = min(1.5 * ref!.tileH, (F - CGFloat(rows - 1) * gap) / CGFloat(rows)); r.tileH = max(r.tileH, ref!.tileH)
            r.rows = rows
        }
        r.mapX = 0; r.mapY = 0; r.blockY = 0
        r.usedHeight = F
        return r
    }
}

/// The phone's Town tile is square (as before); the iPad page gives the tile its own width and height.
private struct SquareOnPhone: ViewModifier {
    let square: Bool
    func body(content: Content) -> some View {
        if square { content.aspectRatio(1, contentMode: .fit) } else { content }
    }
}
