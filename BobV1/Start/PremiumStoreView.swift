//
//  PremiumStoreView.swift
//  The premium store behind the Spring's glow: a plum / midnight room with warm gold light where the premium packs (Store/Packs.swift) are sold for real money.
//  Front page: the featured pack on a lit pedestal worn by the player's own Jelmiko, one small card per other pack, "Yours" collapsed. A pack's page: try-on, a Clothes / Tricks
//  switch, a play button per trick, and the buy button. Prices come ONLY from StoreKit (`SpringStore.price(for:)`); every buy goes through the grown-up gate (`always: true`).
//  App Store rules kept: "Costs real money" beside the price, Buy and Not now the same size, Restore visible, Ask to Buy shows "Waiting for a grown-up to approve",
//  no timers, no discounts, nothing random, and when the products did not load the card says "Not available right now" with no price and no buy button.
//

import SwiftUI
import UIKit

enum Lux {
    static let plum = Color(hex: 0x2B0F47)
    static let midnight = Color(hex: 0x090720)
    static let gold = Color(hex: 0xF4C85C)
    static let goldDeep = Color(hex: 0xB98427)
    static let cream = Color(hex: 0xFFF6E2)
    static let ink = Color(hex: 0x2A1743)
    static let inkSoft = Color(hex: 0x2A1743).opacity(0.72)
    static func font(_ size: CGFloat, _ weight: Font.Weight = .bold) -> Font { SK.font(size, weight) }
    static func smooth(_ x: Double, _ a: Double, _ b: Double) -> Double { let t = min(max((x - a) / (b - a), 0), 1); return t * t * (3 - 2 * t) }
}

/// Plum to midnight, warm gold light behind the pedestal, a soft vignette and a few gentle sparkles.
struct LuxBackdrop: View {
    var lit: Double = 1
    var reduce = false
    var body: some View {
        ZStack {
            LinearGradient(colors: [Lux.plum, Lux.midnight], startPoint: .top, endPoint: .bottom)
            RadialGradient(colors: [Lux.gold.opacity(0.34 * (0.4 + 0.6 * lit)), Lux.gold.opacity(0.08), .clear], center: UnitPoint(x: 0.5, y: 0.34), startRadius: 8, endRadius: 360)
            RadialGradient(colors: [.clear, .black.opacity(0.55)], center: .center, startRadius: 220, endRadius: 640)
            LuxSparkles(reduce: reduce)
        }
        .ignoresSafeArea()
    }
}

struct LuxSparkles: View {
    var reduce: Bool
    var body: some View {
        TimelineView(.animation(paused: reduce)) { ctx in
            let t = reduce ? 0 : ctx.date.timeIntervalSinceReferenceDate
            Canvas { g, size in
                for i in 0..<26 {
                    let a = Double(i) * 12.9898, b = Double(i) * 78.233
                    let x = (sin(a) * 43758.5453).truncatingRemainder(dividingBy: 1), y = (sin(b) * 24634.6345).truncatingRemainder(dividingBy: 1)
                    let px = abs(x) * size.width, py = abs(y) * size.height
                    let tw = reduce ? 0.6 : 0.5 + 0.5 * sin(t * (0.5 + abs(x) * 0.8) + a)
                    let r = 1.2 + 2.2 * abs(sin(a * 3)) * tw
                    g.fill(Path(ellipseIn: CGRect(x: px - r, y: py - r, width: r * 2, height: r * 2)), with: .color(Lux.gold.opacity(0.18 + 0.55 * tw)))
                }
            }
        }
        .allowsHitTesting(false).accessibilityHidden(true)
    }
}

/// Dresses the player's own Jelmiko on a preview stage: what he really wears, with the shown pack pieces on top (never saved, never owned).
@MainActor enum PremiumDress {
    static func apply(_ m: MelonModel, base: [String: String], looks: [WearLook]) {
        let st = m.care.store
        let key = String(st.characterOf(0))
        var o = base
        for l in looks { o[l.slot.rawValue] = l.rawValue }
        st.saved.worn[key] = o
        st.save()
    }
}

struct PremiumStoreView: View {
    let home: [Int]
    /// The LIVE save book (the Shop's `care.store`): what is worn is read and changed here, so the room sees it at once and the live book's next save keeps it.
    let book: StoreBook
    /// The room's roster as it was when the store opened: put back when this view goes away (the 3D preview overwrites the process-wide `JellyRoster.current`).
    let restoreRoster: [Int]
    var lit: Double = 1
    var close: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduce
    @Environment(\.scenePhase) private var scenePhase
    private let store = SpringStore.shared
    @State private var who = 0
    @State private var route: String?          // nil = front page, else a pack slug
    @State private var tab = 0                 // 0 Clothes, 1 Tricks
    @State private var yoursOpen = false
    @State private var gate = false
    @State private var shown: Set<WearLook> = Packs.featured.defaultTryOn
    @State private var model: MelonModel?
    @State private var restoring = false
    @State private var message: String?
    @State private var playing: VoiceTrick?

    /// The window's safe area (the Spring ignores it, so the geometry reads 0): keeps the buttons clear of the status bar and the notch.
    private var inset: UIEdgeInsets {
        UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap(\.windows).first { $0.isKeyWindow }?.safeAreaInsets ?? .zero
    }
    private var pack: Pack? { route.flatMap(Packs.pack(slug:)) }
    private var wearer: Int { home.indices.contains(who) ? home[who] : (home.first ?? 0) }

    var body: some View {
        GeometryReader { geo in
            let landscape = geo.size.width > geo.size.height
            ZStack {
                Group {
                    if let p = pack { packPage(p, size: geo.size, landscape: landscape) }
                    else { front(size: geo.size, landscape: landscape) }
                }
                .transition(.opacity)
            }
            .overlay(alignment: .topTrailing) { closeButton(geo.safeAreaInsets) }
        }
        .background(LuxBackdrop(lit: lit, reduce: reduce))
        .parentGate(isPresented: $gate, always: true) { if let p = pack { Task { await buy(p) } } }
        .onAppear {
            #if targetEnvironment(simulator)
            if UserDefaults.standard.bool(forKey: "PackCaptureNoRetry") { return }          // (capture aid: keep the forced not-available state)
            #endif
            Task { if !store.packsLoaded || store.packProducts.isEmpty { await store.loadProducts() } }          // (offline at launch: try again when the store opens)
        }
        .onDisappear { JellyRoster.current = restoreRoster }
        .onChange(of: scenePhase) { _, p in          // the app is sent away with the store open: the room's roster is whole while it is gone, and the preview's comes back with it
            if p == .background { JellyRoster.current = restoreRoster } else if p == .active { JellyRoster.current = [wearer] }
        }
        .task(id: route) { shown = (pack ?? Packs.featured).defaultTryOn; tab = 0; message = nil }
        .accessibilityIdentifier("premium-store")
        #if targetEnvironment(simulator)
        .onReceive(NotificationCenter.default.publisher(for: Notification.Name("PackCaptureTap"))) { n in
            let w = (n.userInfo?["what"] as? String) ?? ""
            withAnimation(.easeInOut(duration: 0.3)) {
                if w.hasPrefix("open:") { route = String(w.dropFirst(5)) }
                else if w == "back" { route = nil }
                else if w == "tricks" { tab = 1 }
                else if w == "clothes" { tab = 0 }
                else if w == "yours" { yoursOpen.toggle() }
                else if w.hasPrefix("who:") { who = Int(w.dropFirst(4)) ?? 0 }
                else if w.hasPrefix("play:"), let p = pack, let i = Int(w.dropFirst(5)), p.tricks.indices.contains(i) { play(p.tricks[i]) }
                else if w == "buy" { gate = true }
            }
        }
        #endif
    }

    // MARK: pieces

    private func closeButton(_ insets: EdgeInsets) -> some View {
        Button { AudioHub.shared.uiTap(); if route != nil { withAnimation(.easeInOut(duration: 0.3)) { route = nil } } else { close() } } label: {
            Image(systemName: route == nil ? "xmark" : "chevron.left").font(.system(size: 16, weight: .black)).foregroundStyle(Lux.cream)
                .frame(width: 44, height: 44).background(Circle().fill(Color.white.opacity(0.14))).overlay(Circle().strokeBorder(Lux.gold.opacity(0.5), lineWidth: 0.75))
        }
        .buttonStyle(.plain).padding(.top, inset.top + 4).padding(.trailing, max(inset.right, 0) + 16)
        .accessibilityLabel(route == nil ? "Close" : "Back to all packs").accessibilityIdentifier("premium-close")
    }

    private func header(_ title: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(Lux.font(30, .black)).foregroundStyle(Lux.cream).accessibilityAddTraits(.isHeader)
            moneyNote
        }
        .frame(maxWidth: .infinity, alignment: .leading).padding(.trailing, 56)
    }

    /// Said at the top of every page: everything here is paid for with real money.
    private var moneyNote: some View {
        HStack(spacing: 6) {
            Image(systemName: "creditcard.fill").font(.system(size: 12, weight: .bold))
            Text("Packs here cost real money.").font(Lux.font(14, .bold))
        }
        .foregroundStyle(Lux.gold)
        .accessibilityElement(children: .combine)
    }

    private func front(size: CGSize, landscape: Bool) -> some View {
        let p = Packs.featured
        return Group {
            if landscape {
                HStack(alignment: .top, spacing: 24) {
                    featured(p, stageH: min(size.height - 150, 330)).frame(width: size.width * 0.44)
                    ScrollView { VStack(alignment: .leading, spacing: 16) { moreAndYours(landscape: true) }.padding(.bottom, 24) }.scrollIndicators(.hidden)
                }
                .padding(.leading, max(inset.left, 0) + 24).padding(.trailing, max(inset.right, 0) + 24).padding(.top, max(inset.top, 8) + 52)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 24) {
                        header("Premium packs")
                        featured(p, stageH: min(size.height * 0.36, 340))
                        moreAndYours(landscape: false)
                    }
                    .padding(.horizontal, 16).padding(.top, inset.top + 56).padding(.bottom, 32)
                }
                .scrollIndicators(.hidden)
            }
        }
    }

    @ViewBuilder private func moreAndYours(landscape: Bool) -> some View {
        if landscape { header("Premium packs") }
        if Packs.all.count > 1 {
            VStack(alignment: .leading, spacing: 12) {
                Text("More packs").font(Lux.font(18, .heavy)).foregroundStyle(Lux.cream).accessibilityAddTraits(.isHeader)
                ForEach(Packs.all.dropFirst()) { packCard($0) }
            }
        }
        yours
        restoreRow
    }

    private func featured(_ p: Pack, stageH: CGFloat) -> some View {
        VStack(spacing: 12) {
            stage(for: p, height: stageH)
            VStack(spacing: 4) {
                Text(p.title).font(Lux.font(24, .black)).foregroundStyle(Lux.ink)
                Text(p.line).font(Lux.font(15, .medium)).foregroundStyle(Lux.inkSoft).multilineTextAlignment(.center)
                priceLine(p).padding(.top, 2)
            }
            Button { AudioHub.shared.uiTap(); withAnimation(.easeInOut(duration: 0.3)) { route = p.slug } } label: {
                Text("Look inside").font(Lux.font(18, .heavy)).foregroundStyle(Lux.ink).frame(maxWidth: .infinity, minHeight: 52)
                    .background(Capsule().fill(LinearGradient(colors: [Lux.gold, Color(hex: 0xE2AE3E)], startPoint: .top, endPoint: .bottom)))
            }
            .buttonStyle(.plain).accessibilityIdentifier("premium-featured-open")
        }
        .padding(16).background(cardBackground)
    }

    private var cardBackground: some View {
        RoundedRectangle(cornerRadius: 24, style: .continuous).fill(Lux.cream)
            .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).strokeBorder(Lux.gold, lineWidth: 0.75))
            .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(Lux.gold.opacity(0.35), lineWidth: 0.5).padding(4))
    }

    /// "$2.99 · Costs real money", or "Not available right now" when StoreKit has no such product. Never a made-up price.
    @ViewBuilder private func priceLine(_ p: Pack) -> some View {
        if store.owns(pack: p) {
            Label("Yours", systemImage: "checkmark.seal.fill").font(Lux.font(15, .heavy)).foregroundStyle(Lux.goldDeep)
        } else if let price = store.price(for: p) {
            HStack(spacing: 6) {
                Text(price).font(Lux.font(18, .black)).foregroundStyle(Lux.ink)
                Text("Costs real money").font(Lux.font(13, .bold)).foregroundStyle(Lux.inkSoft)
            }
            .accessibilityElement(children: .combine).accessibilityLabel("\(price). Costs real money.")
        } else if !store.packsLoaded {
            Text("Loading\u{2026}").font(Lux.font(14, .bold)).foregroundStyle(Lux.inkSoft)
        } else {
            Text("Not available right now").font(Lux.font(14, .bold)).foregroundStyle(Lux.inkSoft)
        }
    }

    private func packCard(_ p: Pack) -> some View {
        Button { AudioHub.shared.uiTap(); withAnimation(.easeInOut(duration: 0.3)) { route = p.slug } } label: {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(p.title).font(Lux.font(18, .black)).foregroundStyle(Lux.ink)
                    HStack(spacing: 8) { ForEach(Array(icons(p).enumerated()), id: \.offset) { _, s in iconChip(s) } }
                }
                Spacer(minLength: 8)
                priceLine(p).multilineTextAlignment(.trailing)
            }
            .padding(16).frame(maxWidth: .infinity, minHeight: 76).background(cardBackground)
        }
        .buttonStyle(.plain).accessibilityIdentifier("premium-card-\(p.slug)")
    }

    private func icons(_ p: Pack) -> [String] { Array((p.clothing.prefix(2).map { $0.slot.symbol } + p.tricks.prefix(1).map { ShowTrickInfo.symbol($0) }).prefix(3)) }
    private func iconChip(_ symbol: String) -> some View {
        Image(systemName: symbol).font(.system(size: 14, weight: .bold)).foregroundStyle(Lux.goldDeep).frame(width: 30, height: 30)
            .background(Circle().fill(Lux.gold.opacity(0.2))).overlay(Circle().strokeBorder(Lux.gold.opacity(0.6), lineWidth: 0.5))
    }

    private var yours: some View {
        let mine = Packs.all.filter { store.owns(pack: $0) }
        return VStack(alignment: .leading, spacing: 12) {
            Button { AudioHub.shared.uiTap(); withAnimation(.easeInOut(duration: 0.25)) { yoursOpen.toggle() } } label: {
                HStack {
                    Text("Yours").font(Lux.font(18, .heavy)).foregroundStyle(Lux.cream)
                    Text("\(mine.count)").font(Lux.font(14, .bold)).foregroundStyle(Lux.gold)
                    Spacer()
                    Image(systemName: "chevron.down").rotationEffect(.degrees(yoursOpen ? 180 : 0)).foregroundStyle(Lux.gold)
                }
                .frame(minHeight: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain).accessibilityIdentifier("premium-yours")
            if yoursOpen {
                if mine.isEmpty { Text("Nothing yet.").font(Lux.font(14, .medium)).foregroundStyle(Lux.cream.opacity(0.75)) }
                ForEach(mine) { packCard($0) }
            }
        }
    }

    private var restoreRow: some View {
        HStack {
            Button {
                AudioHub.shared.uiTap(); restoring = true
                Task { let ok = await store.restore(); restoring = false; message = ok ? "Your packs are restored." : "Could not check right now. Please try again." }
            } label: {
                Text(restoring ? "Restoring\u{2026}" : "Restore purchases").font(Lux.font(16, .bold)).foregroundStyle(Lux.gold).underline().frame(minWidth: 44, minHeight: 44)
            }
            .buttonStyle(.plain).disabled(restoring).accessibilityIdentifier("premium-restore")
            if let message { Text(message).font(Lux.font(13, .medium)).foregroundStyle(Lux.cream.opacity(0.85)) }
        }
        .padding(.top, 4)
    }

    // MARK: pack page

    private func packPage(_ p: Pack, size: CGSize, landscape: Bool) -> some View {
        let stageH = landscape ? min(size.height - 140, 330) : min(size.height * 0.32, 300)
        let left = VStack(spacing: 10) {
            stage(for: p, height: stageH)
            jellyPicker
        }
        let right = VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text(p.title).font(Lux.font(26, .black)).foregroundStyle(Lux.cream)
                Text(p.line).font(Lux.font(15, .medium)).foregroundStyle(Lux.cream.opacity(0.85))
                moneyNote.padding(.top, 2)
                restoreRow
            }
            .padding(.trailing, 56).frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 8) {
                ForEach(Array(["Clothes", "Tricks"].enumerated()), id: \.offset) { i, name in
                    Button { AudioHub.shared.uiTap(); withAnimation(.easeInOut(duration: 0.2)) { tab = i } } label: {
                        Text(name).font(Lux.font(16, .heavy)).foregroundStyle(tab == i ? Lux.ink : Lux.cream).frame(maxWidth: .infinity, minHeight: 44)
                            .background(Capsule().fill(tab == i ? Lux.gold : Color.white.opacity(0.12)))
                            .overlay(Capsule().strokeBorder(Lux.gold.opacity(0.6), lineWidth: 0.75))
                    }
                    .buttonStyle(.plain).accessibilityAddTraits(tab == i ? .isSelected : []).accessibilityIdentifier("premium-tab-\(i)")
                }
            }
            VStack(spacing: 8) {
                if tab == 0 { ForEach(p.clothing, id: \.self) { clothingRow($0, owned: store.owns(pack: p)) } }
                else { ForEach(p.tricks, id: \.self) { trickRow($0) } }
            }
            .padding(12).background(cardBackground)
        }
        let buy = VStack(spacing: 8) { buyArea(p) }.padding(.horizontal, 16).padding(.top, 10).padding(.bottom, max(inset.bottom, 12))
            .frame(maxWidth: .infinity).background(Lux.midnight.opacity(0.985).overlay(alignment: .top) { Rectangle().fill(Lux.gold.opacity(0.3)).frame(height: 0.5) })
        return Group {
            if landscape {
                HStack(alignment: .top, spacing: 24) {
                    left.frame(width: size.width * 0.42)
                    VStack(spacing: 0) { ScrollView { right.padding(.bottom, 12) }.scrollIndicators(.hidden); buy.padding(.horizontal, -16) }
                }
                .padding(.leading, max(inset.left, 0) + 24).padding(.trailing, max(inset.right, 0) + 24).padding(.top, max(inset.top, 8) + 52)
            } else {
                ScrollView { VStack(spacing: 18) { left; right }.padding(.horizontal, 16).padding(.top, inset.top + 56).padding(.bottom, 16) }.scrollIndicators(.hidden)
                    .safeAreaInset(edge: .bottom, spacing: 0) { buy }
            }
        }
    }

    @ViewBuilder private var jellyPicker: some View {
        if home.count > 1 {
            HStack(spacing: 8) {
                ForEach(Array(home.enumerated()), id: \.offset) { i, id in
                    Button { AudioHub.shared.uiTap(); withAnimation(.easeInOut(duration: 0.25)) { who = i } } label: {
                        Text(JellyRoster.nameOf(id)).font(Lux.font(15, .heavy)).foregroundStyle(who == i ? Lux.ink : Lux.cream).lineLimit(1).minimumScaleFactor(0.7)
                            .padding(.horizontal, 16).frame(minHeight: 44)
                            .background(Capsule().fill(who == i ? Lux.gold : Color.white.opacity(0.12)))
                            .overlay(Capsule().strokeBorder(Lux.gold.opacity(0.6), lineWidth: 0.75))
                    }
                    .buttonStyle(.plain).accessibilityAddTraits(who == i ? .isSelected : [])
                }
            }
        }
    }

    private func clothingRow(_ l: WearLook, owned: Bool) -> some View {
        let on = shown.contains(l), wearing = book.wornPack(wearer, l.slot) == l
        return HStack(spacing: 12) {
            Image(systemName: l.slot.symbol).foregroundStyle(Lux.goldDeep).frame(width: 30)
            Text(l.title).font(Lux.font(16, .bold)).foregroundStyle(Lux.ink).frame(maxWidth: .infinity, alignment: .leading)
            if owned {
                Button { AudioHub.shared.uiTap(); toggleWear(l) } label: {
                    Text(wearing ? "Take off" : "Wear").font(Lux.font(14, .heavy)).foregroundStyle(Lux.ink).frame(width: 88, height: 44)
                        .background(Capsule().fill(Lux.gold.opacity(wearing ? 0.35 : 0.9)))
                }.buttonStyle(.plain).accessibilityIdentifier("premium-wear-\(l.rawValue)")
            } else {
                Button { AudioHub.shared.uiTap(); if on { shown.remove(l) } else { shown = shown.filter { $0.slot != l.slot }; shown.insert(l) } } label: {
                    Text(on ? "Trying on" : "Try on").font(Lux.font(14, .heavy)).foregroundStyle(Lux.ink).frame(width: 88, height: 44)
                        .background(Capsule().fill(Lux.gold.opacity(on ? 0.9 : 0.3)))
                }.buttonStyle(.plain).accessibilityIdentifier("premium-try-\(l.rawValue)")
            }
        }
        .frame(minHeight: 44)
    }

    private func trickRow(_ t: VoiceTrick) -> some View {
        HStack(spacing: 12) {
            Image(systemName: ShowTrickInfo.symbol(t)).foregroundStyle(Lux.goldDeep).frame(width: 30)
            Text(t.title).font(Lux.font(16, .bold)).foregroundStyle(Lux.ink).frame(maxWidth: .infinity, alignment: .leading)
            Button { AudioHub.shared.uiTap(); play(t) } label: {
                Label("Play", systemImage: "play.fill").font(Lux.font(14, .heavy)).foregroundStyle(Lux.ink).frame(width: 88, height: 44)
                    .background(Capsule().fill(Lux.gold.opacity(playing == t ? 0.5 : 0.9)))
            }.buttonStyle(.plain).accessibilityIdentifier("premium-play-\(t.rawValue)")
        }
        .frame(minHeight: 44)
    }

    /// Buy and Not now are the same size. "Costs real money" sits right under Buy. Pending / owned / not loaded each get their own plain line.
    @ViewBuilder private func buyArea(_ p: Pack) -> some View {
        if store.owns(pack: p) {
            Label("You have this pack. Any of your Jelmiko can wear it.", systemImage: "checkmark.seal.fill").font(Lux.font(15, .heavy)).foregroundStyle(Lux.gold)
        } else if store.isPending(pack: p) {
            Label("Waiting for a grown-up to approve", systemImage: "hourglass").font(Lux.font(16, .heavy)).foregroundStyle(Lux.cream)
                .padding(14).frame(maxWidth: .infinity).background(RoundedRectangle(cornerRadius: 16).fill(Color.white.opacity(0.12)))
                .accessibilityIdentifier("premium-pending")
        } else if let price = store.price(for: p) {
            HStack(alignment: .top, spacing: 12) {
                VStack(spacing: 6) {
                    Button { AudioHub.shared.uiTap(); gate = true } label: {
                        Text("Buy for \(price)").font(Lux.font(18, .black)).foregroundStyle(Lux.ink).lineLimit(1).minimumScaleFactor(0.7)
                            .frame(maxWidth: .infinity, minHeight: 56)
                            .background(Capsule().fill(LinearGradient(colors: [Lux.gold, Color(hex: 0xE2AE3E)], startPoint: .top, endPoint: .bottom)))
                    }
                    .buttonStyle(.plain).disabled(store.isBusy(pack: p)).accessibilityIdentifier("premium-buy")
                    Text("Costs real money").font(Lux.font(13, .bold)).foregroundStyle(Lux.cream)
                }
                .frame(maxWidth: .infinity)
                VStack(spacing: 6) {
                    Button { AudioHub.shared.uiTap(); withAnimation(.easeInOut(duration: 0.3)) { route = nil } } label: {
                        Text("Not now").font(Lux.font(18, .black)).foregroundStyle(Lux.cream).frame(maxWidth: .infinity, minHeight: 56)
                            .background(Capsule().strokeBorder(Lux.gold, lineWidth: 1.5))
                    }
                    .buttonStyle(.plain).accessibilityIdentifier("premium-cancel")
                    Text(" ").font(Lux.font(13, .bold))
                }
                .frame(maxWidth: .infinity)
            }
            if let message { Text(message).font(Lux.font(13, .medium)).foregroundStyle(Lux.cream.opacity(0.85)) }
        } else {
            Text(store.packsLoaded ? "Not available right now" : "Loading\u{2026}").font(Lux.font(16, .heavy)).foregroundStyle(Lux.cream)
                .padding(14).frame(maxWidth: .infinity).background(RoundedRectangle(cornerRadius: 16).fill(Color.white.opacity(0.12)))
                .accessibilityIdentifier("premium-unavailable")
        }
    }

    // MARK: actions

    private func buy(_ p: Pack) async {
        message = nil
        switch await store.buy(pack: p) {
        case .success: AudioHub.shared.play(.sparkle, volume: 0.7); message = nil
        case .pending: break
        case .cancelled, .alreadyOwned: break
        case .failed, .unavailable: message = "That did not go through. Nothing was bought. Please try again."
        }
    }

    private func toggleWear(_ l: WearLook) {
        if book.wornPack(wearer, l.slot) == l { book.takeOffPack(l.slot, character: wearer) } else { _ = book.wearPack(l, character: wearer) }
        refreshDress()
    }

    private func play(_ t: VoiceTrick) {
        guard let m = model, !m.paused, let b = m.care.brainFor(0), let k = VoiceCoordinator.idleKind(for: t) else { return }
        playing = t
        b.commandedDizzyEnd = t == .dizzySpin
        b.previewMoveReq = .idle(k)
        Task { @MainActor in
            for _ in 0..<40 {
                try? await Task.sleep(nanoseconds: 500_000_000)
                guard model === m, !m.paused else { return }
                if let br = m.care.brainFor(0), br.idleState.kind != nil || { if case .none = br.script { return false }; return true }() { continue }
                m.care.brainFor(0)?.previewSettle(); m.care.previewFaceCamera(); playing = nil; return
            }
            playing = nil
        }
    }

    private func refreshDress() {
        guard let m = model else { return }
        let base = book.saved.worn[String(wearer)] ?? [:]          // (the live book: what he really wears, an owned pack piece included)
        let looks = pack.map { p in store.owns(pack: p) ? [] : p.clothing.filter { shown.contains($0) } } ?? Array(Packs.featured.defaultTryOn)
        PremiumDress.apply(m, base: base, looks: looks)
    }

    private func stage(for p: Pack, height: CGFloat) -> some View {
        ZStack(alignment: .bottom) {
            RoundedRectangle(cornerRadius: 20, style: .continuous).fill(LinearGradient(colors: [Lux.plum, Lux.midnight], startPoint: .top, endPoint: .bottom))
                .overlay(RadialGradient(colors: [Lux.gold.opacity(0.42 * lit), .clear], center: UnitPoint(x: 0.5, y: 0.78), startRadius: 4, endRadius: height * 0.7).clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous)))
                .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(Lux.gold.opacity(0.5), lineWidth: 0.75))
            Ellipse().fill(Lux.gold.opacity(0.4 * lit)).frame(width: 240, height: 54).blur(radius: 12).offset(y: -height * 0.17)
            Ellipse().fill(LinearGradient(colors: [Color(hex: 0xFFE9B0).opacity(0.35 + 0.65 * lit), Lux.goldDeep.opacity(0.6 + 0.4 * lit)], startPoint: .top, endPoint: .bottom))
                .overlay(Ellipse().strokeBorder(Lux.gold, lineWidth: 1.5)).frame(width: 190, height: 38).offset(y: -height * 0.17)
            ShowcaseStage(roster: [wearer], focusFirst: true, fullScreen: false, cutout: true, onReady: { m in model = m; m.care.previewFaceCamera(); refreshDress() })
                .id("\(wearer)")
                .frame(width: height * 1.05, height: height)
                .opacity(model == nil ? 0.01 : 1)
        }
        .frame(maxWidth: .infinity).frame(height: height)
        .onChange(of: shown) { _, _ in refreshDress() }
        .accessibilityElement().accessibilityLabel("\(JellyRoster.nameOf(wearer)) wearing the \(p.title)")
    }
}
