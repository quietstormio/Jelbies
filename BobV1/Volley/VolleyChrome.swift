//
//  VolleyChrome.swift
//  Jelly Volleyball's screen furniture while the court is up: the score, the controls (drag the lower area to walk, the left / right buttons, a big Jump
//  button that serves, jumps, digs at a low ball and spikes when pressed again in the air), the results card and the white fade.
//  Portrait: the arrows bottom left, Jump bottom right. Landscape: the same corners, bigger. Everything has VoiceOver labels and keyboard shortcuts.
//

import SwiftUI

struct VolleyChrome: View {
    let care: GameCare
    private var volley: VolleyFlow { care.volley }
    @Environment(\.verticalSizeClass) private var vsc
    private var compact: Bool { vsc == .compact }
    @State private var stickOrigin: CGPoint?
    @State private var stickKnob: CGSize = .zero
    @State private var hitDown = false
    /// True while a finger is on the stick / hit button; SwiftUI resets it on a CANCELLED touch too (`onEnded` does not run then).
    @GestureState private var stickTouching = false
    @GestureState private var hitTouching = false
    /// The double tap on your teammate (VolleyDoubleTap): when a finger came down, and the pair of taps so far.
    @State private var tapDown: Date?
    @State private var doubleTap = VolleyDoubleTap()
    @State private var hintArmed = false
    @AppStorage("volley.hint.doubleTap") private var doubleTapHintSeen = false
    @State private var aimShown: SIMD2<Float>?
    @State private var padH: CGFloat = 0
    @State private var scorePillMaxX: CGFloat = 0
    @State private var fxText = ""
    @State private var fxTone = 0
    @State private var fxY: CGFloat = 0
    @State private var fxOpacity: Double = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            if volley.inScene {
                if volley.phase == .playing, volley.live { courtLayer }
                if volley.showsCard { PopupScrim().transition(PopupScrim.transition(motion: !A11ySettings.shared.reduceMotion)) }
                VStack(spacing: 0) {
                    topBar
                    Spacer()
                    if volley.showsCard, PadLayout.isPad { VolleyResultsCard(volley: volley, maxHeight: ResultCardMetrics.maxHeight(screenH: padH)) { volley.goHome() }.resultCardSlot().transition(.scale(scale: 0.85).combined(with: .opacity)) }
                    Spacer()
                    if volley.phase == .playing, !volley.hasResults { controls }
                }
                .padding(.horizontal, 14).padding(.bottom, compact ? 8 : 14)
                .animation(CareMenu.spring, value: volley.showsCard)
                if volley.showsCard, !PadLayout.isPad {          // (a phone: the card is centred in the screen, as the Race's is, not in what the score pill leaves)
                    VolleyResultsCard(volley: volley, maxHeight: ResultCardMetrics.maxHeight(screenH: padH)) { volley.goHome() }.resultCardSlot()
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .transition(.scale(scale: 0.85).combined(with: .opacity))
                        .animation(CareMenu.spring, value: volley.showsCard)
                }
                if volley.live, volley.ui.phase == .intro { banner("Jelly Volleyball!") }
                Text(fxText).font(.system(size: fxTone == 3 ? 52 : 40, weight: .heavy, design: .rounded))
                    .foregroundStyle(fxTone == 1 || fxTone == 3 ? Color(red: 1.0, green: 0.85, blue: 0.25) : fxTone == 2 ? Color.white.opacity(0.85) : .white)
                    .shadow(color: FocusStyle.pink.opacity(0.9), radius: 0, x: 0, y: 3).shadow(color: FocusStyle.shadow.opacity(0.35), radius: 6, y: 3)
                    .opacity(fxOpacity).offset(y: -120 + fxY).allowsHitTesting(false).accessibilityHidden(true)
                    .onChange(of: volley.ui.fxSerial) { _, _ in
                        fxText = volley.ui.fxText; fxTone = volley.ui.fxTone
                        var t = Transaction(); t.disablesAnimations = true
                        withTransaction(t) { fxY = 10; fxOpacity = 1 }
                        withAnimation(.easeOut(duration: 1.0)) { fxY = -40; fxOpacity = 0 }
                    }
            }
            if volley.coachPending, volley.phase == .playing { coachCard }
            ForfeitHomeCard(care: care)
            Color.white.opacity(Double(volley.wipe)).ignoresSafeArea().allowsHitTesting(false)
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { padH = $0 }
        .onChange(of: volley.ui.waitingToServe) { _, now in if !now, hintArmed { doubleTapHintSeen = true; hintArmed = false } }          // (shown through that one serve wait, then never again)
        .allowsHitTesting(volley.active)
        .accessibilityElement(children: .contain)
        .padStatusBarHidden(volley.inScene)
    }

    /// The first match's card: the race's first-race card (same CoachCard, same slot under the Home pill, same Next button), one rule per step.
    private var coachCard: some View {
        let rows = VolleyHelp.rows, step = min(volley.coachStep, rows.count - 1), row = rows[step]
        return ZStack {
            PopupScrim(catchesTouches: true)
            GeometryReader { g in
                let land = g.size.width > g.size.height * 1.2
                let short = !land && g.size.height < 700
                let pad = PadLayout.isPad
                let sideways = land && !pad          // (a phone on its side: the sky above the sea is only ~95 pt tall, so the card is drawn smaller and wide, one line per part, and stays above the players)
                let cardW = pad ? min(TipPlacement.width(g.size), 440) : TipPlacement.width(g.size)          // (an iPad: the pad scale the tip cards use, capped so the text and Next sit together)
                if sideways {
                    // (a phone on its side: the top-trailing corner, right of the score pill and of every player, above the Hit button; text wraps, normal size if it fits, else 0.85)
                    let pillEdge = scorePillMaxX > 0 ? scorePillMaxX - g.frame(in: .global).minX : g.size.width * 0.66
                    let room = max(g.size.width - pillEdge - 48, 150)
                    let beside = room >= 200, w = beside ? min(260, room) : min(272, g.size.width * 0.32), small = w < 200 || !beside          // (a wide one-line score pill leaves no room beside it: the card then sits just under the pill, drawn small, so Next / Disable / Skip are not squeezed to a letter)
                    CoachCard(symbol: VolleyHelp.symbol(row.0), title: row.1, text: row.2, button: step + 1 < rows.count ? "Next" : "Play", buttonID: "tip-got-it", buttonHint: step + 1 < rows.count ? "Shows the next rule" : "Starts the match",
                              onButton: { AudioHub.shared.uiTap(); volley.advanceCoach() }, dots: (current: step + 1, count: rows.count), onSkip: { AudioHub.shared.uiTap(); volley.skipCoach() }, onDisable: { TipBook.shared.disableHelpers(); volley.skipCoach() }, width: w, maxHeight: max(g.size.height - 12 - 170, 140), identifier: "volley-coach-card", padScaled: small, scaleOverride: small ? (beside ? 0.85 : 0.76) : nil, chipHeight: 44)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                        .padding(.top, beside ? 12 : 66).padding(.trailing, 24)
                } else {
                CoachCard(symbol: VolleyHelp.symbol(row.0), title: row.1, text: row.2, button: step + 1 < rows.count ? "Next" : "Play", buttonID: "tip-got-it", buttonHint: step + 1 < rows.count ? "Shows the next rule" : "Starts the match",
                          onButton: { AudioHub.shared.uiTap(); volley.advanceCoach() }, dots: (current: step + 1, count: rows.count), onSkip: { AudioHub.shared.uiTap(); volley.skipCoach() }, onDisable: { TipBook.shared.disableHelpers(); volley.skipCoach() }, width: cardW, maxHeight: max(g.size.height - 200, 160), identifier: "volley-coach-card", padScaled: pad, scaleOverride: pad && land ? Coach.padScale * 0.8 : nil, chipHeight: 44)          // (an iPad on its side: the sky is short, so the card is drawn smaller and ends well above the net)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)          // (top-centre in the sky above the sea, below the Home / score pills, never over a player, the ball or the net)
                    .padding(.top, pad ? 94 + 58 * (padHUD - 1) : (short ? 72 : 80))          // (the score pill (8 + ~58 pt) plus 12+ pt clear, on every screen)
                }
            }
        }
    }

    // MARK: top

    /// The iPad chrome scale (the one the move hint, the coach card and the cards use); 1 on a phone.
    private var padHUD: CGFloat { HUDLayout.padCardScale(size: HUDLayout.padWindowSize) }
    @ViewBuilder private var homePill: some View {
        if volley.canForfeit { ForfeitHomePill(care: care) } else { ForfeitHomePill(care: care).hidden() }          // (only a live match shows it; the same width otherwise)
    }
    private var boardSlot: some View {
        PadScaled(scale: padHUD) { scoreBoard }          // (iPad: drawn at the card scale like the rest of the iPad chrome; a phone: scale 1, untouched)
            .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).maxX } action: { scorePillMaxX = $0 }
    }
    private var topBar: some View {
        VStack(spacing: 10) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 12) {          // (room for the board between two Home-pill widths: centred, never under the pill)
                    homePill.frame(maxWidth: .infinity, alignment: .leading)
                    boardSlot
                    homePill.hidden().frame(maxWidth: .infinity, alignment: .trailing)          // (a hidden twin on the right: the board is centred on the screen, under the same centre as the hint)
                }
                VStack(spacing: 8) {          // (a narrow phone: the board is never squeezed, it takes its own centred row under the Home pill)
                    homePill.frame(maxWidth: .infinity, alignment: .leading)
                    boardSlot
                }
            }
            if volley.live, !volley.ui.touchDots.isEmpty { PadScaled(scale: padHUD) { touchDots } }
            if let hint = hint { PadScaled(scale: padHUD) { Text(hint).playFont(15, .semibold).foregroundStyle(CareMenu.brown).padding(.horizontal, 14).padding(.vertical, 6).background(Capsule().fill(CareMenu.cream.opacity(0.92))).onAppear { if !doubleTapHintSeen, hint == Self.doubleTapHint { hintArmed = true } } }.transition(.opacity) }
            if let t = volley.toast { PadScaled(scale: padHUD) { Text(t).playFont(14, .semibold).foregroundStyle(CareMenu.brown).padding(.horizontal, 14).padding(.vertical, 6).background(Capsule().fill(CareMenu.cream)) } }
        }
        .padding(.top, 8)
    }

    /// 1 · 2 · 3: your side's touches this rally (gold = Perfect).
    private var touchDots: some View {
        HStack(spacing: 6) {
            ForEach(0..<VolleyTuning.maxTouches, id: \.self) { k in
                let v = volley.ui.touchDots.indices.contains(k) ? volley.ui.touchDots[k] : 0
                Circle().fill(v == 2 ? Color(red: 1.0, green: 0.8, blue: 0.2) : v == 1 ? FocusStyle.pink : Color.white.opacity(0.5))
                    .overlay(Circle().strokeBorder(Color.white.opacity(0.8), lineWidth: 1.5)).frame(width: 15, height: 15)
            }
        }
        .padding(.horizontal, 10).padding(.vertical, 5).background(Capsule().fill(CareMenu.cream.opacity(0.85)))
        .accessibilityElement(children: .ignore).accessibilityLabel("Touch \(volley.ui.touchDots.filter { $0 > 0 }.count) of 3")
    }

    /// The two names of each pair, yours first. A Park friend filling in, or a missing name, reads as nothing extra (never an invented word).
    private var pairNames: (mine: [String], theirs: [String]) {
        func clean(_ a: [String]) -> [String] { a.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty } }
        var mine = clean([volley.playerName, volley.partnerName]), theirs = clean(volley.opponentNames)
        #if targetEnvironment(simulator)
        if let f = VolleyDev.string(forKey: "VolleyNames") {          // capture aid: `-VolleyNames Aaa,Bbb,Ccc,Ddd` forces the four shown names (long-name check)
            let n = f.split(separator: ",").map(String.init)
            if n.count == 4 { mine = [n[0], n[1]]; theirs = [n[2], n[3]] }
        }
        #endif
        if mine.isEmpty { mine = ["You"] }
        if theirs.isEmpty { theirs = ["Them"] }
        return (mine, theirs)
    }

    @ViewBuilder
    private var scoreBoard: some View {
        let u = volley.ui
        let n = pairNames
        let mineServes = u.serveTeam == 0 && u.phase != .over, theirsServe = u.serveTeam == 1 && u.phase != .over
        Group {
            scoreRow(n, u.score, mineServes, theirsServe)
            .background(Capsule().fill(CareMenu.cream).shadow(color: FocusStyle.shadow.opacity(0.2), radius: 6, y: 2))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Score. \(n.mine.joined(separator: " and ")) \(u.score[0]), \(n.theirs.joined(separator: " and ")) \(u.score[1]). First to \(VolleyTuning.pointsToWin). Controlling \(volley.teamNames.indices.contains(u.controlled) ? volley.teamNames[u.controlled] : "your Jelmiko").")
            .accessibilityValue(servingSpeech(n, mineServes: mineServes, theirsServe: theirsServe))          // (the serving dot is colour-only: VoiceOver gets it as the value)
            .accessibilityIdentifier("volley-score")
        }
    }

    private func servingSpeech(_ n: (mine: [String], theirs: [String]), mineServes: Bool, theirsServe: Bool) -> String {
        if mineServes { return "Serving: \(n.mine.isEmpty ? "your team" : n.mine.joined(separator: " and "))" }
        if theirsServe { return "Serving: \(n.theirs.isEmpty ? "their team" : n.theirs.joined(separator: " and "))" }
        return ""
    }

    /// [serving dot, names, score] | divider | [score, names, serving dot]: mirrored around the centre, both scores the same size, each pair's names beside its own end.
    private func scoreRow(_ n: (mine: [String], theirs: [String]), _ score: [Int], _ mineServes: Bool, _ theirsServe: Bool) -> some View {
        HStack(spacing: 12) {
            side(n.mine, score[0], serving: mineServes, leading: true)
            Capsule().fill(CareMenu.brown.opacity(0.28)).frame(width: 2, height: 34)
            side(n.theirs, score[1], serving: theirsServe, leading: false)
        }
        .padding(.horizontal, 20).padding(.vertical, 8)
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)          // (the score pill is dense chrome: names and digits stay whole at the largest sizes)
    }

    private func side(_ names: [String], _ pts: Int, serving: Bool, leading: Bool) -> some View {
        let dot = Circle().fill(serving ? FocusStyle.pink : Color.clear).frame(width: 12, height: 12)
            .overlay(Circle().stroke(serving ? CareMenu.brown.opacity(0.45) : Color.clear, lineWidth: 1))          // (the serving side: a clear pink dot; the slot is kept so the board never shifts)
        let nameStack = VStack(alignment: leading ? .leading : .trailing, spacing: 0) {
            ForEach(Array(names.enumerated()), id: \.offset) { _, nm in
                Text(nm).playFont(14, .semibold).lineLimit(1).minimumScaleFactor(0.75).frame(maxWidth: 104, alignment: leading ? .leading : .trailing).fixedSize(horizontal: true, vertical: false)
            }
        }
        let score = Text("\(pts)").playFont(36, .black).monospacedDigit().frame(minWidth: 24)
        return HStack(spacing: 8) {
            if leading { dot; nameStack; score } else { score; nameStack; dot }
        }.foregroundStyle(CareMenu.brown)
    }

    private var hint: String? {
        let u = volley.ui
        guard volley.live else { return nil }
        if u.humanServes { return u.serveBehind ? "Your serve. Tap to toss, tap again at the top" : "Your serve. Walking to the line" }
        if u.waitingToServe { return doubleTapHintSeen ? "Their Serve" : Self.doubleTapHint }
        return nil
    }

    private func banner(_ s: String) -> some View {
        Text(s).font(.system(size: 64, weight: .heavy, design: .rounded)).foregroundStyle(.white)
            .shadow(color: FocusStyle.pink.opacity(0.9), radius: 0, x: 0, y: 3).shadow(color: FocusStyle.shadow.opacity(0.35), radius: 6, y: 3)
            .allowsHitTesting(false).offset(y: -40).transition(.opacity)
    }

    // MARK: controls

    private var assisted: Bool { volley.sim?.autoMove == true }

    /// The whole-screen layer under the HUD: the floating stick on the left half, the double-tap that switches control, the call bubbles.
    private var courtLayer: some View {
        GeometryReader { g in
            ZStack {
                Color.clear.contentShape(Rectangle())
                    .gesture(tapWatch(g.size))
                // the left half: the floating stick (it appears where the thumb lands)
                HStack(spacing: 0) {
                    ZStack {
                        Color.clear.contentShape(Rectangle())
                            .gesture(DragGesture(minimumDistance: 0)
                                .updating($stickTouching) { _, state, _ in state = true }
                                .onChanged { v in
                                    guard !assisted else { return }
                                    if stickOrigin == nil { stickOrigin = v.startLocation }
                                    let o = stickOrigin ?? v.startLocation
                                    var d = CGSize(width: v.location.x - o.x, height: v.location.y - o.y)
                                    let m = hypot(d.width, d.height), R: CGFloat = 54
                                    if m > R { d = CGSize(width: d.width / m * R, height: d.height / m * R) }
                                    stickKnob = d
                                    care.volleyStick(SIMD2(Float(d.width / R), Float(d.height / R)))
                                }
                                .onEnded { _ in stickOrigin = nil; stickKnob = .zero; care.volleyStick(.zero) })
                            .simultaneousGesture(tapWatch(g.size))
                            .accessibilityElement().accessibilityLabel("Move Stick").accessibilityIdentifier("volley-move")
                            .accessibilityHint(assisted ? "Not needed. The Jelmiko walks for you." : "Touch and drag on the left half of the screen to walk. VoiceOver passes your touch straight through.")
                            .accessibilityAddTraits(.allowsDirectInteraction)
                            .padding(.top, 110)
                            .onChange(of: stickTouching) { _, now in
                                guard !now, stickOrigin != nil else { return }          // (a normal lift has cleared it in onEnded)
                                stickOrigin = nil; stickKnob = .zero; care.volleyStick(.zero)
#if DEBUG || JELBIES_DEV_ARGS || targetEnvironment(simulator)
                                NSLog("[touch] volley stick let go after a cancelled touch")
#endif
                            }
                        if let o = stickOrigin {
                            ZStack {
                                Circle().fill(Color.white.opacity(0.22)).frame(width: 118, height: 118)
                                Circle().strokeBorder(Color.white.opacity(0.7), lineWidth: 2.5).frame(width: 118, height: 118)
                                Circle().fill(CareMenu.cream).frame(width: 52, height: 52).shadow(color: FocusStyle.shadow.opacity(0.25), radius: 4, y: 2).offset(stickKnob)
                            }.position(o).allowsHitTesting(false)
                        }
                    }
                    .frame(width: g.size.width * 0.5)
                    Spacer(minLength: 0).allowsHitTesting(false)
                }
                teammateElement(g.size)
                if !volley.ui.calls.isEmpty {
                    TimelineView(.animation(minimumInterval: 1.0 / 60)) { _ in
                        ZStack {
                            ForEach(volley.ui.calls, id: \.self) { i in
                                if volley.bodyPos.indices.contains(i), let pt = GameCamera.screenPoint(floor: SIMD2(volley.bodyPos[i].x, volley.bodyPos[i].z), y: volley.bodyPos[i].y + 0.75, size: g.size) {
                                    Text("!").font(.system(size: 26, weight: .black, design: .rounded)).foregroundStyle(.white)
                                        .frame(width: 36, height: 36).background(Circle().fill(SK.pinkStrong).shadow(color: FocusStyle.shadow.opacity(0.3), radius: 4, y: 2))
                                        .position(pt)
                                }
                            }
                        }
                    }.allowsHitTesting(false)
                }
            }
            #if targetEnvironment(simulator)
            .task {          // capture aid: `-VolleyPickLog 1` writes where each of your two Jelmiko is on the screen (feet, crown, middle, width, reach, layer size, in points) every 2 s: compare with a screenshot (points x scale = pixels)
                guard VolleyDev.bool(forKey: "VolleyPickLog") else { return }
                while !Task.isCancelled {
                    try? await Task.sleep(nanoseconds: 2_000_000_000)
                    for i in 0..<min(4, volley.bodyPos.count) {          // (all four: the end-on spacing check measures each pair's overlap)
                        let b = volley.bodyPos[i]
                        guard let c = VolleyPick.centre(b, size: g.size), let f = GameCamera.screenPoint(floor: SIMD2(b.x, b.z), y: 0, size: g.size), let t = GameCamera.screenPoint(floor: SIMD2(b.x, b.z), y: b.y, size: g.size) else { continue }
                        care.volleyAidLog(String(format: "PICKGEO layer %.0fx%.0f body %d world (%.2f, %.2f, %.2f) feet (%.0f, %.0f) crown (%.0f, %.0f) middle (%.0f, %.0f) reach %.0f width %.1f controlled %d\n", g.size.width, g.size.height, i, b.x, b.y, b.z, f.x, f.y, t.x, t.y, c.x, c.y, VolleyPick.reach(b, size: g.size) ?? 0, VolleyPick.width(b, size: g.size) ?? 0, volley.ui.controlled))
                    }
                }
            }
            .task {          // capture aid: `-VolleyAutoDoubleTap 1` double-taps your teammate (the same lift / pick path as a finger) 6 s into the match, then once more 4 s later
                guard VolleyDev.bool(forKey: "VolleyAutoDoubleTap") else { return }
                for _ in 0..<2 {
                    try? await Task.sleep(nanoseconds: 6_000_000_000)
                    let mate = 1 - min(max(volley.ui.controlled, 0), 1)
                    guard volley.bodyPos.indices.contains(mate), let pt = VolleyPick.centre(volley.bodyPos[mate], size: g.size) else { continue }
                    let t = Date().timeIntervalSinceReferenceDate
                    _ = doubleTap.lift(at: pt, time: t, press: 0.08, travel: 1)
                    if doubleTap.lift(at: pt, time: t + 0.15, press: 0.08, travel: 1) { pick(pt, g.size) }
                }
            }
            #endif
        }
        .coordinateSpace(name: Self.courtSpace)
        .ignoresSafeArea()
        .defersSystemGestures(on: .bottom)          // the bottom-edge controls win over the home swipe on the first touch
    }

    static let courtSpace = "volleyCourt"
    /// Shown once, on the first serve of theirs (the line the screen already uses for "Their serve").
    static let doubleTapHint = "Double-tap your teammate to switch"

    /// Every touch that lifts is watched in the court layer's own space (not the padded left-half layer's: that was ~110 pt off, so a double tap on your teammate, who stands on the left,
    /// missed him): two short, still taps within 0.3 s on one of your Jelmiko switch to him. Whatever else the finger did (the stick) is untouched: this only listens.
    private func tapWatch(_ size: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .named(Self.courtSpace))
            .onChanged { _ in if tapDown == nil { tapDown = Date() } }
            .onEnded { v in
                let down = tapDown ?? v.time
                tapDown = nil
                let travel = hypot(v.translation.width, v.translation.height)
                if doubleTap.lift(at: v.location, time: v.time.timeIntervalSinceReferenceDate, press: v.time.timeIntervalSince(down), travel: travel) { pick(v.location, size) }
            }
    }

    /// VoiceOver: an element on your teammate with the action "Switch to <name>".
    private func teammateElement(_ size: CGSize) -> some View {
        TimelineView(.animation(minimumInterval: 0.25)) { _ in
            let mate = 1 - min(max(volley.ui.controlled, 0), 1)
            let name = volley.teamNames.indices.contains(mate) && !volley.teamNames[mate].isEmpty ? volley.teamNames[mate] : "your teammate"
            if volley.bodyPos.indices.contains(mate), let pt = VolleyPick.centre(volley.bodyPos[mate], size: size) {
                Color.clear.frame(width: 130, height: 150).contentShape(Rectangle()).position(pt)
                    .allowsHitTesting(false)
                    .accessibilityElement().accessibilityLabel(name).accessibilityIdentifier("volley-teammate")
                    .accessibilityAddTraits(.isButton)
                    .accessibilityAction(named: "Switch to \(name)") { care.volleySwitch(to: mate) }
            }
        }
    }

    /// A double tap: the nearest of your two Jelmiko to the finger takes control (see VolleyPick for the touch area). Nothing else happens on a double tap: no hit, serve or aim (those
    /// live on the Hit button). The haptic comes from the `.switched` event. Works in every match state, the serve wait included (it changes who is steered, not who serves).
    private func pick(_ at: CGPoint, _ size: CGSize) {
        guard volley.live, volley.bodyPos.count >= 2 else { return }
        doubleTapHintSeen = true
        if let i = VolleyPick.nearest(bodies: Array(volley.bodyPos.prefix(2)), at: at, size: size), i != volley.ui.controlled { care.volleySwitch(to: i) }
    }

    private var controls: some View {
        HStack(alignment: .bottom, spacing: 12) {
            if assisted {
                PadScaled(scale: HUDLayout.padCardScale(size: HUDLayout.padWindowSize)) {          // iPad: the pill drawn at the card scale (phone: scale 1, untouched)
                    Text("The Jelmiko walks for you").playFont(13, .semibold).foregroundStyle(CareMenu.brown).padding(.horizontal, 12).padding(.vertical, 6)
                        .background(Capsule().fill(CareMenu.cream.opacity(0.9)))
                }.padding(.bottom, 8 * HUDLayout.padCardScale(size: HUDLayout.padWindowSize))
            } else if stickOrigin == nil {
                PadScaled(scale: HUDLayout.padCardScale(size: HUDLayout.padWindowSize)) {
                    Text("Hold the Left Side to Move").playFont(12, .semibold).foregroundStyle(CareMenu.brown.opacity(0.85)).padding(.horizontal, 10).padding(.vertical, 5)
                        .background(Capsule().fill(CareMenu.cream.opacity(0.75)))
                }.padding(.bottom, 10 * HUDLayout.padCardScale(size: HUDLayout.padWindowSize)).allowsHitTesting(false)
            }
            Spacer(minLength: 0)
            hit
        }
        .frame(maxWidth: .infinity)
    }

    private var hit: some View {
        let serving = volley.ui.humanServes || volley.ui.serveMeter >= 0
        let size: CGFloat = compact ? 108 : 138
        return VStack(spacing: 6) {
            if volley.ui.serveMeter >= 0 { serveArc.frame(width: size + 10, height: 46) }
            ZStack {
                Circle().fill(hitDown ? FocusStyle.pink.opacity(0.6) : CareMenu.cream)
                    .shadow(color: FocusStyle.shadow.opacity(hitDown ? 0.12 : 0.28), radius: hitDown ? 4 : 6, y: hitDown ? 1 : 3)
                Circle().strokeBorder(Color.white.opacity(0.6), lineWidth: 2)
                VStack(spacing: 2) {
                    Image(systemName: serving ? "figure.volleyball" : "hand.tap.fill").font(.system(size: compact ? 26 : 34, weight: .bold))
                    Text(volley.ui.hitLabel).playFont(compact ? 18 : 22, .heavy)
                }.foregroundStyle(CareMenu.brown)
                if let a = aimShown {
                    // the ghost aim line: from the button's centre out toward where the hit will go
                    Path { p in p.move(to: CGPoint(x: size / 2, y: size / 2)); p.addLine(to: CGPoint(x: size / 2 + CGFloat(a.x) * size * 0.34, y: size / 2 + CGFloat(a.y) * size * 0.34)) }
                        .stroke(FocusStyle.pink.opacity(0.7), style: StrokeStyle(lineWidth: 5, lineCap: .round, dash: [1, 9]))
                        .frame(width: size, height: size)
                    Circle().fill(FocusStyle.pink).frame(width: 14, height: 14).offset(x: CGFloat(a.x) * size * 0.34, y: CGFloat(a.y) * size * 0.34)
                }
            }
            .frame(width: size, height: size)
            .scaleEffect(hitDown ? 0.96 : 1)
            .opacity(!volley.live ? 0.55 : volley.ui.hitDim ? 0.45 : 1)
            .animation(.easeOut(duration: 0.08), value: hitDown)
            .contentShape(Circle())
            .gesture(DragGesture(minimumDistance: 0)
                .updating($hitTouching) { _, state, _ in state = true }
                .onChanged { v in
                    if !hitDown { hitDown = true; aimShown = nil; care.volleyTap(touched: v.time) }
                    let dx = v.translation.width, dy = v.translation.height
                    if hypot(dx, dy) > 20 {
                        let a = SIMD2<Float>(Float(max(-1, min(1, dx / 52))), Float(max(-1, min(1, dy / 52))))          // (on the screen: right, down)
                        aimShown = a; care.volleyAim(a)
                    }
                }
                .onEnded { _ in hitDown = false; DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { if !hitDown { aimShown = nil } } })
            .onChange(of: hitTouching) { _, now in
                guard !now, hitDown else { return }          // (a normal lift has cleared it in onEnded)
                hitDown = false; DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { if !hitDown { aimShown = nil } }
#if DEBUG || JELBIES_DEV_ARGS || targetEnvironment(simulator)
                NSLog("[touch] volley hit button let go after a cancelled touch")
#endif
            }
            .background { Button("") { care.volleyTap() }.keyboardShortcut(.space, modifiers: []).frame(width: 0, height: 0).opacity(0).accessibilityHidden(true) }
            .accessibilityElement().accessibilityLabel(volley.ui.hitLabel).accessibilityIdentifier("volley-jump").accessibilityAddTraits(.isButton)
            .accessibilityHint("Tap to jump and hit. The label tells you the move: bump, set, spike, dig or block. Optional: slide your thumb on the button to aim the ball.")
            .accessibilityAction { care.volleyTap() }
        }
    }

    /// The serve meter: a small arc with the sweet spot marked; tap again when the dot is in it.
    private var serveArc: some View {
        let u = volley.ui
        let lo: Double = 200 + 140 * Double(u.serveSweet - u.serveHalf)
        let hi: Double = 200 + 140 * Double(u.serveSweet + u.serveHalf)
        let t: Double = Double(min(max(u.serveMeter, 0), 1))
        return GeometryReader { g in
            let r: CGFloat = g.size.width / 2
            let c = CGPoint(x: g.size.width / 2, y: g.size.height + r * 0.2)
            let ang: Double = Angle.degrees(200 + 140 * t).radians
            let dot = CGPoint(x: c.x + CGFloat(cos(ang)) * r, y: c.y + CGFloat(sin(ang)) * r)
            ZStack {
                ServeArcShape(from: 200, to: 340).stroke(Color.white.opacity(0.55), style: StrokeStyle(lineWidth: 8, lineCap: .round))
                ServeArcShape(from: lo, to: hi).stroke(Color(red: 1.0, green: 0.8, blue: 0.2), style: StrokeStyle(lineWidth: 10, lineCap: .round))
                Circle().fill(FocusStyle.pink).frame(width: 16, height: 16).position(dot)
            }
        }.allowsHitTesting(false)
    }
}

struct ServeArcShape: SwiftUI.Shape {
    var from: Double, to: Double
    func path(in rect: CGRect) -> Path {
        let r = rect.width / 2
        var p = Path()
        p.addArc(center: CGPoint(x: rect.midX, y: rect.height + r * 0.2), radius: r, startAngle: .degrees(from), endAngle: .degrees(to), clockwise: false)
        return p
    }
}

/// A button that reports press and release (the arrows hold).
struct HoldButton: View {
    let symbol: String
    let title: String
    let id: String
    var key: KeyEquivalent?
    var size: CGFloat = 84
    let change: (Bool) -> Void
    @State private var down = false
    var body: some View {
        Image(systemName: symbol).font(.system(size: 34, weight: .black)).foregroundStyle(CareMenu.brown)
            .frame(width: size, height: size * 0.95)
            .background(RoundedRectangle(cornerRadius: 30, style: .continuous).fill(down ? FocusStyle.pink.opacity(0.55) : CareMenu.cream)
                .shadow(color: FocusStyle.shadow.opacity(down ? 0.12 : 0.28), radius: down ? 4 : 6, y: down ? 1 : 3))
            .overlay(RoundedRectangle(cornerRadius: 30, style: .continuous).strokeBorder(Color.white.opacity(0.55), lineWidth: 1.5))
            .scaleEffect(down ? 0.96 : 1)
            .contentShape(RoundedRectangle(cornerRadius: 30, style: .continuous))
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { _ in if !down { down = true; change(true) } }
                .onEnded { _ in down = false; change(false) })
            .background { if let key { Button("") { change(true); DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { change(false) } }.keyboardShortcut(key, modifiers: []).frame(width: 0, height: 0).opacity(0).accessibilityHidden(true) } }
            .accessibilityElement().accessibilityLabel(title).accessibilityIdentifier(id).accessibilityAddTraits(.isButton)
            .accessibilityAction { change(true); DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { change(false) } }
    }
}

struct VolleyResultsCard: View {
    let volley: VolleyFlow
    /// The tallest the card may be (the chrome measures the screen); taller content scrolls inside it with "Back home" kept in view.
    var maxHeight: CGFloat = .infinity
    let home: () -> Void
    @Environment(\.verticalSizeClass) private var vsc
    private var tight: Bool { vsc == .compact }

    private var hasSecondary: Bool { volley.pointsEarned > 0 || !volley.awards.isEmpty || volley.unlockedNow != nil }

    var body: some View {
        let s = volley.sim
        let a = s?.score[0] ?? 0, b = s?.score[1] ?? 0
        ResultCardFrame(buttonColor: SK.pinkStrong, homeID: "volley-home", maxHeight: maxHeight, hasSecondary: hasSecondary, home: home) {
            Text(s?.humanTeamWon == true ? "You won!" : "Good game!").playFont(tight ? 26 : 32, .heavy).foregroundStyle(CareMenu.brown)
                .resultText("title").accessibilityAddTraits(.isHeader)
            Text("\(a)  :  \(b)").playFont(30, .heavy).monospacedDigit().foregroundStyle(CareMenu.brown)
                .resultText("score").accessibilityLabel("Score \(a) to \(b)")
            ResultCoinsLine(coinText: volley.earned.coinText)
            if volley.assistFactor < 1 { Text("Auto play pays half").playFont(14, .medium).foregroundStyle(CareMenu.brown.opacity(0.85)).resultText("assist") }
        } secondary: {
            VStack(spacing: 8) {
                if volley.pointsEarned > 0 { ResultPointsRow(title: volley.pointsTitle, detail: volley.pointsDetail, id: "volley-points") }
                if volley.awards.showsRibbonRow { ResultRewardRow(symbol: "rosette", text: "New ribbon!", id: "volley-new-ribbon", probe: "ribbon") }
                if let t = volley.awards.trophies.first {
                    ResultRewardRow(symbol: "trophy.fill", text: volley.awards.trophies.count > 1 ? "New trophy! \(t.title) +\(volley.awards.trophies.count - 1)" : "New trophy! \(t.title)", id: "volley-trophy", probe: "trophy")
                }
            }
            if let t = volley.unlockedNow { Text("\(t.title) unlocked!").playFont(15, .heavy).foregroundStyle(SK.pinkStrong).resultText("unlocked").accessibilityIdentifier("volley-unlocked") }
        }
        .accessibilityElement(children: .contain).accessibilityIdentifier("volley-card")
    }

    @ViewBuilder
    private func gainRow(_ name: String, _ v: Float) -> some View {
        if v > 0.0005 {
            HStack { Text(name).playFont(16, .semibold); Spacer(); Text("+\(Int((v * 100).rounded(.up)))").playFont(16, .heavy).monospacedDigit() }
                .foregroundStyle(CareMenu.brown).frame(width: 180)
        }
    }
}

/// The volleyball section of a Jelmiko's Trophies sheet (trophy-look-r1): one rosette per court in the court's colour with a volleyball in the middle (faint until a match is won there, a small
/// "x N" when it was won more than once), then the 5 / 10 / 25 match-win badges (faint with a lock until won). The first win on a court is that court's rosette.
struct VolleyTrophiesSection: View {
    let care: GameCare
    var who: Int
    private static let courts: [Color] = [Color(hex: 0xF0B84F), Color(hex: 0x2FB6C8), Color(hex: 0xF2705F), Color(hex: 0x4A78E8)]          // sand, aqua, coral, deep blue
    var body: some View {
        let shelf = care.race.trophies.shelf(character: care.jelly(who)?.character ?? who)
        CabinetSection(title: "Jelly Volleyball", symbol: "figure.volleyball", tint: Color(hex: 0xF2A03D), identifier: "volley-trophies") {
            CabinetRow {
                ForEach(Array(VolleyTier.allCases.enumerated()), id: \.element.rawValue) { k, t in
                    let n = shelf.volleyWon(t)
                    let c = Self.courts[min(k, Self.courts.count - 1)]
                    CabinetTile(label: t.title, earned: n > 0, count: n, glow: c, a11y: n > 0 ? "\(t.title) Jelly Volleyball ribbon: \(n) win\(n == 1 ? "" : "s")" : "\(t.title) Jelly Volleyball ribbon, not yet", id: "volley-\(t.rawValue)") {
                        CabinetRosette(base: c, symbol: "figure.volleyball")
                    }
                }
            }
            CabinetRow {
                ForEach(Trophy.allVolley.filter { $0.id.hasPrefix("vwins") }) { t in CabinetMilestone.tile(t, has: shelf.has(t)) }
            }
        }
    }
}
