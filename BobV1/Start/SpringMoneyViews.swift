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
                    Text(moneyPrice)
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
    enum Kind: Equatable { case rareFind, yours, bundle(String), bundleOwned }
    let kind: Kind
    var onBundle: () -> Void = { }

    var body: some View {
        switch kind {
        case .rareFind: chip("sparkles", "Rare find", fill: SK.honey, id: "spring-tag-rare")
        case .yours: chip("checkmark.seal.fill", "Yours", fill: SK.mint, id: "spring-tag-yours")
        case .bundle(let price):
            Button { AudioHub.shared.uiTap(); onBundle() } label: { chip("gift.fill", "All 8 \u{00B7} \(price)", fill: Color.white, id: "spring-tag-bundle") }
                .buttonStyle(.plain).accessibilityLabel("All 8 specials, \(price)").accessibilityHint("Opens the bundle")
        case .bundleOwned:
            Button { AudioHub.shared.uiTap(); onBundle() } label: { chip("gift.fill", "Restore", fill: Color.white, id: "spring-tag-restore") }
                .buttonStyle(.plain).accessibilityLabel("Restore purchases")
        }
    }

    private func chip(_ symbol: String, _ text: String, fill: Color, id: String) -> some View {
        HStack(spacing: 5) {
            Image(systemName: symbol).font(.system(size: 12, weight: .bold))
            Text(text).lineLimit(1).minimumScaleFactor(0.8)
        }
        .font(SK.font(13, .heavy)).foregroundStyle(SK.ink)
        .padding(.horizontal, 12).frame(minHeight: 28)
        .background(Capsule().fill(fill).shadow(color: SK.ink.opacity(0.12), radius: 3, y: 1))
        .accessibilityIdentifier(id)
    }
}

/// The bundle sheet: "All 8 specials" with its price, which ones are already yours, and Restore Purchases.
struct SpringBundleSheet: View {
    let store: SpringStore
    let home: Int, camp: Int
    var buy: () -> Void
    var close: () -> Void
    @State private var restoring = false
    @State private var gate = false          // the grown-up gate (only when ParentGate.required) lives HERE: a cover cannot present from the screen underneath while this sheet is up

    var body: some View {
        let state = SpringStates.bundle(price: store.bundlePrice, ownedCount: store.ownedCount, total: SpringProducts.species.count, pending: store.isBundlePending, home: home, camp: camp)
        ScrollView {
            VStack(spacing: 16) {
                Text("All 8 specials").font(SK.font(26, .black)).foregroundStyle(SK.ink).accessibilityAddTraits(.isHeader)
                Text("Adopt any of them free, for good. Or keep saving coins: every special stays on sale for JellyCoins.")
                    .font(SK.font(15, .medium)).foregroundStyle(SK.ink.opacity(0.75)).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                let cols = [GridItem(.adaptive(minimum: 62), spacing: 10)]
                LazyVGrid(columns: cols, spacing: 12) {
                    ForEach(SpringProducts.species, id: \.self) { s in
                        let info = SpeciesInfo.of(s), has = store.owns(s)
                        VStack(spacing: 4) {
                            ZStack(alignment: .bottomTrailing) {
                                Circle().fill(info.look.dot).frame(width: 34, height: 34).overlay(Circle().strokeBorder(Color.white, lineWidth: 3))
                                if has { Image(systemName: "checkmark.circle.fill").font(.system(size: 16)).foregroundStyle(SK.ink, SK.mint).background(Circle().fill(.white)).offset(x: 4, y: 4) }
                            }
                            Text(info.name).font(SK.font(12.5, .bold)).foregroundStyle(SK.ink).lineLimit(1).minimumScaleFactor(0.7)
                        }
                        .accessibilityElement(children: .combine).accessibilityLabel("\(info.name)\(has ? ", yours" : "")")
                    }
                }
                switch state {
                case .hidden:
                    Label(store.ownsAll ? "All 8 are yours" : "Not available right now", systemImage: store.ownsAll ? "checkmark.seal.fill" : "wifi.slash")
                        .font(SK.font(18, .black)).foregroundStyle(SK.ink).frame(maxWidth: .infinity, minHeight: 56)
                case .buy(let price, let owned):
                    bundleButton(caption: SpringStates.bundleNote(total: SpringProducts.species.count, alreadyOwned: owned).uppercased(), price: price, enabled: true)
                case .pending(let price):
                    bundleButton(caption: "WAITING FOR APPROVAL", price: price, enabled: false)
                case .full(let price):
                    bundleButton(caption: "HOME AND CAMP ARE FULL", price: price, enabled: false)
                }
                if let n = store.notice { Text(n).font(SK.font(14, .semibold)).foregroundStyle(SK.ink.opacity(0.75)).multilineTextAlignment(.center) }
                Button {
                    restoring = true
                    Task { await store.restore(); restoring = false }
                } label: {
                    Text(restoring ? "Restoring\u{2026}" : "Restore purchases").font(SK.font(16, .bold)).foregroundStyle(SK.ink).underline()
                        .frame(minWidth: 44, minHeight: 44)
                }
                .buttonStyle(.plain).disabled(restoring).accessibilityIdentifier("spring-restore")
                Button("Done") { close() }.font(SK.font(16, .heavy)).foregroundStyle(SK.ink.opacity(0.6)).frame(minHeight: 44).accessibilityIdentifier("spring-sheet-done")
            }
            .padding(.horizontal, 22).padding(.top, 24).padding(.bottom, 16).frame(maxWidth: 520).frame(maxWidth: .infinity)
        }
        .background(SK.cream.ignoresSafeArea())
        .overlay(alignment: .topTrailing) {
            Button { AudioHub.shared.uiTap(); close() } label: {
                Image(systemName: "xmark").font(.system(size: 15, weight: .black)).foregroundStyle(SK.ink)
                    .frame(width: 36, height: 36).background(Circle().fill(SK.ink.opacity(0.08))).frame(width: 44, height: 44).contentShape(Circle())
            }
            .buttonStyle(.plain).padding(.top, 10).padding(.trailing, 12).accessibilityLabel("Close").accessibilityIdentifier("spring-sheet-close")
        }
        .parentGate(isPresented: $gate) { buy() }
        .accessibilityIdentifier("spring-bundle-sheet")
    }

    private func bundleButton(caption: String, price: String, enabled: Bool) -> some View {
        Button { AudioHub.shared.uiTap(); gate = true } label: {
            VStack(spacing: 0) {
                Text(caption).font(SK.font(10.5, .heavy)).tracking(0.8).foregroundStyle(SK.ink.opacity(0.75)).lineLimit(1).minimumScaleFactor(0.6)
                HStack(spacing: 6) {
                    if !enabled, store.isBundlePending { Image(systemName: "hourglass").font(.system(size: 17, weight: .black)) }
                    Text("Buy all 8 \u{00B7} \(price)")
                }
                .font(SK.font(22, .black)).foregroundStyle(SK.ink).lineLimit(1).minimumScaleFactor(0.6)
            }
            .padding(.horizontal, 14).frame(maxWidth: .infinity, minHeight: 63)
            .background(Capsule().fill(SK.honeyDeep))
            .background(Capsule().fill(Color(hex: 0xC99A1E)).offset(y: 5))
            .padding(.bottom, 5)
            .opacity(enabled ? 1 : 0.5)
        }
        .buttonStyle(.plain).disabled(!enabled || store.isBusy(SpringProducts.bundleID)).accessibilityIdentifier("spring-bundle-buy")
    }
}
