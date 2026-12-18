//
//  ShopUI.swift
//  The Shop: a full screen with a pink wavy header, tabs (Food / Care / Wear / Tricks / Toys; Furniture is not shown since 2026-11-15), two-column item cards
//  (picture, perk chip, price, owned count) and a bottom sheet per item (what it does, condition chips, quantity, Buy).
//  Drops are earned only; there is no purchase of Drops anywhere.
//

import SwiftUI

enum ShopTab: String, CaseIterable, Identifiable {
    case food = "Food", drinks = "Drinks", care = "Care", wear = "Wear", tricks = "Tricks", furniture = "Furniture", toys = "Toys", rooms = "Rooms"
    var id: String { rawValue }
    var kinds: [StoreKind] {
        switch self {
        case .food: return [.food, .treat]; case .drinks: return [.drink]; case .care: return [.supply]; case .wear: return [.shoes, .wear]; case .tricks: return [.trickPage]; case .furniture: return [.decor]; case .toys: return [.decor, .toy]; case .rooms: return [.room, .wallFrame]
        }
    }
    var items: [StoreItem] {
        switch self {
        case .furniture: return StoreCatalog.decorItems(.furniture)
        case .toys: return StoreCatalog.decorItems(.toys) + StoreCatalog.items(.toy)
        default: return kinds.flatMap { StoreCatalog.items($0) }.filter { !$0.awarded }
        }
    }
    /// A tab the next Shop opening starts on (the Play picker's "no toys yet" button sets it; the Shop takes it once).
    nonisolated(unsafe) static var pending: ShopTab?
    /// The Rooms tab opens scrolled to its "Picture Frames" group (the album's "Get a Frame" sets it; the Shop takes it once).
    nonisolated(unsafe) static var scrollToFrames = false
    /// The tab named by the `-StoreTab` capture aid ("decor" = furniture); nil for a tab the Shop does not show.
    static func named(_ s: String?) -> ShopTab? { let n = (s ?? "").capitalized; guard let t = ShopTab(rawValue: n == "Decor" ? "Furniture" : n), shown.contains(t) else { return nil }; return t }
    /// Tabs with goods in them. 2026-11-15 (the user's ask: "Remove Furniture Section"): Furniture is never shown, so no furniture can be bought; the
    /// furniture a player already owns stays in the Bag and in the rooms.
    static var shown: [ShopTab] { allCases.filter { $0 != .furniture && !$0.items.isEmpty } }
}

/// The Jelly Show's theme in the Shop's Wear tab (the same source as the Studio lobby: ShowSchedule on GameCare.showDay).
enum ShopShowTheme {
    /// Today's theme; the Jelly Show runs every day, so there is always one.
    static var today: ShowTheme { ShowSchedule.theme(dayKey: GameCare.showDay) }
    /// The banner line: "Today's Jelly Show: Bunny Picnic - Cute + Sweet".
    static func banner(_ t: ShowTheme) -> String { "Today\u{2019}s Jelly Show: \(t.title) \u{2014} \(t.main.title) + \(t.friend.title)" }
}

struct ShopScreen: View {
    let care: GameCare
    var who: Int
    var back: () -> Void
    var goHome: () -> Void = {}          // leaves the Town / Shop (a room move starts its fade at once)
    @State private var tab: ShopTab = ShopTab.named(UserDefaults.standard.string(forKey: "StoreTab")) ?? .food          // (-StoreTab decor: capture aid)
    @Environment(\.verticalSizeClass) private var vsc          // .compact = a phone on its side
    private var wide: Bool { vsc == .compact }
    @Environment(\.dynamicTypeSize) private var dts
    /// The Shop itself has a line up (a bought / premium note): it stands in the bottom band, so the list gets room above it.
    private var shopLineUp: Bool { let c = GameMessageCenter.shared; return c.page == "shop" && (c.current != nil || c.caption != nil) }
    /// iPad only: the grid's width (columns follow it) and the scale of the card art, text and tabs (1 on iPhone, so the phone is unchanged).
    @State private var gridSize = CGSize(width: 820, height: 1180)
    private let pad = PadLayout.isPad
    private var sc: CGFloat { pad ? 1.35 : 1 }
    private var columnCount: Int {
        if dts.isAccessibilitySize { return 1 }
        if pad { return max(3, Int(gridSize.width / 230)) }          // portrait 3-4, landscape 5
        return wide ? 4 : 2
    }
    /// The Wear tab's slot filter (nil = all).
    @State private var wearSlot: WearSlot? = WearSlot(rawValue: UserDefaults.standard.string(forKey: "StoreSlot") ?? "")          // (-StoreSlot head: capture aid)
    private var shown: [StoreItem] { tab == .wear ? tab.items.filter { wearSlot == nil || $0.wear?.slot == wearSlot } : tab.items }
    @State private var selected: StoreItem? = UserDefaults.standard.string(forKey: "StoreOpen") == "item" ? StoreCatalog.item(UserDefaults.standard.string(forKey: "StoreItem") ?? "sushi") : nil

    private var book: StoreBook { care.store }
    /// The premium banner's tap point (the host takes it and opens the store) and whether the store is up.
    private let spring = SpringStore.shared
    @State private var premiumRequest: CGPoint?
    @State private var premiumOpen = false
    /// The big banner (true) or the small pill at the bottom (false): the rule is in Start/PremiumBannerDock.swift.
    @State private var bannerShown: Bool = { PremiumBannerStore.applyCaptureReset(); return PremiumBannerStore().bannerVisible(current: PremiumBannerStore.liveSlugs) }()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var shopScenePhase

    private func closePremiumBanner() {
        PremiumBannerStore().close(current: PremiumBannerStore.liveSlugs)
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.25)) { bannerShown = false }
        GameMessageCenter.shared.post("You can always find Premium packs at the bottom of the Shop.", identifier: "premium-banner-closed-toast")
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            if !wide { tabExtras }          // (sideways on a phone they scroll with the list instead: header + chips + banner left no room for a single item)
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(spacing: 0) {
                        if wide { tabExtras }
                        if bannerShown, spring.hasFullGame {          // (premium packs are for Full Game owners only: a free player sees no entry)
                            PremiumBanner(sc: sc, onOpen: { premiumRequest = $0 }, onClose: closePremiumBanner)          // the way into the premium packs (Start/PremiumEntry.swift): first in the scroll, on every tab, until closed
                                .transition(.opacity)
                        }
                        if tab == .rooms {          // the rooms, then the "Picture Frames" group (Room/WallPicture.swift)
                            VStack(alignment: .leading, spacing: 4) {
                                grid(shown.filter { $0.kind == .room })
                                Text("Picture Frames").font(SK.font(22 * sc, .black)).foregroundStyle(SK.ink).padding(.horizontal, 16).padding(.top, 6)
                                    .accessibilityAddTraits(.isHeader).id("shop-frames").accessibilityIdentifier("shop-frames-header")
                                Text("Frame a photo from your Jelmiko album and hang it on the wall.").font(SK.font(13 * sc, .semibold)).foregroundStyle(SK.muted)
                                    .fixedSize(horizontal: false, vertical: true).padding(.horizontal, 16)
                                grid(shown.filter { $0.kind == .wallFrame })
                            }
                        } else {
                            grid(shown)
                        }
                        if spring.hasFullGame { PremiumSmallEntry(sc: sc) { premiumRequest = $0 }.id("shop-premium-pill") }          // the small way back in, last on every tab (owners only)
                    }
                }
                .scrollBounceBehavior(.basedOnSize)
                .onGeometryChange(for: CGSize.self) { $0.size } action: { if pad { gridSize = $0 } }
                #if targetEnvironment(simulator)
                .task {          // capture aid: `-ShopScroll bottom` scrolls the item list to its very end (the small Premium Packs pill)
                    guard DevArgs.enabled, UserDefaults.standard.string(forKey: "ShopScroll") == "bottom" else { return }
                    try? await Task.sleep(nanoseconds: 1_500_000_000)
                    proxy.scrollTo("shop-premium-pill", anchor: .bottom)
                }
                #endif
                .onAppear { if ShopTab.scrollToFrames, tab == .rooms { ShopTab.scrollToFrames = false; Task { try? await Task.sleep(nanoseconds: 150_000_000); withAnimation { proxy.scrollTo("shop-frames", anchor: .top) } } } }
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {          // while the first-time Shop tip is up, the grid ends above it: the card never covers a card to buy
            Color.clear.frame(height: TipBook.shared.current == "shop" ? (dts.isAccessibilitySize ? 250 : 165) : 0)
                .animation(.easeInOut(duration: 0.2), value: TipBook.shared.current)
        }
        .background(SK.cream.ignoresSafeArea())
        .overlay(alignment: .bottom) { if shopLineUp { ShopLineBand(solid: (dts.isAccessibilitySize ? 190 : 92) + GameMessageHost.safeInsets.bottom) } }          // a line the Shop says stands in a bottom band: the cards scroll behind a cream that fades in and reaches the screen's bottom edge, so no card edge is cut hard and none shows under the line
        .accessibilityHidden(premiumOpen)
        .onChange(of: selected != nil) { _, up in GameMessageCenter.shared.sheetUp = up }          // the item sheet covers the bottom band: the Shop's toasts wait for it (UI/GameMessageCenter.swift)
        .onDisappear { GameMessageCenter.shared.sheetUp = false }
        .onChange(of: shopScenePhase) { _, p in if p == .active { bannerShown = PremiumBannerStore().bannerVisible(current: PremiumBannerStore.liveSlugs) } }          // (re-read on a return to the foreground, never while browsing)
        .accessibilityIdentifier("shop-screen")          // (before the overlay: the identifier must not be pushed onto the store's own buttons)
        .overlay { PremiumStoreHost(book: book, request: $premiumRequest, isOpen: $premiumOpen) }          // over the whole screen, header and safe areas included
        .sheet(item: $selected) { item in
            ItemSheet(care: care, item: item, who: who, goHome: goHome, close: { selected = nil }, onBought: { msg in
                if selected?.kind != .wallFrame, selected?.isWearable != true { selected = ShopSelection.afterBuy(selected, bought: true) }          // (a bought frame or wearable keeps its sheet up: its next step, "Hang a Picture" / "Wear It", is on it)
                GameMessageCenter.shared.post(msg, identifier: "shop-bought-toast")          // (the one message bar)
            })
                .presentationDetents(wide || dts.isAccessibilitySize ? [.large] : [.height(560), .large])
                .padSheetSizing()          // iPad: a centred page-sized card (the detents are ignored there); no-op on iPhone
                .presentationDragIndicator(.visible)
                .presentationBackground(SK.cream)
        }
        .onAppear { AudioHub.shared.play(.storeOpen); if let t = ShopTab.pending { ShopTab.pending = nil; tab = t } }
    }

    /// The Wear tab's slot chips and Jelly Show line, the Food tab's power-up line.
    @ViewBuilder private var tabExtras: some View {
            if tab == .wear {
                SlotChips(slot: $wearSlot, slots: WearSlot.allCases.filter { s in ShopTab.wear.items.contains { $0.wear?.slot == s } }, idPrefix: "shop-slot-")
                    .contentMargins(.horizontal, 16, for: .scrollContent)          // (the row runs to the screen edges: the next chip peeks there as the hint, and a chip that fits is never dimmed)
                    .scrollEdgeFade(width: 12)
                    .padding(.top, 8)
            }
            if tab == .wear {
                let t = ShopShowTheme.today
                HStack(spacing: 8) {
                    Image(systemName: "star.fill").font(.system(size: 12 * sc, weight: .black)).foregroundStyle(ShowUI.goldDeep)
                    Text(ShopShowTheme.banner(t).replacingOccurrences(of: " + ", with: "\u{00A0}+\u{00A0}")).font(SK.font(13 * sc, .heavy)).foregroundStyle(SK.ink).lineLimit(2).minimumScaleFactor(0.75)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 12).padding(.vertical, 8)
                .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(ShowUI.tag(t.main).opacity(0.35)))
                .padding(.horizontal, 16).padding(.top, 8)
                .accessibilityElement(children: .combine).accessibilityIdentifier("shop-show-banner")
            }
            if tab == .food {          // what a power-up is and the favourite food rule, in one line (Store/FavouriteFood.swift)
                Text(FavouriteFood.shopLine).font(SK.font(13 * sc, .semibold)).foregroundStyle(SK.muted)
                    .fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 16).padding(.top, 8)
                    .accessibilityIdentifier("shop-food-power-line")
            }
    }

    private var backButton: some View {
        Button { AudioHub.shared.uiTap(); back() } label: {
            Image(systemName: "chevron.left").font(.system(size: 17, weight: .black)).foregroundStyle(SK.ink)
                .frame(width: 44, height: 44).background(Circle().fill(SK.cream))
        }
        .buttonStyle(.plain).accessibilityLabel("Back").accessibilityIdentifier("shop-back")
    }
    private var titleBlock: some View {
        VStack(alignment: .leading, spacing: 4) {          // (was 0: the subtitle sat tight under the title)
            Text("Shop").font(SK.font(28, .black)).foregroundStyle(.white)
            Text("Spend Your JellyCoins on Goodies").font(SK.font(12, .bold)).foregroundStyle(.white.opacity(0.9))
        }
    }
    private var tabScroller: some View {
        ScrollViewReader { proxy in
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(ShopTab.shown) { t in
                    Button {
                        if t != tab { AudioHub.shared.play(.pageTurn); withAnimation(.easeInOut(duration: 0.15)) { tab = t } }
                    } label: {
                        Text(t.rawValue).font(SK.font(pad ? 20 : 15, .heavy)).foregroundStyle(SK.ink)
                            .padding(.horizontal, pad ? 26 : 16).frame(minHeight: pad ? 56 : 44)
                            .background(Capsule().fill(t == tab ? SK.honey : SK.cream.opacity(0.92)))
                    }
                    .buttonStyle(.plain).accessibilityIdentifier("shop-tab-\(t.rawValue.lowercased())")
                    .accessibilityAddTraits(t == tab ? .isSelected : []).id(t)
                }
            }
            .padding(.horizontal, wide ? 4 : 16)
        }
        .onAppear { proxy.scrollTo(tab, anchor: .center) }          // (the open tab is fully in view on every phone and iPad, upright or sideways)
        .onChange(of: tab) { _, t in withAnimation(.easeInOut(duration: 0.2)) { proxy.scrollTo(t, anchor: .center) } }
        }
    }

    private var header: some View {
        Group {
            if wide {          // sideways on a phone: back, title, the tabs (they scroll, with a fade) and the Drops pill share ONE row, so the list gets the height (the stacked header left no room for a single item)
                HStack(spacing: 10) {
                    backButton
                    titleBlock
                    tabScroller.scrollEdgeFade().frame(maxWidth: .infinity)
                    DropsPill(wallet: care.bath.wallet).fixedSize()
                }
                .padding(.horizontal, 16).padding(.top, 8).padding(.bottom, 22)
            } else {
                VStack(spacing: 22) {          // (was 10: the pills row sat tight under the subtitle)
                    HStack(spacing: 10) {
                        backButton
                        titleBlock
                        Spacer()
                        DropsPill(wallet: care.bath.wallet)
                    }
                    .padding(.horizontal, 16).padding(.top, 8)
                    tabScroller.scrollEdgeFade()          // the tab row fades where more tabs wait (iPad upright cut "Rooms" at the edge)
                        .padding(.bottom, 32)          // the wave's crests reach 14 pt above the header's bottom edge (WavyBottom): 18 pt of clear pink stays under the tabs (was 12)
                }
            }
        }
        .background(SK.pinkStrong.clipShape(WavyBottom()).ignoresSafeArea(edges: [.top, .horizontal]))
        .padding(.bottom, 4)
    }

    private func grid(_ items: [StoreItem]) -> some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: columnCount), spacing: 12) {
            ForEach(items) { item in card(item) }
        }
        .padding(.horizontal, 16).padding(.top, 14).padding(.bottom, 14)
    }

    private func card(_ item: StoreItem) -> some View {
        let owned = book.owned(item)
        let afford = care.bath.wallet.count >= item.price
        return Button {
            AudioHub.shared.uiTap(); selected = item
        } label: {
            VStack(spacing: 8 * sc) {
                ItemArt(item: item, size: pad ? 150 : (wide ? 84 : 104))
                Text(item.name).font(SK.font(15 * sc, .heavy)).foregroundStyle(SK.ink).jLine(1, scale: 0.8)
                if let p = item.perk { PerkChip(kind: p) }
                else if item.kind == .room { Text("New Room").font(SK.font(11 * sc, .heavy)).foregroundStyle(SK.ink).padding(.horizontal, 8).padding(.vertical, 4).background(Capsule().fill(SK.mint.opacity(0.8))) }
                else if item.kind == .wallFrame { Text("Picture Frame").font(SK.font(11 * sc, .heavy)).foregroundStyle(SK.ink).padding(.horizontal, 8).padding(.vertical, 4).background(Capsule().fill(SK.mint.opacity(0.8))) }
                else if item.decor?.isPlayOnly == true { Text("Comes Out in Play").font(SK.font(11 * sc, .heavy)).foregroundStyle(SK.ink).padding(.horizontal, 8).padding(.vertical, 4).background(Capsule().fill(SK.mint.opacity(0.8))) }
                else if item.kind == .decor { Text(item.roomUnits == 1 ? "1 spot" : "\(item.roomUnits) spots").font(SK.font(11 * sc, .heavy)).foregroundStyle(SK.ink).padding(.horizontal, 8).padding(.vertical, 4).background(Capsule().fill(SK.mint.opacity(0.8))) }
                else if item.kind == .trickPage {
                    VStack(spacing: 3) {
                        if let t = item.trick {
                            HStack(spacing: 2) {
                                ForEach(0..<3, id: \.self) { k in Image(systemName: k < ShowTrickInfo.difficulty(t) ? "star.fill" : "star").font(.system(size: 11 * sc, weight: .black)).foregroundStyle(k < ShowTrickInfo.difficulty(t) ? ShowUI.goldDeep : SK.muted.opacity(0.5)) }
                            }
                        }
                        Text(item.scope?.tag ?? "New Trick").font(SK.font(11 * sc, .heavy)).foregroundStyle(SK.ink).lineLimit(1).minimumScaleFactor(0.7)
                            .padding(.horizontal, 8).padding(.vertical, 3).background(Capsule().fill(SK.mint.opacity(0.8)))
                    }
                }
                else if item.isWearable, let tags = item.wear?.tags, !tags.isEmpty {          // one soft chip per style, in the Jelly Show's jar colour (colour only: the jars carry no icons)
                    HStack(spacing: 4 * sc) {
                        ForEach(Array(tags.prefix(2)), id: \.rawValue) { t in
                            Text(t.title).font(SK.font(11 * sc, .heavy)).lineLimit(1).minimumScaleFactor(0.7)
                                .foregroundStyle(ShowUI.tag(t).mix(with: .black, by: 0.55))
                                .padding(.horizontal, 8 * sc).padding(.vertical, 3 * sc)
                                .background(Capsule().fill(ShowUI.tag(t).opacity(0.28)))
                                .overlay(Capsule().strokeBorder(ShowUI.tag(t).opacity(0.6), lineWidth: 1))
                        }
                    }
                    .frame(maxWidth: .infinity).fixedSize(horizontal: false, vertical: true)
                }
                else if item.isWearable { Text("Just for Looks").font(SK.font(11 * sc, .bold)).foregroundStyle(SK.muted).padding(.vertical, 4) }
                if item.food != nil, !SK.foodGains(item).isEmpty {          // shop-chips-r1: a food or drink's front page shows what a serving does (top two gains, 0-100 points like the jars), under any perk chip
                    HStack(spacing: 4 * sc) {
                        ForEach(Array(SK.foodGains(item).prefix(2)), id: \.key.rawValue) { g in FoodGainChip(key: g.key, gain: g.gain, size: 11 * sc, compact: true) }
                    }
                    .frame(maxWidth: .infinity).fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)          // (a card with a shorter body than its row neighbour keeps its price row on the same line)
                ShopPriceRow(price: item.price, afford: afford, ownedNote: owned > 0 ? (item.unique && !item.isWearable ? "Owned" : "Owned x\(owned)") : nil, sc: sc)
                    .padding(.top, -8 * sc)          // (cancels the stack gap the spacer adds: the card is as tall as before)
            }
            .padding(10)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(SK.card).shadow(color: SK.shadow.opacity(0.10), radius: 5, y: 2))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("shop-item-\(item.id)")
        .accessibilityLabel("\(item.name), \(item.price) JellyCoins\(owned > 0 ? ", owned \(owned)" : "")")
        .accessibilityHint(item.kind == .wallFrame ? (owned > 0 ? "A picture frame you own. Opens it; you can hang a picture in it from the album or the Bag." : "A picture frame for a photo from your album. Opens it to see what it does and buy it.") : "")
    }
}

/// What the shop's selection does around a purchase: a successful Buy puts the player back on the grid (sheet closed); a failed one keeps the sheet.
enum ShopSelection {
    static func afterBuy(_ selected: StoreItem?, bought: Bool) -> StoreItem? { bought ? nil : selected }
    /// Buys `qty` (1 for once-only goods); returns how many went through.
    /// A per-Jelbie trick goes to `character` (the one picked in the sheet).
    @MainActor static func purchase(_ item: StoreItem, qty: Int, book: StoreBook, character: Int? = nil) -> Int {
        if item.kind == .trickPage, let t = item.trick { return book.buyTrick(t, for: character) == .bought ? 1 : 0 }
        var ok = 0
        for _ in 0..<(item.unique ? 1 : qty) where book.buy(item.id) == .bought { ok += 1 }
        return ok
    }
}

/// The bottom sheet of one item.
struct ItemSheet: View {
    let care: GameCare
    let item: StoreItem
    var who: Int
    var goHome: () -> Void = {}
    var close: () -> Void
    var onBought: (String) -> Void = { _ in }
    @State private var refusal: String?
    @State private var qty = 1
    @State private var bought = 0
    @Environment(\.verticalSizeClass) private var vsc
    @Environment(\.dynamicTypeSize) private var typeSize

    private var book: StoreBook { care.store }
    private var wallet: DropsWallet { care.bath.wallet }
    /// A trick (Store/TrickCatalog.swift): for one Jelbie (pick who) or for everyone.
    private var isTrick: Bool { item.kind == .trickPage }
    private var isPerJelbieTrick: Bool { isTrick && item.scope == .perJelbie }
    @State private var forSlot: Int?
    /// Jelbies who already know this trick (checked in the picker, not pickable).
    private var knowers: Set<Int> { guard let t = item.trick else { return [] }; return Set(care.jellies.filter { book.knows(t, character: $0.character) }.map(\.id)) }
    /// The Jelbie it is for: the one picked, else the selected one if he does not know it yet, else the first who does not.
    private var targetSlot: Int? {
        if let f = forSlot, !knowers.contains(f) { return f }
        if care.jelly(who) != nil, !knowers.contains(who) { return who }
        return care.jellies.first { !knowers.contains($0.id) }?.id
    }
    private var targetCharacter: Int? { targetSlot.flatMap { care.jelly($0)?.character } }
    private var ownedNow: Bool { isPerJelbieTrick ? targetSlot == nil : item.unique && !item.isWearable && book.owns(item) }
    private var total: Int { item.price * (item.unique ? 1 : qty) }
    private var left: Int { wallet.count - total }

    var body: some View {
        Group {
            if vsc == .compact {
                // a phone on its side: the picture and name on the left, what it does and the Buy on the right, all of it scrolling if it must
                HStack(alignment: .top, spacing: 18) {
                    VStack(spacing: 8) {
                        ItemPicture(care: care, item: item, who: who, size: 150).padding(.top, 10)
                        Text(item.name).font(SK.font(22, .black)).foregroundStyle(SK.ink).multilineTextAlignment(.center)
                        Text(item.description).font(SK.font(13, .semibold)).foregroundStyle(SK.muted).multilineTextAlignment(.center)
                        Spacer(minLength: 0)
                    }
                    .frame(maxWidth: 260)
                    ScrollView {
                        VStack(spacing: 12) {
                            effectCard
                            buySection
                        }
                        .padding(.top, 14).padding(.bottom, 16)
                    }
                    .scrollBounceBehavior(.basedOnSize)
                }
                .padding(.horizontal, 20)
            } else if HUDLayout.isPad || typeSize.isAccessibilitySize || HUDLayout.isShortPhone {
                // iPad, the largest text sizes on a phone, and the short phones (the SE: the sheet is 560 high there and the footer used to be sliced): the picture, name and effect scroll; the quantity / who-for / Buy are pinned in a footer outside the scroll so the Buy is always on screen
                VStack(spacing: 0) {
                    ScrollView {
                        VStack(spacing: 12) {
                            ItemPicture(care: care, item: item, who: who, size: isTrick ? 68 : 130).padding(.top, 34)
                            Text(item.name).font(SK.font(26, .black)).foregroundStyle(SK.ink)
                            Text(item.description).font(SK.font(15, .semibold)).foregroundStyle(SK.muted).multilineTextAlignment(.center).padding(.horizontal, 24)
                            effectCard.padding(.horizontal, 16)
                        }
                        .padding(.bottom, 12)
                    }
                    .scrollBounceBehavior(.basedOnSize)
                    .scrollIndicators(.visible)
                    .scrollIndicatorsFlash(onAppear: true)
                    .mask(alignment: .top) {
                        VStack(spacing: 0) { Rectangle(); LinearGradient(colors: [.black, .black.opacity(0.15)], startPoint: .top, endPoint: .bottom).frame(height: 18) }
                    }
                    buySection.padding(.top, 8).padding(.bottom, 24)
                }
            } else {
                VStack(spacing: 14) {
                    ItemPicture(care: care, item: item, who: who, size: isTrick ? 110 : (item.wear != nil && book.owns(item) ? 180 : 230)).padding(.top, 14)          // (an owned look has the "Wear It" button too: a smaller picture keeps the sheet whole)
                    Text(item.name).font(SK.font(26, .black)).foregroundStyle(SK.ink)
                    Text(item.description).font(SK.font(15, .semibold)).foregroundStyle(SK.muted).multilineTextAlignment(.center).padding(.horizontal, 24)
                    effectCard.padding(.horizontal, 16)
                    Spacer(minLength: 0)
                    buySection
                }
            }
        }
        .accessibilityIdentifier("item-sheet")
    }

    private var effectCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("What It Does").font(SK.font(12, .heavy)).foregroundStyle(SK.muted).textCase(.uppercase)
            HStack(spacing: 10) {
                Image(systemName: effectSymbol).font(.system(size: 18, weight: .heavy)).foregroundStyle(SK.ink)
                    .frame(width: 44, height: 44).background(Circle().fill(SK.honey))
                VStack(alignment: .leading, spacing: 2) {
                    Text(effectTitle).font(SK.font(15, .heavy)).foregroundStyle(SK.ink)
                    Text(effectBlurb).font(SK.font(12, .semibold)).foregroundStyle(SK.muted).fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
            if !conditions.isEmpty {
                HStack(spacing: 6) {
                    ForEach(conditions, id: \.0.rawValue) { k, v in FoodGainChip(key: k, gain: v, size: 12, compact: false) }
                    Spacer(minLength: 0)
                }
            }
        }
        .padding(14).frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(SK.card))
    }

    private var buySection: some View {
        VStack(spacing: 12) {
            if !item.unique {
                HStack(spacing: 18) {
                    stepper("minus") { qty = max(1, qty - 1) }.disabled(qty <= 1)
                    Text("\(qty)").font(SK.font(24, .black)).foregroundStyle(SK.ink).frame(minWidth: 40).monospacedDigit()
                    stepper("plus") { if wallet.count >= item.price * (qty + 1), qty < 9 { qty += 1 } else { AudioHub.shared.play(.notEnough) } }
                }
            }
            if isPerJelbieTrick {
                LobbyJelbiePicker(care: care, title: "Who Is It For?", selected: targetSlot.map { [$0] } ?? [], emptyLabel: "Empty Slot", portraitCap: vsc == .compact ? 84 : 84, sideBySide: vsc == .compact, showNote: false, checked: knowers, pick: { forSlot = $0 })
                    .padding(.horizontal, vsc == .compact ? 0 : 16)
            } else if isTrick {
                Label("For All Your Jelmiko", systemImage: "person.3.fill").font(SK.font(14, .heavy)).foregroundStyle(SK.ink)
                    .padding(.horizontal, 14).padding(.vertical, 8).background(Capsule().fill(SK.mint.opacity(0.8))).accessibilityIdentifier("item-scope-everyone")
            }
            buyButton.padding(.horizontal, vsc == .compact ? 0 : 16)
            if item.kind == .room, let r = item.room, book.owns(item), book.currentRoom != r {
                Button {
                    AudioHub.shared.uiTap()
                    if let b = care.switchRoom(r) { refusal = b.message } else { close(); goHome() }
                } label: {
                    Text("Move In Now").font(SK.font(18, .black)).foregroundStyle(SK.ink).frame(maxWidth: .infinity, minHeight: 52)
                        .background(Capsule().fill(SK.honey))
                }
                .buttonStyle(.plain).padding(.horizontal, vsc == .compact ? 0 : 16)
                .accessibilityLabel("Move in to \(item.name)")
                .accessibilityIdentifier("item-movein")
            }
            if let look = item.wear, book.owns(item) {          // the clear next step after a purchase: put it on the Jelmiko the Shop is open for (a taken slot swaps)
                let on = book.worn(who, look.slot) == look
                Button {
                    AudioHub.shared.uiTap()
                    if on { return }
                    if book.wear(look, on: who) {
                        GameMessageCenter.shared.post("\(care.rosterName(who)) is wearing \(item.name)", identifier: "shop-wear-toast")
                        close()
                    }
                } label: {
                    Text(on ? "Wearing It" : "Wear It").font(SK.font(18, .black)).foregroundStyle(SK.ink).frame(maxWidth: .infinity, minHeight: 52)
                        .background(Capsule().fill(on ? SK.honey.opacity(0.5) : SK.honey))
                }
                .buttonStyle(.plain).disabled(on).padding(.horizontal, vsc == .compact ? 0 : 16)
                .accessibilityLabel(on ? "\(care.rosterName(who)) is wearing \(item.name)" : "Wear \(item.name) on \(care.rosterName(who))")
                .accessibilityIdentifier("item-wear-it")
            }
            if item.kind == .wallFrame, book.owns(item) {          // the clear next step after the first purchase: pick a photo to hang
                Button {
                    AudioHub.shared.uiTap(); close(); goHome(); DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { care.wallAlbumOpen = true }
                } label: {
                    Text("Hang a Picture").font(SK.font(18, .black)).foregroundStyle(SK.ink).frame(maxWidth: .infinity, minHeight: 52).background(Capsule().fill(SK.honey))
                }
                .buttonStyle(.plain).padding(.horizontal, vsc == .compact ? 0 : 16)
                .accessibilityHint("Opens your album to pick a photo for this frame.")
                .accessibilityIdentifier("item-hang-picture")
            }
            if let refusal {
                Text(refusal).font(SK.font(14, .heavy)).foregroundStyle(SK.ink)
                    .padding(.horizontal, 14).padding(.vertical, 8).background(Capsule().fill(SK.honey.opacity(0.9)))
                    .accessibilityIdentifier("item-movein-refusal")
            }
            Text(footer).font(SK.font(12, .bold)).foregroundStyle(SK.muted).padding(.bottom, 10)
        }
    }

    private func stepper(_ symbol: String, _ action: @escaping () -> Void) -> some View {
        Button { AudioHub.shared.uiTap(); action() } label: {
            Image(systemName: symbol).font(.system(size: 18, weight: .black)).foregroundStyle(SK.ink)
                .frame(width: 48, height: 48).background(Circle().fill(Color.white.opacity(0.9)))
        }.buttonStyle(.plain).accessibilityLabel(symbol == "plus" ? "More \(item.name)" : "Fewer \(item.name)").accessibilityValue("\(qty)").accessibilityIdentifier("item-qty-\(symbol)")
    }

    private var buyButton: some View {
        let owned = ownedNow
        let can = !owned && left >= 0
        return Button {
            let ok = ShopSelection.purchase(item, qty: qty, book: book, character: targetCharacter)
            if ok > 0 {
                AudioHub.shared.play(.unwrap, volume: 0.8)
                UINotificationFeedbackGenerator().notificationOccurred(.success)
                bought += ok; qty = 1
                onBought(boughtMessage(ok))
            } else { AudioHub.shared.play(.notEnough) }
        } label: {
            HStack(spacing: 8) {
                if owned { Text("You Have It").font(SK.font(18, .black)) }
                else if left < 0 { Text("Need \(-left) more JellyCoins").font(SK.font(18, .black)) }
                else {
                    Text(book.owned(item) > 0 && item.isWearable ? "Buy Another for" : "Buy for").font(SK.font(18, .black))
                    JellyCoinIcon(size: 22)
                    Text("\(total)").font(SK.font(18, .black))
                }
            }
            .foregroundStyle(SK.cream).frame(maxWidth: .infinity, minHeight: 56)
            .background(Capsule().fill(can ? SK.ink : SK.muted.opacity(0.55)))
        }
        .buttonStyle(.plain).disabled(!can)
        .accessibilityLabel(owned ? "\(item.name), you have it" : left < 0 ? "Buy \(item.name), need \(-left) more JellyCoins" : "Buy \(book.owned(item) > 0 && item.isWearable ? "another " : item.unique ? "" : "\(qty) ")\(item.name) for \(total) JellyCoins")
        .accessibilityIdentifier("item-buy")
    }

    private var footer: String {
        if item.kind == .room && book.owns(item) { return "Live There from Rooms" }
        if item.kind == .wallFrame && book.owns(item) { return "Hang It from Your Bag or the Album" }
        if item.kind == .trickPage {
            if ownedNow { return "Yours Already" }
            if left < 0 { return "Win a Jelly Race to earn more JellyCoins" }
            return "You'll have \(left) JellyCoins left \u{00B7} \(item.scope == .everyone ? "Every Jelmiko Knows It at Once" : "Ready at Once")"
        }
        if item.isWearable && book.owns(item) { return "You have \(book.owned(item)) \u{00B7} buy another so two Jelmiko can match" }
        if item.unique && book.owns(item) { return "In Your Bag" }
        if left < 0 { return "Win a Jelly Race to earn more JellyCoins" }
        let dest = item.kind == .room ? "Live There from Rooms" : item.kind == .wallFrame ? "Hang It from Your Bag or the Album" : item.isWearable ? "Wear It Now or from Your Bag" : item.decor?.isPlayOnly == true ? "Comes Out in Play" : item.kind == .decor ? (item.decor.map { book.roomUnitsUsed + $0.spec.units > StoreTuning.roomCapacity } == true ? "Goes to your Bag \u{00B7} \(StoreBook.roomFullLine)" : "Place It from Your Bag") : "goes to your Bag"
        return "You'll have \(left) JellyCoins left \u{00B7} \(dest)"
    }

    private var boughtMessage: (Int) -> String { { n in
        let what = n > 1 ? "\(n) \(item.name)" : item.name
        if item.kind == .room { return "\(what) is yours \u{00B7} live there from Rooms" }
        if item.kind == .wallFrame { return "\(what) frame is yours \u{00B7} hang a picture in it" }
        if item.kind == .trickPage { return "\(what) unlocked" }
        if let k = item.decor, !k.isPlayOnly, book.roomUnitsUsed + k.spec.units > StoreTuning.roomCapacity { return "\(what) added to your Bag \u{00B7} \(StoreBook.roomFullLine)" }          // (toyfix-r1: a full room says so at once; the piece is safe in the Bag, nothing is lost)
        return "\(what) added to your Bag"
    } }

    private var conditions: [(ConditionKey, Float)] {
        SK.foodGains(item).map { ($0.key, $0.gain) }
    }
    private var effectSymbol: String {
        if let p = item.perk { return p.symbol }
        if item.kind == .decor { return "chair.lounge.fill" }
        if item.kind == .room { return "house.fill" }
        if item.kind == .wallFrame { return "photo.artframe" }
        if item.kind == .toy { return "wand.and.stars" }
        if item.food != nil { return item.kind == .drink ? "drop.fill" : "fork.knife" }
        if item.id == TrickCatalog.earsID { return "ear.fill" }
        return item.wear.map { $0.slot.symbol } ?? "book.fill"
    }
    private var effectTitle: String {
        if let p = item.perk { return "\(p.title) \u{00B7} \(durationText(p))" }
        if item.isWearable { return "Looks and the Jelly Show" }
        if item.decor?.isPlayOnly == true { return "Comes Out in Play" }
        if item.kind == .decor { return item.roomUnits == 1 ? "Takes 1 Spot" : "Takes \(item.roomUnits) spots" }
        if item.kind == .room { return "A New Room to Live In" }
        if item.kind == .wallFrame { return "A Frame for the Wall" }
        if item.kind == .toy { return "A Toy to Play With" }
        if let c = item.food.flatMap({ Consumables.with(id: $0) }) { return c.kind == .drink ? "Quenches Thirst" : "Fills the Tummy" }
        if item.id == TrickCatalog.earsID { return "Music Ears \u{00B7} \(TrickScope.everyone.tag)" }
        if let t = item.trick, let d = TrickCatalog.def(t) { return "\(d.name) \u{00B7} \(String(repeating: "\u{2605}", count: d.stars)) \u{00B7} \(d.scope.tag)" }
        return "Goodies"
    }
    private var effectBlurb: String {
        if let p = item.perk { return p.blurb }
        if let w = item.wear { return w.isShoe ? "No effect on speed. Shows in the room and the Jelly Race. Counts in the Jelly Show when it matches the theme." : "No effect on anything but looks. Counts in the Jelly Show when it matches the theme. One piece per spot." }
        if item.kind == .room { return "Your Jelmiko move in and the room keeps its own furniture." }
        if item.kind == .wallFrame { return "Frame any photo from your album. You can move it, make it bigger or smaller, pick upright, square or wide, and slide the photo inside the frame." }
        if item.decor?.isPlayOnly == true { return "It is never placed in the room. It stands at the back when you play soccer with the soccer ball in Play." }
        if item.kind == .decor { return "Your room has \(StoreTuning.roomCapacity) spots; \(book.roomUnitsUsed) used. Place it from your Bag, then drag it where you like." }
        if item.kind == .toy { return "Pick it from Play and the Jelmiko join in." }
        if item.food != nil { return item.description }
        if item.id == TrickCatalog.earsID { return "Dancing to your music and hearing claps and whistles. The microphone is on only while Ears is switched on (Sound panel)." }
        if item.kind == .trickPage { return item.scope == .everyone ? "Bought once: every Jelmiko knows it, adopted ones too. Say it in the room, or pick it in the Jelly Show." : "Only the Jelmiko you pick learns it. Say it in the room, or pick it in the Jelly Show." }
        return item.description
    }
    private func durationText(_ p: PerkKind) -> String { p.bathOnly ? "in the bath" : SK.timeLeft(p.duration) }
}


/// The item sheet's picture. A wearable is shown ON the selected Jelly (the fitting room: the game renderer draws him wearing it before you buy);
/// the small corner picture is the piece alone. Everything else shows its normal art.
struct ItemPicture: View {
    let care: GameCare
    let item: StoreItem
    var who: Int
    var size: CGFloat
    /// The picture drawn, and the key it was drawn for: it is shown only while the key still matches (a Jelmiko, piece or outfit change under a retained sheet never keeps the old picture).
    @State private var fitted: UIImage?
    @State private var fittedKey: TryOnKey?
    @State private var tried = false

    init(care: GameCare, item: StoreItem, who: Int, size: CGFloat) {
        self.care = care; self.item = item; self.who = who; self.size = size
        let hit = item.wear.flatMap { l in WearFittingCache.shared.cached(l, who: who, care: care).map { (WearFittingCache.key(l, who: who, care: care), $0) } }
        _fitted = State(initialValue: hit?.1); _fittedKey = State(initialValue: hit?.0)          // a hit is in the first frame
    }

    /// The picture to show for `key`: the one drawn for exactly that key, else none.
    static func shown(_ fitted: UIImage?, drawnFor: TryOnKey?, key: TryOnKey) -> UIImage? { drawnFor == key ? fitted : nil }

    var body: some View {
        if let look = item.wear {
            let key = WearFittingCache.key(look, who: who, care: care)
            let picture = Self.shown(fitted, drawnFor: fittedKey, key: key)
            ZStack(alignment: .bottomTrailing) {
                RoundedRectangle(cornerRadius: size * 0.1, style: .continuous).fill(SK.sky.opacity(0.22))
                if let picture {
                    Image(uiImage: picture).resizable().scaledToFit().clipShape(RoundedRectangle(cornerRadius: size * 0.1, style: .continuous))
                        .accessibilityIdentifier("fitting-image")
                } else if tried {
                    ItemArt(item: item, size: size * 0.8).frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                if picture != nil {
                    // (a shoe's picture: the whole Jelmiko is framed up to the tallest head piece and nothing may sit on a head piece, so the item's little picture is smaller and sits on the floor line, level with the name tag)
                    ItemArt(item: item, size: look.slot == .feet ? max(28, size * 0.22) : size * 0.3).padding(8)
                }
                VStack {
                    if look.slot == .feet { Spacer() }          // (a shoe's picture frames the whole Jelmiko up to the tallest head piece, so the name tag goes on the floor, not over the antennae / ears)
                    HStack {
                        Text("On \(care.jelly(who)?.name ?? "your Jelmiko")").font(SK.font(12, .heavy)).foregroundStyle(SK.ink)
                            .lineLimit(look.slot == .feet ? 1 : nil).minimumScaleFactor(look.slot == .feet ? 0.6 : 1)          // (a shoe's tag stays one line on the floor, so it never rides up over his feet)
                            .padding(.horizontal, 10).padding(.vertical, 4).background(Capsule().fill(SK.cream.opacity(0.92)))
                        Spacer(minLength: 0)
                    }.padding(.trailing, look.slot == .feet ? max(28, size * 0.22) + 4 : 0)          // (a shoe's tag leaves the corner to the little picture)
                    if look.slot != .feet { Spacer() }
                }.padding(8)
            }
            .frame(width: size, height: size)
            .accessibilityIdentifier("fitting-room")
            .task(id: key) {
                let tOpen = CACurrentMediaTime()
                tried = false
                let cache = WearFittingCache.shared
                if let hit = cache.cached(look, who: who, care: care) { fitted = hit; fittedKey = key; return }
                defer { WearPreviewLog.write("preview-ready look=\(look.rawValue) ms=\(Int((CACurrentMediaTime() - tOpen) * 1000)) shown=\(fittedKey == key)") }
                // Draws on the main actor (the renderer's rule), so Buy waits only for the render itself (~25 ms in the simulator); a short settle lets the sheet's slide-up finish first.
                // The stage may not be up yet (a shop opened at launch): ask again every 100 ms, and after 1 s show the item's own art in place of the spinner (the picture still swaps in when it comes).
                let enabled = WearFittingCache.enabled
                try? await Task.sleep(nanoseconds: enabled ? 120_000_000 : 700_000_000)
                for _ in 0..<(enabled ? 120 : 40) {
                    await Task.yield()
                    if Task.isCancelled { return }
                    if let img = cache.render(look, who: who, care: care) { fitted = img; fittedKey = WearFittingCache.key(look, who: who, care: care); return }
                    if enabled, CACurrentMediaTime() - tOpen > 1.0 { tried = true }
                    try? await Task.sleep(nanoseconds: enabled ? 100_000_000 : 300_000_000)
                }
                tried = true
            }
        } else {
            ItemArt(item: item, size: size)
        }
    }
}

/// The Shop's bottom band while it has a line up: clear to the page's cream over 24 pt, then solid down to the screen's bottom edge. Takes no touch of its own beyond hiding what it covers.
private struct ShopLineBand: View {
    var solid: CGFloat
    var body: some View {
        VStack(spacing: 0) {
            LinearGradient(colors: [SK.cream.opacity(0), SK.cream], startPoint: .top, endPoint: .bottom).frame(height: 24)
            SK.cream.frame(height: solid)
        }
        .frame(height: solid + 24, alignment: .bottom)
        .ignoresSafeArea(edges: .bottom)          // (through the home-indicator area, to the screen's bottom edge)
        .transition(.opacity)
    }
}

/// The price pill and the "owned" note of a shop card. The price keeps its own width on one line (a narrow card, a phone on its side, used to wrap "20" into "2" over "0"); the note gives way (it shrinks, never the price).
struct ShopPriceRow: View {
    let price: Int
    let afford: Bool
    let ownedNote: String?
    let sc: CGFloat
    /// Test hook: the price text's size as laid out.
    var probe: ((CGSize) -> Void)? = nil

    var body: some View {
        HStack(spacing: 6) {
            HStack(spacing: 4) {
                JellyCoinIcon(size: 17 * sc).opacity(afford ? 1 : 0.5)
                Text("\(price)").font(SK.font(15 * sc, .black)).foregroundStyle(afford ? SK.ink : SK.muted).lineLimit(1).fixedSize()
                    .onGeometryChange(for: CGSize.self) { $0.size } action: { probe?($0) }
            }
            .padding(.horizontal, 10).frame(minHeight: 44 * sc)
            .background(Capsule().fill(Color.white.opacity(0.85)))
            .layoutPriority(1)
            Spacer(minLength: 0)
            if let note = ownedNote {
                Text(note).font(SK.font(11 * sc, .heavy)).foregroundStyle(SK.muted).lineLimit(1).minimumScaleFactor(0.7)
            }
        }
    }
}


/// One condition gain ("Cool +25") in the detail card's mint chip: the Shop tile (compact) and the item sheet use the same chip and the same 0-100 points as the jars.
struct FoodGainChip: View {
    let key: ConditionKey
    let gain: Float
    var size: CGFloat
    var compact: Bool
    var body: some View {
        Text("\(key.title) +\(SK.points(gain))").font(SK.font(size, .heavy)).lineLimit(1).minimumScaleFactor(compact ? 0.6 : 0.8).foregroundStyle(SK.ink)
            .padding(.horizontal, compact ? size * 0.64 : 10).padding(.vertical, compact ? size * 0.27 : 5)
            .background(Capsule().fill(SK.mint.opacity(0.75)))
            .accessibilityIdentifier("food-chip-\(key.title)")
    }
}
