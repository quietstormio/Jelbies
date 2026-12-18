//
//  RaceChrome.swift
//  Jelly Circuit's screen furniture: the 3-2-1-GO numerals, the two big foot buttons at the bottom, the placings card and the white fade.
//  The cream / brown look of the care menu and the focus UI.
//

import SwiftUI

struct RaceChrome: View {
    let care: GameCare
    @Environment(\.verticalSizeClass) private var vsc

    var body: some View {
        if PadLayout.isPad {
            GeometryReader { g in
                let land = HUDLayout.isLandscape(vsc: vsc, size: g.size)          // iPad landscape, measured synchronously (no first-frame flash from the bottom to the sides)
                RaceChromeLayout(care: care, compact: land, padLandscape: land).statusBarHidden(care.race.trackVisible)
            }
        } else {
            RaceChromeLayout(care: care, compact: vsc == .compact, padLandscape: false)
        }
    }
}

private struct RaceChromeLayout: View {
    let care: GameCare
    /// A phone on its side (or an iPad in landscape): the foot buttons go to the two sides, the track stays in the middle.
    let compact: Bool
    /// iPad landscape: smaller corner buttons so the track's hedges stay visible.
    let padLandscape: Bool
    private var race: RaceFlow { care.race }
    @State private var padH: CGFloat = 0
    private let light = UIImpactFeedbackGenerator(style: .light)
    private let rigid = UIImpactFeedbackGenerator(style: .rigid)

    var body: some View {
        ZStack {
            if race.trackVisible {
                if pullSurfaceOn { RacePullSurface(race: race) }          // (pull control: the whole screen is the control, under everything else)
                if race.holdsCard { Color.clear.contentShape(Rectangle()).ignoresSafeArea().onTapGesture { race.skipWinHold() } }          // (first place: the card waits for the celebration; a tap anywhere brings it at once)
                VStack(spacing: 0) {
                    topBar.allowsHitTesting(!race.ui.pull)          // (a pull may start on the title pill)
                    Spacer()
                    Spacer()
                    if race.ui.phase != .results, !compact, hasAssistButtons { footButtons }
                }
                .frame(maxWidth: .infinity)
                .padding(.horizontal, 14)
                .padding(.bottom, 14)
                .overlay(alignment: .bottom) {
                    if compact, race.ui.phase != .results, hasAssistButtons { sideButtons.padding(.horizontal, padLandscape ? 26 : 14).padding(.bottom, padLandscape ? 28 : 12) }
                }
                ZStack {          // (the results card: centred in the screen, not in what the title leaves)
                    if race.showsCard {
                        PopupScrim().transition(PopupScrim.transition(motion: !A11ySettings.shared.reduceMotion))
                        RacePlacingsCard(race: race, care: care, maxHeight: max(160, (padH - (compact ? 96 : PadLayout.isPad ? 140 : 88)) / (PadLayout.isPad ? 1.45 : 1)), snug: !compact && !PadLayout.isPad && padH < 700) { race.goHome() }.resultCardSlot()
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .transition(A11ySettings.shared.reduceMotion ? .opacity : .scale(scale: 0.85).combined(with: .opacity))
                    }
                }
                .animation(CareMenu.spring, value: race.showsCard)
                if race.showsCountdown, !race.tutorialPending { numeral(race.ui.countdown == 0 ? "" : "\(race.ui.countdown)") }
                if race.showsGo { numeral("GO!") }
                if race.canForfeit {          // the Home pill sits outside the top bar and above the pull surface (the pull surface owns every touch under it)
                    ForfeitHomePill(care: care).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).padding(.leading, 14).padding(.top, 8)          // (the same corner as the hidden copy in the top bar)
                }
                if race.tutorialPending, race.wipe == 0, let card = TipBook.card("race") {          // (first race: the thumb demo loops on the track and a small card explains it; nothing starts before Next)
                    PopupScrim(catchesTouches: true)
                    RacePullSurface(race: race, demoOnly: true).allowsHitTesting(false).accessibilityHidden(true)          // (the demo is drawn above the dim, in its usual place)
                    GeometryReader { g in
                        let land = g.size.width > g.size.height * 1.2
                        let short = !land && g.size.height < 700          // (a portrait phone: the two sentences sit on consecutive lines, no empty line between, so the card ends 12+ pt above the runners' antennae (SE: also clears the banner); was: the SE class only: the two sentences sit on consecutive lines, no empty line between, so the card is shorter and clears the banner)
                        CoachCard(symbol: card.symbol, title: card.title, text: card.body + (short || (!land && !PadLayout.isPad) ? "\n" : "\n\n") + RaceHelp.streak, button: "Next", buttonID: "tip-got-it", buttonHint: "Starts the race",
                                  onButton: { AudioHub.shared.uiTap(); race.dismissTutorial() }, onSkip: { AudioHub.shared.uiTap(); race.skipTutorial() }, onDisable: { TipBook.shared.disableHelpers(); race.dismissTutorial() }, width: TipPlacement.width(g.size), maxHeight: max(g.size.height - 200, 160), identifier: "tip-\(card.id)", compact: short, chipHeight: short ? 34 : 44)
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: land ? .leading : .top)
                            .padding(.top, land ? 24 : (short ? 56 : 72)).padding(.leading, land ? 0 : 0)          // (portrait: just under the Home pill, up in the hills, clear of the start banner below; short phones (SE) tuck it 7 pt closer to Home so the banner below keeps a gap; landscape: left of the banner, which starts about 380 pt in from the screen's left edge)
                    }
                }
                ForfeitHomeCard(care: care)
            }
            Color.white.opacity(Double(race.wipe)).ignoresSafeArea().allowsHitTesting(false)
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { padH = $0 }
        .allowsHitTesting(race.active)
        .accessibilityElement(children: .contain)
        .defersSystemGestures(on: race.ui.pull ? .all : .bottom)
        .onChange(of: race.ui.bonkSerial) { _, _ in rigid.impactOccurred(intensity: 0.9) }          // (the player's trip, pull control)
    }

    /// Pull control with no assist button: the whole screen is the control (the pull surface), no buttons at all.
    private var pullSurfaceOn: Bool {
        race.ui.pull && race.ui.phase != .results && !race.tutorialPending && (race.assist == .off || race.assist == .forgiving)
    }
    /// The foot buttons (taps) or the Hop / Cheer button of an assist (pull); none when the pull surface is the control.
    private var hasAssistButtons: Bool { !race.ui.pull || race.assist == .oneButton || race.assist == .auto }

    private var topBar: some View {
        VStack(spacing: 6) {
            // the Home pill is drawn above the pull surface (in the overlay); a hidden copy keeps its row here. No title pill: VoiceOver still gets "Jelly Race" as a heading.
            ForfeitHomePill(care: care).hidden().frame(maxWidth: .infinity, alignment: .leading)
                .overlay(alignment: .leading) {
                    Color.clear.frame(width: 1, height: 1)
                        .accessibilityElement().accessibilityLabel(race.ui.course == .puddle ? "Jelly Race" : "Jelly Race, \(race.ui.course.title)").accessibilityAddTraits(.isHeader)
                }
            // the hint has its own row, centred under the header
            Group {
            if race.ui.pull {
                RacePullTopRow(race: race)
            } else if race.ui.stumbling, race.ui.tripped {
                hint(race.ui.playerName.isEmpty ? "Whoops! A trip!" : "Whoops! \(race.ui.playerName) tripped")
            } else if race.ui.stumbling {
                hint("Oops! Left, right, left, right")
            } else if race.ui.stalled {
                hint("Keep tapping!")
            } else if race.ui.hurdleAhead, race.assist != .auto, !A11ySettings.shared.autoJump {
                hint("Jump!")
            } else if race.ui.inTurn {
                hint("Bend! Ease off a little")
            } else if race.ui.phase == .countdown {
                hint("Tap left, right, left, right")
            }
            }
            .frame(maxWidth: .infinity)
        }
        .padding(.top, 8)
        .animation(.easeOut(duration: 0.15), value: race.ui.stumbling)
    }

    private func hint(_ s: String) -> some View {
        Text(s)
            .playFont(15, .semibold)
            .foregroundStyle(CareMenu.brown)
            .padding(.horizontal, 14).padding(.vertical, 6)
            .background(Capsule().fill(CareMenu.cream.opacity(0.92)))
            .transition(.opacity)
    }

    private func numeral(_ s: String) -> some View {
        Text(s)
            .font(.system(size: s == "GO!" ? 96 : 120, weight: .heavy, design: .rounded))
            .foregroundStyle(.white)
            .shadow(color: FocusStyle.pink.opacity(0.9), radius: 0, x: 0, y: 3)
            .shadow(color: FocusStyle.shadow.opacity(0.35), radius: 6, y: 3)
            .id(race.cueSerial)
            .transition(A11ySettings.shared.reduceMotion ? .opacity : .scale(scale: 1.6).combined(with: .opacity))
            .allowsHitTesting(false)
            .accessibilityIdentifier("race-count")
            .offset(y: compact ? 30 : (PadLayout.isPad ? -60 : 25))          // (landscape: the big numeral sits below the header and the hint, never on them, and 14 pt lower than before so it clears the runners' feet; a portrait phone: low on the track, between the start grid and the finish line, clear of the runners' feet)
    }

    private var footButtons: some View {
        assistOrFeet(width: nil).frame(height: 170).frame(maxWidth: PadLayout.isPad ? 640 : .infinity)
    }

    /// The input for the chosen assist (Settings > Accessibility): two feet, one Step button, or a Cheer button while he runs by himself.
    @ViewBuilder
    private func assistOrFeet(width: CGFloat?) -> some View {
        switch race.assist {
        case .oneButton where race.ui.pull:
            FootButton(title: "Hop", id: "race-hop", symbol: "arrow.up.circle.fill", flip: false, live: race.buttonsLive, tilt: false, key: .space, liveValue: "\(race.ui.hopSerial) hops") { hop() }
        case .oneButton:
            HStack(spacing: 14) {
                FootButton(title: "Step", id: "race-step", symbol: "shoeprints.fill", flip: false, live: race.buttonsLive, key: .space) { press(-1) }
                if race.ui.hasHurdles { jumpButton.frame(width: 120) }
            }
        case .auto:
            FootButton(title: "Cheer", id: "race-cheer", symbol: "hands.clap.fill", flip: false, live: true, key: .space) { cheer() }
        default:
            HStack(spacing: 14) {
                FootButton(title: "Left", id: "race-left", symbol: "shoeprints.fill", flip: false, live: race.buttonsLive, key: .leftArrow) { press(0) }
                if race.ui.hasHurdles { jumpButton.frame(width: 104) }          // (hurdle courses: Jump between the two feet, reachable by either thumb)
                FootButton(title: "Right", id: "race-right", symbol: "shoeprints.fill", flip: true, live: race.buttonsLive, key: .rightArrow) { press(1) }
            }
        }
    }

    /// The Jump button of a hurdle course (the Jelbie does his hop; timed just before a bar he clears it).
    private var jumpButton: some View {
        FootButton(title: "Jump", id: "race-jump", symbol: "arrow.up.circle.fill", flip: false, live: race.buttonsLive, tilt: false, key: .upArrow) { jump() }
    }

    /// The one-button assist's Hop in a pull race.
    private func hop() {
        if race.hopAssist() != .ignored { light.impactOccurred(intensity: 0.6) }
    }

    private func jump() {
        if race.jump() { light.impactOccurred(intensity: 0.6) }
    }

    private func cheer() {
        AudioHub.shared.chirp(jelly: race.playerID, .happy)
        light.impactOccurred(intensity: 0.4)
    }

    /// Landscape: Left at the left edge, Right at the right edge, each big enough for a thumb; the middle is left for the track.
    private var sideButtons: some View {
        Group {
            if race.assist == .oneButton || race.assist == .auto {
                assistOrFeet(width: nil).frame(height: padLandscape ? 110 : 150).padding(.horizontal, 40).frame(maxWidth: PadLayout.isPad ? 520 : .infinity)
            } else {
                HStack(alignment: .bottom, spacing: 0) {
                    FootButton(title: "Left", id: "race-left", symbol: "shoeprints.fill", flip: false, live: race.buttonsLive, key: .leftArrow) { press(0) }
                        .frame(width: padLandscape ? 120 : 190, height: padLandscape ? 120 : 170)
                    Spacer(minLength: 0)
                    if race.ui.hasHurdles { jumpButton.frame(width: padLandscape ? 100 : 130, height: padLandscape ? 120 : 170).padding(.trailing, 10) }          // (landscape: Jump just inside the Right foot)
                    FootButton(title: "Right", id: "race-right", symbol: "shoeprints.fill", flip: true, live: race.buttonsLive, key: .rightArrow) { press(1) }
                        .frame(width: padLandscape ? 120 : 190, height: padLandscape ? 120 : 170)
                }
            }
        }
    }

    /// `foot` -1 = the one-button Step (the feet alternate by themselves).
    private func press(_ foot: Int) {
        let o = foot < 0 ? race.stepOne() : race.tap(foot: foot)
        switch o {
        case .stumble: rigid.impactOccurred(intensity: 0.9)
        case .queued: light.impactOccurred(intensity: 0.5)
        case .ignored: break
        }
    }
}

/// One big foot button. It fires on touch DOWN (no tap delay), like a game pad.
struct FootButton: View {
    let title: String
    let id: String
    let symbol: String
    let flip: Bool
    let live: Bool
    var tilt = true
    var key: KeyEquivalent?
    /// What the element reports while it is live (the pull race's Hop button reports the hops, like the pull pad); nil = nothing.
    var liveValue: String?
    let action: () -> Void
    @State private var down = false
    @GestureState private var touching = false          // reset by SwiftUI when the touch ends OR is cancelled

    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: UIImage(systemName: symbol) != nil ? symbol : "figure.walk")
                .font(.system(size: 54, weight: .bold))
                .scaleEffect(x: flip ? -1 : 1, y: 1)
                .rotationEffect(.degrees(tilt ? (flip ? 12 : -12) : 0))
            Text(title)
                .playFont(22, .heavy)
        }
        .foregroundStyle(CareMenu.brown)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 36, style: .continuous)
                .fill(down ? FocusStyle.pink.opacity(0.55) : CareMenu.cream)
                .shadow(color: FocusStyle.shadow.opacity(down ? 0.12 : 0.28), radius: down ? 4 : 6, y: down ? 1 : 3)
        )
        .overlay(RoundedRectangle(cornerRadius: 36, style: .continuous).strokeBorder(Color.white.opacity(0.55), lineWidth: 1.5))
        .scaleEffect(down ? 0.96 : 1)
        .opacity(live ? 1 : 0.55)
        .animation(.easeOut(duration: 0.08), value: down)
        .contentShape(RoundedRectangle(cornerRadius: 36, style: .continuous))
        .gesture(DragGesture(minimumDistance: 0)
            .updating($touching) { _, state, _ in state = true }
            .onChanged { _ in if !down { down = true; action() } }
            .onEnded { _ in down = false })
        .onChange(of: touching) { _, now in
            guard !now, down else { return }          // (a normal lift has cleared it in onEnded)
            down = false
#if DEBUG || JELBIES_DEV_ARGS || targetEnvironment(simulator)
            NSLog("[touch] race foot button let go after a cancelled touch")
#endif
        }
        .background {
            if let key { Button("") { action() }.keyboardShortcut(key, modifiers: []).frame(width: 0, height: 0).opacity(0).accessibilityHidden(true) }          // hardware keyboard / Full Keyboard Access
        }
        .accessibilityElement()
        .accessibilityLabel(title == "Left" || title == "Right" ? "\(title) foot" : title)
        .accessibilityValue(live ? (liveValue ?? "") : "waiting")
        .accessibilityIdentifier(id)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { action() }
    }
}

/// The race results card (owner 12-03: "better spacing and higher quality but fitting"): a title with the course under it, the placings (place badge, round head picture, name, time),
/// then ONE rewards group under a thin divider (coins, race points, ribbon, trophy, a course opened: all the same kind of row), and "Back home" at the card's full width.
/// An 8-pt rhythm, 24 pt inside the card, at most 380 pt wide (two columns on a phone on its side).
struct RacePlacingsCard: View {
    let race: RaceFlow
    /// The game, for the heads (nil: a plain tinted circle instead).
    var care: GameCare? = nil
    /// The tallest the card may be (the chrome measures the screen); taller content scrolls inside it with "Back home" kept in view.
    var maxHeight: CGFloat = .infinity
    /// A short upright phone (the SE): the gaps between the card's blocks are tighter so the placings, four reward rows and "Back home" all fit without scrolling.
    var snug = false
    let home: () -> Void

    @Environment(\.verticalSizeClass) private var vsc
    @Environment(\.dynamicTypeSize) private var dts
    @State private var appeared = false
    private var tight: Bool { vsc == .compact }
    private var reduceMotion: Bool { A11ySettings.shared.reduceMotion }
    private func ordinal(_ p: Int) -> String { p == 1 ? "1st" : p == 2 ? "2nd" : p == 3 ? "3rd" : "\(p)th" }
    private func medal(_ p: Int) -> Color {
        p == 1 ? Color(red: 0.98, green: 0.80, blue: 0.35) : p == 2 ? Color(red: 0.80, green: 0.84, blue: 0.90) : Color(red: 0.90, green: 0.68, blue: 0.52)
    }
    private var pad: CGFloat { 16 }

    // MARK: pieces

    private var header: some View {
        VStack(spacing: 4) {
            Text(race.ui.playerPlace == 1 ? "You won!" : "Finish!")
                .playFont(tight ? 26 : 30, .heavy)
                .foregroundStyle(CareMenu.brown)
                .resultText("title").accessibilityAddTraits(.isHeader)
            Text("\(race.ui.course.title) Course")
                .playFont(15, .semibold)
                .foregroundStyle(CareMenu.brown.opacity(0.92))
                .resultText("course")
        }
    }

    private func head(_ p: RacePlacing) -> some View {
        let tint: Color = {
            let t = p.racer >= 1 && race.rivals.indices.contains(p.racer - 1) ? race.rivals[p.racer - 1].tint : JellyRoster.tint(0)
            return Color(red: Double(t.x), green: Double(t.y), blue: Double(t.z))
        }()
        return ZStack {
            Circle().fill(Color.white.opacity(0.75))
            if let care {
                let r = p.racer >= 1 && race.rivals.indices.contains(p.racer - 1) ? race.rivals[p.racer - 1] : nil
                JelbiePortrait(care: care, who: race.playerID, size: 34, head: true, tint: r?.tint, tintName: r?.name, frameless: true)
            } else {
                Circle().fill(tint).padding(8)
            }
        }
        .frame(width: 36, height: 36).clipShape(Circle())
        .overlay(Circle().strokeBorder(CareMenu.brown.opacity(0.12), lineWidth: 1))
        .accessibilityHidden(true)
    }

    private func row(_ p: RacePlacing) -> some View {
        let place = Text(ordinal(p.place))
            .playFont(16, .heavy)
            .foregroundStyle(CareMenu.brown)
            .fixedSize().resultProbe("place\(p.place)")
            .frame(width: 56, height: 36)
            .background(Capsule().fill(medal(p.place)))
        let name = Text(p.name)
            .playFont(18, p.isPlayer ? .heavy : .semibold)
            .foregroundStyle(CareMenu.brown)
            .multilineTextAlignment(.leading).lineLimit(2).minimumScaleFactor(0.6).fixedSize(horizontal: false, vertical: true).resultProbe("name\(p.place)")
        let time = Text(p.time.map { String(format: "%.1f s", $0) } ?? "-")
            .playFont(16, .semibold).monospacedDigit()
            .foregroundStyle(CareMenu.brown.opacity(0.95))
            .fixedSize().resultProbe("time\(p.place)")
        return Group {
            if dts.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 8) { place; head(p); Spacer(minLength: 8); time }
                    name
                }
            } else {
                HStack(spacing: 8) { place; head(p); name.layoutPriority(1); Spacer(minLength: 8); time.frame(alignment: .trailing) }
            }
        }
        .padding(.horizontal, 8).padding(.vertical, tight || snug ? 2 : 4)
        .frame(maxWidth: .infinity, minHeight: tight ? 40 : 44)
        .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(p.isPlayer ? FocusStyle.pink.opacity(0.28) : Color.clear))
        .accessibilityElement(children: .combine)
    }

    private var placings: some View {
        VStack(spacing: 8) { ForEach(race.ui.placings, id: \.racer) { row($0) } }
    }

    private var rewards: some View {
        VStack(spacing: tight || snug ? 8 : 12) {
            RaceRewardRow(fill: Color.white.opacity(0.62), id: "race-coins", title: "+\(race.ui.earned.coinText) JellyCoins", probe: "coins", detail: race.assist == .auto ? "Auto run pays half the JellyCoins" : nil, detailID: "race-auto-note", detailProbe: "assist") {
                JellyCoinIcon(size: 24)
            }
            if race.ui.pointsEarned > 0 {
                RaceRewardRow(fill: Color.white.opacity(0.62), id: "race-points", title: "Jelly Race points  +\(race.ui.pointsEarned)", probe: "points", detail: "\(race.ui.playerName) now has \(race.ui.pointsAfter) to spend", detailProbe: "pointsDetail") {
                    Image(systemName: "star.fill").playFont(18, .black).foregroundStyle(ResultCardMetrics.gold)
                }
            }
            if race.awards.showsRibbonRow {
                RaceRewardRow(fill: ResultCardMetrics.gold.opacity(0.4), id: "race-new-ribbon", title: "New ribbon!", probe: "ribbon") {
                    Image(systemName: "rosette").playFont(18, .black).foregroundStyle(CareMenu.brown)
                }
            }
            if let t = race.awards.trophies.first {
                RaceRewardRow(fill: ResultCardMetrics.gold.opacity(0.5), id: "race-trophy", title: race.awards.trophies.count > 1 ? "Trophy! \(t.title) +\(race.awards.trophies.count - 1)" : "Trophy! \(t.title)", probe: "trophy") {
                    Image(systemName: "trophy.fill").playFont(18, .black).foregroundStyle(CareMenu.brown)
                }
            }
            if let t = race.unlockedNow {
                RaceRewardRow(fill: FocusStyle.pink.opacity(0.2), id: "race-unlocked", title: "\(t.title) course unlocked!", probe: "unlocked") {
                    Image(systemName: "lock.open.fill").playFont(17, .black).foregroundStyle(SK.pinkStrong)
                }
            }
        }
    }

    private var divider: some View { Rectangle().fill(CareMenu.brown.opacity(0.12)).frame(height: 1) }

    @ViewBuilder private var content: some View {
        if tight && !dts.isAccessibilitySize {
            HStack(alignment: .center, spacing: 24) {          // (a phone on its side: the result left, the rewards and the button right)
                VStack(spacing: 12) { header; placings }.frame(maxWidth: .infinity)
                VStack(spacing: 8) { rewards; button }.frame(maxWidth: .infinity)
            }
        } else {
            VStack(spacing: snug ? 14 : 24) {
                VStack(spacing: snug ? 8 : 12) { header; placings }
                VStack(spacing: snug ? 8 : 12) { divider; rewards }
            }.frame(maxWidth: .infinity)
        }
    }

    private var button: some View {
        Button { UIImpactFeedbackGenerator(style: .soft).impactOccurred(); AudioHub.shared.uiTap(); home() } label: {
            Text("Back Home").playFont(20, .bold).foregroundStyle(.white).resultText("home")
                .frame(maxWidth: .infinity, minHeight: 56)
                .background(Capsule().fill(SK.pinkStrong).shadow(color: FocusStyle.shadow.opacity(0.25), radius: 6, y: 3))
        }.buttonStyle(.plain).accessibilityIdentifier("race-home")
    }

    private var buttonInside: Bool { tight && !dts.isAccessibilitySize }

    private func card(scrolling: Bool) -> some View {
        VStack(spacing: snug ? 14 : 24) {
            Group {
                if scrolling { ScrollView(.vertical, showsIndicators: false) { content }.scrollBounceBehavior(.basedOnSize) } else { content }
            }
            .opacity(appeared || reduceMotion ? 1 : 0).scaleEffect(appeared || reduceMotion ? 1 : 0.97)
            if !buttonInside { button }
        }
        .padding(pad)
        .frame(maxWidth: .infinity)
        .background(RoundedRectangle(cornerRadius: 24, style: .continuous).fill(CareMenu.cream).popupGlow(cornerRadius: 24).shadow(color: FocusStyle.shadow.opacity(0.3), radius: 6, y: 3))
        .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).strokeBorder(Color.white.opacity(0.6), lineWidth: 1.5))
    }

    var body: some View {
        ViewThatFits(in: .vertical) {
            card(scrolling: false)
            card(scrolling: true).frame(height: maxHeight.isFinite ? maxHeight : nil)
        }
        .frame(maxWidth: tight ? 640 : 380, maxHeight: maxHeight)
        .onAppear { if reduceMotion { appeared = true } else { withAnimation(.easeOut(duration: 0.35)) { appeared = true } } }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("race-card")
    }
}

/// One reward of the card: an icon, a bold line and an optional small second line, on a soft tint.
private struct RaceRewardRow<Lead: View>: View {
    let fill: Color
    let id: String
    let title: String
    let probe: String
    var detail: String? = nil
    var detailID: String? = nil
    var detailProbe: String = "detail"
    @ViewBuilder let lead: () -> Lead
    @Environment(\.verticalSizeClass) private var vsc
    private var tight: Bool { vsc == .compact }
    var body: some View {
        HStack(spacing: 12) {
            lead().frame(width: 28, height: 28)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).playFont(16, .bold).foregroundStyle(CareMenu.brown).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true).resultProbe(probe)
                if let detail {
                    Text(detail).playFont(13, .medium).foregroundStyle(CareMenu.brown.opacity(0.92)).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true).resultProbe(detailProbe)
                        .accessibilityIdentifier(detailID ?? "\(id)-detail")
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 16).padding(.vertical, tight ? 4 : 8)
        .frame(maxWidth: .infinity, minHeight: tight ? 36 : 44, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(fill))
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier(id)
        .transition(A11ySettings.shared.reduceMotion ? .opacity : .scale(scale: 0.6).combined(with: .opacity))
    }
}
