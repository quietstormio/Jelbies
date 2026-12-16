//
//  ShowChrome.swift
//  The Jelly Show's screen furniture over the 3D stage (the mockups ShowLook / ShowDance / ShowTrick / ShowResults.dc.html): the round header
//  with its three pips, the Look round's judged walk-on and score card, the Dance round's Cheer meter, prompt lane, flash and foot buttons,
//  the Trick round's turn chips, meters, Glow Burst and trick menu, the results' podium, stacked bars, Drops, cup, stickers and
//  tip, the Studio drill's card, and the white fade. Portrait stacks under the Jelbie; a phone on its side puts the cards beside him.
//

import SwiftUI
import simd

struct ShowChrome: View {
    let care: GameCare
    private var show: ShowFlow { care.show }
    @Environment(\.verticalSizeClass) private var vsc
    private var compact: Bool { vsc == .compact }

    var body: some View {
        let _ = show.revision          // the rules live in the unobserved sim: every step of the show bumps this
        return ZStack {
            if show.onStage {
                ShowSpotlightLayer(care: care)          // (under every piece of chrome: the light dims the stage, never the cards)
                switch show.round {
                case .look: LookRound(care: care)
                case .dance: DanceRound(care: care)
                case .trick: TrickRound(care: care)
                case .results: if show.trickStage != .pick { TrickRound(care: care) } else { ResultsScreen(show: show) }          // (the last turn's rivals still perform)
                }
            }
            if show.coachPending, show.onStage, show.wipe == 0 { ShowCoachCard(show: show) }          // (first Show: the race-style stepped card at the top; nothing runs before the last Next)
            ForfeitHomeCard(care: care)
            Color.white.opacity(Double(show.wipe)).ignoresSafeArea().allowsHitTesting(false)
            ShowCurtainView(show: show)          // (between the dance and the first turn: shut over the whole screen, then parting)
        }
        .allowsHitTesting(show.active)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(show.active ? "show-screen" : "")
    }
}

// MARK: - shared

/// iPad only: draws its content `k` times bigger and reports the bigger size, so the layout around it makes room (phone: k = 1, nothing changes).
private struct PadScaleLayout: Layout {
    var k: CGFloat
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let v = subviews.first else { return .zero }
        let s = v.sizeThatFits(ProposedViewSize(width: proposal.width.map { $0 / k }, height: nil))
        return CGSize(width: (proposal.width ?? s.width * k), height: s.height * k)
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: bounds.origin, anchor: .topLeading, proposal: ProposedViewSize(width: bounds.width / k, height: nil))
    }
}
extension View {
    /// The Show's header and score card on an iPad: the same layout at `k` times the size (phone unchanged).
    @ViewBuilder func showPadScaled(_ k: CGFloat = 1.5) -> some View {
        if PadLayout.isPad { PadScaleLayout(k: k) { self.scaleEffect(k, anchor: .topLeading) } } else { self }
    }
}

/// Where a stage spot lands on the screen (the show camera's projection), for the ring and the chips round the Jelbie.
enum StageProject {
    static func point(_ spot: SIMD2<Float>, y: Float, frame: ShowFrame, size: CGSize) -> CGPoint {
        let cam = GameCamera.camera(aspect: Float(size.width / max(size.height, 1)), show: 1, showFrame: frame)
        let c = cam.viewProj * SIMD4<Float>(spot.x, y, spot.y, 1)
        guard c.w > 1e-4 else { return CGPoint(x: size.width / 2, y: size.height / 2) }
        return CGPoint(x: CGFloat(c.x / c.w * 0.5 + 0.5) * size.width, y: CGFloat(1 - (c.y / c.w * 0.5 + 0.5)) * size.height)
    }
    /// The Jelbie's middle and his half width on screen.
    static func body(_ spot: SIMD2<Float>, frame: ShowFrame, size: CGSize) -> (centre: CGPoint, radius: CGFloat) {
        let c = point(spot, y: BobShape.H * 0.5, frame: frame, size: size)
        let r = point(SIMD2(spot.x + BobShape.R, spot.y), y: BobShape.H * 0.5, frame: frame, size: size)
        return (c, abs(r.x - c.x))
    }
}

struct RoundHeader: View {
    let care: GameCare
    var round: Int
    var title: String
    var kicker: String? = nil
    /// The Trick round counts TURNS, not rounds: how many are used and which one is up (nil = the pips count rounds).
    var turns: TurnPips? = nil
    /// A round's "?" beside its title (the Look round: how the judges score); nil = none.
    var help: (() -> Void)? = nil
    var body: some View {
        let show = care.show
        HStack(spacing: 10) {
            if show.canForfeit { ForfeitHomePill(care: care) }          // (every round: the Home pill, then the "Go home?" card)
            VStack(alignment: .leading, spacing: 0) {
                Text(kicker ?? "ROUND \(round) OF 3 \u{00B7} \(show.rank.title.uppercased())").font(SK.font(12, .black)).foregroundStyle(ShowUI.gold).tracking(0.5)
                Text(title).font(SK.font(24, .black)).foregroundStyle(SK.cream)
            }
            .accessibilityElement(children: .combine).accessibilityIdentifier("show-round")
            Spacer()
            if let help {
                Button { AudioHub.shared.uiTap(); help() } label: {
                    Image(systemName: "questionmark").font(.system(size: 13, weight: .black)).foregroundStyle(ShowUI.brownGold)
                        .frame(width: 25, height: 25).background(Circle().fill(ShowUI.light.opacity(0.95)))
                        .frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain).accessibilityLabel("How judging works").accessibilityIdentifier("look-help")
            }
            HStack(spacing: 6) {
                if let t = turns { TurnPipRow(pips: t) }
                else { ForEach(1...3, id: \.self) { k in Capsule().fill(k <= round ? ShowUI.gold : ShowUI.platform).frame(width: 26, height: 8) } }
            }
            .accessibilityLabel(turns.map { "Round \(round) of 3, turn \(min($0.current, 2) + 1) of 3" } ?? "Round \(round) of 3")
        }
        .showPadScaled()
    }
}

/// The Trick round's pips: `used` turns are over (gold), `current` is the one up now (outlined), the rest are still to come.
struct TurnPips: Equatable {
    var used: Int
    var current: Int
    var kicker: String { "ROUND 3 OF 3" }
    /// The pips of a flow: the SAME turn the pills show (`ShowFlow.isTrickTurnNow`); all filled when no turn is being played (the round is over).
    @MainActor static func of(_ f: ShowFlow) -> TurnPips { let cur = f.trickTurnNow; return TurnPips(used: cur ?? 3, current: cur ?? 3) }
}
struct TurnPipRow: View {
    var pips: TurnPips
    var body: some View {
        HStack(spacing: 6) {
            ForEach(0..<3, id: \.self) { k in
                Capsule().fill(k < pips.used ? ShowUI.gold : ShowUI.platform).frame(width: 26, height: 8)
                    .overlay(Capsule().strokeBorder(ShowUI.gold, lineWidth: 2).opacity(k == pips.current && k >= pips.used ? 1 : 0))
            }
        }
    }
}

/// A line over the stage: the theme or a hint.
struct StagePill: View {
    var text: String
    var scale: CGFloat = 1          // iPad: larger
    var body: some View {
        Text(text).font(SK.font(14 * scale, .black)).foregroundStyle(ShowUI.brownGold).lineLimit(1).minimumScaleFactor(0.7)
            .padding(.horizontal, 14).padding(.vertical, 6).background(Capsule().fill(ShowUI.light.opacity(0.95)))
    }
}

/// The cream card every round's numbers sit in.
struct ShowCard<Content: View>: View {
    var padding: CGFloat = 12
    @ViewBuilder var content: () -> Content
    var body: some View {
        content().padding(padding).frame(maxWidth: .infinity)
            .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(SK.cream.opacity(0.96)).shadow(color: .black.opacity(0.18), radius: 6, y: 3))
    }
}

/// The rivals without a borrowed body: silhouette cards on a side podium at the back of the stage.
struct RivalPodium: View {
    let care: GameCare
    var body: some View {
        let s = care.show.sim
        let missing = (s?.rivals ?? []).indices.filter { !care.showRivalsWithBodies.contains($0) }
        if !missing.isEmpty, let s {
            HStack(spacing: 14) {
                ForEach(missing, id: \.self) { i in
                    VStack(spacing: 2) {
                        RivalBlob(tint: s.rivals[i].tint, size: 46)
                        Text(s.rivals[i].name).font(SK.font(12, .black)).foregroundStyle(ShowUI.mist).lineLimit(1)
                    }
                    .padding(.horizontal, 10).padding(.vertical, 6)
                    .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(.black.opacity(0.22)))
                    .accessibilityElement(children: .combine).accessibilityLabel("\(s.rivals[i].name) on the side podium")
                }
            }
            .accessibilityIdentifier("show-podium-rivals")
        }
    }
}

// MARK: - Look

struct LookRound: View {
    let care: GameCare
    @Environment(\.verticalSizeClass) private var vsc
    private var compact: Bool { vsc == .compact }
    private var show: ShowFlow { care.show }
    @Environment(\.accessibilityReduceMotion) private var reduceMotionEnv
    /// The "?" card is up.
    @State private var helpOpen = false
    /// The reveal: each bar's fill (0...1), the number shown in the circle and the outfit pulse; all start empty and the task below fills them one after another.
    @State private var fills: [CGFloat] = [0, 0, 0]
    @State private var shownTotal = 0
    @State private var pulse = false
    @State private var revealed = false
    private var still: Bool { reduceMotionEnv || A11ySettings.shared.reduceMotion }

    /// A judged walk-on: he stands in the spotlight in what he wore into the Studio, the judges score it, and the show moves on by itself.
    var body: some View {
        let _ = show.revision
        return GeometryReader { g in
            let size = g.size
            VStack(spacing: 0) {
                RoundHeader(care: care, round: 1, title: "Look", kicker: "ROUND 1 OF 3", help: { helpOpen = true })
                HStack { if !compact { Spacer() }; ThemePill(tag: show.theme.main, scale: PadLayout.isPad ? 1.2 : 1); Spacer() }.padding(.top, compact ? 10 : 20)
                Spacer(minLength: 0)
                if compact {
                    HStack(alignment: .bottom, spacing: 12) {
                        Spacer(minLength: 0)
                        VStack(spacing: 8) { score; cta }.frame(width: min(size.width * 0.52, 520)).opacity(show.coachPending ? 0 : 1)          // (the first Show's coach card sits over this corner: hide, keep the layout)
                    }
                } else {
                    VStack(spacing: 0) { score.showPadScaled(); cta.padding(.top, 20) }.opacity(show.coachPending ? 0 : 1)          // (the first Show's coach card sits over this: hide the panel and button, keep the layout)
                }
            }
            .padding(.horizontal, 16).padding(.top, 0).padding(.bottom, PadLayout.isPad ? 14 : 4)
            .background(alignment: .topLeading) { outfitGlow(size) }
            .overlay { if helpOpen && !show.coachPending { lookHelpCard(size) } }
        }
        .task(id: show.coachPending || show.wipe != 0) { await reveal() }
    }

    /// A soft gold halo round the Jelmiko while the Outfit bar fills (only when he wears something in the scored slots).
    @ViewBuilder private func outfitGlow(_ size: CGSize) -> some View {
        if pulse, show.sim?.outfitItems.isEmpty == false {
            let b = StageProject.body(ShowStage.playerSpot, frame: show.frame, size: size)
            Circle().fill(RadialGradient(colors: [ShowUI.gold.opacity(0.0), ShowUI.gold.opacity(0.45)], center: .center, startRadius: b.radius * 0.7, endRadius: b.radius * 1.25))
                .frame(width: b.radius * 2.5, height: b.radius * 2.5)
                .position(b.centre).allowsHitTesting(false).accessibilityHidden(true)
                .transition(.opacity)
        }
    }

    /// The reveal, one step after another: a beat for the bow, then Outfit (with the halo), the theme bar, Glow, and the number counts up in the circle. Nothing blocks the button.
    private func reveal() async {
        guard !show.coachPending, show.wipe == 0, !revealed else { return }
        revealed = true
        let p = show.sim?.lookParts ?? (outfit: 0, stats: 0, glow: 0)
        let target = [p.outfit / ShowTuning.lookOutfit, p.stats / ShowTuning.lookStats, p.glow / ShowTuning.lookGlow].map { CGFloat(min(max($0, 0), 1)) }
        let total = Int((show.sim?.lookScore ?? 0).rounded())
        if still { fills = target; shownTotal = total; return }
        try? await Task.sleep(nanoseconds: 900_000_000)
        for i in 0..<3 {
            if i == 0 { withAnimation(.easeInOut(duration: 0.4)) { pulse = true } }
            withAnimation(.easeOut(duration: 0.55)) { fills[i] = target[i] }
            try? await Task.sleep(nanoseconds: i == 0 ? 900_000_000 : 600_000_000)
            if i == 0 { withAnimation(.easeOut(duration: 0.4)) { pulse = false } }
        }
        let steps = 16
        for k in 1...steps { shownTotal = total * k / steps; try? await Task.sleep(nanoseconds: 30_000_000) }
        shownTotal = total
    }

    /// The "?" card: the game's one CoachCard, over the same dim as the other coach cards.
    private func lookHelpCard(_ size: CGSize) -> some View {
        ZStack(alignment: .top) {
            PopupScrim(catchesTouches: true).onTapGesture { helpOpen = false }
            CoachCard(symbol: "eye.fill", title: "How Judges Score", parts: ShowHelp.lookParts(theme: show.theme.main), partsTotal: ShowHelp.lookTotal, button: "Got It", buttonID: "tip-got-it", buttonHint: "Closes this card",
                      onButton: { AudioHub.shared.uiTap(); helpOpen = false }, width: TipPlacement.width(size), maxHeight: max(size.height - 200, 160), identifier: "tip-show-look", padScaled: true, compact: size.width > size.height * 1.2)
                .padding(.top, size.width > size.height * 1.2 ? 12 : 112)
        }
        .ignoresSafeArea()
    }

    private var score: some View {
        let s = show.sim
        let parts = s?.lookParts ?? (outfit: 0, stats: 0, glow: 0)
        let total = Int((s?.lookScore ?? 0).rounded())
        let d: CGFloat = compact ? 84 : 104
        return ShowCard(padding: compact ? 12 : 16) {
            HStack(spacing: compact ? 14 : 16) {
                VStack(spacing: 0) {
                    Text("\(shownTotal)").font(SK.font(compact ? 32 : 40, .black)).foregroundStyle(SK.ink).monospacedDigit().contentTransition(.numericText())
                    Text("Look").font(SK.font(12, .black)).foregroundStyle(ShowUI.brownGold)
                }
                .frame(width: d, height: d).background(Circle().fill(ShowUI.gold)).overlay(Circle().strokeBorder(ShowUI.goldDeep, lineWidth: 4))
                .accessibilityElement(children: .combine).accessibilityLabel("Look \(total)").accessibilityIdentifier("look-score")
                VStack(spacing: compact ? 8 : 13) {
                    part("Outfit", parts.outfit, ShowTuning.lookOutfit, SK.honeyDeep, fill: fills[0])
                    part(show.theme.main.title, parts.stats, ShowTuning.lookStats, ShowUI.tag(show.theme.main), fill: fills[1])
                    part("Glow", parts.glow, ShowTuning.lookGlow, SK.sky, fill: fills[2])
                }
            }
        }
        .animation(.easeOut(duration: 0.3), value: shownTotal)
    }
    private func part(_ name: String, _ v: Float, _ max: Float, _ c: Color, fill: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 6) {
                Text(name).font(SK.font(16, .black)).foregroundStyle(SK.ink).lineLimit(1)
                Spacer(minLength: 4)
                Text("\(Int((fill * CGFloat(max)).rounded())) / \(Int(max))").font(SK.font(14, .black)).foregroundStyle(ShowUI.brownGold).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
            }
            GeometryReader { g in ZStack(alignment: .leading) { Capsule().fill(ShowUI.bar); Capsule().fill(c).frame(width: Swift.max(4, g.size.width * fill)) } }.frame(height: 12)
        }
        .accessibilityElement(children: .combine).accessibilityLabel("\(name) \(Int(v.rounded())) of \(Int(max))")
    }

    private var cta: some View {
        ShowCTA(title: "Start Dance Contest", symbol: nil, id: "look-next", height: compact ? 50 : 60) { show.finishLook() }
    }
}

// MARK: - Dance

struct DanceRound: View {
    let care: GameCare
    @Environment(\.verticalSizeClass) private var vsc
    private var compact: Bool { vsc == .compact }
    private var show: ShowFlow { care.show }
    private let light = UIImpactFeedbackGenerator(style: .light)
    private var done: Bool { show.beat == .danced }

    // The trimmed Dance screen (boards dance_count / dance_mid / dance_done / land_dance): one dancer, one thin Cheer strip, the flash in its own slot, the lane with the
    // count inside it, a song-progress line, the two foot buttons; after the song one card (score, cheer word, Perfect / Good / Slip once) and "Next: Trick".
    var body: some View {
        Group {
            if compact { landscape } else { portrait }
        }
        .animation(CareMenu.spring, value: show.beat)
    }

    /// Portrait (and iPad): header, then from the bottom up the buttons, the progress line, the lane, the flash slot and the Cheer strip.
    private var portrait: some View {
        VStack(spacing: 0) {
            RoundHeader(care: care, round: 2, title: "Dance", kicker: kicker)
            Spacer(minLength: 0)
            cheer.padding(.bottom, done ? 12 : 6)
            if done {
                doneCard.padding(.bottom, 16)
                next
            } else {
                Group {          // (these leave at once when the song ends: the score card never shares the screen with them)
                    flash.frame(height: 46).padding(.bottom, 6)
                    laneWithCount
                    progress.padding(.top, 10)
                    DanceFeet(live: show.buttonsLive, side: nil, press: press).frame(height: 148).padding(.top, 12)
                }
                .transition(.identity)
            }
        }
        .padding(.horizontal, 16).padding(.bottom, PadLayout.isPad ? 14 : 0)
    }

    /// Landscape: the dancer stays clear. Cheer strip top right with the flash under it; the lane and progress line between two foot buttons in the bottom corners;
    /// after the song the card and "Next: Trick" take that band.
    private var landscape: some View {
        ZStack(alignment: .top) {
            VStack(spacing: 0) {
                RoundHeader(care: care, round: 2, title: "Dance", kicker: kicker).padding(.top, 14)
                HStack {
                    Spacer(minLength: 0)
                    VStack(spacing: 6) {
                        cheer
                        if !done { flash.frame(height: 46) }
                    }
                    .frame(width: 312)
                }
                .padding(.top, 4)
                Spacer(minLength: 0)
                if done {
                    HStack(alignment: .bottom, spacing: 12) {
                        doneCard
                        next.frame(width: 250)
                    }
                    .padding(.bottom, 4)
                } else {
                    HStack(alignment: .bottom, spacing: 12) {
                        DanceFeet(live: show.buttonsLive, side: 0, press: press).frame(width: 152, height: 146)
                        VStack(spacing: 6) { progress; laneWithCount }
                        DanceFeet(live: show.buttonsLive, side: 1, press: press).frame(width: 152, height: 146)
                    }
                    .transition(.identity)
                }
            }
            .padding(.horizontal, 0).padding(.bottom, 0)
        }
    }

    private var kicker: String { "ROUND 2 OF 3" }

    private func press(_ foot: Int) { light.impactOccurred(intensity: 0.5); show.tap(foot: foot) }

    // MARK: Cheer, flash, lane, progress

    private var cheer: some View {
        let c = show.sim?.cheer ?? 0
        return CheerStrip(value: c, tick: ShowScoring.burstCheer)
            .accessibilityElement(children: .combine).accessibilityLabel("Cheer \(Int((c * 100).rounded())) percent").accessibilityIdentifier("dance-cheer")
    }

    /// "Perfect!" / "Good" / "Slip": its own slot above the lane; the old word goes at once, the new one scales in.
    private var flash: some View {
        Group {
            switch show.flash {
            case .perfect?: Text("Perfect!").foregroundStyle(ShowUI.gold)
            case .good?: Text("Good").foregroundStyle(.white)
            case .miss?: Text("Slip").foregroundStyle(ShowUI.mist)
            case nil: Text(" ")
            }
        }
        .font(SK.font(30, .black)).shadow(color: .black.opacity(0.4), radius: 4, y: 2)
        .id(show.flashSerial).transition(.asymmetric(insertion: .scale(scale: 1.4).combined(with: .opacity), removal: .identity))
        .frame(maxWidth: .infinity).frame(height: 46)
        .animation(.easeOut(duration: 0.12), value: show.flashSerial)
        .allowsHitTesting(false)
        .accessibilityIdentifier("dance-flash")
    }

    /// The lane; the 3-2-1 and GO! sit inside it (it is empty until the first step comes).
    private var laneWithCount: some View {
        PromptLane(care: care).accessibilityIdentifier("dance-prompts")
            .overlay {
                // a TimelineView: `showsGo` depends on the dance clock, which the observation system does not track, so the word is re-evaluated every frame (else it stays until some other state changes)
                TimelineView(.animation(minimumInterval: 1.0 / 30)) { _ in
                    ZStack {
                        if show.showsCountdown { count("\(show.countdown)") }
                        else if show.showsGo { count("GO!") }
                    }
                }
            }
    }
    private func count(_ s: String) -> some View {
        Text(s).font(.system(size: 84, weight: .heavy, design: .rounded)).foregroundStyle(.white).minimumScaleFactor(0.5).lineLimit(1)
            .shadow(color: SK.pink.opacity(0.9), radius: 0, x: 0, y: 3).shadow(color: .black.opacity(0.35), radius: 6, y: 3)
            .id(show.cueSerial).transition(.asymmetric(insertion: .scale(scale: 1.6).combined(with: .opacity), removal: .identity)).allowsHitTesting(false)          // (the old number goes at once: never two words in the lane)
            .accessibilityIdentifier("show-count")
    }

    /// A thin line under the lane: how far into the song (no count of steps, so it is right for any pattern); VoiceOver gets the steps as its value.
    private var progress: some View {
        let d = show.sim?.dance
        return TimelineView(.animation(minimumInterval: 1.0 / 30)) { _ in
            let f = CGFloat(show.danceProgress)
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(ShowUI.platform)
                    Capsule().fill(ShowUI.gold).frame(width: g.size.width * f)
                }
            }
            .frame(height: 6)
        }
        .padding(.horizontal, PadLayout.isPad ? 0 : (compact ? 0 : 24))
        .accessibilityElement().accessibilityLabel("Song progress").accessibilityValue("\(min((d?.judged ?? 0) + 1, show.dancePromptTotal)) of \(show.dancePromptTotal)")
        .accessibilityIdentifier("dance-progress")
    }

    // MARK: after the song

    private var doneCard: some View {
        let s = show.sim?.danceScore ?? 0
        let d = show.sim?.dance
        let circle = VStack(spacing: 0) {
            Text("\(Int(s.rounded()))").font(SK.font(compact ? 28 : 40, .black)).foregroundStyle(SK.ink).monospacedDigit()
            Text("Dance").font(SK.font(compact ? 10 : 13, .black)).foregroundStyle(ShowUI.brownGold)
        }
        .frame(width: compact ? 64 : 95, height: compact ? 64 : 95).background(Circle().fill(ShowUI.gold)).overlay(Circle().strokeBorder(ShowUI.goldDeep, lineWidth: 4))
        .accessibilityIdentifier("dance-score")
        let word = Text(ShowFlow.danceCheerWord(score: s)).font(SK.font(compact ? 22 : 30, .black)).foregroundStyle(SK.ink).jLine(2, scale: 0.7)
        let tallies = HStack(spacing: 8) {
            tally("Perfect \(d?.perfects ?? 0)", bg: Color(hex: 0xE3F4DD), fg: Color(hex: 0x2E6B26))
            tally("Good \(d?.goods ?? 0)", bg: Color(hex: 0xFFE7A8), fg: ShowUI.brownGold)
            tally("Slip \(d?.misses ?? 0)", bg: Color(hex: 0xF2ECE6), fg: SK.muted)
        }
        .accessibilityElement(children: .combine).accessibilityIdentifier("dance-stats")
        return ShowCard(padding: compact ? 8 : 16) {
            if compact {
                // landscape: one low row (the band under the dancer's feet, between where the foot buttons were)
                HStack(spacing: 14) { circle; VStack(alignment: .leading, spacing: 6) { word; tallies } }
            } else {
                VStack(spacing: 14) { HStack(spacing: 18) { circle; word }; tallies }
            }
        }
        .transition(.scale(scale: 0.9).combined(with: .opacity))
    }
    private func tally(_ s: String, bg: Color, fg: Color) -> some View {
        Text(s).font(SK.font(compact ? 13 : 16, .black)).foregroundStyle(fg).monospacedDigit().padding(.horizontal, 12).padding(.vertical, 6).background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(bg))
    }

    private var next: some View {
        ShowCTA(title: "Next: Trick", id: "dance-next", height: compact ? 52 : 60) { show.finishDance() }
            .transition(.scale(scale: 0.9).combined(with: .opacity))
    }
}

/// The one thin Cheer strip: the word, a bar with the Glow Burst mark (an ink tick and a small sparkle) at 75%; the bar turns gold once the mark is passed. No number, no sentence.
struct CheerStrip: View {
    var value: Float
    var tick: Float
    var body: some View {
        HStack(spacing: 12) {
            Text("Cheer").font(SK.font(16, .black)).foregroundStyle(SK.ink)
            GeometryReader { g in
                let w = g.size.width, h = g.size.height
                ZStack(alignment: .leading) {
                    Capsule().fill(ShowUI.bar)
                    Capsule().fill(value >= tick ? ShowUI.gold : SK.pink).frame(width: max(0, w * CGFloat(min(max(value, 0), 1))))
                    RoundedRectangle(cornerRadius: 2).fill(SK.ink).frame(width: 3, height: 24).offset(x: w * CGFloat(tick) - 1.5, y: 0)
                    CheerSparkle().fill(SK.cream).overlay(CheerSparkle().stroke(SK.ink, lineWidth: 1.4)).frame(width: 22, height: 22)
                        .offset(x: w * CGFloat(tick) + 12, y: -(h / 2) - 4)
                }
                .frame(height: h)
            }
            .frame(height: 14)
            .animation(.easeOut(duration: 0.25), value: value)
        }
        .padding(.horizontal, 16).frame(height: 46).frame(maxWidth: .infinity)
        .background(RoundedRectangle(cornerRadius: 23, style: .continuous).fill(SK.cream.opacity(0.96)).shadow(color: .black.opacity(0.18), radius: 6, y: 3))
    }
}

/// The four-point sparkle of the boards (24 x 24 viewBox).
struct CheerSparkle: SwiftUI.Shape {
    func path(in r: CGRect) -> Path {
        let k = r.width / 24
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: r.minX + x * k, y: r.minY + y * k) }
        var s = Path()
        s.move(to: p(12, 1.5))
        s.addCurve(to: p(22.5, 12), control1: p(12.8, 7.1), control2: p(16.9, 11.2 + 0))
        s.addCurve(to: p(12, 22.5), control1: p(16.9, 12.8), control2: p(12.8, 16.9))
        s.addCurve(to: p(1.5, 12), control1: p(11.2, 16.9), control2: p(7.1, 12.8))
        s.addCurve(to: p(12, 1.5), control1: p(7.1, 11.2), control2: p(11.2, 7.1))
        s.closeSubpath()
        return s
    }
}

/// Left / Right with the feet in the steps' colours (sky = L, pink = R). `side` nil = both in a row (portrait); 0 / 1 = one corner button (landscape). The one-button and
/// auto assists keep their own buttons.
struct DanceFeet: View {
    let live: Bool
    let side: Int?
    let press: (Int) -> Void
    var body: some View {
        switch A11ySettings.shared.raceAssist {
        case .oneButton, .auto:
            if let side { AssistFoot(side: side, prefix: "show", live: live, press: press) } else { AssistFeetRow(prefix: "show", live: live, press: press) }
        default:
            if let side { DanceFootButton(foot: side, live: live, press: press) }
            else { HStack(spacing: 14) { DanceFootButton(foot: 0, live: live, press: press); DanceFootButton(foot: 1, live: live, press: press) } }
        }
    }
}

struct DanceFootButton: View {
    let foot: Int
    let live: Bool
    let press: (Int) -> Void
    @State private var down = false
    @GestureState private var touching = false          // reset by SwiftUI when the touch ends OR is cancelled
    private var color: Color { foot == 0 ? SK.sky : SK.pink }
    private var plate: some View {
        let fill: Color = down ? FocusStyle.pink.opacity(0.55) : SK.cream
        let shadow: Color = Color.black.opacity(down ? 0.12 : 0.28)
        return RoundedRectangle(cornerRadius: 36, style: .continuous).fill(fill).shadow(color: shadow, radius: down ? 4 : 6, y: down ? 1 : 3)
    }
    var body: some View {
        VStack(spacing: 4) {
            Footprints().fill(color).frame(width: 58, height: 50)
            Text(foot == 0 ? "Left" : "Right").font(SK.font(26, .black)).foregroundStyle(SK.ink)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(plate)
        .overlay(RoundedRectangle(cornerRadius: 36, style: .continuous).strokeBorder(Color.white.opacity(0.55), lineWidth: 1.5))
        .scaleEffect(down ? 0.96 : 1).opacity(live ? 1 : 0.55)
        .animation(.easeOut(duration: 0.08), value: down)
        .contentShape(RoundedRectangle(cornerRadius: 36, style: .continuous))
        .gesture(DragGesture(minimumDistance: 0).updating($touching) { _, state, _ in state = true }.onChanged { _ in if !down { down = true; press(foot) } }.onEnded { _ in down = false })      // fires on touch DOWN
        .onChange(of: touching) { _, now in
            guard !now, down else { return }          // (a normal lift has cleared it in onEnded)
            down = false
#if DEBUG || JELBIES_DEV_ARGS || targetEnvironment(simulator)
            NSLog("[touch] show foot button let go after a cancelled touch")
#endif
        }
        .background { Button("") { press(foot) }.keyboardShortcut(foot == 0 ? .leftArrow : .rightArrow, modifiers: []).frame(width: 0, height: 0).opacity(0).accessibilityHidden(true) }
        .accessibilityElement().accessibilityLabel("\(foot == 0 ? "Left" : "Right") foot").accessibilityValue(live ? "" : "waiting")
        .accessibilityIdentifier(foot == 0 ? "show-left" : "show-right").accessibilityAddTraits(.isButton).accessibilityAction { press(foot) }
    }
}

/// The footprint of the boards: heel and toe pads of two feet in a 58 x 50 box.
struct Footprints: SwiftUI.Shape {
    func path(in r: CGRect) -> Path {
        let kx = r.width / 58, ky = r.height / 50
        var p = Path()
        func e(_ cx: CGFloat, _ cy: CGFloat, _ rx: CGFloat, _ ry: CGFloat, rot: Double = 0) {
            var q = Path(ellipseIn: CGRect(x: -rx, y: -ry, width: 2 * rx, height: 2 * ry))
            q = q.applying(CGAffineTransform(rotationAngle: CGFloat(rot * .pi / 180)).concatenating(CGAffineTransform(translationX: cx, y: cy)))
            p.addPath(q.applying(CGAffineTransform(scaleX: kx, y: ky)).applying(CGAffineTransform(translationX: r.minX, y: r.minY)))
        }
        e(17, 16, 10, 14); e(17, 38, 7, 6); e(41, 20, 10, 14, rot: 8); e(42, 42, 7, 6)
        return p
    }
}

/// The Cheer / Glow meter: a bar with a threshold tick and its label.
struct CheerMeter: View {
    var value: Float
    var tick: Float
    var color: Color
    var label: String
    var body: some View {
        VStack(spacing: PadLayout.isPad ? 7 : 2) {
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(ShowUI.bar)
                    Capsule().fill(color).frame(width: max(0, g.size.width * CGFloat(min(max(value, 0), 1))))
                    RoundedRectangle(cornerRadius: 2).fill(SK.ink).frame(width: 3, height: g.size.height + 8).offset(x: g.size.width * CGFloat(tick) - 1.5)
                }
            }
            .frame(height: 16)
            .animation(.easeOut(duration: 0.25), value: value)
            GeometryReader { g in
                Text(label).font(SK.font(11, .black)).foregroundStyle(ShowUI.brownGold).fixedSize()
                    .position(x: min(max(g.size.width * CGFloat(tick), 70), g.size.width - 70), y: 8)
            }
            .frame(height: 16)
        }
    }
}

/// The L / R prompts scrolling toward the ring, on the music's clock. 96 pt per beat, chips 40 pt and only the NEXT step grows to 52 pt (a half-beat double is 48 pt
/// apart against 46 pt of radii, so two chips never touch, also at the ring); a rest is simply a gap.
struct PromptLane: View {
    let care: GameCare
    static let pointsPerBeat: CGFloat = 96
    var body: some View {
        let show = care.show
        TimelineView(.animation(minimumInterval: 1.0 / 60)) { _ in
            let song = show.danceNow()
            let items = show.sim?.dance?.visible(at: song) ?? []
            let next = items.map(\.prompt.index).min()
            ZStack(alignment: .leading) {
                Capsule().fill(Color(red: 0.08, green: 0.05, blue: 0.13).opacity(0.6))
                Circle().strokeBorder(Color(hex: 0xFFF6EC), lineWidth: 4).frame(width: 60, height: 60).padding(.leading, 14)
                ForEach(items, id: \.prompt.index) { it in
                    let big = it.prompt.index == next
                    let size: CGFloat = big ? 52 : 40
                    Text(it.prompt.foot == 0 ? "L" : "R").font(SK.font(big ? 22 : 17, .black)).foregroundStyle(.white)
                        .frame(width: size, height: size)
                        .background(Circle().fill(it.prompt.foot == 0 ? SK.sky : SK.pink))
                        .opacity(max(0.4, 1 - 0.13 * max(it.ahead, 0)))
                        .offset(x: 14 + 30 - size / 2 + CGFloat(max(it.ahead, -0.3)) * Self.pointsPerBeat)
                }
            }
            .frame(height: 84)
            .clipShape(Capsule())
        }
        .accessibilityElement().accessibilityLabel("Prompts")
    }
}

// MARK: - Trick

struct TrickRound: View {
    let care: GameCare
    @Environment(\.verticalSizeClass) private var vsc
    private var compact: Bool { vsc == .compact }
    private var show: ShowFlow { care.show }
    /// iPad only: the chips, cards and the trick menu are drawn ~1.35x; 1 on iPhone.
    private var sc: CGFloat { PadLayout.isPad ? 1.35 : 1 }

    var body: some View {
        let _ = show.revision
        return GeometryReader { g in
            let size = g.size
            let full = CGSize(width: size.width + g.safeAreaInsets.leading + g.safeAreaInsets.trailing, height: size.height + g.safeAreaInsets.top + g.safeAreaInsets.bottom)
            let body = StageProject.body(ShowStage.playerSpot, frame: show.frame, size: size)
            ZStack(alignment: .top) {
                if show.burstFlash > 0 { Confetti(serial: show.burstFlash, at: body.centre).allowsHitTesting(false) }
                if compact {
                    // a phone on its side: the performer has the left half (the camera frame), the right column holds the turn chips and, at the bottom, the toast, the scoreboard strip
                    // and the menu (or Skip); the title and the round pips sit at the top left
                    HStack(alignment: .top, spacing: 12) {
                        VStack(alignment: .leading, spacing: 8) {
                            HStack(alignment: .center, spacing: 10) {          // (the top row, as the Dance round sideways: the Home pill, then the title; nothing of it over a Jelmiko)
                                if show.canForfeit { ForfeitHomePill(care: care) }
                                SideHeader(round: 3, title: "Trick", kicker: turnPips.kicker, turns: turnPips)
                            }
                            Spacer(minLength: 0)
                        }
                        Spacer(minLength: 0)
                        VStack(spacing: 8) {
                            turns
                            Spacer(minLength: 0)
                            bottomStack(full: full, rowCap: 4, burstHeight: 40)
                        }
                        .frame(width: size.width * 0.5)
                    }
                    .padding(.horizontal, Space.gutter).padding(.top, 10).padding(.bottom, 8)          // (inside the side safe area, a clear margin; nothing touches the bottom edge)
                } else if PadLayout.isPad && size.width > size.height {
                    // iPad landscape: the stage fills the left ~55% (the camera frame puts the Jelmiko there); chips, toast, strip and the menu / Skip are a clear right column
                    VStack(spacing: 8) {
                        RoundHeader(care: care, round: 3, title: "Trick", kicker: turnPips.kicker, turns: turnPips)
                        HStack(alignment: .top, spacing: 24) {
                            Color.clear.frame(width: size.width * 0.55 - 16)
                            VStack(spacing: 10) {
                                turns
                                Spacer(minLength: 0)
                                bottomStack(full: full, rowCap: 6, burstHeight: 48 * sc)
                            }
                            .frame(maxWidth: 560)
                        }
                    }
                    .padding(.horizontal, 16).padding(.top, 8).padding(.bottom, 24 + g.safeAreaInsets.bottom)
                } else {
                    VStack(spacing: 10) {
                        RoundHeader(care: care, round: 3, title: "Trick", kicker: turnPips.kicker, turns: turnPips)
                        turns.padReadable(760)
                        Spacer(minLength: 0)
                        bottomStack(full: full, rowCap: nil, burstHeight: 40 * sc).padReadable(760)
                    }
                    .padding(.horizontal, 16).padding(.top, 0).padding(.bottom, PadLayout.isPad ? 24 + g.safeAreaInsets.bottom : 10)
                }
            }
        }
    }

    // MARK: the bottom of the screen (the stage owns everything above it)

    /// What sits low on the screen, bottom up: the action (Skip while the entrants perform, the trick menu while he picks, a clear slot otherwise so nothing moves), the scoreboard strip,
    /// and the toast (his result, or the entrant's trick) just above the strip, with the Glow Burst button on the same row while it is ready.
    private func bottomStack(full: CGSize, rowCap: Int?, burstHeight: CGFloat) -> some View {
        let picking = show.trickStage == .pick && !(show.sim?.tricksDone ?? true)
        return VStack(spacing: 8 * sc) {
            HStack(spacing: 8 * sc) {
                ZStack {
                    if let s = show.sim, s.burstReady, picking, show.pickLive { burst(height: burstHeight) }
                    else { toast }
                }
                .frame(maxWidth: .infinity, minHeight: toastHeight)
                if rivalsOn { skipButton }          // (show-perfect-r1: Skip is a small chip beside the entrant's banner; the trick cards stay up below)
            }
            ScoreStrip(care: care, scale: sc, compact: compact)
            if show.cardsTappable || picking { menuBox(rowCap: rowCap) }          // (show-perfect-r1: the cards are up from the first second of the round; before his go they are dim and a tap queues the move: "Up next")
            else { Color.clear.frame(height: (compact ? 46 : 50) * sc) }          // (the action slot: kept so the strip stays where it is while nothing is asked of him)
        }
    }
    /// A trick row on a phone on its side: 48 pt, 44 (the tap minimum) on the smallest phones so all four moves fit without scrolling.
    /// The smallest phones (375 pt wide or tall): the entrant banner is a little tighter so a long trick name still shows whole.
    static var smallPhone: Bool { min(UIScreen.main.bounds.width, UIScreen.main.bounds.height) < 400 }
    static var compactRowH: CGFloat { smallPhone ? 44 : 48 }
    private var toastHeight: CGFloat { (compact ? 36 : 40) * sc }

    private var skipButton: some View {
        Button { UIImpactFeedbackGenerator(style: .soft).impactOccurred(); AudioHub.shared.uiConfirm(); show.skipRivals() } label: {
            HStack(spacing: 6) {
                Image(systemName: "forward.fill").font(.system(size: 14 * sc, weight: .black))
                Text("Skip").font(SK.font(16 * sc, .black))
            }
            .foregroundStyle(SK.ink).padding(.horizontal, (Self.smallPhone ? 11 : 16) * sc).frame(minHeight: toastHeight)
            .background(Capsule().fill(ShowUI.gold))
            .overlay(Capsule().strokeBorder(ShowUI.light, lineWidth: 3))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Skip").accessibilityIdentifier("rivals-skip")
    }

    private var rivalsOn: Bool { show.trickStage == .rivals }

    /// ONE line, 36 to 44 pt tall, never wider than the screen: his result ("Corkscrew jump! +24"), or the entrant on stage with her trick, stars and points (tap: skip just her).
    @ViewBuilder private var toast: some View {
        if rivalsOn, let n = show.rivalNow, let s = show.sim {
            let r = s.rivals[n.rival], t = n.turn, stars = ShowTrickInfo.difficulty(t.trick)
            Button { AudioHub.shared.uiTap(); show.skipCurrentRival() } label: {
                ViewThatFits(in: .horizontal) {          // (full size with the stars; then without the stars; then at 12 / 11 pt: the longest entrant ("Duchess Marmalade") with the longest trick ("Corkscrew jump") never ends in "…")
                    rivalRow(r.name, t.trick.title, stars: stars, showStars: true, nameSize: Self.smallPhone ? 15 : 16, trickSize: Self.smallPhone ? 13 : 14, points: t.points)
                    rivalRow(r.name, t.trick.title, stars: stars, showStars: false, nameSize: Self.smallPhone ? 15 : 16, trickSize: Self.smallPhone ? 13 : 14, points: t.points)
                    rivalRow(r.name, t.trick.title, stars: stars, showStars: false, nameSize: 12, trickSize: 11, points: t.points)
                    rivalStack(r.name, t.trick.title, stars: stars, points: t.points)          // (last: two lines inside the same 36 pt banner, every word whole)
                }
                .padding(.horizontal, (Self.smallPhone ? 9 : 14) * sc).frame(maxWidth: .infinity).frame(height: toastHeight)
                .background(Capsule().fill(SK.cream.opacity(0.97)))
                .overlay(Capsule().strokeBorder(ShowUI.lilac, lineWidth: 2))
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(rivalToastLabel)
            .accessibilityHint("Skips just this turn")
            .accessibilityAddTraits(.isButton)
            .accessibilityIdentifier("rival-banner")
        } else if let h = hint {
            Text(h).font(SK.font(17 * sc, .black)).foregroundStyle(ShowUI.brownGold).lineLimit(1).minimumScaleFactor(0.6)
                .padding(.horizontal, 16 * sc).frame(maxWidth: .infinity).frame(height: toastHeight)
                .background(Capsule().fill(ShowUI.light.opacity(0.97)))
                .accessibilityIdentifier("trick-hint")
        }
    }
    private func rivalStack(_ name: String, _ trick: String, stars: Int, points: Int) -> some View {
        HStack(spacing: 6 * sc) {
            VStack(alignment: .leading, spacing: 0) {
                Text(name).font(SK.font(13 * sc, .black)).foregroundStyle(SK.ink).lineLimit(1)
                HStack(spacing: 4 * sc) {
                    Text(trick).font(SK.font(12 * sc, .heavy)).foregroundStyle(SK.ink).lineLimit(1)
                    StarRow(n: stars, size: 9 * sc)
                }
            }
            Spacer(minLength: 2)
            Text(show.rivalScored ? "+\(points)" : "\u{2026}").font(SK.font(17 * sc, .black)).foregroundStyle(SK.ink).monospacedDigit().lineLimit(1).fixedSize().layoutPriority(2)
        }
    }
    private func rivalRow(_ name: String, _ trick: String, stars: Int, showStars: Bool, nameSize: CGFloat, trickSize: CGFloat, points: Int) -> some View {
        HStack(spacing: (Self.smallPhone ? 4 : 8) * sc) {
            Text(name).font(SK.font(nameSize * sc, .black)).foregroundStyle(SK.ink).lineLimit(1)
            Text(trick).font(SK.font(trickSize * sc, .heavy)).foregroundStyle(SK.ink).lineLimit(1)
            if showStars { StarRow(n: stars, size: (Self.smallPhone ? 10 : 11) * sc) }
            Spacer(minLength: 2)
            Text(show.rivalScored ? "+\(points)" : "\u{2026}").font(SK.font((Self.smallPhone ? 17 : 20) * sc, .black)).foregroundStyle(SK.ink).monospacedDigit().lineLimit(1).fixedSize().layoutPriority(2)
        }
    }
    private var rivalToastLabel: String {
        guard let n = show.rivalNow, let s = show.sim else { return "" }
        let t = n.turn, stars = ShowTrickInfo.difficulty(t.trick)
        let tail = show.rivalScored ? (t.success ? ", \(t.points) points" : ", a cute flop, \(t.points) points") : ""
        return "\(s.rivals[n.rival].name), \(t.trick.title), \(stars) star\(stars == 1 ? "" : "s")\(tail)"
    }

    /// The flash over the stage while he performs ("Jumping jacks! +24"); nothing otherwise.
    private var hint: String? {
        guard show.sim != nil, show.trickStage == .performing, let t = show.lastTurn else { return show.sim?.tricksDone == true && show.trickStage == .pick ? "All three done!" : nil }
        return t.success ? "\(t.trick.title)! +\(t.points)\(t.burst ? " and Glow Burst +10" : "")" : "A cute flop. +\(t.points)"
    }

    /// Three small capsules: which of the three turns it is (gold = the turn under way: "Your go", his result, or the entrant who is up) and what he scored in the ones done.
    /// The header pips follow the SAME turn index as the pills (`ShowFlow.trickTurnNow`): the turns before it are filled, it is outlined, all filled when the round is over.
    private var turnPips: TurnPips {
        TurnPips.of(show)
    }
    private var turns: some View {
        ViewThatFits(in: .horizontal) {          // (the chips share the row evenly; when their words do not all fit like that, every chip takes the width its own words need)
            turnChips(sized: false)
            turnChips(sized: true)
        }
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .accessibilityIdentifier("trick-turns")
    }
    private func turnChips(sized: Bool) -> some View {
        let s = show.sim
        let done = s?.turns.count ?? 0
        let stage = show.trickStage
        return HStack(spacing: 8) {
            ForEach(0..<3, id: \.self) { k in
                let turn = done > k ? s?.turns[k] : nil
                let playerBack = stage == .rivals && show.rivalStep == .playerBack          // (the last entrant is back: his next go is next)
                let entrantNow = stage == .rivals && show.rivalRound == k && !playerBack
                let now: Bool = show.isTrickTurnNow(k)
                let text: String = {
                    let tag = "Turn \(k + 1)"
                    if entrantNow {
                        if let i = show.rivalTurn, let s { return "\(tag) \u{00B7} \(ScoreStrip.shortName(s.rivals[i].name))" }
                        return "\(tag) \u{00B7} Rivals"
                    }
                    if let turn { return "\(tag) \u{00B7} +\(turn.points)" }
                    return now ? "\(tag) \u{00B7} \(show.pickLive ? ScoreStrip.shortName(s?.player.name ?? "You") : "Up next")" : tag          // (show-perfect-r1: "Your go" only when the move he taps runs at once; his Jelmiko still walking back = "Up next")
                }()
                TurnChip(text: text, now: now, mine: now && !entrantNow, scale: sc, height: 34, font: 15, grow: sized || entrantNow || now)
                    .accessibilityElement(children: .combine)
                    .accessibilityLabel("\(text.replacingOccurrences(of: "\u{00B7}", with: ",")) \(now ? ", now" : "")")
            }
        }
    }

    /// The Glow Burst: only while it can be used (Cheer and Glow high enough, not used yet); gone after the Burst.
    @ViewBuilder private func burst(height: CGFloat) -> some View {
        if let s = show.sim, s.burstReady {
            Button { AudioHub.shared.uiConfirm(); show.armBurst() } label: {
                HStack(spacing: 10) {
                    Image(systemName: "sparkles").font(.system(size: 22 * sc, weight: .black)).foregroundStyle(SK.ink)
                    Text("Glow Burst +10").font(SK.font((compact ? 19 : 21) * sc, .black)).foregroundStyle(SK.ink)
                }
                .frame(maxWidth: .infinity, minHeight: height)
                .background(Capsule().fill(ShowUI.gold))
                .overlay(Capsule().strokeBorder(ShowUI.light, lineWidth: 3))
                .shadow(color: ShowUI.gold.opacity(0.7), radius: 7)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Glow Burst. Plus 10 points").accessibilityIdentifier("trick-burst")
        }
    }

    /// The trick menu: one row per trick this Jelmiko knows (icon, name, stars, theme tag where it matches, points). Tap a row and he performs it.
    /// `rowCap`: the most rows shown before the list scrolls (nil = four, as the board); a soft fade at the bottom hints at more.
    private func menuBox(rowCap: Int?) -> some View {
        let s = show.sim
        let known = s?.knownTricks ?? []
        let live = show.pickLive          // (his go: full colour; before it the cards are dim and a tap queues the move)
        let cap = rowCap ?? 4
        return ScrollView(.vertical, showsIndicators: false) {
            VStack(spacing: compact ? (Self.compactRowH < 48 ? 4 : 5) : 6) { ForEach(known, id: \.rawValue) { t in row(t, live: live) } }.padding(.vertical, 2)
        }
        .scrollBounceBehavior(.basedOnSize)
        .frame(maxHeight: Self.menuHeight(rows: min(known.count, cap), compact: compact, scale: sc))
        .modifier(SoftBottomFade(on: known.count > cap))
        .accessibilityIdentifier("trick-cards")
    }
    /// The rows' height (54 pt, 48 on a phone on its side, 6 / 5 pt gaps: the trick menu is as low and as small as it can be, the stage keeps the screen above it).
    static func menuHeight(rows: Int, compact: Bool, scale: CGFloat = 1) -> CGFloat {
        let row: CGFloat = (compact ? Self.compactRowH : 54) * scale, gap: CGFloat = compact ? (Self.compactRowH < 48 ? 4 : 5) : 6
        let shown = CGFloat(max(rows, 1))
        return shown * row + (shown - 1) * gap + 4
    }
    private func row(_ t: VoiceTrick, live: Bool) -> some View {
        let s = show.sim!
        let used = s.usedTricks.contains(t), pts = s.points(t), stars = ShowTrickInfo.difficulty(t)
        let tag = ShowTrickInfo.tags(t).first { $0 == show.theme.main } ?? ShowTrickInfo.tags(t).first { $0 == show.theme.friend }
        let queued = show.queuedPick == t && !live
        return Button { if show.cardsTappable { AudioHub.shared.uiTap(); show.pick(t) } } label: {
            HStack(spacing: 12 * sc) {
                Image(systemName: ShowTrickInfo.symbol(t)).font(.system(size: 22 * sc, weight: .heavy)).foregroundStyle(SK.ink).frame(width: 30 * sc)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(t.title).font(SK.font(19 * sc, .black)).foregroundStyle(SK.ink).lineLimit(1).minimumScaleFactor(0.7)
                        if used { Image(systemName: "checkmark.circle.fill").font(.system(size: 14 * sc, weight: .black)).foregroundStyle(SK.muted) }
                    }
                    StarRow(n: stars, size: 13 * sc)
                }
                Spacer(minLength: 4)
                if queued { Text("Up Next").font(SK.font(13 * sc, .black)).foregroundStyle(SK.ink).padding(.horizontal, 10 * sc).padding(.vertical, 3 * sc).background(Capsule().fill(ShowUI.gold)) }
                else if let tag { Text(tag.title).font(SK.font(13 * sc, .black)).foregroundStyle(SK.ink).padding(.horizontal, 10 * sc).padding(.vertical, 3 * sc).background(Capsule().fill(ShowUI.tag(tag))) }
                Text("+\(pts)").font(SK.font(24 * sc, .black)).foregroundStyle(SK.ink).monospacedDigit().frame(minWidth: 52 * sc, alignment: .trailing)
            }
            .padding(.horizontal, 16 * sc).frame(maxWidth: .infinity, minHeight: (compact ? Self.compactRowH : 54) * sc)
            .background(RoundedRectangle(cornerRadius: 20 * sc, style: .continuous).fill(SK.cream.opacity(queued ? 0.97 : (!live ? 0.8 : (used ? 0.84 : 0.97)))))          // (a card he cannot play yet or has played is paler, but its words stay full ink: they were drawn at 55 % and the stars vanished)
            .overlay { if queued { RoundedRectangle(cornerRadius: 20 * sc, style: .continuous).strokeBorder(ShowUI.gold, lineWidth: 3) } }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).disabled(!show.cardsTappable)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(t.title), \(stars) star\(stars == 1 ? "" : "s"), \(pts) points\(tag.map { ", matches \($0.title)" } ?? "")\(used ? ", shown already" : "")\(queued ? ", picked, up next" : "")")
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier("trick-\(t.rawValue)")
    }
}

/// A short burst of confetti from a point (the Glow Burst).
struct Confetti: View {
    var serial: Int
    var at: CGPoint
    @State private var start = Date()
    var body: some View {
        if A11ySettings.shared.reduceMotion { glowText } else { confetti }
    }

    /// Reduce Motion: a still "Glow Burst!" that fades, in place of the confetti.
    private var glowText: some View {
        TimelineView(.animation(minimumInterval: 0.1)) { ctx in
            let t = ctx.date.timeIntervalSince(start)
            Text("Glow Burst!").playFont(26, .black).foregroundStyle(ShowUI.gold)
                .shadow(color: .black.opacity(0.35), radius: 3, y: 2)
                .opacity(max(0, 1 - t / 1.8))
                .position(x: at.x, y: at.y - 40)
        }
        .allowsHitTesting(false).accessibilityHidden(true)
        .id(serial)
        .onAppear { start = Date() }
        .onChange(of: serial) { _, _ in start = Date() }
    }

    private var confetti: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30)) { ctx in
            let t = ctx.date.timeIntervalSince(start)
            Canvas { g, _ in
                guard t < 1.8 else { return }
                var rng = RaceRNG(seed: UInt64(serial) &* 97 &+ 5)
                for i in 0..<42 {
                    let a = Double(rng.next()) * 2 * .pi, sp = 120 + Double(rng.next()) * 220, k = Double(i % 5)
                    let x = at.x + CGFloat(cos(a) * sp * t), y = at.y + CGFloat(sin(a) * sp * t + 180 * t * t)
                    let c: Color = [ShowUI.gold, SK.pink, SK.sky, SK.mint, .white][Int(k)]
                    g.opacity = max(0, 1 - t / 1.8)
                    g.fill(Path(roundedRect: CGRect(x: x, y: y, width: 7, height: 10), cornerRadius: 2), with: .color(c))
                }
            }
        }
        .ignoresSafeArea()
        .id(serial)
        .onAppear { start = Date() }
        .onChange(of: serial) { _, _ in start = Date() }
    }
}

// MARK: - Results

struct ResultsScreen: View {
    let show: ShowFlow
    @Environment(\.verticalSizeClass) private var vsc
    private var compact: Bool { vsc == .compact }
    /// The compact card sizes: a phone on its side, or an upright phone as short as the SE (so the whole column fits with no scroll).
    private var tight: Bool { compact || HUDLayout.isShortPhone }
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var grown = false

    var body: some View {
        let s = show.sim
        let place = s?.playerPlace ?? 4
        return GeometryReader { g in
            let ins = g.safeAreaInsets
            let full = CGSize(width: g.size.width + ins.leading + ins.trailing, height: g.size.height + ins.top + ins.bottom)
            // the creature's feet on screen (the stage camera's projection): the place ribbon sits right under her, the cards under that, nothing over her
            let feet = StageProject.point(ShowStage.playerSpot, y: 0, frame: .results(pad: PadLayout.isPad), size: full)
            let feetX = feet.x - ins.leading, feetY = feet.y - ins.top
            // a phone on its side grows with its window height: 1 at 375 pt tall (the smallest phone), up to 1.2 (a Pro Max is 440)
            let gk: CGFloat = compact ? min(1.2, max(1, full.height / 375)) : 1
            let ge = (gk - 1) * 20          // (a taller phone on its side: the spare height goes into the gaps, so they stay even)
            let ribbon = ribbonView(place, k: gk)
            ZStack(alignment: .topLeading) {
                header
                if compact {
                    ribbon.position(x: feetX, y: feetY + 34 * gk)
                    HStack {
                        Spacer(minLength: 0)
                        ViewThatFits(in: .vertical) {          // (a phone on its side: the whole column fits, so the reward cards are never under a fade; the scroll is only the last resort)
                            VStack(spacing: 0) {
                                groups(podiumK: 0.45 * gk, rowGap: 7 * gk + ge, groupGap: 8 * gk + ge, k: gk).frame(maxHeight: .infinity, alignment: .center)
                                buttons(k: gk).padding(.top, Space.row * gk + ge).padding(.bottom, Space.gutter)
                            }
                            VStack(spacing: 0) {          // (the first show's badge row adds a line: the podium tiles, the buttons and the gaps give back height so it still fits whole; the words keep their size)
                                groups(podiumK: 0.45, rowGap: 6, groupGap: 6, k: 1, snug: true).frame(maxHeight: .infinity, alignment: .center)
                                buttons(k: 1, snug: true).padding(.top, 8).padding(.bottom, 12)
                            }
                            VStack(spacing: 0) {
                                ScrollView { groups(podiumK: 0.45, rowGap: 4, groupGap: 6).padding(.vertical, Space.rowTight) }.scrollBounceBehavior(.basedOnSize).scrollEdgeFadeVertical()
                                buttons(k: gk).padding(.top, Space.row * gk + ge).padding(.bottom, Space.gutter)
                            }
                        }
                        .frame(width: g.size.width * 0.51)
                    }
                    .padding(.trailing, Space.gutter)          // (a phone on its side: a clear margin inside the side safe area)
                } else {
                    VStack(spacing: 0) {
                        // the ribbon stays right under the creature; whatever room is left goes between it and the podium (never between rows). When the groups do not fit 24 apart they
                        // come closer (16, then 12 with tight rows); only then does the column scroll.
                        ViewThatFits(in: .vertical) {
                            VStack(spacing: 0) { column(rowGap: Space.row, groupGap: Space.section, k: 1, ribbon: ribbon).frame(maxHeight: .infinity, alignment: .top); buttons().padding(.top, Space.row) }
                            VStack(spacing: 0) { column(rowGap: Space.row, groupGap: 16, k: 1, ribbon: ribbon).frame(maxHeight: .infinity, alignment: .top); buttons().padding(.top, Space.row) }
                            VStack(spacing: 0) { column(rowGap: Space.rowTight, groupGap: Space.row, k: 0.65, ribbon: ribbon).frame(maxHeight: .infinity, alignment: .top); buttons().padding(.top, Space.row) }
                            VStack(spacing: 0) { column(rowGap: 8, groupGap: 8, k: 0.45, ribbon: ribbon).frame(maxHeight: .infinity, alignment: .top); buttons().padding(.top, Space.row) }
                            VStack(spacing: 0) {          // (the first show's badge row adds a line on the smallest phone: tiles, buttons and gaps give back height, the words keep their size)
                                column(rowGap: 6, groupGap: 6, k: 0.45, ribbon: ribbon, snug: true).frame(maxHeight: .infinity, alignment: .top)
                                buttons(snug: true).padding(.top, 8)
                            }
                            VStack(spacing: 0) {
                                ScrollView { column(rowGap: Space.rowTight, groupGap: Space.row, k: 0.65, ribbon: ribbon) }.scrollBounceBehavior(.basedOnSize).scrollEdgeFadeVertical()
                                buttons().padding(.top, Space.row)
                            }
                        }
                    }
                    .padReadable(560)          // iPad: the same 560 pt card width as the Race and Volleyball results
                    .padding(.top, max(52, feetY + 10)).padding(.bottom, Space.gutter)
                }
            }
            .padding(.horizontal, compact ? 0 : Space.gutter)
            .padding(.top, 0)
        }
        .onAppear { if reduceMotion { grown = true } else { withAnimation(.spring(response: 0.8, dampingFraction: 0.7).delay(0.3)) { grown = true } } }
        .accessibilityElement(children: .contain).accessibilityIdentifier("results-screen")
    }

    /// The groups under the ribbon: podium / the player's scores / what she earned. Rows inside a group `rowGap` apart, groups `groupGap` apart.
    private func groups(podiumK: CGFloat, rowGap: CGFloat, groupGap: CGFloat, k: CGFloat = 1, snug: Bool = false) -> some View {
        VStack(spacing: groupGap) {
            podium(podiumK, k: k, snug: snug)
            VStack(spacing: rowGap) { chips(k); dressedLine(k) }
            VStack(spacing: rowGap) { rewards(rowGap, k: k, snug: snug); tip(k) }
        }
    }

    private func column(rowGap: CGFloat, groupGap: CGFloat, k: CGFloat, ribbon: some View, snug: Bool = false) -> some View {
        VStack(spacing: 0) {
            ribbon.padding(.bottom, -10)
            Spacer(minLength: groupGap)
            groups(podiumK: k, rowGap: rowGap, groupGap: groupGap, snug: snug)
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("\(show.theme.title.uppercased()) \u{00B7} \(show.rank.title.uppercased())").font(SK.font(12, .black)).foregroundStyle(ShowUI.gold).tracking(0.5)
            Text("Results").font(SK.font(24, .black)).foregroundStyle(SK.cream)
        }
        .accessibilityElement(children: .combine)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.top, compact ? 14 : 0).padding(.leading, compact ? Space.gutter : 0)
    }

    /// The place, said once, as a ribbon under the creature.
    private func ribbonView(_ place: Int, k: CGFloat = 1) -> some View {
        Text(place == 1 ? "\(show.playerName) Wins!" : "\(show.playerName) Comes \(ShowUI.ordinal(place))")
            .font(SK.font(24 * k, .black)).resultProbe("place").foregroundStyle(SK.ink).lineLimit(1).minimumScaleFactor(0.6)
            .padding(.horizontal, 26 * k).padding(.vertical, 8 * k)
            .background(Capsule().fill(ShowUI.gold)).overlay(Capsule().strokeBorder(ShowUI.goldDeep, lineWidth: 3))
            .accessibilityIdentifier("results-place")
    }

    private func podium(_ k: CGFloat, k sk: CGFloat = 1, snug: Bool = false) -> some View {
        let list = show.sim?.standings ?? []
        let heights: [CGFloat] = [72, 56, 48, 44]          // (3rd and 4th were 42 / 34 pt: too short for the place and the score, so the 4th place's score was cut by the tile's base)
        let colours: [Color] = [ShowUI.goldDeep, Color(hex: 0xC9CFD8), Color(hex: 0xC98B55), ShowUI.lilac]
        let tint = JellyRoster.tint(show.character)
        // the podium order: 2nd, 1st, 3rd, 4th (the winner in the middle)
        let order = list.count == 4 ? [list[1], list[0], list[2], list[3]] : list
        return HStack(alignment: .bottom, spacing: 6) {
            ForEach(Array(order.enumerated()), id: \.offset) { _, e in
                VStack(spacing: (tight ? 2 : Space.rowTight) * sk) {
                    if e.isPlayer {
                        EntrantBubble(tint: tint, size: 34 * k).overlay(Circle().strokeBorder(ShowUI.gold, lineWidth: 3)).shadow(color: ShowUI.gold.opacity(0.8), radius: 6)
                    } else { EntrantBubble(tint: e.tint, size: 34 * k) }
                    Text(e.name).font(SK.font((tight ? 12 : 13) * sk, .black)).resultProbe("podiumName\(e.place)").foregroundStyle(e.isPlayer ? ShowUI.gold : ShowUI.mist).lineLimit(1).minimumScaleFactor(0.6).frame(height: (tight ? 16 : 20) * sk)
                    VStack(spacing: 1) {
                        Text(ShowUI.ordinal(e.place)).font(SK.font((tight ? 17 : 20) * sk, .black)).resultProbe("podiumPlace\(e.place)").foregroundStyle(SK.ink)
                        Text("\(e.scores.totalPts)").font(SK.font(12 * sk, .black)).resultProbe("podiumPts\(e.place)").foregroundStyle(SK.ink)
                    }                    .fixedSize(horizontal: false, vertical: true)          // (the two numbers keep their whole height: the 4th place's score was cut through by the tile's bottom)
                    .frame(maxWidth: .infinity, minHeight: grown ? max(heights[min(max(e.place - 1, 0), 3)] * k, (tight ? (snug ? 38 : 46) : 44) * sk) : 20)
                    .background(UnevenRoundedRectangle(topLeadingRadius: 12, topTrailingRadius: 12).fill(colours[min(max(e.place - 1, 0), 3)]))
                }
                .accessibilityElement(children: .combine).accessibilityLabel("\(e.name) \(ShowUI.ordinal(e.place)) with \(e.scores.totalPts)")
            }
        }
        .padding(.horizontal, 8)
        .background(alignment: .bottom) { Capsule().fill(ShowUI.platform).frame(height: 4).offset(y: 4) }          // (behind the tiles: the base line never crosses the 4th place's numbers)
        .padding(.bottom, 4)
        .accessibilityIdentifier("results-podium")
    }

    /// The player's own three scores (the chart of all four is gone).
    private func chips(_ k: CGFloat = 1) -> some View {
        let sc = show.sim?.playerScores ?? ShowScores()
        return HStack(spacing: Space.chipGap * k) {
            scoreChip("Look", sc.lookPts, SK.pink, k); scoreChip("Dance", sc.dancePts, Color(hex: 0xB58BDB), k); scoreChip("Trick", sc.trickPts, SK.honeyDeep, k)
        }
        .accessibilityIdentifier("results-scores")
    }
    /// A rival's Look beat the player's because of her outfit: one small line, with the pieces she wore on the scored slots.
    @ViewBuilder private func dressedLine(_ k: CGFloat = 1) -> some View {
        if let w = show.sim?.rivalLookWin {
            HStack(spacing: 6) {
                ForEach(show.rank.slotOrder.compactMap { w.outfit[$0] }, id: \.rawValue) { l in
                    if let item = StoreCatalog.item(wearing: l) { ItemArt(item: item, size: (tight ? 18 : 22) * k) }
                }
                Text("\(ScoreStrip.shortName(w.name))\u{2019}s Look \(w.look) Beat \(w.mine): Dressed for the Theme").font(SK.font((tight ? 12 : 13) * k, .heavy)).foregroundStyle(ShowUI.mist).lineLimit(2).minimumScaleFactor(tight ? 0.92 : 0.85).multilineTextAlignment(.center)          // (two lines at 11 pt or more, never one line squeezed to 8 pt)
            }
            .accessibilityElement(children: .combine).accessibilityIdentifier("results-dressed")
        }
    }
    private func scoreChip(_ name: String, _ v: Int, _ c: Color, _ k: CGFloat = 1) -> some View {
        HStack(spacing: 6 * k) { Circle().fill(c).frame(width: 11 * k, height: 11 * k); Text("\(name) \(v)").font(SK.font(15 * k, .black)).fixedSize().resultProbe("score\(name)").foregroundStyle(SK.ink) }
            .padding(.horizontal, 10 * k).padding(.vertical, 6 * k).background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(SK.cream.opacity(0.96)))
            .accessibilityElement(children: .combine)
    }

    private func cardMinH(_ k: CGFloat = 1) -> CGFloat { (tight ? 50 : 72) * k }

    private func coinCard(_ k: CGFloat = 1) -> some View {
        HStack(spacing: 10 * k) {
            JellyCoinIcon(size: (tight ? 32 : 40) * k)
            Text("+\(show.earned.coinText)").font(SK.font((tight ? 24 : 28) * k, .black)).resultProbe("coins").foregroundStyle(SK.ink).lineLimit(1).minimumScaleFactor(0.6)
        }
        .padding(.horizontal, 14).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading).background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(SK.sky).popupGlow(cornerRadius: 20))
        .accessibilityElement(children: .combine).accessibilityLabel("\(show.earned.coinText) JellyCoins").accessibilityIdentifier("results-drops")
    }

    /// The cup card (`RewardsRowLayout` sizes it, and adds the 8 points above and below the words in the split and stacked rows).
    private func cupCard(_ a: ShowProgress.Awards?, _ k: CGFloat = 1) -> some View {
        let title = a?.cup.map { $0 == 1 ? "Gold Cup" : $0 == 2 ? "Silver Cup" : "Bronze Cup" } ?? (show.sim?.playerPlace ?? 4 <= 3 ? "Cup Kept" : "No Cup This Time")
        let detail = ShowTitle.cased(a?.unlocked.map { "\($0.title) is open!" } ?? (show.rank.above.map { show.progress.requirement($0) ?? "\($0.title) is open" } ?? "Top rank!"))
        let card = HStack(spacing: (tight ? 6 : 10) * k) {
            Image(systemName: "trophy.fill").font(.system(size: (tight ? 24 : 30) * k, weight: .black)).foregroundStyle(a?.cup == 1 ? ShowUI.goldDeep : a?.cup == 2 ? Color(hex: 0x9AA3B2) : a?.cup == 3 ? Color(hex: 0xC98B55) : SK.muted.opacity(0.35))
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(SK.font((tight ? 16 : 18) * k, .black)).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true).resultProbe("cup").foregroundStyle(SK.ink)
                Text(detail).font(SK.font((tight ? 12 : 14) * k, .heavy)).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true).resultProbe("cupDetail").foregroundStyle(ShowUI.brownGold)
            }
        }
        .padding(.horizontal, (tight ? 10 : 14) * k)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading).background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(Color(hex: 0xFFE7A8)).popupGlow(cornerRadius: 20))
        return card.cardProbe("cupCard").accessibilityElement(children: .combine).accessibilityIdentifier("results-cup")
    }

    private func rewards(_ rowGap: CGFloat, k: CGFloat = 1, snug: Bool = false) -> some View {
        let a = show.awards
        return VStack(spacing: rowGap) {
            ResultsRewardsRow(minH: cardMinH(k), vPad: snug ? 4 : 8, coin: AnyView(coinCard(k)), cup: AnyView(cupCard(a, k)))
            if let a, !(a.stickers.isEmpty && a.rosette == nil) {
                let chips = Group {
                    ForEach(a.stickers, id: \.rawValue) { s in Text("\u{2605} \(s.title)").font(SK.font(11, .black)).resultProbe("sticker\(s.rawValue)").foregroundStyle(ShowUI.brownGold).lineLimit(1).fixedSize().padding(.horizontal, 7).padding(.vertical, 5).background(Capsule().fill(ShowUI.light)) }
                    if let r = a.rosette { Text("\u{2605} \(r.title)").font(SK.font(11, .black)).resultProbe("rosette").foregroundStyle(Color(hex: 0x2E6B26)).lineLimit(1).fixedSize().padding(.horizontal, 7).padding(.vertical, 5).background(Capsule().fill(Color(hex: 0xE3F4DD))) }
                }
                ViewThatFits(in: .horizontal) {          // (one row when they fit, as the board; else they wrap)
                    HStack(spacing: 4) { chips }
                    FlowLayout(spacing: 6) { chips }
                }
                .frame(maxWidth: .infinity).fixedSize(horizontal: false, vertical: true).padding(.vertical, 4)          // (the badge chips keep their whole height and a little air above and below: they were squeezed between the cards and the tip)
                .accessibilityIdentifier("results-stickers")
            }
        }
    }

    private func tip(_ k: CGFloat = 1) -> some View {
        let t = ShowShortTip.parts(show.sim, theme: show.theme)
        return ShowCard(padding: (tight ? 5 : 10) * k) {
            HStack(spacing: 10 * k) {
                Image(systemName: "lightbulb.fill").font(.system(size: (tight ? 16 : 22) * k, weight: .black)).foregroundStyle(SK.honeyDeep)
                (Text(t.head).font(SK.font((tight ? 14 : 17) * k, .black)) + (t.stars ? Text("\u{2605}\u{2605}\u{2605}").font(SK.font((tight ? 14 : 17) * k, .black)).foregroundColor(ShowUI.goldDeep) : Text("")) + Text(t.tail).font(SK.font((tight ? 14 : 17) * k, .black)))
                    .lineLimit(tight ? 1 : nil).minimumScaleFactor(tight ? 0.7 : 1).fixedSize(horizontal: false, vertical: !tight).resultProbe("tip").foregroundStyle(SK.ink)
                Spacer(minLength: 0)
            }
            .frame(minHeight: (tight ? 18 : 36) * k)
        }
        .accessibilityElement(children: .ignore).accessibilityLabel(ShowShortTip.text(show.sim, theme: show.theme))
        .accessibilityIdentifier("results-tip")
    }

    private func buttons(k: CGFloat = 1, snug: Bool = false) -> some View {
        HStack(spacing: Space.row) {
            Button { AudioHub.shared.uiTap(); show.goHome(again: true) } label: {
                Text("Again").font(SK.font(20, .black)).foregroundStyle(SK.ink).frame(maxWidth: .infinity, minHeight: (snug ? 48 : Space.buttonH) * k).background(Capsule().fill(SK.cream))
            }.buttonStyle(.plain).accessibilityIdentifier("results-again")
            ShowCTA(title: "Done", id: "results-done", height: (snug ? 48 : Space.buttonH) * k) { show.goHome() }
        }
    }
}


/// The coin card and the cup card of the results, laid out in one pass (no measuring state, so nothing can flip back and forth). Two equal cards side by side (the
/// design board). When the cup card's words do not fit its half in the card's own height (the long "Win a 1st at ..." line), the row is split 38 / 62 (coin card
/// narrower, cup card wider, same height); at the accessibility text sizes the two stack full width. The cup card gets 8 points above and below its words in the split and stacked rows;
/// in the equal row it is just the card height, so short lines look exactly as before.
private struct ResultsRewardsRow: View {
    let minH: CGFloat
    var vPad: CGFloat = 8
    let coin: AnyView
    let cup: AnyView
    @Environment(\.dynamicTypeSize) private var dts
    var body: some View {
        RewardsRowLayout(minH: minH, vPad: vPad, stackAtLargeText: dts.isAccessibilitySize) { coin; cup }
    }
}

private struct RewardsRowLayout: Layout {
    let minH: CGFloat
    let vPad: CGFloat
    let stackAtLargeText: Bool

    private func plan(_ w: CGFloat, _ subviews: Subviews) -> (coin: CGRect, cup: CGRect, size: CGSize) {
        let half = max(0, (w - 10) / 2)
        let textH = subviews[1].sizeThatFits(ProposedViewSize(width: half, height: nil)).height
        if textH <= minH + 0.5 {
            let h = max(minH, textH)
            return (CGRect(x: 0, y: 0, width: half, height: h), CGRect(x: half + 10, y: 0, width: half, height: h), CGSize(width: w, height: h))
        }
        if stackAtLargeText {
            let cupH = max(minH, subviews[1].sizeThatFits(ProposedViewSize(width: w, height: nil)).height + 2 * vPad)
            return (CGRect(x: 0, y: 0, width: w, height: minH), CGRect(x: 0, y: minH + Space.row, width: w, height: cupH), CGSize(width: w, height: minH + Space.row + cupH))
        }
        let coinW = max(0, (w - Space.row) * 0.38), cupW = max(0, w - Space.row - coinW)
        let h = max(minH, subviews[1].sizeThatFits(ProposedViewSize(width: cupW, height: nil)).height + 2 * vPad)
        return (CGRect(x: 0, y: 0, width: coinW, height: h), CGRect(x: coinW + Space.row, y: 0, width: cupW, height: h), CGSize(width: w, height: h))
    }
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        plan(proposal.width ?? 320, subviews).size
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let p = plan(bounds.width, subviews)
        subviews[0].place(at: CGPoint(x: bounds.minX + p.coin.minX, y: bounds.minY + p.coin.minY), anchor: .topLeading, proposal: ProposedViewSize(p.coin.size))
        subviews[1].place(at: CGPoint(x: bounds.minX + p.cup.minX, y: bounds.minY + p.cup.minY), anchor: .topLeading, proposal: ProposedViewSize(p.cup.size))
    }
}

/// Test-only: records the frame of a whole card (not a text) so a layout test can check that its texts lie inside it. Off unless the results probe is on.
private struct CardProbe: ViewModifier {
    let id: String
    @Environment(\.resultProbeOn) private var on
    func body(content: Content) -> some View {
        if on {
            content.background(GeometryReader { p in
                Color.clear.preference(key: ResultTextKey.self, value: [ResultTextInfo(id: id, frame: p.frame(in: .named("resultScreen")), actualHeight: p.size.height, idealHeight: p.size.height)])
            })
        } else { content }
    }
}
private extension View {
    func cardProbe(_ id: String) -> some View { modifier(CardProbe(id: id)) }
}


/// What the Show teaches itself with, and the Studio lobby's "How to Play" sheet shows: the same words (one list, two places). Symbols: the CoachCard draws SF Symbols, the lobby sheet its own icon set.
enum ShowHelp {
    struct Step { let icon: LobbyIcon.Kind, symbol: String, title: String, text: String }
    static let steps: [Step] = [
        Step(icon: .hanger, symbol: HUDMenu.symbol(.dress), title: "Dress for the Theme", text: "Pick the rank, then tap Dress Up. Clothes in today\u{2019}s style count most. A gold edge means a match."),
        Step(icon: .drop, symbol: "drop.fill", title: "Feed and Shine", text: "Theme foods fill the jars. A Clean before the Jelly Show adds Glow."),
        Step(icon: .trophy, symbol: "trophy.fill", title: "Enter the Jelly Show", text: "Look, Dance and Trick, each scored out of 100."),
        Step(icon: .tap, symbol: "hand.tap.fill", title: "Pick a Move", text: "More stars, more points."),
    ]
    /// The first Show's how-to-play cards, one as each round starts: the Dance (controls, timing) and the Trick (how to pick). The Look round only shows the outfit, so it has none.
    static let coachSteps: [Step] = [
        Step(icon: .tap, symbol: "figure.dance", title: "Dance", text: "Tap Left or Right when its chip reaches the ring.\nBlue L chips are Left, pink R chips are Right.\nRight on the beat is Perfect. A wrong foot is a Slip."),
        Step(icon: .tap, symbol: "hand.tap.fill", title: "Pick a Move", text: "Pick a trick for each of your three turns. More stars, more points.\nTap early and your pick waits for Your go."),
    ]
    /// The "?" card's three rows, mirroring the score card's bars (colours as in LookRound.score; true to ShowScoring.lookParts).
    static func lookParts(theme: WearTag) -> [CoachScorePart] {
        let name = theme.title
        return [
            CoachScorePart(symbol: "tshirt.fill", color: SK.honeyDeep, name: "Outfit", points: "\(Int(ShowTuning.lookOutfit)) Pts", line: "Wear \(name) clothes. Second-style pieces count half."),
            CoachScorePart(symbol: statSymbol(theme), color: ShowUI.tag(theme), name: name, points: "\(Int(ShowTuning.lookStats)) Pts", line: "Your Jelmiko\u{2019}s own \(name) stat. Theme foods raise it."),
            CoachScorePart(symbol: "sparkles", color: SK.sky, name: "Glow", points: "\(Int(ShowTuning.lookGlow)) Pts", line: "A fresh bath adds sparkle. Dirt halves it."),
        ]
    }
    static var lookTotal: String { "Out of \(Int(ShowTuning.lookOutfit + ShowTuning.lookStats + ShowTuning.lookGlow)) Points" }
    private static func statSymbol(_ t: WearTag) -> String {
        switch t { case .cute: "heart.fill"; case .cool: "snowflake"; case .sparkly: "diamond.fill"; case .sporty: "figure.run"; case .sweet: "birthday.cake.fill" }
    }
    /// The lobby sheet's rows: the first three steps (the Trick tip is the Show's own).
    static var lobbyRows: [(LobbyIcon.Kind, String, String)] { steps.prefix(3).map { ($0.icon, $0.title, $0.text) } }
}

/// The first Show's stepped coach card, placed and sized as the race's (RaceChrome.swift): top, under the Home pill, a scrim under it that takes the touches, "Next" on every step.
private struct ShowCoachCard: View {
    let show: ShowFlow
    var body: some View {
        let step = ShowHelp.coachSteps[min(show.coachStep, ShowHelp.coachSteps.count - 1)]
        PopupScrim(catchesTouches: true)
        GeometryReader { g in
            let land = g.size.width > g.size.height * 1.2
            // Sideways Dance card: it stands between the two foot buttons (152 pt each) and left of the Cheer strip (312 pt wide), under the header, so it covers neither; too little room (a small phone) = the old place, top right.
            let danceLeft = land && show.coachStep == 0
            let leftRoom = g.size.width - 312 - 12 - 164
            let between = danceLeft && leftRoom >= 330
            // Upright Trick card on a phone: lower, over the empty stage floor, clear of the performers and the turn chips.
            let lowTrick = !land && show.coachStep == 1 && g.size.width < 600 && g.size.height >= 800
            let w = between ? leftRoom : TipPlacement.width(g.size)
            CoachCard(symbol: step.symbol, title: step.title, text: step.text, button: "Got It", buttonID: "tip-got-it", buttonHint: "Starts the round",
                      onButton: { AudioHub.shared.uiTap(); show.advanceCoach() }, onSkip: { AudioHub.shared.uiTap(); show.skipCoachThisShow() }, onDisable: { TipBook.shared.disableHelpers(); show.skipCoach() }, width: w, maxHeight: max(g.size.height - 200, 160), identifier: "tip-show-coach", padScaled: true, compact: land, chipHeight: land ? 34 : 44)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: between ? .topLeading : (land ? .trailing : .top))          // (portrait: the card stands up under the header, over the dimmed performer, so the lane, the count and the L / R buttons it explains stay in view)
                .padding(.top, between ? 64 : (land ? 12 : (lowTrick ? g.size.height * 0.37 : 112))).padding(.trailing, land && !between ? 24 : 0).padding(.leading, between ? 164 : 0)
        }
    }
}
