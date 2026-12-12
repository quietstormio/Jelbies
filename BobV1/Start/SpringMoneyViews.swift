//
//  SpringMoneyViews.swift
//  The money half of the Jelly Spring's look, drawn in the Spring's own style (cream and ink, honey accents, the dark pill with the darker lip).
//  Pure views: AdoptionCenter owns the state and passes the words and the actions in. Prices are always the App Store's text, never typed here.
//

import SwiftUI

/// The pick page's button slot for a special that is for sale: two clear choices side by side, coins and money.
struct SpringChoiceRow: View {
    enum Coin: Equatable {
        case afford(Int)            // enough coins
        case need(price: Int, missing: Int)
        case full(Int)              // home and Camp are full
    }
    let coin: Coin
    let money: SpringStates.Money
    var stacked = false             // large text: one above the other
    var buyCoin: () -> Void
    var buyMoney: () -> Void

    private var coinEnabled: Bool { if case .afford = coin { return true }; return false }
    private var coinPrice: Int { switch coin { case .afford(let p), .full(let p): return p; case .need(let p, _): return p } }
    private var coinCaption: String {
        switch coin {
        case .afford: return "USE COINS"
        case .need(_, let n): return "NEED \(n.coinText) MORE"
        case .full: return "HOME AND CAMP FULL"
        }
    }
    private var moneyCaption: String {
        switch money {
        case .pending: return "WAITING FOR APPROVAL"
        case .full: return "HOME AND CAMP FULL"
        case .unavailable: return "OR BUY"
        default: return "OR BUY"
        }
    }
    private var moneyPrice: String { switch money { case .buy(let p), .pending(let p), .full(let p): return p; default: return "" } }

    var body: some View {
        let layout = stacked ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(HStackLayout(spacing: 12))
        layout {
            pill(id: "adopt-coins", caption: coinCaption, enabled: coinEnabled, fill: SK.ink, lip: Color(hex: 0x2E1E12), text: SK.cream, action: buyCoin) {
                HStack(spacing: 6) { JellyCoinIcon(size: 26); Text(coinPrice.coinText) }
            }
            pill(id: "adopt-money", caption: moneyCaption, enabled: SpringStates.moneyEnabled(money), fill: SK.honeyDeep, lip: Color(hex: 0xC99A1E), text: SK.ink, action: buyMoney) {
                HStack(spacing: 6) {
                    if case .pending = money { Image(systemName: "hourglass").font(.system(size: 17, weight: .black)) }
                    Text(money == .unavailable ? "Not available" : moneyPrice)
                }
            }
        }
        .frame(maxWidth: .infinity)
    }

    private func pill<V: View>(id: String, caption: String, enabled: Bool, fill: Color, lip: Color, text: Color, action: @escaping () -> Void, @ViewBuilder value: () -> V) -> some View {
        Button { AudioHub.shared.uiTap(); action() } label: {
            ZStack(alignment: .top) {
                Capsule().fill(lip).frame(height: 63).offset(y: 5)
                Capsule().fill(fill).frame(height: 63)
                VStack(spacing: 0) {
                    Text(caption).font(SK.font(10.5, .heavy)).tracking(0.8).foregroundStyle(text.opacity(0.78)).lineLimit(1).minimumScaleFactor(0.6)
                    value().font(SK.font(22, .black)).foregroundStyle(text).lineLimit(1).minimumScaleFactor(0.6)
                }
                .padding(.horizontal, 12).frame(height: 63)
            }
            .frame(maxWidth: .infinity).frame(height: 68, alignment: .top)
            .opacity(enabled ? 1 : 0.62)
        }
        .buttonStyle(.plain).disabled(!enabled).accessibilityIdentifier(id)
    }
}

/// A small pill that sits under the Spring's room line: "Rare find", "Yours", or the bundle.
struct SpringTag: View {
    enum Kind: Equatable { case rareFind, yours, bundle(String), bundleOwned, bundleUnavailable }
    let kind: Kind
    /// The canvas scale the chip is drawn at (1 = a phone at design size): the words stay at least 11 pt and the touch area 44 pt on screen.
    var u: CGFloat = 1
    var onBundle: () -> Void = { }

    var body: some View {
        switch kind {
        case .rareFind: chip("sparkles", "Rare find", fill: SK.honey, id: "spring-tag-rare", small: true)
        case .yours: chip("checkmark.seal.fill", "Yours", fill: SK.mint, id: "spring-tag-yours", small: true)
        case .bundle(let price):
            Button { AudioHub.shared.uiTap(); onBundle() } label: {
                ViewThatFits(in: .horizontal) {          // the words never truncate: the full line, then a smaller one (a long price such as "US$12.99"), then just "All 8"
                    chip("gift.fill", "All 8 \u{00B7} \(price)", fill: Color.white, id: "spring-tag-bundle", fixed: 13, tap: true)
                    chip("gift.fill", "All 8 \u{00B7} \(price)", fill: Color.white, id: "spring-tag-bundle", fixed: 11, tap: true)
                    chip("gift.fill", "All 8", fill: Color.white, id: "spring-tag-bundle", fixed: 13, tap: true)
                }
            }
                .buttonStyle(.plain).accessibilityLabel("All 8 specials, \(price)").accessibilityHint("Opens the bundle")
        case .bundleUnavailable:          // products did not load: the chip still opens the sheet, which says "Not available right now" (and has Restore)
            Button { AudioHub.shared.uiTap(); onBundle() } label: { chip("gift.fill", "All 8", fill: Color.white.opacity(0.7), id: "spring-tag-bundle", fixed: 13, tap: true) }          // (no price: just "All 8"; the sheet says "Not available right now")
                .buttonStyle(.plain).accessibilityLabel("All 8 specials, not available right now").accessibilityHint("Opens the bundle")
        case .bundleOwned:
            Button { AudioHub.shared.uiTap(); onBundle() } label: { chip("gift.fill", "Restore", fill: Color.white, id: "spring-tag-restore", tap: true) }
                .buttonStyle(.plain).accessibilityLabel("Restore purchases")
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

/// The bundle sheet: "All 8 specials" with its price, which ones are already yours, and Restore Purchases.
struct SpringBundleSheet: View {
    let store: SpringStore
    let home: Int, camp: Int
    var buy: () -> Void
    var close: () -> Void
    /// The height the sheet needs to show everything with no empty band (the caller may use it as the sheet's one detent); 0 until measured.
    var fitted: Binding<CGFloat> = .constant(0)
    @State private var bodyH: CGFloat = 0
    @State private var footH: CGFloat = 0
    @State private var pinned = false          // small phones: the footer is pinned only when the content is taller than the sheet; otherwise it follows the eight directly (no empty band)
    @State private var restoring = false
    @Environment(\.verticalSizeClass) private var vsc
    /// The smallest phones (SE, a phone on its side): the sheet is short, so the buy button, Restore purchases and Done stay pinned and whole and the eight scroll above them.
    private var pinFooter: Bool { !PadLayout.isPad && UIScreen.main.bounds.height < 760 }
    /// iPad: the sheet is a page card, so its words, dots and button grow with it (1.5). An iPhone on its side grows with the sheet's own height instead: 1 at 375 pt (the smallest phone), up to 1.2.
    private func zoom(_ height: CGFloat) -> CGFloat { PadLayout.isPad ? 1.5 : (vsc == .compact && pinFooter ? min(1.2, max(1, height / 375)) : 1) }
    @State private var gate = false          // the grown-up gate (only when ParentGate.required) lives HERE: a cover cannot present from the screen underneath while this sheet is up

    var body: some View {
        let state = SpringStates.bundle(price: store.bundlePrice, ownedCount: store.ownedCount, total: SpringProducts.bundleSpecies.count, pending: store.isBundlePending, home: home, camp: camp)
        GeometryReader { geo in let pz = zoom(geo.size.height); ScrollView {          // (centred in the sheet when it is taller than its content: the iPad page card)
            VStack(spacing: (pinFooter ? 10 : 16) * pz + (PadLayout.isPad ? 0 : (pz - 1) * 200)) {          // (a taller phone on its side: the extra height goes into even gaps between the title, the words and the eight)
                Text("All 8 specials").font(SK.font(26 * pz, .black)).foregroundStyle(SK.ink).accessibilityAddTraits(.isHeader)
                Text("Adopt any of them free, for good. Or keep saving coins: every special stays on sale for JellyCoins.")
                    .font(SK.font(15 * pz, .medium)).foregroundStyle(SK.ink.opacity(0.75)).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                let avail = min(geo.size.width - 44, (vsc == .compact && pinFooter ? 760 : 520) * pz)          // (the width the eight get: the sheet minus its 22 pt sides, capped as the content is)
                let oneRow = avail >= 8 * 62 * pz + 7 * 4          // all eight fit in one row at the normal disc and label size; else two rows of four, never 5 + 3, 6 + 2 or 7 + 1
                let cols = Array(repeating: GridItem(.flexible(), spacing: oneRow ? 4 : 10 * pz, alignment: .top), count: oneRow ? 8 : 4)
                LazyVGrid(columns: cols, spacing: 12 * pz) {
                    ForEach(SpringProducts.bundleSpecies, id: \.self) { s in
                        let info = SpeciesInfo.of(s), has = store.owns(s), pd = PadLayout.isPad ? pz : 1 + (pz - 1) * 3          // (the dots grow a little faster than the words: the names must stay whole in their eighth of the row)
                        VStack(spacing: 4) {
                            ZStack(alignment: .bottomTrailing) {
                                Circle().fill(info.look.dot).frame(width: 34 * pd, height: 34 * pd).overlay(Circle().strokeBorder(Color.white, lineWidth: 3))
                                if has { Image(systemName: "checkmark.circle.fill").font(.system(size: 16 * pd)).foregroundStyle(SK.ink, SK.mint).background(Circle().fill(.white)).offset(x: 4, y: 4) }
                            }
                            Text(info.name).font(SK.font(12.5 * pz, .bold)).foregroundStyle(SK.ink).lineLimit(pinFooter ? 2 : 1).minimumScaleFactor(pinFooter ? 0.9 : 0.7).multilineTextAlignment(.center)
                        }
                        .accessibilityElement(children: .combine).accessibilityLabel("\(info.name)\(has ? ", yours" : "")")
                    }
                }
                if !pinFooter || !pinned { footer(state, pz).background(GeometryReader { g in Color.clear.onAppear { footH = g.size.height }.onChange(of: g.size.height) { _, h in footH = h } }) }          // iPad and tall phones: the footer scrolls with the page; a small phone's too while everything fits
            }
            .padding(.horizontal, 22).padding(.top, (pinFooter ? 20 : 24) * (PadLayout.isPad ? 1 : pz)).padding(.bottom, pinFooter ? 8 : 16)
            .background(GeometryReader { g in Color.clear.onAppear { bodyH = g.size.height; decide(geo.size.height) }.onChange(of: g.size.height) { _, h in bodyH = h; decide(geo.size.height) } })
            .frame(maxWidth: (vsc == .compact && pinFooter ? 760 : 520) * pz).frame(maxWidth: .infinity).frame(minHeight: geo.size.height, alignment: pinFooter ? .top : .center)          // (small phones: the content starts under the grabber, not centred in a blank sheet)
        }
        .scrollEdgeFadeVertical()
        .safeAreaInset(edge: .bottom, spacing: 0) {          // phone: the buy button, Restore purchases and Done stay pinned and whole; the eight scroll above them
            if pinFooter && pinned { footer(state, pz).padding(.horizontal, 22).padding(.bottom, 8).frame(maxWidth: 760).frame(maxWidth: .infinity).background(SK.cream).background(GeometryReader { g in Color.clear.onAppear { footH = g.size.height }.onChange(of: g.size.height) { _, h in footH = h } }) }
        } }
        .background(SK.cream.ignoresSafeArea())
        .onChange(of: fitTotal) { _, h in fitted.wrappedValue = h }
        .onAppear { fitted.wrappedValue = fitTotal }
        .overlay(alignment: .topTrailing) {
            Button { AudioHub.shared.uiTap(); close() } label: {
                Image(systemName: "xmark").font(.system(size: 15, weight: .black)).foregroundStyle(SK.ink)
                    .frame(width: 36, height: 36).background(Circle().fill(SK.ink.opacity(0.08))).frame(width: 44, height: 44).contentShape(Circle())
            }
            .buttonStyle(.plain).padding(.top, 10).padding(.trailing, 12).accessibilityLabel("Close").accessibilityIdentifier("spring-sheet-close")
        }
        .parentGate(isPresented: $gate) { buy() }
        .modifier(SpringPreviewPaymentCard(store: store))          // REMOVE BEFORE APP STORE (layout preview)
        #if targetEnvironment(simulator)
        .onReceive(NotificationCenter.default.publisher(for: Notification.Name("SpringCaptureTap"))) { n in if n.userInfo?["what"] as? String == "sheetbuy" { gate = true } }          // capture aid (simulator only)
        #endif
        .accessibilityIdentifier("spring-bundle-sheet")
    }

    /// What the sheet needs: the content (footer inside it) or, when pinned, the content plus the pinned footer.
    private var fitTotal: CGFloat { pinned ? bodyH + footH + 8 : bodyH }
    private func decide(_ sheetH: CGFloat) {
        guard pinFooter, sheetH > 0, bodyH > 0 else { return }
        if !pinned, bodyH > sheetH + 0.5 { pinned = true }
        else if pinned, bodyH + footH + 8 + 12 < sheetH { pinned = false }
    }

    @ViewBuilder private func footer(_ state: SpringStates.Bundle, _ pz: CGFloat) -> some View {
        VStack(spacing: (PadLayout.isPad ? 16 : 0) * pz) {
                switch state {
                case .hidden:
                    Label(store.ownsAll ? "All 8 are yours" : "Not available right now", systemImage: store.ownsAll ? "checkmark.seal.fill" : "wifi.slash")
                        .font(SK.font(18 * pz, .black)).foregroundStyle(SK.ink).frame(maxWidth: .infinity, minHeight: (PadLayout.isPad ? 56 : 44) * pz)
                case .buy(let price, let owned):
                    bundleButton(pz, caption: SpringStates.bundleNote(total: SpringProducts.bundleSpecies.count, alreadyOwned: owned).uppercased(), price: price, enabled: true)
                case .pending(let price):
                    bundleButton(pz, caption: "WAITING FOR APPROVAL", price: price, enabled: false)
                case .full(let price):
                    bundleButton(pz, caption: "HOME AND CAMP ARE FULL", price: price, enabled: false)
                }
                if let n = store.notice { Text(n).font(SK.font(14 * pz, .semibold)).foregroundStyle(SK.ink.opacity(0.75)).multilineTextAlignment(.center) }
                if vsc == .compact { HStack(spacing: 28) {          // a phone on its side: Restore purchases and Done share one row (the height is short)
                Button {
                    restoring = true
                    Task { await store.restore(); restoring = false }
                } label: {
                    Text(restoring ? "Restoring\u{2026}" : "Restore purchases").font(SK.font(16 * pz, .bold)).foregroundStyle(SK.ink).underline()
                        .frame(minWidth: 44, minHeight: 44)
                }
                .buttonStyle(.plain).disabled(restoring).accessibilityIdentifier("spring-restore")
                Button("Done") { close() }.font(SK.font(16 * pz, .heavy)).foregroundStyle(SK.ink.opacity(0.6)).frame(minHeight: 44).accessibilityIdentifier("spring-sheet-done")
                } } else {
                Button {
                    restoring = true
                    Task { await store.restore(); restoring = false }
                } label: {
                    Text(restoring ? "Restoring\u{2026}" : "Restore purchases").font(SK.font(16 * pz, .bold)).foregroundStyle(SK.ink).underline()
                        .frame(minWidth: 44, minHeight: 44)
                }
                .buttonStyle(.plain).disabled(restoring).accessibilityIdentifier("spring-restore")
                Button("Done") { close() }.font(SK.font(16 * pz, .heavy)).foregroundStyle(SK.ink.opacity(0.6)).frame(minHeight: 44).accessibilityIdentifier("spring-sheet-done")
                }
        }
    }

    private func bundleButton(_ pz: CGFloat, caption: String, price: String, enabled: Bool) -> some View {
        Button { AudioHub.shared.uiTap(); gate = true } label: {
            VStack(spacing: 0) {
                Text(caption).font(SK.font(10.5 * pz, .heavy)).tracking(0.8).foregroundStyle(SK.ink.opacity(0.75)).lineLimit(1).minimumScaleFactor(0.6)
                HStack(spacing: 6) {
                    if !enabled, store.isBundlePending { Image(systemName: "hourglass").font(.system(size: 17 * pz, weight: .black)) }
                    Text("Buy all 8 \u{00B7} \(price)")
                }
                .font(SK.font(22 * pz, .black)).foregroundStyle(SK.ink).lineLimit(1).minimumScaleFactor(0.6)
            }
            .padding(.horizontal, 14).frame(maxWidth: .infinity, minHeight: 63 * pz)
            .background(Capsule().fill(SK.honeyDeep))
            .background(Capsule().fill(Color(hex: 0xC99A1E)).offset(y: 5))
            .padding(.bottom, 5)
            .opacity(enabled ? 1 : 0.5)
        }
        .buttonStyle(.plain).disabled(!enabled || store.isBusy(SpringProducts.bundleID)).accessibilityIdentifier("spring-bundle-buy")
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

extension View {
    /// The bundle sheet's size: the phone sheet is one detent, exactly as tall as its content (`fitted` is what the sheet measured); the iPad sheet is a form-sized card, not the full page.
    @ViewBuilder func springBundleSheetSizing(fitted: CGFloat, fallback: [PresentationDetent]) -> some View {
        let sized = self.presentationDetents(fitted > 0 ? [.height(fitted)] : Set(fallback)).presentationDragIndicator(.visible)
        if HUDLayout.isPad { sized.presentationSizing(.form) } else { sized }
    }
}
