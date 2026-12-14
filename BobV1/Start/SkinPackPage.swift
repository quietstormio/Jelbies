//
//  SkinPackPage.swift
//  The premium store's "cash Jelly Spring" (the store's bundle card opens it). It works like a Jelly Spring species page, in the store's gold palette: the Spring's five tab pills, one dot per Jelmiko of the
//  open tab, one Jelmiko on the pedestal (live 3D, nothing worn, drag to spin), arrows / swipe, the name, the tagline and the About card (SpeciesInfo), and a pinned bar: the gold "<Name> . price" button
//  for THAT Jelmiko (the existing one-species product), "Costs real money", Restore purchases, the always-on grown-up gate. The eight bundle members also carry a small gold-outline "All 8" button.
//  Only the 1.0 lineup (SpringLineup.onSale) is here. Only one live stage runs: the store's own hero stage is not on screen under it.
//  Layouts (all drawn in a design space that an iPad scales up, `k`): upright = header, tabs, dots, stage, About card, pinned bar; phone / iPad sideways = the stage on the left, the words and the bar on the right.
//

import SwiftUI

struct SkinPackPage: View {
    static let route = "skins"
    let size: CGSize
    let inset: UIEdgeInsets
    let home: [Int]
    var back: () -> Void
    private let store = SpringStore.shared
    @State private var index = 0          // into SpringLineup.onSale
    @State private var gateTarget: Target = .species
    private enum Target { case species, bundle, fullGame }
    @State private var ready = false
    @State private var camera = PickerCamera()
    @State private var lastDrag: CGSize = .zero
    @State private var gate = false
    @State private var restoring = false

    /// The stage block is the Spring's 440 x 470 drawing cropped to the rows that hold a Jelmiko and his pedestal: from `cropTop` for `cropH` (the tallest head, Teddy's ears, stands at 133 on it).
    static let cropTop: CGFloat = 122, cropH: CGFloat = 318

    private var species: Int { SpringLineup.onSale[index] }
    private var tab: SpringTab { SpeciesInfo.springTab(of: species) }
    private var tabSpecies: [Int] { SpringLineup.species(in: tab) }
    private var info: SpeciesInfo { SpeciesInfo.of(species) }
    private var look: SpeciesLook { info.look }

    /// What the gold button shows for the open Jelmiko: "Loading" until a product request has finished, "Not available right now" only after one finished with no price for him.
    private var buyState: PremiumCardState.Bar {
        PremiumCardState.bar(owned: store.owns(species), pending: store.isPending(species), price: store.price(for: species), settled: store.productsSettled)
    }
    /// The bundle's small button: only the eight members' pages, while not every one is yours and the bundle has a price.
    private var bundleOffer: String? {
        guard !locked, SpringProducts.bundleSpecies.contains(species), !store.ownsAll, store.moneyAvailable else { return nil }
        return store.bundlePrice
    }
    /// The Full Game is not owned: a $ Jelmiko adds a Jelmiko, so its bar and the bundle ask for the Full Game first (the free game keeps ONE Jelmiko; clothing packs are not affected).
    private var locked: Bool { !store.hasFullGame }
    private func buyNow() {
        let t = gateTarget, sp = species
        Task {
            if t == .fullGame { if await store.buyFullGame() == .success { AudioHub.shared.play(.sparkle, volume: 0.7) }; return }
            let outcome = t == .bundle ? await store.buyBundle() : await store.buy(species: sp)
            if outcome == .success { AudioHub.shared.play(.sparkle, volume: 0.7) }
        }
    }
    private static let tabRowH: CGFloat = 44
    private static func barH(bottom: CGFloat) -> CGFloat { 12 + 56 + 4 + 18 + 4 + 44 + bottom }          // the same for every page: the stage never changes size

    var body: some View {
        let land = size.width > size.height
        // an iPad draws the page in a smaller design space and scales it up (never under the store's own 1.35)
        let k: CGFloat = PadLayout.isPad ? max(1.35, land ? min(size.width / 760, size.height / 430) : min(size.width / 440, size.height / 900)) : 1
        let W = size.width / k, H = size.height / k
        let ins = UIEdgeInsets(top: inset.top / k, left: inset.left / k, bottom: inset.bottom / k, right: inset.right / k)
        Group { if land { landscape(W: W, H: H, ins: ins, k: k) } else { portrait(W: W, H: H, ins: ins, k: k) } }
            .frame(width: W, height: H, alignment: .topLeading)
            .scaleEffect(k, anchor: .topLeading)
            .frame(width: size.width, height: size.height, alignment: .topLeading)
            .onAppear { JellyVariants.clearPreviews(); camera.setSpecies(species); camera.engage(); wingTurn() }
            .onDisappear { JellyVariants.clearPreviews() }          // (the store's own camera is taken back by its route change)
            .parentGate(isPresented: $gate, always: true) { buyNow() }
            .accessibilityIdentifier("skin-pack-page")
            .task { if store.products.isEmpty { await store.loadProducts() } }          // (offline at launch: try again when the page opens; a second request at once waits for the first)
    }

    // MARK: upright

    private func portrait(W: CGFloat, H: CGFloat, ins: UIEdgeInsets, k: CGFloat) -> some View {
        let bottom = max(ins.bottom, 12)
        let barH = Self.barH(bottom: bottom)
        let above = ins.top + 4 + 71 + Self.tabRowH + 4 + 52 + 4          // (status bar, the header, the tabs, the dots, the stage's top)
        let cardEst: CGFloat = W >= 520 ? 150 : 160          // (a wide iPad page sets the sentence on one line)
        let full = (H - above - 12 - cardEst - 12 - barH) / Self.cropH          // the stage's scale when the whole About card fits too
        let s = full >= 0.9 ? min(1.3, full) : max(0.55, min(1.1, (H - above - barH - 72) / Self.cropH))          // a short phone: the card sits under the fold, its first line shows above the bar
        return ZStack(alignment: .topLeading) {
            VStack(spacing: 0) {
                GeometryReader { geo in
                    ScrollView {
                        VStack(spacing: 0) {
                            VStack(spacing: 0) { header(size: 34); tabStrip(width: min(W, 640) - (W >= 400 ? 32 : 24)).padding(.top, 4); dots(width: W - 16) }.swipeStep(step)
                            Spacer(minLength: 0)
                            stageBlock(s: s, width: W, k: k).padding(.top, 4)
                            Spacer(minLength: 0)
                            card(compact: false).padding(.top, 12).padding(.horizontal, 16).swipeStep(step)
                            Spacer(minLength: 0)
                        }
                        .padding(.top, ins.top + 4).padding(.bottom, 12)
                        .frame(maxWidth: 640).frame(maxWidth: .infinity)
                        .frame(minHeight: geo.size.height)          // (spare height on a big screen is shared between the gaps, never one empty band above the bar)
                    }
                    .scrollBounceBehavior(.basedOnSize)
                }
                bar(bottom: bottom, compact: false)
            }
            backButton.padding(.leading, 16).padding(.top, ins.top + 4)
        }
    }

    // MARK: sideways (the stage on the left half, the words and the bar on the right)

    private func landscape(W: CGFloat, H: CGFloat, ins: UIEdgeInsets, k: CGFloat) -> some View {
        let left = max(ins.left, 0), right = max(ins.right, 0)
        let usable = W - left - right
        let paneL = usable * (PadLayout.isPad ? 0.55 : 0.5), paneR = usable - paneL
        let vPad: CGFloat = 8
        let s = max(0.45, min(1.3, paneL / 440, (H - ins.top - max(ins.bottom, 0) - 2 * vPad) / Self.cropH))
        let roomy = H > 520
        let bottom = max(ins.bottom, 0) + vPad
        return ZStack(alignment: .topLeading) {
            HStack(spacing: 0) {
                stageBlock(s: s, width: paneL, k: k).frame(width: paneL, height: H - ins.top - bottom, alignment: .center)
                VStack(spacing: roomy ? (PadLayout.isPad ? 0 : 14) : 6) {          // (the column sits centred; spare height goes above and below it. This page is drawn in a space scaled by k, so on an iPad the pills' and dots' own touch padding already makes each gap about 28 pt on screen: no extra spacing)
                    header(size: roomy ? (PadLayout.isPad ? 42 : 34) : 28)
                    if roomy, PadLayout.isPad { Spacer(minLength: 0) }          // (iPad sideways: the spare height is shared between the blocks, so the column runs from the top margin to the bottom one)
                    tabStrip(width: paneR - 32)
                    if roomy, PadLayout.isPad { Spacer(minLength: 0) }
                    dots(width: paneR - 24)
                    if roomy, PadLayout.isPad { Spacer(minLength: 0) }
                    if roomy {
                        card(compact: true).fixedSize(horizontal: false, vertical: true).padding(.horizontal, 16).padding(.top, PadLayout.isPad ? 4 : 0).padding(.bottom, PadLayout.isPad ? 8 : 0)          // (a tall screen always has the room: the whole card, never a clipped edge)
                    } else {
                        ViewThatFits(in: .vertical) {          // (the card at its own height when it fits; a short phone scrolls it between the dots and the buy button)
                            card(compact: true).fixedSize(horizontal: false, vertical: true).padding(.horizontal, 16)
                            ScrollView { card(compact: true).padding(.horizontal, 16) }.scrollBounceBehavior(.basedOnSize)
                        }
                    }
                    if roomy, PadLayout.isPad { Spacer(minLength: 0) }
                    bar(bottom: 0, compact: true)
                }
                .padding(.vertical, 8)
                .frame(width: paneR).frame(maxHeight: .infinity)
                .swipeStep(step)
            }
            .padding(.leading, left).padding(.top, ins.top).padding(.bottom, bottom - 0)
            backButton.padding(.leading, left + 8).padding(.top, ins.top + 4)
        }
    }

    // MARK: pieces

    private var backButton: some View {
        Button { AudioHub.shared.uiTap(); back() } label: {
            Image(systemName: "chevron.left").font(.system(size: 17, weight: .heavy)).foregroundStyle(Lux.cream)
                .frame(width: 44, height: 44).background(Circle().fill(Color.white.opacity(0.1))).overlay(Circle().strokeBorder(Lux.gold.opacity(0.5), lineWidth: 1))
        }
        .buttonStyle(.plain).accessibilityLabel("Back to all packs").accessibilityIdentifier("premium-close")
    }

    private func header(size fs: CGFloat) -> some View {
        VStack(spacing: 2) {
            Text(info.name).font(Lux.font(fs, .black)).foregroundStyle(Lux.cream).lineLimit(1).minimumScaleFactor(0.6).padding(.horizontal, 60)
                .frame(height: fs + (fs < 30 ? 4 : 14)).accessibilityAddTraits(.isHeader).accessibilityIdentifier("skin-pack-name")
            Text(info.epithet).font(Lux.font(17, .bold)).foregroundStyle(Lux.gold).lineLimit(1)
        }
    }

    private func tabStrip(width: CGFloat) -> some View {
        let fs: CGFloat = max(10.5, min(13, ((width - 16) / 5 - 16) / 4.3))          // (one size for all five pills, from the strip's width; 8 pt of padding either side of the words even on the 375 pt phone)
        let padH: CGFloat = width >= 330 ? 8 : 5
        return HStack(spacing: 4) {
            ForEach(SpringLineup.tabs, id: \.rawValue) { t in
                let on = t == tab
                Button { if let f = SpringLineup.species(in: t).first, let i = SpringLineup.onSale.firstIndex(of: f) { go(i) } } label: {
                    Text(t.title).font(Lux.font(fs, .heavy)).foregroundStyle(on ? Lux.ink : Lux.cream).lineLimit(1).minimumScaleFactor(0.9).padding(.horizontal, padH)
                        .frame(maxWidth: .infinity, minHeight: 34)
                        .background(Capsule().fill(on ? AnyShapeStyle(Lux.goldGradient) : AnyShapeStyle(Color.white.opacity(0.1))))
                        .overlay(Capsule().strokeBorder(on ? Color.clear : Lux.gold.opacity(0.45), lineWidth: 1))
                        .frame(minHeight: Self.tabRowH).contentShape(Rectangle())
                }
                .buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : []).accessibilityIdentifier("skin-tab-\(t.title.lowercased())")
            }
        }
        .frame(width: width, height: Self.tabRowH)
    }

    private func dots(width: CGFloat) -> some View {
        let list = tabSpecies
        let cw = min(56, max(34, width / CGFloat(max(list.count, 1))))
        return HStack(spacing: 0) {
            ForEach(Array(list.enumerated()), id: \.offset) { _, sp in
                let on = sp == species
                Button { if let i = SpringLineup.onSale.firstIndex(of: sp) { go(i) } } label: {
                    Circle().fill(SpeciesInfo.of(sp).look.dot).frame(width: on ? 24 : 18, height: on ? 24 : 18)
                        .overlay(Circle().strokeBorder(on ? Lux.cream : Lux.cream.opacity(0.35), lineWidth: on ? 2.5 : 1))
                        .frame(width: cw, height: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain).accessibilityLabel(SpeciesInfo.of(sp).name).accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .frame(height: 44)
    }

    // MARK: stage

    private var orbit: some Gesture {
        DragGesture(minimumDistance: 3).onChanged { v in
            let dx = v.translation.width - lastDrag.width, dy = v.translation.height - lastDrag.height
            lastDrag = v.translation
            camera.drag(dx: Float(dx), dy: Float(dy))
        }.onEnded { _ in lastDrag = .zero; camera.endDrag() }
    }

    private func arrow(_ symbol: String, label: String, _ d: Int) -> some View {
        Button { step(d) } label: {
            Image(systemName: symbol).font(.system(size: 18, weight: .heavy)).foregroundStyle(Lux.cream)
                .frame(width: 44, height: 44).background(Circle().fill(Color.white.opacity(0.12))).overlay(Circle().strokeBorder(Lux.gold.opacity(0.5), lineWidth: 1))
        }
        .buttonStyle(.plain).accessibilityLabel(label)
    }

    /// The Spring's pedestal and live stage drawn at scale `s` in a box `width` wide; the 3D view is made `sharp` times bigger and drawn back down so a scaled-up stage keeps real pixels.
    private func stageBlock(s: CGFloat, width: CGFloat, k: CGFloat) -> some View {
        let sharp = min(2.5, max(1, k * s))
        return ZStack(alignment: .topLeading) {
            PickerPedestal(look: look).offset(x: PickerPedestal.stageCentreX - PickerPedestal.width / 2, y: PickerPedestal.stageTop)
            ShowcaseStage(roster: [JellyRoster.previewID(species)], focusFirst: true, fullScreen: false, cutout: true, onReady: { m in m.care.previewFaceCamera(); ready = true }, plantedWave: AdoptionCenter.springPlantedWave)
                .id(species).frame(width: 420 * sharp, height: 420 * sharp).scaleEffect(1 / sharp, anchor: .topLeading).frame(width: 420, height: 420, alignment: .topLeading)
                .offset(x: 10, y: 46)
                .opacity(ready ? 1 : 0).animation(.easeInOut(duration: 0.3), value: ready)
                .allowsHitTesting(false)
            Rectangle().fill(Color.clear).contentShape(Rectangle()).frame(width: 300, height: 260).gesture(orbit).offset(x: 70, y: 215)
        }
        .frame(width: 440, height: 470, alignment: .topLeading)
        .scaleEffect(s, anchor: .top)
        .offset(y: -Self.cropTop * s)
        .frame(width: width, height: Self.cropH * s, alignment: .top)
        .overlay(alignment: .topLeading) {
            HStack { arrow("chevron.left", label: "Previous Jelmiko", -1); Spacer(); arrow("chevron.right", label: "Next Jelmiko", 1) }
                .padding(.horizontal, 14).offset(y: (247 - Self.cropTop) * s)
        }
    }

    private func step(_ d: Int) { go((index + d + SpringLineup.onSale.count) % SpringLineup.onSale.count) }
    private func go(_ i: Int) {
        guard i != index else { return }
        AudioHub.shared.uiTap()
        ready = false
        JellyVariants.clearPreviews()
        index = i
        camera.setSpecies(species); camera.engage(); wingTurn()
    }
    /// A winged kind (Taro, Pearl) starts turned a little further than the Spring's near-front rest view, so both wings read; dragging still turns it freely.
    private func wingTurn() { if JellyRoster.feature(species) == .wings { PhotoCam.yaw = Self.wingYaw } }
    static var wingYaw: Float {
        #if targetEnvironment(simulator)
        if UserDefaults.standard.object(forKey: "SkinWingYaw") != nil { return UserDefaults.standard.float(forKey: "SkinWingYaw") }          // capture aid: try other angles
        #endif
        return 0.55
    }

    // MARK: the About card (the Spring's sentence and its three tiles, on the store's dark glass)

    private func card(compact: Bool) -> some View {
        VStack(alignment: .leading, spacing: compact ? 8 : 12) {
            Text(info.about).font(Lux.font(compact ? 14 : 15, .medium)).foregroundStyle(Lux.cream).lineSpacing(compact ? 2 : 3).fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                tile("Best at", dot: SpeciesInfo.jarNames.firstIndex(of: info.bestAt).map { AdoptionCenter.jarColor($0) }, value: info.bestAt, compact: compact)
                tile("Signature", dot: nil, value: info.signature, compact: compact)
                tile("Loves", dot: nil, value: info.loves, compact: compact)
            }
        }
        .padding(compact ? 12 : 14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(Color.white.opacity(0.08)))
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(Lux.gold.opacity(0.35), lineWidth: 1))
        .id(species)
        .accessibilityIdentifier("skin-pack-card")
    }

    private func tile(_ title: String, dot: Color?, value: String, compact: Bool) -> some View {
        VStack(alignment: .leading, spacing: compact ? 1 : 6) {
            Text(title).font(Lux.font(12.5, .bold)).foregroundStyle(Lux.cream.opacity(0.78)).lineLimit(1)
            HStack(alignment: .top, spacing: 6) {
                if let dot { Circle().fill(dot).frame(width: compact ? 11 : 13, height: compact ? 11 : 13).padding(.top, 4) }
                Text(value).font(Lux.font(compact ? 14 : 16, .black)).foregroundStyle(Lux.cream).lineLimit(compact && PadLayout.isPad ? 1 : 2).minimumScaleFactor(compact && PadLayout.isPad ? 0.7 : 0.8).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 10).padding(.vertical, compact ? 5 : 9)
        .frame(maxWidth: .infinity, minHeight: compact ? 52 : 78, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.white.opacity(0.07)))
        .accessibilityElement(children: .combine)
    }

    // MARK: the pinned bar (the bundle sheet's states and words, on the store's gold button)

    private func restoreButton() -> some View {
        Button {
            restoring = true
            Task { _ = await store.restore(); restoring = false }
        } label: {
            Text(restoring ? "Restoring\u{2026}" : "Restore purchases").font(Lux.font(15, .bold)).foregroundStyle(Lux.cream.opacity(0.85)).underline().lineLimit(1).minimumScaleFactor(0.75).frame(minWidth: 44, minHeight: 44)
        }
        .buttonStyle(.plain).disabled(restoring).accessibilityIdentifier("spring-restore")
    }

    private var showsCosts: Bool { PremiumCardState.barShowsCosts(buyState) && !(locked && Self.isBuy(buyState)) }
    private static func isBuy(_ s: PremiumCardState.Bar) -> Bool { if case .buy = s { return true }; return false }          // (the Full Game button carries its price only: the premium store has the "Costs real money" line)

    private func bundleButton(_ price: String) -> some View {
        Button { AudioHub.shared.uiTap(); gateTarget = .bundle; gate = true } label: {
            Text("All 8 \u{00B7} \(price)").font(Lux.font(15, .heavy)).foregroundStyle(Lux.gold).lineLimit(1).minimumScaleFactor(0.7).padding(.horizontal, 10)
                .frame(maxWidth: .infinity, minHeight: 44)
                .overlay(Capsule().strokeBorder(Lux.gold, lineWidth: 1.5))
                .opacity(store.isBundlePending ? 0.5 : 1).contentShape(Capsule())
        }
        .buttonStyle(.plain).disabled(store.isBundlePending || store.isBusy(SpringProducts.bundleID))
        .accessibilityLabel("All 8 specials, \(price)").accessibilityIdentifier("skin-pack-bundle")
    }

    private func bar(bottom: CGFloat, compact: Bool) -> some View {
        VStack(spacing: compact ? 6 : 4) {
            let words = Text(PremiumCardState.barText(buyState, name: info.name))
            switch buyState {
            case .buy where locked: unlockButton(compact: compact)
            case .buy: buyButton(words, enabled: PremiumCardState.barEnabled(buyState), compact: compact, symbol: nil)
            case .pending: buyButton(words, enabled: false, compact: compact, symbol: "hourglass")
            case .yours: buyButton(words, enabled: false, compact: compact, symbol: "checkmark.seal.fill", flat: true)
            case .loading where locked, .unavailable where locked: unlockButton(compact: compact)          // (a locked page never ends in a disabled button: no price opens the premium store)
            case .loading: buyButton(words, enabled: false, compact: compact, symbol: nil, flat: true)
            case .unavailable: buyButton(words, enabled: false, compact: compact, symbol: "wifi.slash", flat: true)
            }
            if let b = bundleOffer {          // a bundle member: the costs line, then "All 8" and Restore on one row
                costsLine.opacity(showsCosts ? 1 : 0)
                HStack(spacing: 12) { bundleButton(b); restoreButton().frame(width: 150) }
            } else if showsCosts {          // every other page: one row, the costs line on the left and Restore on the right (the bar is one row shorter; the Jelmiko keeps its size)
                HStack(spacing: 12) { costsLine; Spacer(minLength: 8); restoreButton() }.padding(.horizontal, 6)
            } else {
                restoreButton()
            }
            ForEach(store.notice.map { [$0] } ?? [], id: \.self) { n in Text(n).font(Lux.font(14, .semibold)).foregroundStyle(Lux.cream.opacity(0.85)).multilineTextAlignment(.center) }
        }
        .padding(.top, compact ? 4 : 12).padding(.horizontal, 16).padding(.bottom, bottom)
        .frame(maxWidth: .infinity, minHeight: compact ? 0 : Self.barH(bottom: bottom), alignment: .center)          // (the same height on every page: the pages with one row less centre their two lines evenly)
        .background { if !compact { Lux.midnight.overlay(alignment: .top) { Rectangle().fill(Lux.gold.opacity(0.3)).frame(height: 1) } } }
        .accessibilityElement(children: .contain).accessibilityIdentifier("skin-pack-bar")
    }

    private var costsLine: some View {
        HStack(spacing: 6) {
            Image(systemName: "creditcard").font(.system(size: 13, weight: .bold)).foregroundStyle(Lux.gold)
            Text("Costs real money").font(Lux.font(13, .bold)).foregroundStyle(Lux.cream).lineLimit(1).minimumScaleFactor(0.8)
        }
        .frame(height: 18)
    }

    /// "Unlock Full Game · $3.99" on the same gold bar (the App Store's own price text; "Costs real money" sits under it like on every bar here).
    private func unlockButton(compact: Bool) -> some View {
        let price = store.fullGamePrice
        let act = FullGameCTA.action(hasPrice: price != nil, pending: store.isFullGamePending, busy: store.isFullGameBusy)
        return Button {
            AudioHub.shared.uiTap()
            switch act {
            case .openStore: back()          // (this page lives inside the premium store: its front page opens with the Full Game card at the top, which asks the App Store again)
            case .buy: gateTarget = .fullGame; gate = true
            case .wait: break
            }
        } label: {
            Text(FullGameCTA.label(price: price, pending: store.isFullGamePending))
                .font(Lux.font(compact ? 20 : 22, .black)).foregroundStyle(Lux.ink).lineLimit(1).minimumScaleFactor(0.6)
                .padding(.horizontal, 14).frame(maxWidth: .infinity, minHeight: compact ? 50 : 56)
                .background(Capsule().fill(Lux.goldGradient)).opacity(act == .wait ? 0.55 : 1)
        }
        .buttonStyle(.plain).disabled(act == .wait).accessibilityIdentifier("skin-pack-unlock")
        .accessibilityLabel(price.map { "Unlock Full Game, \($0)." } ?? FullGameCTA.accessibilityNoPrice)
    }

    private func buyButton(_ label: Text, enabled: Bool, compact: Bool, symbol: String?, flat: Bool = false) -> some View {
        Button { AudioHub.shared.uiTap(); gateTarget = .species; gate = true } label: {
            HStack(spacing: 6) {
                if let symbol { Image(systemName: symbol).font(.system(size: 17, weight: .black)) }
                label
            }
            .font(Lux.font(compact ? 20 : 22, .black)).foregroundStyle(flat ? Lux.cream : Lux.ink).lineLimit(1).minimumScaleFactor(0.6)
            .padding(.horizontal, 14).frame(maxWidth: .infinity, minHeight: compact ? 50 : 56)
            .background(Capsule().fill(flat ? AnyShapeStyle(Color.white.opacity(0.1)) : AnyShapeStyle(Lux.goldGradient)))
            .overlay(Capsule().strokeBorder(flat ? Color.white.opacity(0.18) : Color.clear, lineWidth: 1))
            .opacity(enabled || flat ? 1 : 0.55)
        }
        .buttonStyle(.plain).disabled(!enabled || store.isBusy(SpringProducts.productID(for: species))).accessibilityIdentifier(flat ? "skin-pack-state" : "skin-pack-buy")
    }
}

private extension View {
    /// A clear sideways swipe (not a spin of the Jelmiko: the stage is outside the views that carry this) steps to the next / previous special.
    func swipeStep(_ step: @escaping (Int) -> Void) -> some View {
        simultaneousGesture(DragGesture(minimumDistance: 30).onEnded { v in
            if abs(v.translation.width) > abs(v.translation.height) * 1.5, abs(v.translation.width) > 50 { step(v.translation.width < 0 ? 1 : -1) }
        })
    }
}
