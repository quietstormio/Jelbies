//
//  PremiumStoreView.swift
//  The premium store behind the Shop's glowing banner: a plum / midnight room with warm gold light where the premium packs (Store/Packs.swift) are sold for real money.
//  Front page: the featured pack on a lit pedestal worn by the player's own Jelmiko, dark glass cards for the other packs, "Yours" collapsed, Restore at the bottom.
//  A pack's page (the mockup: Main.dc.html / NotAvailable.dc.html): a pinned stage (the Jelmiko on a drawn pedestal, drag to spin), the pack's name, a Clothes / Tricks
//  switch, one sideways row of picture tiles, and a pinned bottom bar with the buy buttons. Prices come ONLY from StoreKit (`SpringStore.price(for:)`); every buy goes through the
//  grown-up gate (`always: true`). App Store rules kept: "Costs real money" beside the price, Buy and Not now the same size, Restore visible, Ask to Buy shows "Waiting for a grown-up
//  to approve", no timers, no discounts, nothing random, and when the products did not load the bar says "Not available right now" with no price and no buy button.
//  The pure parts (count line, tile order, bar state, pictures, camera) are in PackPageKit.swift.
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
    static let goldTop = Color(hex: 0xF4C85C), goldBottom = Color(hex: 0xE2AE3E)
    static func font(_ size: CGFloat, _ weight: Font.Weight = .bold) -> Font { SK.font(size, weight) }
    static func smooth(_ x: Double, _ a: Double, _ b: Double) -> Double { let t = min(max((x - a) / (b - a), 0), 1); return t * t * (3 - 2 * t) }
    static var goldGradient: LinearGradient { LinearGradient(colors: [goldTop, goldBottom], startPoint: .top, endPoint: .bottom) }
}

/// Plum to midnight (the mockup's three stops), and optionally a few gentle sparkles. The pack page draws its dust inside the stage only, so it asks for none here.
struct LuxBackdrop: View {
    var lit: Double = 1
    var reduce = false
    var dust = true
    var body: some View {
        ZStack {
            LinearGradient(stops: [.init(color: Color(hex: 0x2B0F47), location: 0), .init(color: Color(hex: 0x160A34), location: 0.48), .init(color: Color(hex: 0x090720), location: 1)], startPoint: .top, endPoint: .bottom)
            if dust { LuxSparkles(reduce: reduce) }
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

/// The pedestal's bottom band: straight sides, a rounded (elliptical) underside.
private struct PackPedestalSide: SwiftUI.Shape {
    var ry: CGFloat
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.addRect(CGRect(x: r.minX, y: r.minY, width: r.width, height: max(r.height - ry, 0)))
        p.addEllipse(in: CGRect(x: r.minX, y: r.maxY - 2 * ry, width: r.width, height: 2 * ry))
        return p
    }
}

private struct PackBeam: SwiftUI.Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: r.minX + r.width * 0.4, y: r.minY)); p.addLine(to: CGPoint(x: r.minX + r.width * 0.6, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX, y: r.maxY)); p.addLine(to: CGPoint(x: r.minX, y: r.maxY)); p.closeSubpath()
        return p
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
    @Environment(\.dynamicTypeSize) private var dts
    private let store = SpringStore.shared
    @State private var who = 0
    @State private var route: String?          // nil = front page, else a pack slug
    @State private var tab = 0                 // 0 Clothes, 1 Tricks
    @State private var yoursOpen = false
    @State private var gate = false
    @State private var gateFull = false          // the open hold-check is for the Full Game, not a pack
    @State private var shown: Set<WearLook> = []
    @State private var model: MelonModel?
    @State private var restoring = false
    @State private var message: String?
    @State private var playing: VoiceTrick?
    @State private var camera = PackCamera()
    @State private var frontDragStart = CGPoint(x: -1, y: -1)
    @State private var frontSideways = false
    @State private var frontStageRect = CGRect.zero
    @State private var spun = false
    @State private var lastDrag: CGSize = .zero
    @State private var chipsW: CGFloat = 0
    @State private var frontScroll = ScrollPosition()
    @State private var rowW: CGFloat = 0
    @State private var bundleFit: CGFloat = 0          // the bundle sheet's own height
    @State private var bundleSheet = false          // the Spring's bundle sheet, opened from the bundle card (the same view the Spring's chip opens)

    /// iPad: the scale of the lower blocks (the Shop's factor).
    private var sc: CGFloat { PadLayout.isPad ? 1.35 : 1 }
    /// The window's safe area (the host ignores it, so the geometry reads 0): keeps the buttons clear of the status bar and the notch.
    private var inset: UIEdgeInsets {
        UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap(\.windows).first { $0.isKeyWindow }?.safeAreaInsets ?? .zero
    }
    private var pack: Pack? { route.flatMap(Packs.pack(slug:)) }
    private var wearer: Int { home.indices.contains(who) ? home[who] : (home.first ?? 0) }
    private var column: CGFloat { PadLayout.isPad ? 560 : .infinity }

    var body: some View {
        GeometryReader { geo in
            let landscape = geo.size.width > geo.size.height
            ZStack {
                Group {
                    if route == SkinPackPage.route { SkinPackPage(size: geo.size, inset: inset, home: home, back: { withAnimation(.easeInOut(duration: 0.3)) { route = nil } }) }
                    else if let p = pack { packPage(p, size: geo.size, landscape: landscape) }
                    else { front(size: geo.size, landscape: landscape) }
                }
                .transition(.opacity)
            }
            .overlay(alignment: .top) {          // the front scrolls under a solid plum band, so nothing ever runs under the status bar or the close button
                if pack == nil, route != SkinPackPage.route, frontPad(geo.size) == nil {
                    ZStack(alignment: .topTrailing) {
                        VStack(spacing: 0) {          // a solid band in the page's own plum, as tall as the button row (nothing readable passes under the X), then a short fade
                            Rectangle().fill(Lux.plum).frame(height: inset.top + 52)
                            LinearGradient(colors: [Lux.plum, Lux.plum.opacity(0)], startPoint: .top, endPoint: .bottom).frame(height: 12)
                        }
                        .allowsHitTesting(false)
                        closeButton
                    }
                    .frame(maxWidth: .infinity, alignment: .top)
                }
            }
        }
        .background(LuxBackdrop(lit: lit, reduce: reduce, dust: false))
        .parentGate(isPresented: $gate, always: true) { if gateFull { gateFull = false; Task { await buyFull() } } else if let p = pack { Task { await buy(p) } } }
        .onAppear {
            camera.reduceMotion = reduce
            PackCamera.startZoom = PackStageGeometry.zoom(for: pack, wearer: wearer, crowded: dts.isAccessibilitySize)
            camera.engage()
            captureLaunch()
            #if targetEnvironment(simulator)
            if UserDefaults.standard.string(forKey: "PackCaptureBar") == "owned" { PackAccess.set(Set(Packs.allProductIDs), fromStoreKit: false) }
            #endif
            #if targetEnvironment(simulator)
            if UserDefaults.standard.bool(forKey: "PackCaptureNoRetry") { return }          // (capture aid: keep the forced not-available state)
            #endif
            Task { if !store.packsLoaded || store.packProducts.isEmpty { await store.loadProducts() } }          // (offline at launch: try again when the store opens)
        }
        .onDisappear { camera.release(); JellyRoster.current = restoreRoster }
        .onChange(of: scenePhase) { _, p in          // the app is sent away with the store open: the room's roster is whole and the camera is handed back while it is gone
            if p == .background { camera.release(); JellyRoster.current = restoreRoster } else if p == .active { JellyRoster.current = [wearer]; camera.engage() }
        }
        .onChange(of: shown) { _, _ in refreshDress() }
        .onChange(of: dts) { _, _ in model = nil; playing = nil; camera.release(); PackCamera.startZoom = PackStageGeometry.zoom(for: pack, wearer: wearer, crowded: dts.isAccessibilitySize); camera.engage() }
        .onChange(of: who) { _, _ in model = nil; playing = nil; camera.release(); PackCamera.startZoom = PackStageGeometry.zoom(for: pack, wearer: wearer, crowded: dts.isAccessibilitySize); camera.engage() }          // a new Jelmiko: the loader stands on the pedestal and the view starts again
        .onChange(of: route) { _, r in model = nil; playing = nil; spun = false; camera.release(); if r == SkinPackPage.route { return }          // (the skin pack page runs its own camera and its own one stage)
            PackCamera.startZoom = PackStageGeometry.zoom(for: pack, wearer: wearer, crowded: dts.isAccessibilitySize); camera.engage() }
        .task(id: route) { shown = []; tab = 0; message = nil }          // a pack opens bare: nothing tried on
        .overlay(alignment: .topLeading) { Color.clear.frame(width: 1, height: 1).accessibilityElement().accessibilityIdentifier("premium-store").allowsHitTesting(false) }          // (a marker: an identifier on the whole page would replace every button's own)
        #if targetEnvironment(simulator)
        .onReceive(NotificationCenter.default.publisher(for: Notification.Name("PackCaptureTap"))) { n in
            let w = (n.userInfo?["what"] as? String) ?? ""
            withAnimation(.easeInOut(duration: 0.3)) {
                if w.hasPrefix("open:") { route = String(w.dropFirst(5)) }
                else if w == "back" { route = nil }
                else if w == "tricks", pack?.hasTricks == true { tab = 1 }
                else if w == "clothes" { tab = 0 }
                else if w == "yours" { yoursOpen.toggle() }
                else if w.hasPrefix("who:") { who = Int(w.dropFirst(4)) ?? 0 }
                else if w.hasPrefix("play:"), let p = pack, let i = Int(w.dropFirst(5)), p.tricks.indices.contains(i) { play(p.tricks[i]) }
                else if w.hasPrefix("yaw:"), let y = Float(w.dropFirst(4)) { PhotoCam.yaw = PackCamera.startYaw + y }
                else if w == "buy" { gate = true }
            }
        }
        #endif
    }

    // MARK: shared pieces

    private var closeButton: some View {
        Button { AudioHub.shared.uiTap(); close() } label: {
            Image(systemName: "xmark").font(.system(size: 16, weight: .black)).foregroundStyle(Lux.cream)
                .frame(width: 44, height: 44).background(Circle().fill(Color.white.opacity(0.14))).overlay(Circle().strokeBorder(Lux.gold.opacity(0.5), lineWidth: 0.75))
        }
        .buttonStyle(.plain).padding(.top, inset.top + 3).padding(.trailing, max(inset.right, 0) + 16)
        .accessibilityLabel("Close").accessibilityIdentifier("premium-close")
    }

    private var backButton: some View {
        Button { AudioHub.shared.uiTap(); withAnimation(.easeInOut(duration: 0.3)) { route = nil } } label: {
            Image(systemName: "chevron.left").font(.system(size: 17, weight: .heavy)).foregroundStyle(Lux.cream)
                .frame(width: 44, height: 44).background(Circle().fill(Color.white.opacity(0.1))).overlay(Circle().strokeBorder(Lux.gold.opacity(0.5), lineWidth: 1))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Back to all packs").accessibilityIdentifier("premium-close")
    }

    /// The Jelmiko chips (only when more than one lives at home): 36 high, 16 side padding, 8 gap, 44 tap area; the row scrolls sideways and never pushes Back.
    /// Side padding inside a name chip: 16, or 12 on a short phone on its side so three names fit the stage pane without a fade.
    private var chipPad: CGFloat { UIScreen.main.bounds.height < 430 && UIScreen.main.bounds.width > UIScreen.main.bounds.height && !PadLayout.isPad ? 12 : 16 }
    @ViewBuilder private var jellyChips: some View {
        if home.count > 1 {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(Array(home.enumerated()), id: \.offset) { i, id in
                        let on = who == i
                        Button { AudioHub.shared.uiTap(); withAnimation(.easeInOut(duration: 0.25)) { who = i } } label: {
                            Text(JellyRoster.nameOf(id)).font(Lux.font(15, .heavy)).foregroundStyle(on ? Lux.ink : Lux.cream).lineLimit(1)
                                .fixedSize().padding(.horizontal, chipPad).frame(height: 36)
                                .background(Capsule().fill(on ? AnyShapeStyle(Lux.goldGradient) : AnyShapeStyle(Color.white.opacity(0.08))))
                                .overlay(Capsule().strokeBorder(on ? Lux.gold : Lux.gold.opacity(0.45), lineWidth: 1))
                                .frame(minHeight: 44).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : []).accessibilityIdentifier("premium-who-\(i)")
                    }
                }
                .frame(minWidth: chipsW, alignment: .trailing).padding(.trailing, 16)
            }
            .scrollBounceBehavior(.basedOnSize).scrollEdgeFade(width: 12).padding(.trailing, -16)
            .dynamicTypeSize(...DynamicTypeSize.xxLarge)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { chipsW = $0 }
        } else {
            Spacer(minLength: 0)
        }
    }

    // MARK: the stage

    /// The stage is drawn in the mockup's 390 x 412 space (pedestal, glow, beam, dust, pill) scaled by `u` and anchored at the bottom and the middle: a taller stage only adds headroom.
    private func stage(width w: CGFloat, height hs: CGFloat, u: CGFloat, interactive: Bool, label: String, lift: CGFloat = 0, pinPill: Bool = false) -> some View {
        let x0 = (w - 390 * u) / 2, y0 = hs - 412 * u + lift          // (`lift` only on the iPad front: the drawing sits lower so the platform's foot stands near the stage's bottom)
        func X(_ x: CGFloat) -> CGFloat { x0 + x * u }
        func Y(_ y: CGFloat) -> CGFloat { y0 + y * u }
        let feetY = Y(322), S = PackStageGeometry.frame * u, feetF = PackStageGeometry.feetFraction(zoom: PackStageGeometry.zoom(for: pack, wearer: wearer, crowded: dts.isAccessibilitySize))
        return ZStack(alignment: .topLeading) {
            Circle().fill(RadialGradient(stops: [.init(color: Lux.gold.opacity(0.26), location: 0), .init(color: Lux.gold.opacity(0.07), location: 0.66), .init(color: Lux.gold.opacity(0), location: 1)], center: .center, startRadius: 0, endRadius: 162 * u))
                .frame(width: 320 * u, height: 320 * u).offset(x: X(35), y: Y(60) + 0.05 * 320 * u)
            PackBeam().fill(LinearGradient(colors: [Color(hex: 0xFFF0B8).opacity(0.1), Color(hex: 0xFFF0B8).opacity(0.02)], startPoint: .top, endPoint: .bottom))
                .frame(width: 180 * u, height: 322 * u).blur(radius: 14 * u).offset(x: X(105), y: Y(0))
            PackDust(u: u, reduce: reduce).frame(width: 390 * u, height: 412 * u).offset(x: x0, y: y0)
            Ellipse().fill(RadialGradient(colors: [Lux.gold.opacity(0.38), Lux.gold.opacity(0)], center: .center, startRadius: 0, endRadius: 160 * u))
                .frame(width: 320 * u, height: 56 * u).blur(radius: 6 * u).offset(x: X(35), y: Y(338))
            PackPedestalSide(ry: 25 * u).fill(LinearGradient(colors: [Color(hex: 0x2E1550), Color(hex: 0x130829)], startPoint: .top, endPoint: .bottom))
                .frame(width: 240 * u, height: 44 * u).offset(x: X(75), y: Y(322))
            Ellipse().trim(from: 0, to: 0.5).stroke(Lux.gold.opacity(0.6), lineWidth: 1).frame(width: 240 * u, height: 50 * u).offset(x: X(75), y: Y(316))
            Ellipse().fill(RadialGradient(stops: [.init(color: Color(hex: 0x56307E), location: 0), .init(color: Color(hex: 0x33175A), location: 0.55), .init(color: Color(hex: 0x1F0D3A), location: 1)], center: UnitPoint(x: 0.5, y: 0.35), startRadius: 0, endRadius: 130 * u))
                .overlay(Ellipse().strokeBorder(Color(hex: 0xFFF0B8).opacity(0.22), lineWidth: 5 * u).blur(radius: 5 * u).clipShape(Ellipse()))
                .overlay(Ellipse().strokeBorder(Lux.gold, lineWidth: 1.5))
                .shadow(color: Lux.gold.opacity(0.45), radius: 13 * u)
                .frame(width: 240 * u, height: 50 * u).offset(x: X(75), y: Y(297))
            if model == nil { PackStagePlaceholder(calm: reduce).scaleEffect(u, anchor: .bottom).position(x: w / 2, y: feetY - 64 * u) }
            ShowcaseStage(roster: [wearer], focusFirst: true, fullScreen: false, cutout: true, onReady: { m in m.shoesInCutout = true; model = m; m.care.previewFaceCamera(); refreshDress(); captureView() }, phoneMotionOff: true)
                .id("\(wearer)-\(route ?? "front")")
                .frame(width: S, height: S)
                .opacity(model == nil ? 0 : 1).animation(reduce ? nil : .easeInOut(duration: 0.3), value: model == nil)
                .offset(x: w / 2 - S / 2, y: feetY - feetF * S)
                .allowsHitTesting(false)
            if interactive {
                Color.clear.contentShape(Rectangle()).frame(width: w, height: hs)
                    .gesture(DragGesture(minimumDistance: 3).onChanged { v in
                        guard playing == nil else { return }          // (a trick is on: the view holds still so he stays over the pedestal)
                        let dx = v.translation.width - lastDrag.width, dy = v.translation.height - lastDrag.height
                        lastDrag = v.translation; camera.drag(dx: Float(dx), dy: Float(dy))
                        if !spun { withAnimation(.easeOut(duration: 0.25)) { spun = true } }
                    }.onEnded { _ in lastDrag = .zero; camera.endDrag() })
                    .simultaneousGesture(TapGesture(count: 2).onEnded { camera.returnToStart() })
                    .accessibilityElement().accessibilityLabel(label)
                    .accessibilityHint("Swipe up or down to turn the Jelmiko. Double tap to reset the view.")
                    .accessibilityAdjustableAction { d in camera.nudge(d == .increment ? 0.5 : -0.5) }
                    .accessibilityIdentifier("premium-stage")
                HStack(spacing: 7) {
                    Image(systemName: "arrow.counterclockwise").font(.system(size: max(13, 11.5 / u), weight: .heavy))
                    Text("Drag to spin").font(Lux.font(max(13, 11.5 / u), .heavy))          // (drawn size = this x u: never under 11 pt on a small phone, the pill itself keeps its place)
                }
                .foregroundStyle(Lux.cream).padding(.horizontal, 14).frame(height: 30)
                .background(Capsule().fill(Color.white.opacity(0.1))).overlay(Capsule().strokeBorder(Lux.gold.opacity(0.35), lineWidth: 1))
                .scaleEffect(u).position(x: w / 2, y: pinPill ? min(Y(393), hs - 8 - 15 * u) : Y(393))          // (a short phone on its side: the pill stays 8 pt clear of the screen's bottom edge)
                .opacity(spun ? 0 : 1).allowsHitTesting(false).accessibilityHidden(true)
            }
        }
        .frame(width: w, height: hs, alignment: .topLeading)
        .clipped()
    }

    // MARK: pack page

    private func packPage(_ p: Pack, size: CGSize, landscape: Bool) -> some View {
        let name = "\(JellyRoster.nameOf(wearer)) wearing the \(p.title)"
        if landscape, PadLayout.isPad, size.width >= 900, !dts.isAccessibilitySize { return padPackPage(p, size: size, name: name) }
        if landscape {
            let leftW = size.width * 0.46
            let u = max(0.55, min(size.height / 412, leftW / 390))
            let tight = size.height < 430          // a short phone on its side: the buy bar and the blocks above the tiles shrink so the tile row shows whole at rest (no tile under the bar)
            return AnyView(HStack(spacing: 0) {
                stage(width: leftW, height: size.height, u: u, interactive: true, label: name, pinPill: tight)
                    .overlay(alignment: .top) {
                        HStack(spacing: 12) { backButton; jellyChips }
                            .padding(.top, max(inset.top, 8) + 3).padding(.leading, max(inset.left, 0) + 16).padding(.trailing, 8)
                    }
                    .frame(width: leftW)
                VStack(spacing: 0) {
                    ScrollView(.vertical) { lowerBlocks(p, compact: true, tight: tight).padding(.trailing, max(inset.right, 0)) }
                        .scrollBounceBehavior(.basedOnSize)
                        .scrollEdgeFadeVertical()          // (the tiles that run on past the buy bar fade out above it: they scroll, and the fade says so)
                    bar(p, bottomInset: max(inset.bottom, tight ? 8 : 12), trailingInset: max(inset.right, 0), tight: tight)
                }
                .frame(maxWidth: .infinity)
            })
        }
        // The stage takes what is left, never less than 220 (a tall head piece or antenna is handled by a wider camera: PackStageGeometry.zoom). When that
        // does not leave room for the info and the tiles (small phones, big text), the part between the stage and the bar scrolls and the stage keeps its minimum.
        let hsMin: CGFloat = 220
        let stageView = GeometryReader { g in
            stage(width: g.size.width, height: g.size.height, u: max(0.55, min(g.size.height / 412, g.size.width / 390)), interactive: true, label: name)
                .overlay(alignment: .top) {
                    HStack(spacing: 12) { backButton; jellyChips }
                        .padding(.horizontal, 16).padding(.top, inset.top + 3).frame(maxWidth: .infinity)
                }
        }
        return AnyView(ViewThatFits(in: .vertical) {
            VStack(spacing: 0) {
                stageView.frame(minHeight: hsMin, maxHeight: .infinity)
                lowerBlocks(p).frame(maxWidth: .infinity)
                bar(p, bottomInset: max(inset.bottom, 16), trailingInset: 0)
            }
            VStack(spacing: 0) {
                stageView.frame(height: hsMin)
                ScrollView(.vertical) { lowerBlocks(p).frame(maxWidth: .infinity) }.scrollBounceBehavior(.basedOnSize).scrollEdgeFadeVertical()
                bar(p, bottomInset: max(inset.bottom, 16), trailingInset: 0)
            }
        })
    }

    /// Info, the Clothes / Tricks switch and the row of tiles. The words sit in one column (at most 560 on an iPad); the row of tiles is as wide as the page and starts where the column starts, so on an iPad it
    /// scrolls to the screen's edge instead of being cut at the column's. At the biggest text sizes the title, the switch and the tiles come first and the small print (count line, description) after them.
    private func lowerBlocks(_ p: Pack, compact: Bool = false, tight: Bool = false, pad: PadPack? = nil) -> some View {
        let big = dts.isAccessibilitySize && !compact
        let eyebrow = Text("PREMIUM PACK").font(Lux.font(12 * sc, .heavy)).tracking(1.6).foregroundStyle(Lux.gold)
        let counts = Text(PackText.count(p)).font(Lux.font(13 * sc, .bold)).foregroundStyle(Lux.cream.opacity(0.72))
        let eyebrowRow = Group {
            if dts.isAccessibilitySize { VStack(alignment: .leading, spacing: 2) { eyebrow; counts }.frame(maxWidth: .infinity, alignment: .leading) }
            else { HStack(alignment: .firstTextBaseline) { eyebrow; Spacer(minLength: 8); counts } }
        }
        .padding(.horizontal, 16)
        let title = Text(p.title).font(Lux.font((tight ? 26 : 30) * sc, .black)).foregroundStyle(Lux.cream).padding(.top, 4).padding(.horizontal, 16).accessibilityAddTraits(.isHeader)
        let line = Text(p.line).font(Lux.font(15 * sc, .medium)).foregroundStyle(Lux.cream.opacity(0.8)).padding(.top, 4).padding(.horizontal, 16).fixedSize(horizontal: false, vertical: true)
        let switchRow = segmented.padding(.top, tight ? 8 : (compact ? 12 : 16)).padding(.horizontal, 16)
        return VStack(alignment: .leading, spacing: 0) {
            if pad != nil { Spacer(minLength: 0) }
            VStack(alignment: .leading, spacing: 0) {
                if big {
                    title; if p.hasTricks { switchRow }
                } else {
                    eyebrowRow; title; line; if p.hasTricks { switchRow }
                }
            }
            .frame(maxWidth: pad.map { $0.blockW + 32 } ?? column).frame(maxWidth: .infinity)
            if pad != nil { Spacer(minLength: 12) }
            if let pad { padGrid(p, pad) } else { tiles(p, bleed: compact ? max(inset.right, 0) : 0).padding(.top, tight ? 6 : (compact ? 8 : (p.hasTricks ? 12 : 16))) }
            if pad != nil { Spacer(minLength: 0) }
            if big {
                VStack(alignment: .leading, spacing: 0) { eyebrowRow.padding(.top, 16); line }
                    .frame(maxWidth: pad.map { $0.blockW + 32 } ?? column).frame(maxWidth: .infinity)
            }
        }
        .padding(.top, pad != nil ? 0 : (tight ? 6 : (compact ? 12 : 8))).padding(.bottom, compact ? 4 : 12)
    }

    private var segmented: some View {
        HStack(spacing: 4) {
            ForEach(Array(["Clothes", "Tricks"].enumerated()), id: \.offset) { i, name in
                Button { AudioHub.shared.uiTap(); withAnimation(.easeInOut(duration: 0.2)) { tab = i } } label: {
                    Text(name).font(Lux.font(16 * sc, .heavy)).foregroundStyle(tab == i ? Lux.ink : Lux.cream.opacity(0.88)).frame(maxWidth: .infinity).frame(minHeight: 38 * sc)
                        .background(Capsule().fill(tab == i ? AnyShapeStyle(Lux.goldGradient) : AnyShapeStyle(Color.clear)))
                }
                .buttonStyle(.plain).accessibilityAddTraits(tab == i ? .isSelected : []).accessibilityIdentifier("premium-tab-\(i)")
            }
        }
        .padding(3).frame(minHeight: 44 * sc)
        .background(Capsule().fill(Color.white.opacity(0.07)))
        .overlay(Capsule().strokeBorder(Lux.gold.opacity(0.35), lineWidth: 1))
    }

    private func tiles(_ p: Pack, bleed: CGFloat = 0) -> some View {
        let owned = PackBarState.isOwned(p, store: store)
        return ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 12) {          // (fixed to the tallest tile: every tile stretches to it)
                if tab == 0 || !p.hasTricks {
                    ForEach(PackTiles.clothingOrder(p), id: \.self) { l in
                        let on = owned ? book.wornPack(wearer, l.slot) == l : shown.contains(l)
                        tile(title: l.title, picture: PackArt.image(l), symbol: nil, on: on, badge: .check, label: "\(l.title), \(owned ? (on ? "wearing" : "not wearing") : (on ? "trying on" : "not trying on"))",
                             id: owned ? "premium-wear-\(l.rawValue)" : "premium-try-\(l.rawValue)") {
                            if owned { toggleWear(l) } else { withAnimation(.easeInOut(duration: 0.15)) { shown = PackTiles.toggledTryOn(shown, l) } }
                        }
                    }
                } else {
                    ForEach(p.tricks, id: \.self) { t in
                        tile(title: t.title, picture: nil, symbol: ShowTrickInfo.symbol(t), on: playing == t, badge: .play, label: "\(t.title), play", id: "premium-play-\(t.rawValue)") { play(t) }
                    }
                }
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        .contentMargins(.horizontal, tileMargin, for: .scrollContent)
        .scrollBounceBehavior(.basedOnSize)
        .scrollEdgeFade()          // (a tile that runs on past the edge fades; it is never cut hard)
        .padding(.trailing, -bleed)          // (sideways the row runs on to the screen's edge instead of ending hard at the page's inset)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { rowW = $0 }
    }

    /// Where the first tile starts: the page's side margin, or the column's own edge (plus the margin) on an iPad, so the row lines up with the words above it.
    private var tileMargin: CGFloat { column.isFinite ? max(0, (rowW - column) / 2) + 16 : 16 }

    private enum Badge { case check, play }

    private func tile(title: String, picture: UIImage?, symbol: String?, on: Bool, badge: Badge, label: String, id: String, scale: CGFloat? = nil, width: CGFloat? = nil, action: @escaping () -> Void) -> some View {
        let sc = scale ?? self.sc          // (an iPad pack page grid passes its own, bigger scale)
        return Button { AudioHub.shared.uiTap(); action() } label: {
            VStack(spacing: 8 * sc) {
                PackDiscArt(picture: picture, symbol: symbol, size: 66 * sc)
                Text(title).font(Lux.font(13 * sc, .heavy)).foregroundStyle(Lux.cream).multilineTextAlignment(.center).lineLimit(dts.isAccessibilitySize ? 4 : (scale != nil ? 3 : 2)).dynamicTypeSize(...DynamicTypeSize.xxxLarge)          // (round 3: at the biggest sizes a three-word title ("Black and gold beanie") takes three lines instead of ending in "...")
                    .fixedSize(horizontal: false, vertical: true)          // (one size for every label: it wraps between words, never shrinks; the tiles are as wide as the widest word needs (PackTileMetrics))
            }
            .padding(.top, 12 * sc).padding(.horizontal, 8 * sc).padding(.bottom, 8 * sc)
            .frame(width: width ?? PackTileMetrics.width(for: pack ?? Packs.featured, scale: sc), alignment: .top).frame(minHeight: 124 * sc, maxHeight: .infinity, alignment: .top)          // (every tile as tall as the tallest in the row)
            .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(on ? Lux.gold.opacity(0.12) : Color.white.opacity(0.07)))
            .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(on ? Lux.gold : Color.white.opacity(0.16), lineWidth: on ? 1.5 : 1))
            .shadow(color: on ? Lux.gold.opacity(0.28) : .clear, radius: 8)
            .overlay(alignment: .topTrailing) {
                if on || badge == .play {
                    Image(systemName: badge == .check ? "checkmark" : "play.fill").font(.system(size: (badge == .check ? 11 : 9) * sc, weight: .black)).foregroundStyle(Lux.ink)
                        .frame(width: 20 * sc, height: 20 * sc).background(Circle().fill(Lux.gold)).padding(8 * sc)
                } else {
                    Image(systemName: "plus").font(.system(size: 10 * sc, weight: .black)).foregroundStyle(Lux.cream)
                        .frame(width: 20 * sc, height: 20 * sc).overlay(Circle().strokeBorder(Lux.cream.opacity(0.85), lineWidth: 1.5)).padding(8 * sc)
                }
            }
        }
        .buttonStyle(.plain).accessibilityLabel(label).accessibilityAddTraits(on ? .isSelected : []).accessibilityIdentifier(id)
    }

    // MARK: iPad pack page (sideways, 900 points or wider)

    /// The iPad pack page's tile grid: `n` columns of tiles `tw` wide drawn at scale `s`; the block is `blockW` wide and the words above it and the buy bar below share its edges.
    struct PadPack { var n: Int, tw: CGFloat, s: CGFloat, blockW: CGFloat, ah: CGFloat }

    /// The grid is sized from the Clothes tab (the pack's pieces), so the header and the switch do not move when the tab changes. It tries 3, 4 and 5 columns; for each it finds the biggest tile scale (picture, words,
    /// padding together, down to the phone's tile size) whose block fits the column and whose rows all fit the free height, and keeps the layout with the biggest tiles (fewest empty cells on a tie).
    /// When even the phone's tile size does not fit, the most columns that fit across are used at the phone's size and the page scrolls (see `padPackPage`).
    private func padPackLayout(_ p: Pack, availW aw: CGFloat, availH ah: CGFloat) -> PadPack {
        let count = max(1, PackTiles.clothingOrder(p).count), gap: CGFloat = 12
        func lines(_ k: CGFloat) -> CGFloat {          // the most lines any label of the pack needs at scale k (two at least; a long name like "Sunset rimless shades" in a narrow tile takes three, never "...")
            let size = PackTileMetrics.labelSize(scale: k)
            var f = UIFont.systemFont(ofSize: size, weight: .heavy)
            if let d = f.fontDescriptor.withDesign(.rounded) { f = UIFont(descriptor: d, size: size) }
            let w = PackTileMetrics.width(for: p, scale: k) - 16 * k
            let most = (p.clothing.map(\.title) + p.tricks.map(\.title)).map { ($0 as NSString).boundingRect(with: CGSize(width: w, height: .greatestFiniteMagnitude), options: .usesLineFragmentOrigin, attributes: [.font: f], context: nil).height / f.lineHeight }.max() ?? 2
            return min(3, max(2, ceil(most - 0.1)))
        }
        func tileH(_ k: CGFloat) -> CGFloat { 92 * k + 15.6 * k * lines(k) + 3 }          // a tile's height at scale k: picture, paddings and the label
        func blockW(_ n: Int, _ k: CGFloat) -> CGFloat { CGFloat(n) * PackTileMetrics.width(for: p, scale: k) + CGFloat(n - 1) * gap }
        func rows(_ n: Int) -> CGFloat { CGFloat((count + n - 1) / n) }
        func fits(_ n: Int, _ k: CGFloat) -> Bool { blockW(n, k) <= aw && rows(n) * tileH(k) + (rows(n) - 1) * gap <= ah }
        var best: (n: Int, s: CGFloat, waste: Int)?
        for n in 3...5 where n <= max(3, count) {
            var s: CGFloat = 2.0
            while s > 1.0, !fits(n, s) { s -= 0.05 }
            s = max(s, 1.0)
            guard fits(n, s) else { continue }
            let waste = Int(rows(n)) * n - count
            if let b = best, b.s > s || (b.s == s && b.waste <= waste) { continue }
            best = (n, s, waste)
        }
        let n: Int, s: CGFloat
        if let best { n = best.n; s = best.s }
        else { n = (3...5).filter { $0 <= max(3, count) && blockW($0, 1.0) <= aw }.max() ?? 3; s = 1.0 }          // nothing fits: the page scrolls
        let tw = PackTileMetrics.width(for: p, scale: s)
        return PadPack(n: n, tw: tw, s: s, blockW: blockW(n, s), ah: ah)
    }

    private func tileItems(_ p: Pack, scale s: CGFloat, width w: CGFloat?, forceClothes: Bool = false) -> [AnyView] {
        let owned = PackBarState.isOwned(p, store: store)
        if forceClothes || tab == 0 || !p.hasTricks {
            return PackTiles.clothingOrder(p).map { l in
                let on = owned ? book.wornPack(wearer, l.slot) == l : shown.contains(l)
                return AnyView(tile(title: l.title, picture: PackArt.image(l), symbol: nil, on: on, badge: .check, label: "\(l.title), \(owned ? (on ? "wearing" : "not wearing") : (on ? "trying on" : "not trying on"))",
                                    id: owned ? "premium-wear-\(l.rawValue)" : "premium-try-\(l.rawValue)", scale: s, width: w) {
                    if owned { toggleWear(l) } else { withAnimation(.easeInOut(duration: 0.15)) { shown = PackTiles.toggledTryOn(shown, l) } }
                })
            }
        }
        return p.tricks.map { t in AnyView(tile(title: t.title, picture: nil, symbol: ShowTrickInfo.symbol(t), on: playing == t, badge: .play, label: "\(t.title), play", id: "premium-play-\(t.rawValue)", scale: s, width: w) { play(t) }) }
    }

    /// Every piece of the pack on view at once (no sideways scrolling): rows of `pad.n`, every tile as tall as the tallest of its row.
    /// The Clothes grid is always laid out (hidden on the Tricks tab), so the area under the switch is the same size on both tabs and the words and the switch never move when the tab changes;
    /// the tricks then fill that same area (`padTrickBlock`).
    @ViewBuilder private func padGrid(_ p: Pack, _ pad: PadPack) -> some View {
        let tricks = !(tab == 0 || !p.hasTricks)
        let items = tileItems(p, scale: pad.s, width: pad.tw, forceClothes: true)
        let rows = stride(from: 0, to: items.count, by: pad.n).map { Array(items[$0 ..< min($0 + pad.n, items.count)].enumerated()) }
        let clothes = Grid(horizontalSpacing: 12, verticalSpacing: 12) {
            ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                GridRow { ForEach(row, id: \.offset) { _, v in v } }
            }
        }
        .fixedSize(horizontal: false, vertical: true)          // (its natural height: the free space goes between the blocks, not into the tiles)
        .frame(width: pad.blockW, alignment: .leading)
        if tricks {
            clothes.hidden().overlay { GeometryReader { g in padTrickBlock(p, size: g.size) } }.frame(maxWidth: .infinity)
        } else {
            clothes.frame(maxWidth: .infinity)
        }
    }

    /// The tricks of a pack filling `size` (the Clothes grid's area): the arrangement (columns) whose cards cover the most of the area, a card at most 300 tall, the block centred in the area.
    private func padTrickBlock(_ p: Pack, size: CGSize) -> some View {
        let n = max(1, p.tricks.count), g: CGFloat = 12, cap: CGFloat = 300
        func card(_ c: Int) -> CGSize {
            let r = (n + c - 1) / c
            return CGSize(width: (size.width - CGFloat(c - 1) * g) / CGFloat(c), height: min(cap, (size.height - CGFloat(r - 1) * g) / CGFloat(r)))
        }
        func score(_ c: Int) -> CGFloat { let s = card(c); return s.width * s.height - abs(s.width - s.height) * 0.01 }          // (the most area; the squarer one on a tie)
        let cols = (1...n).max { score($0) < score($1) } ?? 1
        let cs = card(cols)
        let m = trickCardMetrics(cs)
        var nameW: CGFloat?
        if m.sideways {          // a wide card: every name gets the width of the widest name, so the pictures share one column and the names start on one line
            let fp = UIFont.systemFont(ofSize: m.fs, weight: .heavy), f = fp.fontDescriptor.withDesign(.rounded).map { UIFont(descriptor: $0, size: m.fs) } ?? fp
            let widest = p.tricks.map { ($0.title as NSString).size(withAttributes: [.font: f]).width }.max() ?? 0
            nameW = min(ceil(widest * 1.04) + 2, max(0, cs.width - 24 * sc - m.disc - 28 * m.k))
        }
        let rows = stride(from: 0, to: p.tricks.count, by: cols).map { Array(p.tricks[$0 ..< min($0 + cols, p.tricks.count)]) }
        return VStack(spacing: g) {
            ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                HStack(spacing: g) { ForEach(Array(row.enumerated()), id: \.offset) { _, tr in padTrickCard(title: tr.title, symbol: ShowTrickInfo.symbol(tr), on: playing == tr, id: "premium-play-\(tr.rawValue)", size: cs, nameWidth: nameW) { play(tr) } } }
            }
        }
        .frame(width: size.width, height: size.height)
    }

    /// One trick card of `size`. A wide card (over 1.4 x its height) puts the picture on the left and the name beside it; a squarer one stacks them. Both grow with the card: the picture up to 2 x today's size.
    private func trickCardMetrics(_ size: CGSize) -> (sideways: Bool, disc: CGFloat, k: CGFloat, fs: CGFloat) {
        let base = 66 * sc, sideways = size.width > 1.4 * size.height
        let disc = sideways ? min(base * 2, size.height * 0.62) : min(base * 2, size.width * 0.58, size.height * 0.5)
        let k = max(1, min(2, disc / base))
        return (sideways, disc, k, 13 * sc * k * (sideways ? 1.2 : 0.95))
    }

    private func padTrickCard(title: String, symbol: String, on: Bool, id: String, size: CGSize, nameWidth: CGFloat? = nil, action: @escaping () -> Void) -> some View {
        let (sideways, disc, k, fs) = trickCardMetrics(size)
        let name = Text(title).font(Lux.font(fs, .heavy)).foregroundStyle(Lux.cream).lineLimit(2).minimumScaleFactor(0.6).dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        return Button { AudioHub.shared.uiTap(); action() } label: {
            Group {
                if sideways { HStack(spacing: 28 * k) { PackDiscArt(picture: nil, symbol: symbol, size: disc); name.multilineTextAlignment(.leading).frame(width: nameWidth, alignment: .leading) } }
                else { VStack(spacing: 10 * sc * k) { PackDiscArt(picture: nil, symbol: symbol, size: disc); name.multilineTextAlignment(.center) } }
            }
            .padding(12 * sc).frame(width: size.width, height: size.height)
            .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(on ? Lux.gold.opacity(0.12) : Color.white.opacity(0.07)))
            .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(on ? Lux.gold : Color.white.opacity(0.16), lineWidth: on ? 1.5 : 1))
            .shadow(color: on ? Lux.gold.opacity(0.28) : .clear, radius: 8)
            .overlay(alignment: .topTrailing) {
                Image(systemName: "play.fill").font(.system(size: 9 * sc * k, weight: .black)).foregroundStyle(Lux.ink)
                    .frame(width: 20 * sc * k, height: 20 * sc * k).background(Circle().fill(Lux.gold)).padding(8 * sc * k)
            }
        }
        .buttonStyle(.plain).accessibilityLabel("\(title), play").accessibilityAddTraits(on ? .isSelected : []).accessibilityIdentifier(id)
    }

    private func padPackPage(_ p: Pack, size: CGSize, name: String) -> AnyView {
        let M = min(40, max(24, size.width * 0.03))
        let leftW = (size.width * 0.48).rounded(), rightW = size.width - leftW
        let chipsBottom = max(inset.top, 8) + 3 + 44 + 8          // the Back button and the chips' row
        let free = size.height - chipsBottom - M
        let u = max(0.55, min(free / 290, (leftW - 2 * M) / 300))          // the Jelmiko, pedestal and glow are about 265 x 300 of the stage's 390 x 412 drawing
        let y0 = chipsBottom + (free - 265 * u) / 2 - 143 * u          // the visible part (head top at 143, pill bottom at 408) is centred in the free height
        let lift = y0 - (size.height - 412 * u)
        let barH = 135 * sc / 1.35 + max(inset.bottom, 12) - 24 + 0
        let aw = rightW - max(inset.right, 0) - 2 * M
        let ah = size.height - barH - inset.top - (p.hasTricks ? 176 : 139) - 30          // (30 = a little spare so a row never ends at the bar; the words, and the switch when there is one, take about 139 / 176; the bar about 135)
        var lay = padPackLayout(p, availW: aw, availH: ah)
        let size15 = JFont.scaledSize(15 * sc)
        var f15 = UIFont.systemFont(ofSize: size15, weight: .medium)
        if let d = f15.fontDescriptor.withDesign(.rounded) { f15 = UIFont(descriptor: d, size: size15) }
        let lineH = f15.lineHeight, descH = (p.line as NSString).boundingRect(with: CGSize(width: lay.blockW, height: .greatestFiniteMagnitude), options: .usesLineFragmentOrigin, attributes: [.font: f15], context: nil).height
        if descH > lineH * 1.5 { lay = padPackLayout(p, availW: aw, availH: ah - lineH) }          // (the description wraps to a second line: the header is one line taller, so the grid gets that much less; the 139 / 176 above count one line)
        return AnyView(HStack(spacing: 0) {
            stage(width: leftW, height: size.height, u: u, interactive: true, label: name, lift: lift)
                .overlay(alignment: .top) {
                    HStack(spacing: 12) { backButton; jellyChips }
                        .padding(.top, max(inset.top, 8) + 3).padding(.leading, max(inset.left, 0) + M).padding(.trailing, 8)
                }
                .frame(width: leftW)
            VStack(spacing: 0) {
                ViewThatFits(in: .vertical) {          // everything fits: the words, the grid and the free space above, between and below them in three equal parts; else the block scrolls
                    lowerBlocks(p, compact: true, pad: lay).padding(.trailing, max(inset.right, 0)).padding(.top, inset.top).frame(maxHeight: .infinity)
                    ScrollView(.vertical) { lowerBlocks(p, compact: true, pad: lay).padding(.trailing, max(inset.right, 0)).padding(.top, inset.top).padding(.bottom, 32) }.scrollBounceBehavior(.basedOnSize)
                        .mask(VStack(spacing: 0) { Color.black; LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom).frame(height: 32) })          // (no tile ends in a hard edge above the bar: it fades, so a partly seen row reads as "more below")
                }
                bar(p, bottomInset: max(inset.bottom, 12), trailingInset: max(inset.right, 0), width: lay.blockW + 32)
            }
            .frame(maxWidth: .infinity)
        })
    }

    // MARK: the bar

    /// Pinned, opaque, a 1 pt gold hairline on top. The buy buttons, the quiet capsules and the one line under them (the mockup's exact texts).
    private func bar(_ p: Pack, bottomInset: CGFloat, trailingInset: CGFloat, width: CGFloat? = nil, tight: Bool = false) -> some View {
        let state = PackBarState.of(p, store: store)
        let btnH: CGFloat = (tight ? 44 : 56) * sc
        return VStack(spacing: tight ? 6 : 8) {
            if let message, case .buy = state { Text(message).font(Lux.font(13 * sc, .medium)).foregroundStyle(Lux.cream.opacity(0.85)).multilineTextAlignment(.center) }
            switch state {
            case .buy(let price):
                let layout = dts.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 12)) : AnyLayout(HStackLayout(spacing: 12))
                layout {
                    Button { AudioHub.shared.uiTap(); gateFull = false; gate = true } label: {
                        Text("Buy for \(price)").font(Lux.font(18 * sc, .black)).foregroundStyle(Lux.ink).lineLimit(1).minimumScaleFactor(0.6)
                            .padding(.horizontal, 12).frame(maxWidth: .infinity, minHeight: btnH).background(Capsule().fill(Lux.goldGradient))
                    }
                    .buttonStyle(.plain).disabled(store.isBusy(pack: p)).accessibilityIdentifier("premium-buy")
                    Button { AudioHub.shared.uiTap(); withAnimation(.easeInOut(duration: 0.3)) { route = nil } } label: {
                        Text("Not now").font(Lux.font(18 * sc, .black)).foregroundStyle(Lux.cream).lineLimit(1).minimumScaleFactor(0.6)
                            .padding(.horizontal, 12).frame(maxWidth: .infinity, minHeight: btnH).background(Capsule().strokeBorder(Lux.gold, lineWidth: 1.5))
                    }
                    .buttonStyle(.plain).accessibilityIdentifier("premium-cancel")
                }
                HStack(spacing: 6) {
                    Image(systemName: "creditcard").font(.system(size: 13 * sc, weight: .bold)).foregroundStyle(Lux.gold)
                    Text("Costs real money").font(Lux.font(13 * sc, .bold)).foregroundStyle(Lux.cream)
                }
                .frame(minHeight: 18)
            case .loading:
                quietCapsule("Loading\u{2026}", id: "premium-loading")
            case .unavailable:
                quietCapsule("Not available right now", id: "premium-unavailable")
                Text("Packs can\u{2019}t be bought at the moment.").font(Lux.font(13 * sc, .bold)).foregroundStyle(Lux.cream.opacity(0.72)).frame(minHeight: 18)
            case .pending:
                Label("Waiting for approval", systemImage: "hourglass").font(Lux.font(16 * sc, .heavy)).foregroundStyle(Lux.cream)
                    .frame(maxWidth: .infinity, minHeight: 56 * sc).background(Capsule().fill(Color.white.opacity(0.1))).overlay(Capsule().strokeBorder(Color.white.opacity(0.18), lineWidth: 1))
                    .accessibilityIdentifier("premium-pending")
            case .owned:
                Label("You have this pack", systemImage: "checkmark.seal.fill").font(Lux.font(17 * sc, .heavy)).foregroundStyle(Lux.gold)
                    .frame(maxWidth: .infinity, minHeight: 56 * sc).background(Capsule().fill(Lux.gold.opacity(0.12))).overlay(Capsule().strokeBorder(Lux.gold.opacity(0.5), lineWidth: 1))
                    .accessibilityIdentifier("premium-owned")
                if tab == 1, p.hasTricks {          // (a pack's tricks are not worn: every Jelmiko knows them, as with a trick bought in the Shop)
                    Text("Every Jelmiko knows these tricks.").font(Lux.font(13 * sc, .bold)).foregroundStyle(Lux.cream.opacity(0.72))
                        .multilineTextAlignment(.center).frame(minHeight: 18).accessibilityIdentifier("pack-tricks-line")
                } else {
                    Text("Any of your Jelmiko can wear it.").font(Lux.font(13 * sc, .bold)).foregroundStyle(Lux.cream.opacity(0.72)).frame(minHeight: 18)
                }
            }
        }
        .padding(.top, tight ? 8 : 12).padding(.horizontal, 16).padding(.bottom, bottomInset)
        .frame(maxWidth: width ?? column).frame(maxWidth: .infinity)
        .padding(.trailing, trailingInset)
        .background(Lux.midnight.overlay(alignment: .top) { Rectangle().fill(Lux.gold.opacity(0.3)).frame(height: 1) })
    }

    private func quietCapsule(_ text: String, id: String) -> some View {
        Text(text).font(Lux.font(17 * sc, .heavy)).foregroundStyle(Lux.cream.opacity(0.86))
            .frame(maxWidth: .infinity, minHeight: 56 * sc).background(Capsule().fill(Color.white.opacity(0.1)))
            .overlay(Capsule().strokeBorder(Color.white.opacity(0.18), lineWidth: 1)).accessibilityIdentifier(id)
    }

    // MARK: the Full Game card (the free game keeps one Jelmiko; this is the one-time unlock, Store/FullGame.swift)

    private var fullGameLabel: String {
        if store.isFullGamePending { return "Waiting for approval" }
        if let price = store.fullGamePrice { return "Unlock Full Game \u{00B7} \(price)" }
        return store.productsSettled ? "Not available right now" : "Loading\u{2026}"
    }
    private var fullGameOn: Bool { store.fullGamePrice != nil && !store.isFullGamePending && !store.isFullGameBusy }
    private func openFullGameGate() { AudioHub.shared.uiTap(); gateFull = true; gate = true }
    private func buyFull() async {
        message = nil
        switch await store.buyFullGame() {
        case .success: AudioHub.shared.play(.sparkle, volume: 0.7)
        case .failed, .unavailable: message = "That did not go through. Nothing was bought. Please try again."
        default: break
        }
    }
    private func fullGameButton(ts: CGFloat = 1) -> some View {
        Button { openFullGameGate() } label: {
            Text(fullGameLabel).font(Lux.font(18 * ts, .black)).foregroundStyle(Lux.ink).lineLimit(1).minimumScaleFactor(0.6)
                .padding(.horizontal, 12).frame(maxWidth: .infinity, minHeight: 56 * ts).background(Capsule().fill(Lux.goldGradient)).opacity(fullGameOn ? 1 : 0.55)
        }
        .buttonStyle(.plain).disabled(!fullGameOn).accessibilityIdentifier("premium-fullgame-buy")
    }
    private func costsLine(ts: CGFloat = 1) -> some View {
        HStack(spacing: 6) {
            Image(systemName: "creditcard").font(.system(size: 13 * ts, weight: .bold)).foregroundStyle(Lux.gold)
            Text("Costs real money").font(Lux.font(13 * ts, .bold)).foregroundStyle(Lux.cream)
        }
        .frame(minHeight: 18)
    }
    /// The phone's card, the first thing under the title (hidden once the Full Game is owned).
    @ViewBuilder private func fullGameCard() -> some View {
        if !store.hasFullGame {
            VStack(spacing: 12) {
                VStack(spacing: 4) {
                    Label("Full Game", systemImage: "sparkles").font(Lux.font(24, .black)).foregroundStyle(Lux.cream)
                    Text("Adopt up to three Jelmiko and every colour at the Jelly Spring.").font(Lux.font(15, .medium)).foregroundStyle(Lux.cream.opacity(0.8)).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                }
                fullGameButton()
                costsLine()
            }
            .padding(16).frame(maxWidth: .infinity).background(glass)
            .accessibilityIdentifier("premium-fullgame")
        }
    }
    /// The iPad's banner across the content width: the words at the left, the button and the costs line at the right.
    private func padFullGameBanner(_ f: FrontPad) -> some View {
        HStack(spacing: 24) {
            VStack(alignment: .leading, spacing: 6) {
                Label("Full Game", systemImage: "sparkles").font(Lux.font(24 * f.ts, .black)).foregroundStyle(Lux.cream)
                Text("Adopt up to three Jelmiko and every colour at the Jelly Spring.").font(Lux.font(15 * f.ts, .medium)).foregroundStyle(Lux.cream.opacity(0.8)).lineLimit(2).fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            VStack(spacing: 6) { fullGameButton(ts: f.ts); costsLine(ts: f.ts) }.frame(width: min(420, f.contentW * 0.45))
        }
        .padding(.horizontal, 24).frame(maxHeight: .infinity).background(glass)
        .accessibilityIdentifier("premium-fullgame")
    }

    // MARK: front page

    private func front(size: CGSize, landscape landscapeIn: Bool) -> some View {
        let p = Packs.featured
        let landscape = landscapeIn && !(PadLayout.isPad && size.width < 900)          // an iPad window under 900 points wide keeps the one column (the two phone panes are crushed there)
        let cw = landscape ? (size.width - max(inset.left, 0) - max(inset.right, 0)) * 0.44 : size.width - 32
        let pad = frontPad(size)
        let page: AnyView = pad != nil ? AnyView(padFront(pad!)) : (landscape ? AnyView(phoneSideways(p, cw: cw, size: size)) : AnyView(phoneFront(p, cw: cw, landscape: false)))
        return page
        // The featured Jelmiko turns when dragged sideways. The gesture sits on the list itself and runs together with its scrolling (a gesture on the stage would take the touch from the
        // list), and it only counts a touch that began on the stage: the list keeps every vertical drag.
        .simultaneousGesture(DragGesture(minimumDistance: 6, coordinateSpace: .global).onChanged { v in
            if v.startLocation != frontDragStart { frontDragStart = v.startLocation; lastDrag = .zero; frontSideways = frontStageRect.contains(v.startLocation) && abs(v.translation.width) > abs(v.translation.height) }
            guard frontSideways else { return }
            let dx = v.translation.width - lastDrag.width
            lastDrag = v.translation; camera.drag(dx: Float(dx), dy: 0)
        }.onEnded { _ in lastDrag = .zero; frontDragStart = CGPoint(x: -1, y: -1); if frontSideways { camera.endDrag() }; frontSideways = false })
        .simultaneousGesture(SpatialTapGesture(count: 2, coordinateSpace: .global).onEnded { if frontStageRect.contains($0.location) { camera.returnToStart() } })
        .onAppear {
            #if targetEnvironment(simulator)
            if UserDefaults.standard.object(forKey: "PackFrontScroll") != nil {          // capture aid: `-PackFrontScroll <points>` scrolls the store front that far
                let y = CGFloat(UserDefaults.standard.double(forKey: "PackFrontScroll"))
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { frontScroll.scrollTo(y: y) }
            }
            #endif
        }
    }

    /// Sideways (phone, or an iPad window too narrow for the iPad layout): the left pane is the featured pack as one block centred both ways (the stage shrinks first, the words and the button never), and does not scroll; the right pane scrolls the title and the other packs on its own.
    private func phoneSideways(_ p: Pack, cw: CGFloat, size: CGSize) -> some View {
        let v = 24 + max(max(inset.top, 0), max(inset.bottom, 0))
        return HStack(alignment: .top, spacing: 24) {
            VStack(spacing: 12) {
                Color.clear.frame(maxWidth: .infinity, minHeight: 72, maxHeight: 240).layoutPriority(-1)          // takes all the height the words and the button leave (cap 240)
                    .overlay { GeometryReader { g in
                        Group {
                            if g.size.height >= 160 { padStage(p, width: g.size.width, height: g.size.height, fadeTop: 4, fadeBottom: 24) }          // (the iPad stage: the figure scaled up to fill the box)
                            else {          // (a short box, the smallest phones: the plain drawing, the cap never touches the top)
                                stage(width: g.size.width, height: g.size.height, u: max(0.05, min(g.size.height / 412, g.size.width / 390)), interactive: false, label: "\(JellyRoster.nameOf(wearer)) wearing the \(p.title)")
                                    .accessibilityElement().accessibilityLabel("\(JellyRoster.nameOf(wearer)) wearing the \(p.title)")
                                    .accessibilityHint("Swipe up or down to turn the Jelmiko. Double tap to reset the view.")
                                    .accessibilityAdjustableAction { d in camera.nudge(d == .increment ? 0.5 : -0.5) }
                                    .accessibilityIdentifier("premium-stage")
                                    .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frontStageRect = $0 }
                            }
                        }
                    } }
                VStack(spacing: 4) {
                    Text(p.title).font(Lux.font(24, .black)).foregroundStyle(Lux.cream)
                    Text(p.line).font(Lux.font(15, .medium)).foregroundStyle(Lux.cream.opacity(0.8)).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                    priceLine(p, onDark: true).padding(.top, 4)
                }
                .frame(maxWidth: .infinity).padding(.horizontal, 8).fixedSize(horizontal: false, vertical: true)
                Button { AudioHub.shared.uiTap(); withAnimation(.easeInOut(duration: 0.3)) { route = p.slug } } label: {
                    Text("Look inside").font(Lux.font(18, .heavy)).foregroundStyle(Lux.ink).frame(maxWidth: .infinity, minHeight: 56, maxHeight: 56).background(Capsule().fill(Lux.goldGradient))
                }
                .buttonStyle(.plain).padding(.horizontal, 8).accessibilityIdentifier("premium-featured-open")
            }
            .frame(width: cw, height: max(size.height - 2 * v, 100), alignment: .center)
            .padding(.top, v)
            ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: 24) { header; fullGameCard(); moreAndYours }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.trailing, max(inset.right, 0) + 24).padding(.top, max(inset.top, 8) + 64).padding(.bottom, max(inset.bottom, 16) + 16)
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollPosition($frontScroll)
        }
        .padding(.leading, max(inset.left, 0) + 24)
    }

    /// The phone front page (and an iPad window too narrow for the iPad layout, or at accessibility text sizes): one column, as it always was.
    private func phoneFront(_ p: Pack, cw: CGFloat, landscape: Bool) -> some View {
        ScrollView(.vertical) {
            Group {
                if landscape {
                    HStack(alignment: .top, spacing: 24) {
                        VStack(alignment: .leading, spacing: 16) { featured(p, width: cw) }.frame(width: cw)
                        VStack(alignment: .leading, spacing: 24) { header; fullGameCard(); moreAndYours }.frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .padding(.leading, max(inset.left, 0) + 24).padding(.trailing, max(inset.right, 0) + 24).padding(.top, max(inset.top, 8) + 64)
                } else {
                    VStack(alignment: .leading, spacing: 24) {
                        header
                        fullGameCard()
                        featured(p, width: cw)
                        moreAndYours
                    }
                    .padding(.horizontal, 16).padding(.top, inset.top + 64)
                    .frame(maxWidth: column)
                }
            }
            .padding(.bottom, max(inset.bottom, 16) + 16).frame(maxWidth: .infinity)
        }
        .scrollBounceBehavior(.basedOnSize)
        .scrollPosition($frontScroll)
    }

    // MARK: iPad front page (the wireframe: a header row across the page; two panes sideways, a banner and a 2-column grid upright)

    struct FrontPad {
        var W: CGFloat, H: CGFloat, ml: CGFloat, mr: CGFloat, ts: CGFloat, G: CGFloat, top: CGFloat, bottom: CGFloat, sideways: Bool
        /// The Full Game banner's height plus its gap, when it is shown (0 once owned): the body starts that much lower, so the row arithmetic below keeps filling the rest.
        var extraTop: CGFloat = 0
        var bannerH: CGFloat { 96 * ts }
        var contentW: CGFloat { W - ml - mr }
        var titleH: CGFloat { ceil(30 * ts * 1.22) }
        var subH: CGFloat { ceil(14 * ts * 1.3) }
        var bodyTop: CGFloat { top + 24 + titleH + 8 + subH + 24 + extraTop }
        var moreH: CGFloat { ceil(18 * ts * 1.25) + 12 }          // "More packs" line + the gap under it
        var nonDisc: CGFloat { 40 + 70 * ts }          // a grid card's height without the pictures: padding 32, name, count, status line and two gaps
        var floorRow: CGFloat { ceil(141 + (ts - 1.1) * 50) }          // the review's smallest row: 141 at ts 1.1, 146 at ts 1.2 (name, count, one picture of about 24 to 36 points, status line, 16-point padding all round)
    }

    /// nil = the phone layout (every iPhone, accessibility text sizes, an iPad window under 640 points of content width).
    private func frontPad(_ size: CGSize) -> FrontPad? {
        guard PadLayout.isPad, !dts.isAccessibilitySize else { return nil }
        let W = size.width, H = size.height, short = min(W, H)
        let M = min(40, max(24, W * 0.03))
        let sideways = W >= 900 && W > H
        guard sideways || W - 2 * M >= 640 else { return nil }
        let ts: CGFloat = short < 700 ? 1 : min(1.2, max(1.0, 1.1 + (short - 744) / 288 * 0.1))
        var f = FrontPad(W: W, H: H, ml: M + max(inset.left, 0), mr: M + max(inset.right, 0), ts: ts, G: W >= 1000 ? 24 : 16, top: inset.top, bottom: max(inset.bottom, 24), sideways: sideways)
        if !store.hasFullGame { f.extraTop = f.bannerH + 16 }
        return f
    }

    private func padHeader(_ f: FrontPad) -> some View {
        HStack(alignment: .top, spacing: 16) {
            VStack(alignment: .leading, spacing: 8) {
                Text("Premium packs").font(Lux.font(30 * f.ts, .black)).foregroundStyle(Lux.cream).lineLimit(1).accessibilityAddTraits(.isHeader)
                HStack(spacing: 6) {
                    Image(systemName: "creditcard.fill").font(.system(size: 12 * f.ts, weight: .bold))
                    Text("Packs here cost real money.").font(Lux.font(14 * f.ts, .bold))
                }
                .foregroundStyle(Lux.gold).accessibilityElement(children: .combine)
            }
            Spacer(minLength: 8)
            Button { AudioHub.shared.uiTap(); close() } label: {
                Image(systemName: "xmark").font(.system(size: 16, weight: .black)).foregroundStyle(Lux.cream)
                    .frame(width: 44, height: 44).background(Circle().fill(Color.white.opacity(0.14))).overlay(Circle().strokeBorder(Lux.gold.opacity(0.5), lineWidth: 0.75))
            }
            .buttonStyle(.plain).offset(y: (f.titleH - 44) / 2).accessibilityLabel("Close").accessibilityIdentifier("premium-close")
        }
        .padding(.leading, f.ml).padding(.trailing, f.mr).padding(.top, f.top + 24)
    }

    private func padFront(_ f: FrontPad) -> some View {
        let p = Packs.featured
        let tailH: CGFloat = 16 + 56 + 12 + 44          // (even pack count only) the Yours row + Restore under the grid
        let n = Packs.all.count, rows = max(1, (n + 1) / 2), odd = n % 2 == 1          // (the cards: the other packs and the bundle card in front of them)
        let paneH = f.H - f.bodyTop - f.bottom
        return ZStack(alignment: .topLeading) {
            if f.sideways {
                let lw = 0.42 * (f.contentW - f.G), rw = f.contentW - f.G - lw
                let cardW = (rw - f.G) / 2
                let free = paneH - f.moreH - CGFloat(rows - 1) * f.G - (odd ? 0 : tailH)
                let rowH = min(228, max(f.floorRow, floor(free / CGFloat(rows))))
                let blockH = odd ? min(paneH, f.moreH + CGFloat(rows) * rowH + CGFloat(rows - 1) * f.G) : paneH          // an odd count: both panes are one block as high as the grid, centred between the lines
                HStack(alignment: .top, spacing: f.G) {
                    padFeaturedPane(p, f, width: lw, height: blockH).frame(width: lw, height: paneH, alignment: .center)
                    ScrollView(.vertical) {
                        VStack(alignment: .leading, spacing: 0) {
                            padMoreGrid(f, rowH: rowH, cardW: cardW, lastCell: odd).padding(.bottom, odd ? 0 : 16)
                            if !odd {
                                Spacer(minLength: 0)
                                yoursBlock(f, rowH: rowH, cardW: cardW, single: false)
                                restoreRow.padding(.top, 12)
                            }
                        }
                        .frame(maxWidth: .infinity, minHeight: paneH, alignment: odd ? .center : .topLeading)
                    }
                    .scrollBounceBehavior(.basedOnSize).scrollPosition($frontScroll)
                    .frame(width: rw, height: paneH)
                }
                .padding(.leading, f.ml).padding(.top, f.bodyTop)
            } else {
                let side = 0.88 * max(0.49 * f.contentW, f.contentW - 24 - 480)          // (a little under the old square so the words column, centred against the stage, leaves no empty band over about 40 points above or below it; "Look inside" still ends on the right margin)
                let cardW = (f.contentW - f.G) / 2
                let free = paneH - side - 24 - f.moreH - CGFloat(rows - 1) * f.G - (odd ? 0 : tailH)
                let rowH = min(228, max(f.floorRow, floor(free / CGFloat(rows))))
                ScrollView(.vertical) {
                    VStack(alignment: .leading, spacing: 0) {
                        padBanner(p, f, side: side)
                        padMoreGrid(f, rowH: rowH, cardW: cardW, lastCell: odd).padding(.top, 24).padding(.bottom, odd ? 0 : 16)
                        if !odd {
                            yoursBlock(f, rowH: rowH, cardW: cardW, single: false)
                            restoreRow.padding(.top, 12)
                        }
                    }
                    .padding(.horizontal, 0).frame(width: f.contentW, alignment: .topLeading)
                    .padding(.bottom, f.bottom)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(.leading, f.ml)
                }
                .scrollBounceBehavior(.basedOnSize).scrollPosition($frontScroll)
                .padding(.top, f.bodyTop)
            }
            if !store.hasFullGame { padFullGameBanner(f).frame(width: f.contentW, height: f.bannerH).padding(.leading, f.ml).padding(.top, f.bodyTop - f.extraTop) }
            padHeader(f).frame(width: f.W, alignment: .topLeading)
        }
        .frame(width: f.W, height: f.H, alignment: .topLeading)
    }

    /// The stage on the iPad front: the 390 x 412 drawing is scaled up (never past what the stage can hold: the figure's cap 12 points under the top, the glow inside the width) and lowered as far as the floor glow still fits inside the frame (no hard cut). The figure then fills about 85% of the stage instead of 65%.
    private func padStage(_ p: Pack, width: CGFloat, height: CGFloat, fadeTop: CGFloat = 24, fadeBottom: CGFloat = 48) -> some View {
        let u0 = height / 412
        let k = max(1, min(1.37, (width - 16) / (275 * u0), (height - 16) / (300.5 * u0)))
        let ue = u0 * k
        return stage(width: width, height: height, u: ue, interactive: false, label: "\(JellyRoster.nameOf(wearer)) wearing the \(p.title)", lift: max(0, 18 * ue - 4))
            .mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: min(0.2, fadeTop / max(height, 1))), .init(color: .black, location: max(0.7, 1 - fadeBottom / max(height, 1))), .init(color: .clear, location: 1)], startPoint: .top, endPoint: .bottom))          // (the stage's top 24 and bottom 48 points fade out: no hard edge of the box, no flat cut of the floor glow)
            .accessibilityElement().accessibilityLabel("\(JellyRoster.nameOf(wearer)) wearing the \(p.title)")
            .accessibilityHint("Swipe up or down to turn the Jelmiko. Double tap to reset the view.")
            .accessibilityAdjustableAction { d in camera.nudge(d == .increment ? 0.5 : -0.5) }
            .accessibilityIdentifier("premium-stage")
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frontStageRect = $0 }
    }

    private func padOpenButton(_ p: Pack, _ f: FrontPad, width: CGFloat, k: CGFloat = 1, cap: CGFloat = 480) -> some View {
        Button { AudioHub.shared.uiTap(); withAnimation(.easeInOut(duration: 0.3)) { route = p.slug } } label: {
            Text("Look inside").font(Lux.font(18 * f.ts * k, .heavy)).foregroundStyle(Lux.ink).frame(maxWidth: .infinity, minHeight: 56 * k).background(Capsule().fill(Lux.goldGradient))
        }
        .buttonStyle(.plain).frame(width: min(cap, width)).accessibilityIdentifier("premium-featured-open")
    }

    /// Sideways, the left pane: the featured pack as one block exactly `height` high (the grid's block): the stage takes what the words and the button leave (never under 240).
    private func padFeaturedPane(_ p: Pack, _ f: FrontPad, width: CGFloat, height: CGFloat) -> some View {
        VStack(spacing: 0) {
            Color.clear.frame(maxWidth: .infinity, minHeight: 240, maxHeight: .infinity)
                .overlay { GeometryReader { g in padStage(p, width: g.size.width, height: g.size.height) } }
            Text(p.title).font(Lux.font(24 * f.ts, .black)).foregroundStyle(Lux.cream).padding(.top, 16)
            Text(p.line).font(Lux.font(15 * f.ts, .medium)).foregroundStyle(Lux.cream.opacity(0.8)).multilineTextAlignment(.center).lineLimit(2).padding(.top, 8)
            priceLine(p, onDark: true, ts: f.ts).padding(.top, 8)
            padOpenButton(p, f, width: width).padding(.top, 16)
        }
        .frame(width: width, height: height)
    }

    /// Upright: the featured pack as one banner across the content width: the stage square at the left, the words and the button centred against it.
    private func padBanner(_ p: Pack, _ f: FrontPad, side: CGFloat) -> some View {
        let k: CGFloat = 1.9, kb: CGFloat = 1.45          // the words and the button are drawn 1.45 x bigger beside the stage, so the column is as tall as the stage and no dark band is left above and below it
        return HStack(alignment: .center, spacing: 24) {
            padStage(p, width: side, height: side).frame(width: side, height: side)
            VStack(alignment: .leading, spacing: 8 * k) {
                Text(p.title).font(Lux.font(24 * f.ts * k, .black)).foregroundStyle(Lux.cream)
                Text(p.line).font(Lux.font(15 * f.ts * k, .medium)).foregroundStyle(Lux.cream.opacity(0.8)).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                priceLine(p, onDark: true, ts: f.ts * k)
                padOpenButton(p, f, width: f.contentW - side - 24, k: kb, cap: 640).padding(.top, 8 * k)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    /// "More packs" and the grid of two columns. With an odd number of cards the empty cell beside the last card holds "Yours" and "Restore purchases".
    @ViewBuilder private func padMoreGrid(_ f: FrontPad, rowH: CGFloat, cardW: CGFloat, lastCell: Bool) -> some View {
        if Packs.all.count > 1 {
            VStack(alignment: .leading, spacing: 12) {
                Text("More packs").font(Lux.font(18 * f.ts, .heavy)).foregroundStyle(Lux.cream).accessibilityAddTraits(.isHeader)
                LazyVGrid(columns: [GridItem(.fixed(cardW), spacing: f.G), GridItem(.fixed(cardW))], alignment: .leading, spacing: f.G) {
                    padBundleCard(f, rowH: rowH, cardW: cardW)
                    ForEach(Packs.all.dropFirst()) { padPackCard($0, f, rowH: rowH, cardW: cardW) }
                    if lastCell {
                        VStack(alignment: .leading, spacing: 0) {          // one card the size of the cell: Yours on top, the opened list between (it scrolls inside), Restore at the bottom
                            yoursBlock(f, rowH: max(100, rowH - 40), cardW: cardW - 32, single: true)
                            if yoursOpen { Spacer(minLength: 0) } else { padYoursMiddle(f) }
                            restoreRow
                        }
                        .padding(.horizontal, 16).padding(.top, 16).padding(.bottom, 2)
                        .frame(width: cardW, height: rowH, alignment: .topLeading).background(glass)
                    }
                }
            }
        }
    }

    /// The free middle of the Yours card while its list is closed: nothing owned = a bag and one line; packs owned = their names (the symbol and line go first when the cell is too short).
    private func padYoursMiddle(_ f: FrontPad) -> some View {
        let mine = Packs.all.filter { store.owns(pack: $0) }
        let muted = Lux.cream.opacity(0.72)
        let line = Text(mine.isEmpty ? "Packs you buy show up here." : mine.map(\.title).joined(separator: ", "))
            .font(Lux.font(15 * f.ts, .medium)).foregroundStyle(muted).multilineTextAlignment(.center).lineLimit(3).minimumScaleFactor(0.8)
        return ViewThatFits(in: .vertical) {
            VStack(spacing: 8) { Image(systemName: "bag").font(.system(size: 40, weight: .regular)).foregroundStyle(muted).accessibilityHidden(true); line }
            line
            Color.clear.frame(height: 1)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    /// Picture size and count for a grid card: as big as the row allows (at most 100), as many as fit in the card's width (never fewer than three, never more than the pack has).
    private func padDiscs(_ f: FrontPad, rowH: CGFloat, cardW: CGFloat, items: Int) -> (d: CGFloat, n: Int) {
        let dmax = max(22, min(100, floor(rowH - f.nonDisc)))
        let inner = cardW - 32
        let n = max(min(3, items), min(items, Int(((inner + 12) / (dmax + 12)).rounded())))
        let d = min(dmax, (inner - 12 * CGFloat(n - 1)) / CGFloat(n))          // the row of pictures fills the card's inner width
        return (d, n)
    }

    /// A grid card: name and count line, the item pictures, then the price / status line on the same left edge. The whole card is the button.
    private func padPackCard(_ p: Pack, _ f: FrontPad, rowH: CGFloat, cardW: CGFloat) -> some View {
        let items = PackTiles.clothingOrder(p)
        let (d, n) = padDiscs(f, rowH: rowH, cardW: cardW, items: items.count)
        return Button { AudioHub.shared.uiTap(); withAnimation(.easeInOut(duration: 0.3)) { route = p.slug } } label: {
            VStack(alignment: .leading, spacing: 0) {
                Text(p.title).font(Lux.font(17 * f.ts, .black)).foregroundStyle(Lux.cream).lineLimit(1).minimumScaleFactor(0.8)
                Text(PackText.count(p)).font(Lux.font(13 * f.ts, .bold)).foregroundStyle(Lux.cream.opacity(0.72)).lineLimit(1).padding(.top, 4)
                Spacer(minLength: 8)
                HStack(spacing: 12) { ForEach(Array(items.prefix(n)), id: \.self) { disc($0, size: d) } }
                Spacer(minLength: 8)
                priceLine(p, onDark: true, ts: f.ts, compact: true).lineLimit(1).minimumScaleFactor(0.8)
            }
            .padding(16).frame(maxWidth: .infinity, minHeight: rowH, maxHeight: rowH, alignment: .topLeading).background(glass)
        }
        .buttonStyle(.plain).accessibilityIdentifier("premium-card-\(p.slug)")
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Premium packs").font(Lux.font(30, .black)).foregroundStyle(Lux.cream).accessibilityAddTraits(.isHeader)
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

    @ViewBuilder private var moreAndYours: some View {
        if Packs.all.count > 1 {
            VStack(alignment: .leading, spacing: 12) {
                Text("More packs").font(Lux.font(18, .heavy)).foregroundStyle(Lux.cream).accessibilityAddTraits(.isHeader)
                bundleCard
                ForEach(Packs.all.dropFirst()) { packCard($0) }
            }
        }
        yours
        restoreRow
    }

    private func featured(_ p: Pack, width: CGFloat) -> some View {
        VStack(spacing: 12) {
            stage(width: width, height: 240, u: 240 / 412, interactive: false, label: "\(JellyRoster.nameOf(wearer)) wearing the \(p.title)")
                .accessibilityElement().accessibilityLabel("\(JellyRoster.nameOf(wearer)) wearing the \(p.title)")
                .accessibilityHint("Swipe up or down to turn the Jelmiko. Double tap to reset the view.")
                .accessibilityAdjustableAction { d in camera.nudge(d == .increment ? 0.5 : -0.5) }
                .accessibilityIdentifier("premium-stage")
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frontStageRect = $0 }
            VStack(spacing: 4) {
                Text(p.title).font(Lux.font(24, .black)).foregroundStyle(Lux.cream)
                Text(p.line).font(Lux.font(15, .medium)).foregroundStyle(Lux.cream.opacity(0.8)).multilineTextAlignment(.center)
                priceLine(p, onDark: true).padding(.top, 4)
            }
            .padding(.horizontal, 16)
            Button { AudioHub.shared.uiTap(); withAnimation(.easeInOut(duration: 0.3)) { route = p.slug } } label: {
                Text("Look inside").font(Lux.font(18, .heavy)).foregroundStyle(Lux.ink).frame(maxWidth: .infinity, minHeight: 56).background(Capsule().fill(Lux.goldGradient))
            }
            .buttonStyle(.plain).padding(.horizontal, 16).accessibilityIdentifier("premium-featured-open")
        }
    }

    /// "$2.99 · Costs real money", or "Not available right now" when StoreKit has no such product. Never a made-up price.
    @ViewBuilder private func priceLine(_ p: Pack, onDark: Bool = false, ts: CGFloat = 1, compact: Bool = false) -> some View {
        let main = onDark ? Lux.cream : Lux.ink, soft = onDark ? Lux.cream.opacity(0.72) : Lux.inkSoft
        if store.owns(pack: p) {
            Label("Yours", systemImage: "checkmark.seal.fill").font(Lux.font((compact ? 14 : 15) * ts, .heavy)).foregroundStyle(Lux.gold)
        } else if let price = store.price(for: p) {
            HStack(spacing: 6) {
                Text(price).font(Lux.font((compact ? 15 : 18) * ts, .black)).foregroundStyle(main)
                Text("\u{00B7} Costs real money").font(Lux.font(13 * ts, .bold)).foregroundStyle(soft)
            }
            .accessibilityElement(children: .combine).accessibilityLabel("\(price). Costs real money.")
        } else if !store.productsSettled {
            Text("Loading\u{2026}").font(Lux.font((compact ? 13 : 14) * ts, .bold)).foregroundStyle(soft)
        } else {
            Text("Not available right now").font(Lux.font((compact ? 13 : 14) * ts, .bold)).foregroundStyle(soft)
        }
    }

    private var glass: some View {
        RoundedRectangle(cornerRadius: 24, style: .continuous).fill(Color.white.opacity(0.07))
            .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).strokeBorder(Lux.gold.opacity(0.35), lineWidth: 1))
    }

    private func packCard(_ p: Pack) -> some View {
        Button { AudioHub.shared.uiTap(); withAnimation(.easeInOut(duration: 0.3)) { route = p.slug } } label: {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 8) {
                    Text(p.title).font(Lux.font(18, .black)).foregroundStyle(Lux.cream)
                    Text(PackText.count(p)).font(Lux.font(13, .bold)).foregroundStyle(Lux.cream.opacity(0.72))
                    HStack(spacing: 8) { ForEach(Array(PackTiles.clothingOrder(p).prefix(3)), id: \.self) { disc($0) } }
                }
                Spacer(minLength: 8)
                cardPrice(p)
            }
            .padding(16).frame(maxWidth: .infinity, minHeight: 76).background(glass)
        }
        .buttonStyle(.plain).accessibilityIdentifier("premium-card-\(p.slug)")
    }

    // MARK: the Jelmiko bundle card (first in the list; opens the cash Jelly Spring page)

    private var bundleSpeciesShown: [Int] { [JellyRoster.teddyID, JellyRoster.pearlID, JellyRoster.pandaID] }
    private func bundleDot(_ species: Int, size: CGFloat) -> some View {
        Circle().fill(SpeciesInfo.of(species).look.dot).frame(width: size, height: size).overlay(Circle().strokeBorder(Color.white, lineWidth: max(2, size / 12))).accessibilityHidden(true)
    }
    private var bundleA11y: String { "The Jelly Spring, \(SpringLineup.onSale.count) Jelmiko, \(PremiumCardState.cardSpoken(store.cardPhase))" }
    /// Right-hand words of the card (the same words the pack cards use): "Loading" until a product request has finished, "Costs real money" once an on-sale Jelmiko has a price, "Not available right now" only after a request finished with none.
    @ViewBuilder private func bundleState(ts: CGFloat = 1, stacked: Bool) -> some View {
        let phase = store.cardPhase
        if phase == .loaded {
            Label(PremiumCardState.cardText(phase), systemImage: "creditcard").font(Lux.font((stacked ? 13 : 13) * ts, .bold)).foregroundStyle(Lux.cream.opacity(0.72)).multilineTextAlignment(.trailing)
        } else {
            Text(PremiumCardState.cardText(phase)).font(Lux.font((stacked ? 14 : 13) * ts, .bold)).foregroundStyle(Lux.cream.opacity(0.72)).multilineTextAlignment(.trailing)
        }
    }

    private var bundleCard: some View {
        Button { AudioHub.shared.uiTap(); withAnimation(.easeInOut(duration: 0.3)) { route = SkinPackPage.route } } label: {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("The Jelly Spring").font(Lux.font(18, .black)).foregroundStyle(Lux.cream).lineLimit(1).minimumScaleFactor(0.7)
                    Text("\(SpringLineup.onSale.count) Jelmiko").font(Lux.font(13, .bold)).foregroundStyle(Lux.cream.opacity(0.72))
                    HStack(spacing: 8) { ForEach(bundleSpeciesShown, id: \.self) { bundleDot($0, size: 36) } }
                }
                Spacer(minLength: 8)
                bundleState(stacked: true).frame(maxWidth: 150, alignment: .trailing).layoutPriority(-1)
            }
            .padding(16).frame(maxWidth: .infinity, minHeight: 76).background(glass)
        }
        .buttonStyle(.plain).accessibilityElement(children: .ignore).accessibilityLabel(bundleA11y).accessibilityAddTraits(.isButton).accessibilityIdentifier("premium-card-bundle")
    }

    private func padBundleCard(_ f: FrontPad, rowH: CGFloat, cardW: CGFloat) -> some View {
        let (d, n) = padDiscs(f, rowH: rowH, cardW: cardW, items: 3)
        return Button { AudioHub.shared.uiTap(); withAnimation(.easeInOut(duration: 0.3)) { route = SkinPackPage.route } } label: {
            VStack(alignment: .leading, spacing: 0) {
                Text("The Jelly Spring").font(Lux.font(17 * f.ts, .black)).foregroundStyle(Lux.cream).lineLimit(1).minimumScaleFactor(0.8)
                Text("\(SpringLineup.onSale.count) Jelmiko").font(Lux.font(13 * f.ts, .bold)).foregroundStyle(Lux.cream.opacity(0.72)).lineLimit(1).padding(.top, 4)
                Spacer(minLength: 8)
                HStack(spacing: 12) { ForEach(Array(bundleSpeciesShown.prefix(n)), id: \.self) { bundleDot($0, size: d) } }
                Spacer(minLength: 8)
                bundleState(ts: f.ts, stacked: false).lineLimit(1).minimumScaleFactor(0.8)
            }
            .padding(16).frame(maxWidth: .infinity, minHeight: rowH, maxHeight: rowH, alignment: .topLeading).background(glass)
        }
        .buttonStyle(.plain).accessibilityElement(children: .ignore).accessibilityLabel(bundleA11y).accessibilityAddTraits(.isButton).accessibilityIdentifier("premium-card-bundle")
    }

    /// The card's price, stacked at the right so "Costs real money" never wraps beside it.
    @ViewBuilder private func cardPrice(_ p: Pack) -> some View {
        if !store.owns(pack: p), let price = store.price(for: p) {
            VStack(alignment: .trailing, spacing: 2) {
                Text(price).font(Lux.font(18, .black)).foregroundStyle(Lux.cream)
                Text("Costs real money").font(Lux.font(13, .bold)).foregroundStyle(Lux.cream.opacity(0.72))
            }
            .accessibilityElement(children: .combine).accessibilityLabel("\(price). Costs real money.")
        } else { priceLine(p, onDark: true).multilineTextAlignment(.trailing) }
    }

    private func disc(_ l: WearLook, size: CGFloat = 36) -> some View {
        PackDiscArt(picture: PackArt.image(l), size: size)
    }

    private var yours: some View { yoursBlock(nil, rowH: 0, cardW: 0, single: false) }

    private func yoursBlock(_ f: FrontPad?, rowH: CGFloat, cardW: CGFloat, single: Bool) -> some View {
        let mine = Packs.all.filter { store.owns(pack: $0) }
        return VStack(alignment: .leading, spacing: 12) {
            Button { AudioHub.shared.uiTap(); withAnimation(.easeInOut(duration: 0.25)) { yoursOpen.toggle() } } label: {
                HStack {
                    Text("Yours").font(Lux.font(18, .heavy)).foregroundStyle(Lux.cream)
                    Text("\(mine.count)").font(Lux.font(14, .bold)).foregroundStyle(Lux.gold)
                    Spacer()
                    Image(systemName: "chevron.down").rotationEffect(.degrees(yoursOpen ? 180 : 0)).foregroundStyle(Lux.gold)
                }
                .padding(.horizontal, single ? 0 : 16).frame(minHeight: 56).background { if !single { glass } }.contentShape(Rectangle())
            }
            .buttonStyle(.plain).accessibilityIdentifier("premium-yours")
            if yoursOpen {
                if mine.isEmpty { Text("Nothing yet.").font(Lux.font(14, .medium)).foregroundStyle(Lux.cream.opacity(0.75)).padding(.horizontal, single ? 0 : 16) }
                if let f, single {
                    ScrollView(.vertical) { VStack(spacing: f.G) { ForEach(mine) { padPackCard($0, f, rowH: rowH, cardW: cardW) } } }          // (in the grid's empty cell: one column of cards under the row, scrolling inside the cell)
                } else if let f {
                    LazyVGrid(columns: [GridItem(.fixed(cardW), spacing: f.G), GridItem(.fixed(cardW))], alignment: .leading, spacing: f.G) { ForEach(mine) { padPackCard($0, f, rowH: rowH, cardW: cardW) } }
                } else {
                    ForEach(mine) { packCard($0) }
                }
            }
        }
    }

    private var restoreRow: some View {
        VStack(spacing: 4) {
            Button {
                AudioHub.shared.uiTap(); restoring = true
                Task { let ok = await store.restore(); restoring = false; message = ok ? "Your packs are restored." : "Could not check right now. Please try again." }
            } label: {
                Text(restoring ? "Restoring\u{2026}" : "Restore purchases").font(Lux.font(15, .bold)).foregroundStyle(Lux.cream.opacity(0.8)).underline().frame(minWidth: 44, minHeight: 44)
            }
            .buttonStyle(.plain).disabled(restoring).accessibilityIdentifier("premium-restore")
            if let message { Text(message).font(Lux.font(13, .medium)).foregroundStyle(Lux.cream.opacity(0.85)).multilineTextAlignment(.center) }
        }
        .frame(maxWidth: .infinity)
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
        camera.returnToStart()          // the trick is seen from the start view (a sideways trick then travels across the picture), and the follow below keeps him over the pedestal
        follow(b, trick: t, model: m)
        b.commandedDizzyEnd = t == .dizzySpin
        b.previewMoveReq = .idle(k)
        Task { @MainActor in
            for _ in 0..<40 {
                try? await Task.sleep(nanoseconds: 500_000_000)
                guard model === m, !m.paused else { if model !== m { playing = nil }; return }          // (his stage was rebuilt: no trick is on any more)
                if let br = m.care.brainFor(0), br.idleState.kind != nil || { if case .none = br.script { return false }; return true }() { continue }
                m.care.brainFor(0)?.previewSettle(); m.care.previewFaceCamera(); playing = nil; camera.returnToStart(); return
            }
            playing = nil
        }
    }

    /// A trick that travels (the moonwalk glides about a body-and-a-quarter backward, then walks back): the camera's target follows his root sideways, so on the stage he stays over the pedestal and the
    /// trick plays in place (what a moonwalk is). Only the page's own camera moves (`PhotoCam.pan`); the trick itself plays exactly as everywhere else.
    private func follow(_ b: BlobBrain, trick t: VoiceTrick, model m: MelonModel) {
        let mark = b.previewMark ?? SIMD2(b.px, b.pz)
        let base = GameCamera.focusPose(aspect: 1)
        let v = base.eye - base.target, y0 = atan2f(v.x, v.z)
        Task { @MainActor in
            while playing == t, model === m, !m.paused {
                let y = y0 + PhotoCam.yaw
                let d = SIMD2(b.px, b.pz) - mark
                PhotoCam.pan.x = max(-PhotoCam.panX, min(PhotoCam.panX, d.x * cosf(y) - d.y * sinf(y)))
                try? await Task.sleep(nanoseconds: 16_000_000)
            }
            PhotoCam.pan = .zero
        }
    }

    /// Capture aid (simulator only): `-PackOpen <slug>` (read by the host too, which opens the store at launch) opens that pack's page; `-PackTab tricks` the Tricks tab; `-PackTry a,b` tries those pieces on;
    /// `-PackPlay <index>` plays that trick once the Jelmiko stands. One launch, one picture.
    private func captureLaunch() {
        #if targetEnvironment(simulator)
        let d = UserDefaults.standard
        guard let slug = d.string(forKey: "PackOpen"), route == nil, Packs.pack(slug: slug) != nil else { return }
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 300_000_000)
            route = slug
            try? await Task.sleep(nanoseconds: 400_000_000)
            if d.string(forKey: "PackTab") == "tricks" { tab = 1 }
            if let list = d.string(forKey: "PackTry"), let p = Packs.pack(slug: slug) { shown = Set(list.split(separator: ",").compactMap { WearLook(rawValue: String($0)) }.filter { p.clothing.contains($0) }) }
        }
        #endif
    }

    /// Capture aid (simulator only): `-PackCaptureYaw <radians>` / `-PackCapturePitch <radians>` set the camera once the Jelmiko is up.
    private func captureView() {
        #if targetEnvironment(simulator)
        let d = UserDefaults.standard
        if d.object(forKey: "PackCaptureYaw") != nil { PhotoCam.yaw = PackCamera.startYaw + d.float(forKey: "PackCaptureYaw") }
        if d.object(forKey: "PackCapturePitch") != nil { PhotoCam.pitch = d.float(forKey: "PackCapturePitch") }
        if d.object(forKey: "PackCaptureZoom") != nil { PhotoCam.zoom = d.float(forKey: "PackCaptureZoom") }
        if d.object(forKey: "PackPlay") != nil, let p = pack {
            let i = d.integer(forKey: "PackPlay")
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 2_500_000_000)
                if p.tricks.indices.contains(i) { play(p.tricks[i]) }
            }
        }
        #endif
    }

    private func refreshDress() {
        guard let m = model else { return }
        let owned = pack.map { PackBarState.isOwned($0, store: store) } ?? false
        let live = book.saved.worn[String(wearer)] ?? [:]          // (the live book: read only here; an owned pack shows what he really wears, a pack piece included)
        let base = PackOutfit.base(owned: owned, live: live)
        let looks = PackOutfit.looks(pack: pack, owned: owned, shown: shown)
        PremiumDress.apply(m, base: base, looks: looks)
    }
}

/// The stage's few specks of gold dust, in the mockup's places (inside the stage only, never near text or buttons).
private struct PackDust: View {
    let u: CGFloat
    let reduce: Bool
    private static let dots: [(x: CGFloat, y: CGFloat, d: CGFloat, o: Double)] = [(46, 152, 4, 0.7), (338, 130, 3, 0.6), (58, 270, 3, 0.5), (330, 238, 5, 0.75), (300, 112, 2, 0.6)]
    var body: some View {
        TimelineView(.animation(paused: reduce)) { ctx in
            let t = reduce ? 0 : ctx.date.timeIntervalSinceReferenceDate
            ZStack(alignment: .topLeading) {
                ForEach(Array(Self.dots.enumerated()), id: \.offset) { i, d in
                    Circle().fill(Lux.gold).frame(width: d.d * u, height: d.d * u)
                        .opacity(d.o * (reduce ? 1 : 0.75 + 0.25 * sin(t * 0.9 + Double(i) * 1.7)))
                        .offset(x: d.x * u, y: d.y * u)
                }
            }
        }
        .allowsHitTesting(false).accessibilityHidden(true)
    }
}

/// Where the 3D Jelmiko sits in its square frame (calibrated on captures): the frame's side in mockup points, and where the feet stand in it.
enum PackStageGeometry {
    static let frame: CGFloat = 420
    /// The camera's start zoom: the mockup's size, further back for a Jelmiko with antennae (Matcha) and for a pack with a tall head piece (the heart boppers) so nothing reaches the top row.
    static func zoom(for p: Pack?, wearer: Int, crowded: Bool = false) -> Float {
        let base = zoomBase(for: p, wearer: wearer)
        return crowded ? base * 1.7 : base          // (big text: the stage is short, so the Jelmiko stands smaller and clear of the top row)
    }
    private static func zoomBase(for p: Pack?, wearer: Int) -> Float {
        let tall = p?.clothing.contains(.heartBoppers) == true, antennae = JellyRoster.species(wearer) == 2
        return tall && antennae ? 2.2 : (tall ? 2.0 : (antennae ? 1.85 : 1.65))
    }
    /// At a zoom the feet stand at this fraction of the frame's height (the camera looks at the Jelmiko's middle, so the feet's distance below it shrinks with the zoom).
    static func feetFraction(zoom: Float) -> CGFloat { 0.5 + 0.3835 / CGFloat(zoom) }
}
