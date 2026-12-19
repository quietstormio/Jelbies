//
//  ParkChrome.swift
//  The park outing's screen furniture: the picker (who comes along), the white veil, the top bar (the Park chip, the Drops pill, a dot per visitor), a visitor's card
//  (a bottom card in portrait, a trailing panel in landscape), the Go home button at the bottom and the toast. Views only; GameCare+Park.swift owns the rules.
//

import SwiftUI

struct ParkChrome: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    let care: GameCare
    @Environment(\.verticalSizeClass) private var vsc
    @State private var soundOpen = false
    @State private var toysOpen = false
    @State private var cardH: CGFloat = 0          // the open visitor card's real height: the toy strip stands above its top edge, never over its rows
    private var park: ParkTrip { care.park }
    private var book: ParkBook { care.parkBook }

    private func tint(_ c: ParkColour) -> Color { Color(red: Double(c.swatch.x), green: Double(c.swatch.y), blue: Double(c.swatch.z)) }
    private func jellyTint(_ slot: Int) -> Color {
        let t = JellyRoster.tint(care.jelly(slot)?.character ?? slot)
        return Color(red: Double(t.x), green: Double(t.y), blue: Double(t.z))
    }

    var body: some View {
        let _ = book.revision          // (the visitors' levels and text: read through `revision`)
        GeometryReader { g in
            ZStack {
                if park.phase == .playing, park.place == .park { TipAnchor("park", delay: 0.8) }          // the first-time tip: the walk-in is over
                if park.picking { picker }
                if park.inScene, park.place == .park, !care.play.active {          // (Play mode has its own Done pill in the corner: the park's bar steps aside, like the home HUD)
                    let wide = g.size.width > g.size.height          // landscape: the visitor chips join the top row (they scroll sideways inside it) so they never cover the lawn
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(alignment: .top) {
                            HStack(spacing: 7) {
                                Image(systemName: park.place == .camp ? "tent.fill" : "tree.fill").font(.system(size: 15, weight: .heavy))
                                Text(park.place == .camp ? "Jelmiko Camp" : "Park").font(SK.font(17, .black))
                            }
                            .foregroundStyle(SK.ink).padding(.horizontal, 14).frame(minHeight: 44)
                            .background(Capsule().fill(SK.cream).shadow(color: SK.shadow.opacity(0.2), radius: 5, y: 2))
                            .overlay(Capsule().strokeBorder(Color.white.opacity(0.5), lineWidth: 1))
                            .accessibilityElement(children: .ignore).accessibilityLabel(park.place == .camp ? "Jelmiko Camp" : "Park").accessibilityIdentifier("park-chip")
                            musicButton
                            if wide { friends.frame(maxWidth: .infinity) } else { Spacer() }
                            DropsPill(wallet: care.bath.wallet)
                        }
                        if !wide {
                            friends.background(GeometryReader { r in Color.clear.preference(key: ParkFriendsRowKey.self, value: r.frame(in: .global).maxY) })          // (the message bar stands under it)
                        }
                        Spacer()
                    }
                    .padding(.horizontal, 16).padding(.top, 8)
                }
                if soundOpen, park.inScene, park.place == .park, !care.play.active {
                    SoundSettingsPanel(hub: AudioHub.shared, phoneSized: HUDLayout.isPad) { withAnimation(CareMenu.spring) { soundOpen = false } }
                        .homePanelSlot(rail: false, top: 60, edge: 12)
                    .transition(.scale(scale: 0.9, anchor: .topLeading).combined(with: .opacity))
                }
                if park.place == .camp { CampChrome(care: care) }          // (the Camp yard's furniture: Park/CampChrome.swift)
                if park.phase == .playing, park.place == .park, !care.play.active {
                    if let vid = park.card, let v = book.visitor(vid), park.gift == nil {          // (a friend's gift is the news: the visitor card waits, still open, until the gift card is gone)
                        let top: CGFloat = g.size.width > g.size.height ? 60 : 112, bottom: CGFloat = 84          // (the top row(s) above, Go home below: the card lives in the band between, never resizes the HUD)
                        if vsc == .compact {
                            HStack { Spacer(); VisitorCard(care: care, visitor: v, maxHeight: g.size.height - top - bottom).frame(width: min(320, g.size.width * 0.38)) }
                                .padding(.top, top).padding(.bottom, bottom).padding(.trailing, 8)
                                .frame(width: g.size.width, height: g.size.height, alignment: .trailing)
                                .transition(.move(edge: .trailing).combined(with: .opacity))
                        } else {
                            let s = HUDLayout.padScale(size: g.size)          // (iPad: a centred card of a readable width, text at the iPad scale; a phone is s = 1 and unchanged)
                            VStack { Spacer(minLength: 0); VisitorCard(care: care, visitor: v, scale: s, maxHeight: g.size.height - top - bottom).frame(maxWidth: HUDLayout.isPad ? 460 * s : .infinity).fixedSize(horizontal: false, vertical: true).onGeometryChange(for: CGFloat.self) { $0.size.height } action: { cardH = $0 }.padding(.horizontal, 10).padding(.bottom, bottom) }
                                .frame(width: g.size.width, height: g.size.height)
                                .transition(.move(edge: .bottom).combined(with: .opacity))
                        }
                    }
                    VStack(spacing: 10) {
                        Spacer()
                        if toysOpen { toyStrip.padding(.bottom, park.card != nil && park.gift == nil && vsc != .compact ? cardH + 4 : 0).padding(.trailing, park.card != nil && park.gift == nil && vsc == .compact ? min(320, g.size.width * 0.38) + 24 : 0).transition(.scale(scale: 0.9, anchor: .bottomLeading).combined(with: .opacity)) }
                        Button { UIImpactFeedbackGenerator(style: .soft).impactOccurred(); AudioHub.shared.uiTap(); toysOpen = false; park.goHome() } label: {
                            HStack(spacing: 8) { Image(systemName: "house.fill"); Text("Go Home") }
                                .font(SK.font(19, .black)).foregroundStyle(SK.ink)
                                .padding(.horizontal, 26).frame(minHeight: 54)
                                .background(Capsule().fill(SK.honey).shadow(color: SK.shadow.opacity(0.25), radius: 6, y: 3))
                        }
                        .buttonStyle(.plain).accessibilityIdentifier("park-home")
                        .overlay(alignment: .leading) { if park.place == .park { playButton.offset(x: -(HUDLayout.parkPlaySize + HUDLayout.parkPlayGap)) } }          // (round, left of the pill, centred on it; HUDLayout.parkHomeRect keeps the roam floor clear of both)
                    }
                    .padding(.bottom, 24)
                    .transition(.opacity)
                }
                if let gf = park.gift, let item = StoreCatalog.item(gf.itemID) {
                    ParkGiftCard(friend: gf.friend, item: item, top: g.size.width > g.size.height ? 60 : 112, bottom: 86) { park.gift = nil }
                        .transition(.opacity)
                }
                Color.white.opacity(Double(park.wipe)).ignoresSafeArea().allowsHitTesting(park.wipe > 0).accessibilityHidden(true)
            }
            .frame(width: g.size.width, height: g.size.height)
            .onPreferenceChange(ParkFriendsRowKey.self) { GameMessageLayout.parkRowMaxY = $0 }
            .animation(.easeInOut(duration: 0.25), value: park.card)
            .animation(.easeInOut(duration: 0.25), value: park.phase == .playing)
            .animation(.easeInOut(duration: 0.2), value: toysOpen)
            .onChange(of: care.play.active) { _, on in if on { toysOpen = false } }
            .onChange(of: park.gift != nil) { _, on in if on { toysOpen = false } }          // (the gift is the news: the toy strip steps aside so the gift card stands clear of every button)
            .animation(.easeInOut(duration: 0.25), value: park.gift?.itemID)
        }
        .allowsHitTesting(park.active || park.gift != nil)
    }

    /// The home Play row's round button (GameScreen.swift CareMenu.row: cream circle, brown teddy, white rim), opening the toy picker.
    private var playButton: some View {
        let on = care.canPlay
        return Button {
            UIImpactFeedbackGenerator(style: .soft).impactOccurred(); AudioHub.shared.uiTap()
            withAnimation(CareMenu.spring) { toysOpen.toggle() }
        } label: {
            Image(systemName: HUDMenu.symbol(.play))
                .font(.system(size: 21, weight: .semibold)).foregroundStyle(CareMenu.brown)
                .frame(width: HUDLayout.parkPlaySize, height: HUDLayout.parkPlaySize)
                .background(Circle().fill(CareMenu.cream).shadow(color: Color(red: 0.3, green: 0.2, blue: 0.12).opacity(0.22), radius: 7, y: 3))
                .overlay(Circle().strokeBorder(Color.white.opacity(0.5), lineWidth: 1))
                .opacity(on ? 1 : 0.45)
        }
        .buttonStyle(.plain).disabled(!on)
        .accessibilityIdentifier("park-play").accessibilityLabel("Play").accessibilityHint(care.playBlocker ?? "Pick a toy to play with")
    }

    /// The toy picker, the same entries as the home Play row (the toys the player owns): tap one to start the ball or the bubble wand.
    private var toyStrip: some View {
        let toys = PlayToyRegistry.offered(book: care.store, park: true)          // (play-net-r1: the net is the home room's)
        return Group {
            if toys.isEmpty {
                Text("No toys yet. Find some in the Shop").font(SK.font(13, .heavy)).foregroundStyle(CareMenu.brown)
                    .padding(.horizontal, 14).padding(.vertical, 8).background(Capsule().fill(CareMenu.cream).shadow(color: SK.shadow.opacity(0.2), radius: 5, y: 2))
                    .accessibilityIdentifier("play-toys-empty")
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) {
                        ForEach(toys, id: \.toyID) { t in
                            if let item = StoreCatalog.item(t.storeID) {
                                Button {
                                    UIImpactFeedbackGenerator(style: .soft).impactOccurred(); AudioHub.shared.uiTap()
                                    withAnimation(CareMenu.spring) { toysOpen = false }
                                    t.activate(care: care)
                                } label: {
                                    VStack(spacing: 3) {
                                        ItemArt(item: item, size: HUDLayout.isPad ? 72 : 50)
                                        Text(t.title).font(SK.font(11, .semibold)).foregroundStyle(CareMenu.brown).lineLimit(1)
                                            .padding(.horizontal, 6).padding(.vertical, 2).background(Capsule().fill(CareMenu.cream))
                                    }
                                }
                                .buttonStyle(.plain).accessibilityIdentifier("play-toy-\(t.toyID)").accessibilityLabel(t.title)
                            }
                        }
                    }
                    .padding(.horizontal, 8).padding(.vertical, 8)
                }
                .frame(maxWidth: 360)
            }
        }
        .toyMenuAutoClose { withAnimation(CareMenu.spring) { toysOpen = false } }          // (1.5 s with no touch on it)
    }

    /// The same button as the café's (the home HUD's sound look): opens the Sound panel, whose Skip cycles the park playlist.
    private var musicButton: some View {
        Button {
            AudioHub.shared.uiTap()
            withAnimation(CareMenu.spring) { soundOpen.toggle() }
        } label: {
            Image(systemName: soundOpen ? "speaker.wave.2.fill" : "speaker.wave.2").font(.system(size: 21, weight: .semibold)).foregroundStyle(CareMenu.brown)
                .frame(width: 48, height: 44)
                .background(Capsule().fill(SK.cream).shadow(color: SK.shadow.opacity(0.2), radius: 5, y: 2))
                .overlay(Capsule().strokeBorder(Color.white.opacity(0.5), lineWidth: 1))
        }
        .buttonStyle(.plain).accessibilityLabel("Sound").accessibilityHint("Music and sound settings").accessibilityValue(soundOpen ? "expanded" : "collapsed")
        .accessibilityIdentifier("park-sound-button")
    }

    /// A dot per visitor in the park: tap one for his card (also the way in for VoiceOver).
    private var friends: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(book.cast, id: \.self) { vid in
                    if let v = book.visitor(vid) {
                        let best = book.comers.compactMap { care.jelly($0)?.character }.map { v.level(with: $0) }.max() ?? .stranger
                        Button { care.parkOpenCard(vid) } label: {
                            HStack(spacing: 6) {
                                Circle().fill(tint(v.colour)).frame(width: 22, height: 22).overlay(Circle().strokeBorder(Color.white.opacity(0.8), lineWidth: 1.5))
                                Text(v.name).font(SK.font(13, .heavy)).foregroundStyle(SK.ink).lineLimit(1)
                                if best > .stranger { Image(systemName: "heart.fill").font(.system(size: 11, weight: .heavy)).foregroundStyle(SK.pinkStrong).accessibilityLabel("Friend") }
                            }
                            .padding(.horizontal, 10).frame(minHeight: 44)
                            .background(Capsule().fill(park.card == vid ? SK.honey : SK.cream.opacity(0.92)))
                        }
                        .buttonStyle(.plain).accessibilityLabel("\(v.name), \(best.title)").accessibilityIdentifier("park-friend-\(vid)")
                    }
                }
            }
            .padding(.vertical, 2)
        }
        .accessibilityIdentifier("park-friends")
    }

    private func pickChip(_ j: JellyProfile, snug: Bool) -> some View {
        let on = park.picked.contains(j.id)
        return Button {
            AudioHub.shared.uiTap()
            if on { if park.picked.count > 1 { park.picked.removeAll { $0 == j.id } } }
            else { park.picked.append(j.id); park.picked.sort() }
        } label: {
            HStack(spacing: snug ? 5 : 7) {
                Circle().fill(jellyTint(j.id)).frame(width: snug ? 18 : 22, height: snug ? 18 : 22).overlay(Circle().strokeBorder(Color.white.opacity(0.7), lineWidth: 1.5))
                Text(j.name).font(SK.font(15, .heavy)).foregroundStyle(SK.ink).lineLimit(1).fixedSize()
                Image(systemName: on ? "checkmark.circle.fill" : "circle").font(.system(size: 15, weight: .bold)).foregroundStyle(SK.ink)
            }
            .padding(.horizontal, snug ? 8 : 12).frame(minHeight: 44)
            .background(Capsule().fill(on ? SK.honey : Color.white.opacity(0.8)))
        }
        .buttonStyle(.plain).accessibilityLabel(j.name).accessibilityAddTraits(on ? .isSelected : []).accessibilityIdentifier("park-pick-\(j.id)")
    }

    /// Who comes along: a chip per Jelbie (all on to start), then Go.
    private var picker: some View {
        ZStack {
            PopupScrim(catchesTouches: true).onTapGesture { park.cancelPicker() }
            VStack(spacing: 12) {
                HStack {
                    Image(systemName: "tree.fill").font(.system(size: 20, weight: .heavy)).foregroundStyle(SK.ink)
                    Text("Who Comes to the Park?").font(SK.font(20, .black)).foregroundStyle(SK.ink)
                    Spacer(minLength: 0)
                }
                Text("Pick one to three. Visitors are there to meet.").font(SK.font(13, .bold)).foregroundStyle(SK.muted).frame(maxWidth: .infinity, alignment: .leading)
                if typeSize.isAccessibilitySize {          // (largest text sizes: the wrapping grid straight away, the rows above squeeze their chips together)
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 6, alignment: .leading)], alignment: .leading, spacing: 6) { ForEach(care.jellies, id: \.id) { pickChip($0, snug: true) } }
                } else {
                ViewThatFits(in: .horizontal) {          // the names are never cut: full chips, then snugger ones, then a wrapping grid
                    HStack(spacing: 8) { ForEach(care.jellies, id: \.id) { pickChip($0, snug: false) }; Spacer(minLength: 0) }
                    HStack(spacing: 6) { ForEach(care.jellies, id: \.id) { pickChip($0, snug: true) }; Spacer(minLength: 0) }
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 110), spacing: 6, alignment: .leading)], alignment: .leading, spacing: 6) { ForEach(care.jellies, id: \.id) { pickChip($0, snug: true) } }
                }
                }
                HStack(spacing: 10) {
                    Button { AudioHub.shared.uiTap(); park.cancelPicker() } label: {
                        Text("Not Now").font(SK.font(16, .heavy)).foregroundStyle(SK.muted).padding(.horizontal, 18).frame(minHeight: 48)
                            .background(Capsule().fill(Color.white.opacity(0.8)))
                    }
                    .buttonStyle(.plain).accessibilityIdentifier("park-cancel")
                    Button { UIImpactFeedbackGenerator(style: .soft).impactOccurred(); care.startPark() } label: {
                        HStack(spacing: 8) { Image(systemName: "figure.walk"); Text("Go to the Park").lineLimit(1).minimumScaleFactor(0.5) }
                            .font(SK.font(18, .black)).foregroundStyle(.white).frame(maxWidth: .infinity, minHeight: 48)
                            .background(Capsule().fill(SK.pinkStrong))
                    }
                    .buttonStyle(.plain).accessibilityIdentifier("park-go")
                }
            }
            .padding(16).frame(maxWidth: PadLayout.isPad ? 560 : 440)
            .background(RoundedRectangle(cornerRadius: 26, style: .continuous).fill(SK.cream).shadow(color: SK.shadow.opacity(0.25), radius: 6, y: 3))
            .popupGlow(cornerRadius: 26)
            .padding(.horizontal, 16)
            .accessibilityElement(children: .contain).accessibilityIdentifier("park-picker")
        }
        .transition(.opacity)
    }
}

/// A visitor: his name and style, one line about him, and how much each of the player's Jelbies and he like each other.
struct VisitorCard: View {
    let care: GameCare
    let visitor: ParkVisitor
    /// At home the card is the guest's (a friend over): all the Jelbies' hearts, and Say goodbye instead of the invite.
    var home = false
    /// iPad (`HUDLayout.padScale`): the text and the round buttons grow with it; 1 on a phone and at home.
    var scale: CGFloat = 1
    /// The tallest the card may be (the band between the park's top row and Go home); nil = as tall as it needs. A card that cannot fit scrolls its middle (the blurb and the hearts) between the
    /// pinned name row and the pinned buttons, with the shared fade on the edge that has more.
    var maxHeight: CGFloat? = nil
    @State private var headH: CGFloat = 0
    @State private var midH: CGFloat = 0
    @State private var footH: CGFloat = 0
    private var slots: [Int] { home ? Array(care.jellies.indices) : care.parkBook.comers }
    private var isFriend: Bool { visitor.bestLevel(among: slots.compactMap { care.jelly($0)?.character }) >= .friend }

    private func f(_ size: CGFloat, _ w: Font.Weight = .bold) -> Font { SK.font(size * scale, w) }

    var body: some View {
        let c = visitor.colour.swatch
        let spacing = 8 * scale, pad = 14 * scale
        // the middle's height: all of it when the card fits, else what is left under the cap
        let midCap: CGFloat? = maxHeight.map { max(56, $0 - 2 * pad - (hasFooter ? 2 : 1) * spacing - headH - (hasFooter ? footH : 0)) }
        let midFrame: CGFloat? = (midH > 0 && midCap != nil && midCap! < midH - 0.5) ? midCap : nil
        VStack(alignment: .leading, spacing: spacing) {
            HStack(spacing: 10 * scale) {
                Circle().fill(Color(red: Double(c.x), green: Double(c.y), blue: Double(c.z))).frame(width: 44 * scale, height: 44 * scale).overlay(Circle().strokeBorder(Color.white.opacity(0.8), lineWidth: 2))
                VStack(alignment: .leading, spacing: 1) {
                    Text(visitor.name).font(f(20, .black)).foregroundStyle(SK.ink)
                    Text("\(visitor.style.word)").font(f(12, .heavy)).foregroundStyle(SK.muted)
                }
                Spacer(minLength: 0)
                Button { AudioHub.shared.uiTap(); care.closeVisitorCard(home: home) } label: {
                    Image(systemName: "xmark").font(.system(size: 13 * scale, weight: .black)).foregroundStyle(SK.ink).frame(width: 44 * scale, height: 44 * scale).background(Circle().fill(Color.white.opacity(0.85)))
                }
                .buttonStyle(.plain).accessibilityLabel("Close").accessibilityIdentifier("park-card-close")
            }
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { headH = $0 }
            if let h = midFrame {
                ScrollView(.vertical, showsIndicators: false) { middle.onGeometryChange(for: CGFloat.self) { $0.size.height } action: { midH = $0 } }
                    .scrollEdgeFadeVertical().frame(height: h)
            } else {
                middle.onGeometryChange(for: CGFloat.self) { $0.size.height } action: { midH = $0 }
            }
            if hasFooter { footer.onGeometryChange(for: CGFloat.self) { $0.size.height } action: { footH = $0 } }
        }
        .padding(pad)
        .background(RoundedRectangle(cornerRadius: 24 * scale, style: .continuous).fill(SK.cream).popupGlow(cornerRadius: 24 * scale).shadow(color: SK.shadow.opacity(0.25), radius: 6, y: 3))
        .accessibilityElement(children: .contain).accessibilityIdentifier("park-card")
    }

    /// The blurb and one row per Jelmiko (name, hearts and the level together).
    private var middle: some View {
        VStack(alignment: .leading, spacing: 8 * scale) {
            Text(visitor.blurb).font(f(13, .bold)).foregroundStyle(SK.ink).fixedSize(horizontal: false, vertical: true)
            ForEach(slots, id: \.self) { slot in
                if let prof = care.jelly(slot) {
                    let lvl = visitor.level(with: prof.character)
                    HStack(spacing: 8 * scale) {
                        Text(prof.name).font(f(14, .heavy)).foregroundStyle(SK.ink).lineLimit(1)
                        Spacer(minLength: 4)
                        HStack(spacing: 2) {
                            ForEach(0..<3, id: \.self) { i in
                                Image(systemName: i < lvl.hearts ? "heart.fill" : "heart").font(.system(size: 14 * scale, weight: .heavy)).foregroundStyle(i < lvl.hearts ? SK.pink : SK.muted.opacity(0.5))
                            }
                        }
                        Text(lvl.title).font(f(12, .heavy)).foregroundStyle(SK.muted).frame(minWidth: 70 * scale, alignment: .trailing)
                    }
                    .accessibilityElement(children: .combine).accessibilityLabel("\(prof.name): \(lvl.title)")
                }
            }
        }
    }

    private var hasFooter: Bool { home || (isFriend && (care.guestBook.visit == nil || care.guestBook.visit?.visitor == visitor.id)) }

    /// Say goodbye (at home), the invite (a friend at the park) or the visit's state.
    @ViewBuilder private var footer: some View {
        if home {
            Button { UIImpactFeedbackGenerator(style: .soft).impactOccurred(); care.guestSayGoodbye() } label: {
                HStack(spacing: 8) { Image(systemName: "hand.wave.fill"); Text("Say Goodbye") }
                    .font(f(16, .black)).foregroundStyle(SK.ink).frame(maxWidth: .infinity, minHeight: 46 * scale).background(Capsule().fill(SK.honey))
            }
            .buttonStyle(.plain).accessibilityIdentifier("guest-goodbye")
        } else if isFriend, care.guestBook.visit == nil {
            InviteChooser(care: care, visitorID: visitor.id, scale: scale)
        } else if isFriend, let cur = care.guestBook.visit, cur.visitor == visitor.id {
            Text(cur.arrived ? "Visiting Now" : "Coming over when you get home").font(f(13, .heavy)).foregroundStyle(SK.muted)
        }
    }
}

/// The bottom edge of the park's friends-chip row in window points (nil while the row is not drawn): where the message bar stands.
private struct ParkFriendsRowKey: PreferenceKey {
    static let defaultValue: CGFloat? = nil
    static func reduce(value: inout CGFloat?, nextValue: () -> CGFloat?) { value = nextValue() ?? value }
}
