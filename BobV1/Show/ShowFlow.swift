//
//  ShowFlow.swift
//  The Jelly Show's whole trip, as one state machine (no bodies of its own; GameCare+Show.swift wires it to the Jelbies):
//
//      off -> fade to white -> [swap to the stage] -> fade in -> Look (a judged walk-on, auto-advances) -> Dance (3-2-1-GO on the stage music, the prompt
//      lane) -> Trick (three turns: pick a trick off his menu) -> results (podium, Drops, trophies) -> (Done) fade -> room.
//
//  The rules are `ShowSim`; this class adds time: the fade, the countdown that waits for the music, the song clock the dance is judged by, the
//  seconds a trick takes to perform, the one-time settlement at the results, and the cues.
//

import Foundation
import Observation
import simd

/// The show's sound cues (AudioHub.showCue maps them to files; tests count them).
nonisolated enum ShowCue: Equatable, Sendable { case perfect, good, slip, countdown, go, ring, land, flop, burst, jingle(win: Bool) }

@MainActor
@Observable
final class ShowFlow {
    enum Phase: Equatable { case off, fade, stage }
    enum Dest { case stage, room }
    enum FadeStage { case out, hold, `in` }
    /// The Dance round's clock.
    enum Beat: Equatable { case idle, countdown, dancing, danced }
    /// The Trick round's turn.
    /// `rivals`: the player's trick is over and the rivals take their turn one after another (walk up, perform, step back), then it is his turn again.
    enum TrickStage: Equatable { case pick, performing, rivals }
    /// What one rival is doing now (and, last, the player's Jelbie walking back to the centre).
    enum RivalStep: Equatable { case playerAway, walkIn, perform, walkOut, playerBack }
    /// What the bodies are asked to do (GameCare+Show.swift): the player steps aside / back, rival `i` walks up / performs / steps back, everybody snaps home (Skip).
    enum RivalCue: Equatable { case playerAside(Bool), walkIn(Int), perform(Int, VoiceTrick, Bool), walkOut(Int), snap, enter, formLine }
    /// `formLine` (show-handover-r1): the hard backstop of a handover: every stage body that is not on its seat for the step under way is put on it, at once (the glue clears every pending walk).

    private(set) var phase: Phase = .off
    /// 0...1 white overlay opacity (the view draws it).
    private(set) var wipe: Float = 0
    /// show-line-r1 pass 2 (the owner: "after the dance it fades to a closed curtain and then it opens and you hear light applause and they're in place and then it's the first Jelmiko's turn"):
    /// 1 = the stage curtain is shut over the whole screen, 0 = open. The glue turns it on (`curtainEnabled`); the flow keeps scoring, order and turn timings exactly as they were.
    enum CurtainMode: Equatable { case none, closing, held, opening }
    @ObservationIgnored var curtainEnabled = false
    private(set) var curtain: Float = 0
    private(set) var curtainMode: CurtainMode = .none
    @ObservationIgnored private var curtainT: Float = 0
    /// The applause slot: called as the curtain starts to open. (No applause sound ships in the bundle, so the glue leaves it silent.)
    @ObservationIgnored var onCurtainOpen: () -> Void = {}
    static let curtainClose: Float = 0.5, curtainHold: Float = 0.7, curtainOpen: Float = 1.6, curtainDraw: Float = 1.3          // (the camera pull-back takes curtainOpen; the two halves are fully off screen after curtainDraw)
    /// Reduce Motion (set by the glue): the curtain only cross-fades and the camera does not zoom.
    @ObservationIgnored var curtainReduceMotion: () -> Bool = { false }
    /// The stage is shown instead of the room (0 / 1: snapped under the white, never blended on screen).
    @ObservationIgnored private(set) var cameraBlend: Float = 0
    /// The rules (nil when off). Not observed (the dance changes it every step); the views read `revision` and the published bits.
    @ObservationIgnored var sim: ShowSim?
    /// Bumped whenever the show moved on in a way the screens redraw for.
    private(set) var revision = 0
    /// Ranks won and trophies (saved outside tests).
    var progress = ShowProgress(persists: ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil)

    private(set) var playerID = 0
    var playerName = ""
    var character = 0
    var rank: ShowRank = .puddle
    var theme: ShowTheme = .bunnyPicnic
    private(set) var dayKey = 0
    /// How many bodies stand on the stage (the player's plus the rival bodies borrowed from the room).
    private(set) var bodies = 1

    // the Dance round
    private(set) var beat: Beat = .idle
    private(set) var countdown = 0
    /// Bumped on every countdown number / GO so the view can animate each.
    private(set) var cueSerial = 0
    private(set) var flash: DrillGrade?
    private(set) var flashSerial = 0
    @ObservationIgnored private var flashAge: Float = 0
    @ObservationIgnored private var countdownLeft: Float = 0
    @ObservationIgnored private var audioWait: Float = 0
    @ObservationIgnored private(set) var song: Double = 0
    /// The dance song of this show (picked from the seed at `begin`); its clock is the song's own playback time.
    @ObservationIgnored private(set) var danceSong: DanceSong = DanceSong.all[0]
    /// The dance clock: seconds of the dance song as heard (0 = its first sample). Held at 0 until the song is audible, then the audio engine's own player time.
    @ObservationIgnored private(set) var danceT: Double = 0
    /// Set once, the moment a dance has run 1.5 s without the song's clock and so counts frames: the reason (diagnostics; also logged under `-AudioLog 1`).
    @ObservationIgnored private(set) var danceFallback: String?
    @ObservationIgnored private var danceNoClock: Double = 0
    @ObservationIgnored private var danceMusicOn = false
    @ObservationIgnored private var danceHeard = false
    @ObservationIgnored private var danceAudioWait: Float = 0
    @ObservationIgnored private var goAge: Float = 0
    @ObservationIgnored private var dancedAge: Float = 0
    /// Seconds the Look card has been up.
    @ObservationIgnored private(set) var lookAge: Float = 0

    // the Trick round
    private(set) var trickStage: TrickStage = .pick
    @ObservationIgnored private var clock: Double = 0
    private(set) var lastTurn: ShowTrickTurn?
    /// The rival on the stage now (nil between turns) and what she is doing; `rivalRound` is the turn (0...2) the rivals are on.
    private(set) var rivalTurn: Int?
    private(set) var rivalStep: RivalStep = .walkIn
    private(set) var rivalRound = 0
    @ObservationIgnored private var rivalQueue: [Int] = []
    /// show-trick-tut-r1: WHERE THE PLAYER GOES IN EACH TURN. The turn's entrants (`turnQueue`) are `preCount(turn:)` before him and the rest after (so he sometimes goes first, sometimes last). `rivalPre`: the
    /// entrants on the stage now are the ones BEFORE his go (his Jelmiko walks back after them, to a go of the SAME turn, not the next); `preTurnDone`: the turn whose "before" part is handled. Off = he always goes first (tests).
    private(set) var rivalPre = false
    @ObservationIgnored private var preTurnDone = -1
    @ObservationIgnored var randomTurnOrder = true
    /// show-perfect-r1: the move he tapped while it was not his go yet (the cards are always up in the Trick round). It runs the instant his go starts.
    private(set) var queuedPick: VoiceTrick?
    @ObservationIgnored private var queuedWait: Float = 0
    /// The turn's last entrant has been sent off and his Jelmiko has been called to the middle at the same time (the walk back starts when her trick ends).
    private(set) var playerCalled = false
    /// show-perfect-r1 (diagnostics): hand-overs the flow had to form by hand (`.formLine`), and how long the last walk back took from the call.
    @ObservationIgnored private(set) var handoverSnaps = 0
    /// HOW MANY OTHER ENTRANTS PERFORM ON STAGE AFTER EACH OF THE PLAYER'S TRICKS: the one place to change it (1 = one entrant per turn, in a fixed order: entrant k on turn k;
    /// 3 = all three every turn: 2026-11-17, the owner: "my Jelmiko went three times and the other three went once, they should all go during a round"). Every entrant's three tricks
    /// are rolled and scored whatever this is (ShowSim.rollRivalTurns), so the Results totals do not depend on it. `entrantsPerTurn` of a flow is this unless a test sets it.
    static let entrantsPerTurn = 3
    @ObservationIgnored var entrantsPerTurn = ShowFlow.entrantsPerTurn
    /// An entrant's trick is shown for at most this long on the stage (a highlight: the long ones, a 7 s moonwalk, are cut at it; her points are the same), so three entrants take about 12 s.
    static let rivalPerformCap: Float = 1.6
    /// The entrants that have performed in the turn under way (their points are on the scoreboard strip).
    private(set) var rivalPerformed: Set<Int> = []
    /// The Trick round opens with the entrants walking on from the wing (the wide shot); `entranceDone` ends it and the camera moves in on the contestant for "pick a trick".
    @ObservationIgnored private var entranceStarted = false
    @ObservationIgnored private var entranceDone = false
    @ObservationIgnored private var playerWalkSent = false
    @ObservationIgnored private var entranceT: Float = 0
    @ObservationIgnored private var entranceTapT: Float = 0
    /// The entrants are walking on (the wide camera shot, the contestant's menu already usable).
    var trickEntering: Bool { sim?.round == .trick && phase == .stage && !entranceDone }
    @ObservationIgnored private var rivalT: Float = 0
    @ObservationIgnored private var performLeft: Float = 0
    /// The Glow Burst fired on the last turn (the view throws confetti).
    private(set) var burstFlash = 0

    // results
    var earned = 0
    var awards: ShowProgress.Awards?
    @ObservationIgnored private(set) var settled = false
    /// The player went home in the middle (Race/ForfeitHome.swift): nothing is settled and the trip is not a win.
    @ObservationIgnored private(set) var forfeited = false
    var cardAge: Float = 0
    /// "Show again" was tapped: the lobby reopens once the room is back.
    @ObservationIgnored private(set) var againWanted = false

    @ObservationIgnored private(set) var fadeDest: Dest = .stage
    @ObservationIgnored private(set) var fadeStage: FadeStage = .out
    @ObservationIgnored private var holdT: Float = 0
    @ObservationIgnored private var swapped = false
    @ObservationIgnored private(set) var leaving = false
    @ObservationIgnored private(set) var started = 0

    /// Where the world swaps happen (GameCare+Show.swift): called with the white opaque.
    @ObservationIgnored var onSwap: (Dest) -> Void = { _ in }
    /// The trip is over and the room is back (`won`: a 1st; `again`: open the lobby again).
    @ObservationIgnored var onReturned: (_ playerID: Int, _ won: Bool, _ again: Bool) -> Void = { _, _, _ in }
    /// The player's Jelbie performs `trick` (`success` false = the cute flop) / the whole stage dances (`on`) / the results: he celebrates (`place`).
    @ObservationIgnored var onPerform: (VoiceTrick, Bool) -> Void = { _, _ in }
    @ObservationIgnored var onDance: (DanceID?, Bool) -> Void = { _, _ in }
    @ObservationIgnored var onHit: (DrillGrade) -> Void = { _ in }
    /// A press of the L (0) / R (1) button during the dance, before it is judged: his foot on that side steps.
    @ObservationIgnored var onTap: (Int) -> Void = { _ in }
    @ObservationIgnored var onResults: (Int) -> Void = { _ in }
    /// A cup placing (1...3) was settled for this character at this rank (the trophy plate's date: Trophies/TrophyBook.swift).
    @ObservationIgnored var onCup: (Int, ShowRank, Int) -> Void = { _, _, _ in }
    @ObservationIgnored var onBurst: () -> Void = {}
    /// The rivals' turn on the stage (bodies) and whether a body has got where it was sent (`who` nil = the player's Jelbie; `atCentre`: at the middle, else at his rest / aside spot).
    @ObservationIgnored var onRival: (RivalCue) -> Void = { _ in }
    @ObservationIgnored var rivalReady: (_ who: Int?, _ atCentre: Bool) -> Bool = { _, _ in true }
    /// The walk to the middle has used up its own allowance (its length at the stage pace + 1.5 s, counted on the body by the glue): the turn goes on with her where she stands.
    @ObservationIgnored var rivalGiveUp: (_ who: Int?) -> Bool = { _ in false }
    /// Everybody who has a seat stands in it (the glue's line keeper): an entrant performs, and his go opens, only with the line formed (show-line-r1). Always true without a stage (the pure-flow tests).
    @ObservationIgnored var lineFormed: () -> Bool = { true }
    /// Money (the care glue sets it).
    @ObservationIgnored var wallet: DropsWallet?
    @ObservationIgnored var cue: (ShowCue) -> Void = { AudioHub.shared.showCue($0) }
    /// The audio clock of the stage / studio music (song seconds), nil = not playing (muted, still decoding): the dance then counts frames.
    @ObservationIgnored var songClock: (SceneTrack) -> Double? = { AudioHub.shared.songTime(of: $0) }
    /// Why `songClock` is nil for a track (the log line and `danceFallback`).
    @ObservationIgnored var songClockWhy: (SceneTrack) -> String = { AudioHub.shared.songClockWhy(of: $0) }
    /// The music is up (muted = nothing to wait for).
    @ObservationIgnored var audioReady: (MusicScene) -> Bool = { AudioHub.shared.muted || AudioHub.shared.scenePlaying($0) }
    /// Test / capture aid: the dance is tapped for him (a few late, one missed) and the tricks are picked for him.
    @ObservationIgnored var auto = false
    /// Capture aid (`-ShowHomeAfter s`, with `-ShowAuto`): the auto player presses Done this many seconds after the Results card is up (nil = never).
    @ObservationIgnored var autoHomeAfter: Float?
    /// show-soak-r1 (dev arguments only, off by default; Dev/ShowSoakProbe.swift): the dance is played for him (the tricks are NOT), and / or cut short this many song seconds in (the soak's fast lane).
    @ObservationIgnored var soakAutoDance = false
    @ObservationIgnored var soakFastDance: Double?
    var soakPreTurnDone: Int { preTurnDone }
    @ObservationIgnored private var autoDone = 0
    /// Dance prompts whose left / right audio cue has played (accessibility; PlayAssist.swift).
    @ObservationIgnored var danceCued = 0
    @ObservationIgnored private var autoTrickWait: Float = 0

    /// Seconds of white (fade out / hold / fade in), the countdown beat, how long a trick holds the stage.
    static let fadeOut: Float = 0.45, fadeHold: Float = 0.3, fadeIn: Float = 0.5
    static let countdownBeat: Float = 0.85
    static let performSeconds: Float = 2.6
    /// How long the judged walk-on (Look) shows before it moves on by itself.
    static let lookSeconds: Float = 3
    /// The Look round waits for the "Start Dance Contest" tap (the owner: it must not run straight into the dance). Set by the Look screen when its button appears; false = no screen, it goes on by itself.
    @ObservationIgnored var lookWaitsForTap = false

    init() {}
    nonisolated deinit {}

    // MARK: queries

    var active: Bool { phase != .off }
    var onStage: Bool { cameraBlend > 0 }
    var round: ShowRound { sim?.round ?? .look }
    var showsCountdown: Bool { phase == .stage && beat == .countdown && countdown > 0 }
    /// "GO!" in the lane: while the DANCE CLOCK (the song's own time, the one the chips run on) is under `goWordSeconds`, never longer than 2 s on the wall clock. Tied to the song clock
    /// so a slow frame can never leave the word up while the first step arrives (the first prompt is at beat 4; the chip reaches the word's area at about 0.66 s on the fastest song in landscape).
    var showsGo: Bool { phase == .stage && beat == .dancing && danceT < Self.goWordSeconds && goAge < 2.0 }
    static let goWordSeconds: Double = 0.5
    /// The foot buttons are live.
    var buttonsLive: Bool { phase == .stage && beat == .dancing && wipe == 0 && !(sim?.danceDone ?? false) }
    var hasResults: Bool { sim?.round == .results && trickStage == .pick }
    /// Is turn `k` (0...2) of the Trick round the one being played right now, by anyone: his go, his result showing, the entrant on stage, or (the last entrant back) his next go.
    /// The ONE source for the turn pills and the header pips (the pips never keep a counter of their own).
    func isTrickTurnNow(_ k: Int) -> Bool {
        guard let s = sim, k >= 0, k < 3 else { return false }
        let done = s.turns.count
        let playerBack = trickStage == .rivals && rivalStep == .playerBack
        let entrantNow = trickStage == .rivals && rivalRound == k && !playerBack
        let nextGo = playerBack && k == rivalRound + (rivalPre ? 0 : 1)
        return entrantNow || nextGo || (trickStage == .performing && k == done - 1) || (trickStage == .pick && !s.tricksDone && k == done && !prePending)
    }
    /// The entrants of turn `k` (the ones who perform on it, in a fixed order: all of them, or `entrantsPerTurn` of them).
    func turnQueue(_ k: Int) -> [Int] {
        guard let s = sim else { return [] }
        let n = s.rivals.count, per = min(max(entrantsPerTurn, 1), n)
        guard n > 0 else { return [] }
        if per >= n {
            // show-perfect-r1: with three entrants the order is 0, 2, 1 (2 when two go before him: 2, 0 | 1). Entrant 2's seat is in the BACK row and her walks go through the gate his Jelmiko uses to leave / come back:
            // the entrant who leaves the middle last must be a front-row one (then his Jelmiko sets off for the middle at once; behind a back-row one he waited her whole walk, 4 s, and the walk back hit its cap).
            return n == 3 ? (rawPre(k) == 2 ? [2, 0, 1] : [0, 2, 1]) : Array(s.rivals.indices)
        }
        return (0..<per).map { (k * per + $0) % n }          // (one per turn: entrant k on turn k)
    }
    /// How many of turn `k`'s entrants go BEFORE the player: 0...all, from the show's seed and the turn alone (its own generator: the player's slip rolls are never touched), so a replay of the seed is the same.
    func preCount(turn k: Int) -> Int {
        guard randomTurnOrder, let s = sim, !s.rivals.isEmpty else { return 0 }
        return rawPre(k)
    }
    /// The draw for turn `k` (0 when the random order is off or there are no entrants).
    private func rawPre(_ k: Int) -> Int {
        guard randomTurnOrder, let s = sim, !s.rivals.isEmpty else { return 0 }
        let n = s.rivals.count, q = min(max(entrantsPerTurn, 1), n)
        var g = RaceRNG(seed: s.seed &* 0x9E3779B97F4A7C15 &+ 0xD1B54A32D192ED03 &+ 0x7A11)
        _ = g.next()
        return min(Self.preTable[min(Int(g.next() * Float(Self.preTable.count)), Self.preTable.count - 1)][min(max(k, 0), 2)], q)
    }
    /// show-perfect-r1: the draws a show can have, entrants BEFORE him on turns 1 / 2 / 3 (of three), eight equally likely rows. Each row is non-increasing, so the entrants after him on turn k plus the ones before him on
    /// turn k+1 (3 - pre(k) + pre(k+1)) are never more than THREE: the old 3 + 3 chain (six entrants in a row with no card for him) cannot happen. Two rows in eight put him first on turn 1 (25%); with the cards always
    /// up and a move queueable the whole time, a long stretch is a wait with a pick already made.
    static let preTable: [[Int]] = [[0, 0, 0], [0, 0, 0], [1, 0, 0], [1, 1, 0], [2, 1, 0], [2, 2, 1], [3, 1, 0], [3, 2, 1]]
    /// The Trick round is at a turn whose entrants-before are still to go (so it is not his go yet: the menu is dim, the pill does not say "Your go").
    var prePending: Bool {
        guard let s = sim, s.round == .trick, !s.tricksDone, phase == .stage, trickStage == .pick, preTurnDone != s.turns.count else { return false }
        return preCount(turn: s.turns.count) > 0
    }
    /// The first-Show coach (the owner: every mini game teaches itself the way the Jelly Race does): a stepped CoachCard at the top of the stage at the start of the player's FIRST Show, holding the show
    /// (no clock, no judging) until the last "Next". Written under `coachKey` on the last Next; a player who already picked a move under the old one-line "Pick a move" tip (`trickTutorialKey`) counts as having seen it.
    static let coachKey = "show.coach.seen.v1"
    static let trickTutorialKey = "show.hint.pickMove"          // (the old tip's flag: still read, never written)
    @ObservationIgnored var tutorialDefaults: UserDefaults = .standard
    /// Whether this show shows the coach (tests set it; the app: not a unit-test host, not the dev auto player, neither flag set).
    @ObservationIgnored var coachNeeded: () -> Bool = { ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil && !TipBook.shared.isDisabled }
    /// The how-to-play cards (ShowHelp.coachSteps: 0 = the Dance, 1 = the Trick) come when THAT round starts, first Show only. `coachWanted` is decided when the show begins; `coachPending` is a card being up.
    private(set) var coachPending = false
    private(set) var coachStep = 0
    private(set) var coachWanted = false
    @ObservationIgnored private var coachDue: Int?
    /// "Disable Helpers" was answered Yes (TipBook); a card never waits then, and one that is up when it flips is released by the next tick.
    @ObservationIgnored var helpersDisabled: () -> Bool = { TipBook.shared.isDisabled }
    /// "Got It": the card goes and the round starts; the flag is written after the Trick card (the last).
    func advanceCoach() {
        guard coachPending else { return }
        coachPending = false
        if coachStep + 1 >= ShowHelp.coachSteps.count { tutorialDefaults.set(true, forKey: Self.coachKey); coachWanted = false }
        revision += 1
    }
    private func offerCoach(_ step: Int) {
        guard coachWanted, !helpersDisabled() else { return }          // (a card only ever waits while it can be on screen; Disable / seen / disabled helpers: the round starts at once)
        coachStep = step; coachPending = true
    }
    /// Disable > Yes on the card: the card goes, the flag is written, the show goes on.
    func skipCoach() {
        guard coachPending else { return }
        coachPending = false; coachWanted = false; tutorialDefaults.set(true, forKey: Self.coachKey); revision += 1
    }
    /// The trick menu takes taps: his go, the round not over, no entrant still to go before him.
    var pickLive: Bool { trickStage == .pick && !(sim?.tricksDone ?? true) && !prePending && !trickEntering }
    /// show-perfect-r1: the trick cards are up and take a tap from the moment the Trick round starts until his third trick is in (a tap that is not his go yet is queued).
    var cardsTappable: Bool { phase == .stage && sim?.round == .trick && !(sim?.tricksDone ?? true) && wipe == 0 && !leaving }
    /// "Your go" is on the pill: only when his move runs at once (his Jelmiko is on the middle and the line is formed); while he walks back the pill says "Up next".
    var yourGoShowing: Bool { pickLive }
    /// The turn being played now (0...2), nil when none is (the round is over, or a pause between turns).
    var trickTurnNow: Int? { (0..<3).first { isTrickTurnNow($0) } }
    /// The rival under the lights and what she shows this turn (her name, trick, stars and points come from this).
    var rivalNow: (rival: Int, turn: ShowTrickTurn)? {
        guard trickStage == .rivals, let i = rivalTurn, let s = sim, s.rivalTurns.indices.contains(i), s.rivalTurns[i].indices.contains(rivalRound) else { return nil }
        return (i, s.rivalTurns[i][rivalRound])
    }
    /// How many of rival `i`'s turns have been SHOWN on the stage (or settled by Skip): the scoreboard strip counts only those, so it never gives away the turn about to be shown.
    func rivalShownTurns(_ i: Int) -> Int {
        guard let s = sim else { return 0 }
        switch trickStage {
        case .pick: return min(s.turns.count + (rivalPerformed.contains(i) ? 1 : 0), s.rivalTurns.indices.contains(i) ? s.rivalTurns[i].count : 0)          // (an entrant who went before him this turn has shown it)
        case .performing: return max(s.turns.count - 1, 0) + (rivalPerformed.contains(i) ? 1 : 0)
        case .rivals: return rivalRound + (rivalPerformed.contains(i) ? 1 : 0)
        }
    }
    /// The Trick points of rival `i` shown so far (the Results' Trick score once all three are shown: ShowSim.rivalScores).
    func rivalTrickPoints(_ i: Int) -> Int {
        guard let s = sim, s.rivalTurns.indices.contains(i) else { return 0 }
        return min(100, s.rivalTurns[i].prefix(rivalShownTurns(i)).reduce(0) { $0 + $1.points })
    }
    /// The player's Trick points so far (his own turns are shown as he takes them; the Burst included).
    var playerTrickPoints: Int { sim?.trickTotal ?? 0 }
    /// Her points are on the screen (she has performed).
    var rivalScored: Bool { rivalStep == .perform || rivalStep == .walkOut }
    /// The scene track the stage plays now.
    var track: SceneTrack { .contestStage }
    /// The dance song's track (plays once under the dance) and its measured beat grid.
    var danceTrack: SceneTrack { danceSong.track }
    var grid: ShowBeat { danceSong.grid }
    /// The prompt pattern of this show's dance (by rank; `-DancePattern` forces one in dev builds).
    var dancePattern: DancePattern { DancePattern.resolve(rank: rank) }
    /// Capture aid (dev builds): `-ShowDoneHold <s>` keeps the auto player on the score card that long (default 1.5 s).
    /// Capture aid (dev builds): `-ShowPickHold <s>` keeps the Trick menu open that long (default 1.2 s) before the auto player picks.
    static var autoPickAfter: Float { DevArgs.enabled ? max(1.2, Float(UserDefaults.standard.double(forKey: "ShowPickHold"))) : 1.2 }
    static var autoDoneHold: Float { DevArgs.enabled ? max(1.5, Float(UserDefaults.standard.double(forKey: "ShowDoneHold"))) : 1.5 }
    /// The cheer word of the score card after the song.
    static func danceCheerWord(score: Float) -> String { score >= 80 ? "Great dancing!" : score >= 50 ? "Nice moves!" : "Good try!" }
    /// Seconds in the dance song's file (44.1 kHz), else the last prompt plus the ring-out.
    @ObservationIgnored private var lengthCache: [Int: Double] = [:]
    var danceLength: Double {
        if let c = lengthCache[danceSong.song] { return c }
        let v = SceneRender.fileLength(danceTrack).map { Double($0) / 44100 } ?? (danceSong.time(ofSlot: 2 * danceSong.lastBeat) + DanceSong.ringOut)
        lengthCache[danceSong.song] = v
        return v
    }
    /// 0...1: how far into the dance song (the thin progress line under the lane).
    var danceProgress: Double { beat == .danced ? 1 : (beat == .dancing ? min(max(danceNow() / max(danceLength, 1), 0), 1) : 0) }
    /// How many prompts the dance has (the chip's "y"): the running dance's count, else the count this show's pattern will have.
    var dancePromptTotal: Int { sim?.dance?.total ?? danceSong.promptCount(dancePattern) }
    /// The dance song is playing under the dance.
    var danceSongOn: Bool { beat == .dancing && danceMusicOn }

    /// What the stage plays (Audio/SceneMusic.swift): the stage music; silence at the results (a jingle plays) and on the way home.
    var musicScene: MusicScene {
        guard phase != .off, cameraBlend > 0, !(phase == .fade && fadeDest == .room) else { return .none }
        if hasResults { return .results }
        if danceSongOn { return .danceSong(danceSong.song - 1) }          // the dance song plays once; the stage loop comes back after the dance
        return .show
    }
    /// How the camera frames the stage this moment (GameCamera.showPose).
    var frame: ShowFrame {
        switch round {
        case .look: return .look(pad: PadLayout.isPad)
        case .dance: return .dance(bodies: bodies, pad: PadLayout.isPad)
        case .trick: return curtainFrame()          // (one frame for the whole round: the performer big, the others behind it; while the curtain opens the camera pulls back to it)
        case .results: return trickStage == .pick ? .results(pad: PadLayout.isPad) : .trick(pad: PadLayout.isPad)          // (the rivals' last turn still plays on the trick frame)
        }
    }

    /// The curtain's camera: shut = the close-up on the contestant (the Look round's frame), opening = a smooth pull-back to the Trick round's wide frame with the whole row in place.
    private func curtainFrame() -> ShowFrame {
        let wide = ShowFrame.trick(pad: PadLayout.isPad)
        guard curtainMode != .none, !curtainReduceMotion() else { return wide }
        let close = ShowFrame.look(pad: PadLayout.isPad)
        switch curtainMode {
        case .held: return close
        case .opening: let p = min(1, curtainT / Self.curtainOpen); return ShowFrame.mix(close, wide, p * p * (3 - 2 * p))
        default: return wide
        }
    }

    // MARK: start

    /// "Start show": Jelbie `id` enters at `rank`. Ignored while a trip is running or the rank is locked.
    func begin(playerID id: Int, name: String, character c: Int, input: ShowPlayerInput, rank r: ShowRank, dayKey day: Int, bodies n: Int, seed: UInt64) {
        guard phase == .off, progress.unlocked(r) else { return }
        playerID = id; playerName = name; character = c; rank = r; dayKey = day; bodies = max(1, min(n, 4))
        theme = ShowSchedule.theme(dayKey: day)
        let rivals = ShowRivalSource.rivals(dayKey: day, rank: r, theme: theme, firstShow: progress.firstShowEver)
        sim = ShowSim(rank: r, theme: theme, dayKey: day, player: input, rivals: rivals, seed: seed)
        danceSong = DanceSong.pick(seed: seed)
        resetStage()
        coachPending = false
        coachWanted = !auto && coachNeeded() && !tutorialDefaults.bool(forKey: Self.coachKey) && !tutorialDefaults.bool(forKey: Self.trickTutorialKey)          // (first Show only: the Dance and Trick cards come as those rounds start)
        phase = .fade; fadeDest = .stage; fadeStage = .out; holdT = 0; swapped = false; leaving = false
        started += 1
        JLog.show("show begin rank=\(r.rawValue) seed=\(seed) pre=\((0..<3).map { preCount(turn: $0) })")
        revision += 1
    }

    private func resetStage() {
        beat = .idle; countdown = 0; countdownLeft = 0; audioWait = 0; song = 0; flash = nil; flashAge = 0; dancedAge = 0; lookAge = 0; goAge = 0
        danceT = 0; danceMusicOn = false; danceHeard = false; danceAudioWait = 0; danceFallback = nil; danceNoClock = 0
        trickStage = .pick; clock = 0; lastTurn = nil; performLeft = 0; burstFlash = 0
        coachPending = false; coachWanted = false; coachDue = nil; coachStep = 0; entranceStarted = false; entranceDone = false; playerWalkSent = false; entranceT = 0; entranceTapT = 0
        rivalTurn = nil; rivalStep = .walkIn; rivalRound = 0; rivalQueue = []; rivalT = 0; rivalPre = false; preTurnDone = -1; rivalPerformed = []
        queuedPick = nil; queuedWait = 0; playerCalled = false; handoverSnaps = 0
        earned = 0; awards = nil; settled = false; forfeited = false; cardAge = 0; againWanted = false
        autoDone = 0; autoTrickWait = 0; danceCued = 0
        curtain = 0; curtainMode = .none; curtainT = 0
        ShowAssist.refresh()
    }

    /// A forfeit can be asked: the stage is up and live, before the results.
    var canForfeit: Bool { phase == .stage && wipe == 0 && cameraBlend > 0 && round != .results && !leaving && !forfeited }
    /// The sim clock can stand still behind the card (everything but the dance, which follows the song's own audio clock).
    var canPause: Bool { !(round == .dance && beat == .dancing) }

    /// "Go home" in the middle of the show: the usual fade home with no settlement (no Drops, ribbon, trophy or stats) and no win.
    func forfeit() {
        guard canForfeit else { return }
        forfeited = true; settled = true; leaving = true; againWanted = false; queuedPick = nil
        JLog.show("forfeit (Home) round=\(round) stage=\(trickStage)")
        onDance(nil, false)
        phase = .fade; fadeDest = .room; fadeStage = .out; holdT = 0; swapped = false
    }

    /// "Done" / "Show again" on the results (or the X on a drill): back to the room.
    func goHome(again: Bool = false) {
        guard phase == .stage, !leaving else { return }
        leaving = true; againWanted = again; queuedPick = nil
        JLog.show("go home again=\(again)")
        onDance(nil, false)
        phase = .fade; fadeDest = .room; fadeStage = .out; holdT = 0; swapped = false
    }

    // MARK: the Look round

    /// The tags worn in the scored slots, read when the show starts (the Studio's Dress up chose them; the stage has no wardrobe).
    func setOutfit(_ o: [WearSlot: [WearTag]]) {
        guard var s = sim, s.round == .look else { return }
        s.setOutfit(o); sim = s
        revision += 1
    }
    /// "Next" (or the walk-on timing out): on to the Dance.
    func finishLook() {
        guard var s = sim, s.round == .look, phase == .stage else { return }
        s.finishLook(); sim = s
        A11yEvents.say("Round 2: Dance", .normal); JLog.show("round dance")
        beat = .countdown; countdown = 3; countdownLeft = Self.countdownBeat; audioWait = 0; cueSerial += 1; cue(.countdown)
        onDance(s.player.dance, true)
        offerCoach(0)          // (the first Show: how to play the dance; the countdown waits behind the card)
        revision += 1
    }

    // MARK: the Dance round

    private func songNow(dt: Float) -> Double {
        if let a = songClock(track) { song = a } else { song += Double(dt) }
        return song
    }

    private func tickDance(dt: Float) {
        var now = songNow(dt: dt)
        switch beat {
        case .idle, .danced:
            if beat == .danced { dancedAge += dt }
            return
        case .countdown:
            if !audioReady(musicScene), audioWait < 3 { audioWait += dt; return }
            countdownLeft -= dt
            if countdownLeft <= 0 {
                countdown -= 1
                if countdown > 0 { countdownLeft = Self.countdownBeat; cueSerial += 1; cue(.countdown) }
                else {
                    beat = .dancing; goAge = 0; cueSerial += 1; cue(.go)
                    if var s = sim {
                        // the dance song starts now (the scene switches on the next frame) and its prompts are on ITS beats: the clock is the song's own
                        // player time, held at 0 until the song is audible, so the start can never drift from the clock
                        danceT = 0; danceMusicOn = true; danceHeard = false; danceAudioWait = 0; danceFallback = nil; danceNoClock = 0
                        s.beginDance(song: danceSong, songTime: 0); sim = s
                        if AudioHub.audioLog, let d = s.dance { NSLog("[melon] dance start song=%d \"%@\" pattern=%@ bpm=%.2f firstBeat=%.4f prompts=%d %.3f..%.3f s", danceSong.song, danceSong.title, dancePattern.rawValue, danceSong.bpm, danceSong.grid.firstBeat, d.total, d.prompts.first?.time ?? 0, d.prompts.last?.time ?? 0) }
                    }
                    revision += 1
                }
            }
        case .dancing:
            flashAge += dt; goAge += dt
            if flashAge > 0.7, flash != nil { flash = nil }
            now = danceClock(dt: dt)
            if let f = soakFastDance, danceT > f, !(sim?.danceDone ?? false) { beat = .danced; dancedAge = 0; danceMusicOn = false; revision += 1; return }
            if auto || soakAutoDance || ShowAssist.autoDance { autoPlay(now) }
            promptCues(now: now)
            guard var s = sim else { return }
            let ev = s.tickDance(songTime: now)
            sim = s
            handle(ev)
            if s.danceDone { beat = .danced; dancedAge = 0; danceMusicOn = false; revision += 1 }          // (the stage loop comes back)
        }
    }

    /// The dance clock, advanced once per tick: the song's OWN playback time from the audio engine (player sample time minus output latency), so the prompts
    /// stay with the music however the frames drop. Held at 0 while the song decodes; frame counted only when there is no audio clock (muted, tests, a failed decode).
    private func danceClock(dt: Float) -> Double {
        if let a = songClock(danceTrack) {
            if !danceHeard, AudioHub.audioLog { NSLog("[melon] dance song heard: clock %.3f s (output latency %.0f ms)", a, AudioHub.shared.outputLatencyMS) }
            danceHeard = true; danceT = max(danceT, a); return danceT
        }
        if !danceHeard, !audioReady(.danceSong(danceSong.song - 1)), danceAudioWait < 1.5 { danceAudioWait += dt; danceNoClock += Double(dt); return danceT }          // decoding: the prompts wait
        if !danceHeard {
            danceNoClock += Double(dt)
            if danceNoClock >= 1.5, danceFallback == nil {          // the song's clock never came: say so (the phone build used to go quiet here)
                let why = songClockWhy(danceTrack) + (audioReady(.danceSong(danceSong.song - 1)) ? "" : "; scene voice not playing")
                danceFallback = why
                if AudioHub.audioLog { NSLog("[melon] dance song NOT heard after %.2f s: %@", danceNoClock, why) }
            }
        }
        danceT += Double(dt)
        return danceT
    }
    /// The dance clock read now (a tap, the prompt lane's frame): the audio's latest answer once the song is heard.
    func danceNow() -> Double {
        guard danceMusicOn, danceHeard, let a = songClock(danceTrack) else { return danceT }
        return max(danceT, a)
    }

    /// A tap of the foot button during the dance.
    func tap(foot: Int) {
        guard buttonsLive else { return }
        let now = danceNow()
        danceT = max(danceT, now)
        guard var s = sim else { return }
        onTap(foot)
        let nearest = s.dance?.nearestPrompt(to: ShowDanceSim.judgedTime(now))
        let ev = s.tapDance(foot: foot, at: now)
        sim = s
        if AudioHub.audioLog, let n = nearest {          // the phone's proof of sync: how far each tap landed from the song's prompt (positive = late)
            NSLog("[melon] dance tap song=%d foot=%d t=%.3f prompt#%d at %.3f err=%+.0f ms (heard=%d)", danceSong.song, foot, now, n.index, n.time, (ShowDanceSim.judgedTime(now) - n.time) * 1000, danceHeard ? 1 : 0)
        }
        handle(ev)
    }

    private func handle(_ events: [ShowDanceSim.Event]) {
        for e in events {
            switch e {
            case .hit(_, _, let g): flash = g; flashSerial += 1; flashAge = 0; cue(g == .perfect ? .perfect : .good); onHit(g); if flashSerial % 3 == 0 { A11yEvents.say(g == .perfect ? "Perfect" : "Good", .low) }
            case .slip: flash = .miss; flashSerial += 1; flashAge = 0; cue(.slip); onHit(.miss); if flashSerial % 3 == 0 { A11yEvents.say("Slip", .low) }
            case .stray, .finished: break
            }
        }
    }

    /// Plays the dance for him: every prompt on the beat, except a few (a late good one, a missed one) so the screen shows all the grades.
    private func autoPlay(_ now: Double) {
        let prompts = sim?.dance?.prompts ?? []
        while autoDone < prompts.count {
            let p = prompts[autoDone]
            let late: Double = ShowAssist.autoDance ? 0.07 : (autoDone % 5 == 3 ? 0.1 : (autoDone % 7 == 4 ? 0.02 : 0))
            let at = p.time + ShowDanceSim.latencyOffset + late
            if at > now { break }
            autoDone += 1
            if autoDone % 11 == 6, !ShowAssist.autoDance { continue }
            song = max(song, at)
            onTap(p.foot)
            if var s = sim { handle(s.tapDance(foot: p.foot, at: at)); sim = s }
        }
    }

    /// "On to Trick" after the dance (also taken by the auto player).
    func finishDance() {
        guard let s0 = sim, s0.round == .dance, phase == .stage, beat == .danced || s0.danceDone else { return }
        if curtainEnabled { guard curtainMode == .none else { return }; curtainMode = .closing; curtainT = 0; revision += 1; return }          // (the curtain closes first; `finishDanceNow` runs behind it)
        finishDanceNow()
    }
    private func finishDanceNow() {
        guard var s = sim, s.round == .dance else { return }
        s.finishDance(); sim = s
        A11yEvents.say("Round 3: Trick", .normal); JLog.show("round trick")
        onDance(nil, false)
        beat = .idle
        trickStage = .pick
        if coachWanted { coachDue = 1 }          // (the first Show: how to pick a trick; offered by `tick` once the curtain is open)
        revision += 1
    }

    // MARK: the Trick round

    /// A menu row is tapped: he performs it at once (a slip is the cute flop).
    func pick(_ t: VoiceTrick) {
        guard var s = sim, s.round == .trick, phase == .stage, !s.tricksDone, wipe == 0, !leaving else { return }
        guard pickLive else {          // not his go yet (the walk-on, an entrant before him, the entrants after his trick): the tap is QUEUED and runs the instant his go starts
            if queuedPick != t { queuedPick = t; queuedWait = 0 }          // (a tap on another card swaps the move; the same card stays picked)
            JLog.show("pick queued \(queuedPick?.rawValue ?? "none") stage=\(trickStage) turns=\(s.turns.count)")
            revision += 1
            return
        }
        queuedPick = nil
        guard let turn = s.perform(t) else { return }
        JLog.show("pick \(t.rawValue) turn=\(s.turns.count) ok=\(turn.success)")
        sim = s
        land(turn)
    }
    /// The Glow Burst button.
    func armBurst() {
        guard var s = sim, s.round == .trick, s.burstReady else { return }
        s.armBurst(); sim = s
        revision += 1
    }
    private func land(_ turn: ShowTrickTurn) {
        lastTurn = turn
        trickStage = .performing; performLeft = ShowTrickInfo.seconds(turn.trick)
        cue(turn.success ? .land : .flop)
        if turn.burst { burstFlash += 1; cue(.burst); onBurst() }
        onPerform(turn.trick, turn.success)
        revision += 1
    }
    private func tickTrick(dt: Float) {
        clock += Double(dt)
        if trickEntering { tickEntrance(dt: dt); return }
        switch trickStage {
        case .pick:
            if let s = sim, s.round == .trick, !s.tricksDone, preTurnDone != s.turns.count {          // a new turn: the entrants before him go first (when the draw puts any there)
                preTurnDone = s.turns.count
                if !s.rivals.isEmpty, preCount(turn: s.turns.count) > 0 { startRivals(pre: true); return }
            }
            if let t = queuedPick, pickLive, let s = sim {          // his go has started: the move he queued runs now (a ready Glow Burst gets 1.5 s to be armed first)
                queuedWait += dt
                if !s.burstReady || queuedWait >= 1.5 { queuedPick = nil; pick(t); return }
            }
            if auto, let s = sim, !s.tricksDone {
                autoTrickWait += dt
                if autoTrickWait > Self.autoPickAfter {
                    let t = s.knownTricks.first(where: { !s.usedTricks.contains($0) }) ?? s.knownTricks.first ?? .sit
                    autoTrickWait = 0
                    if s.burstReady { armBurst() }
                    pick(t)
                }
            }
        case .performing:
            performLeft -= dt
            if performLeft <= 0 {
                if let s = sim, !s.rivals.isEmpty { startRivals(pre: false) }
                else { trickStage = .pick; if sim?.round == .results { settle() }; revision += 1 }
            }
        case .rivals: tickRivals(dt: dt)
        }
    }

    private func tickCurtain(dt: Float) {
        switch curtainMode {
        case .none: return
        case .closing:
            curtainT += dt; curtain = min(1, curtainT / Self.curtainClose)
            if curtain >= 1 { curtainMode = .held; curtainT = 0; finishDanceNow() }
        case .held:
            curtainT += dt; curtain = 1
            if curtainT >= Self.curtainHold && (entranceStarted || sim?.round != .trick) { curtainMode = .opening; curtainT = 0; onCurtainOpen() }
        case .opening:
            curtainT += dt; curtain = max(0, 1 - curtainT / Self.curtainDraw)
            if curtainT >= Self.curtainOpen {          // (the camera has finished its pull-back too)
                curtain = 0; curtainMode = .none
            }
        }
        revision += 1
    }

    /// The player's Jelmiko stands in the row (the aside seat) from the shut curtain until the first turn needs him in the middle: with entrants before him all along, else until the curtain is open.
    var playerStartsAside: Bool { curtainEnabled && trickEntering && (curtainMode != .none || preCount(turn: 0) > 0 || !playerWalkSent) }

    // MARK: the entrants' walk-on

    /// The Trick round's first seconds: the camera shows the whole stage, the entrants walk on from the wing to their rest spots (the walk they use to come to the middle),
    /// about two seconds; then the camera moves in on the contestant. A trick tapped meanwhile ends it within a second (a walker still on the way is put at its spot).
    private func tickEntrance(dt: Float) {
        guard let s = sim else { return }
        if !entranceStarted { entranceStarted = true; entranceT = 0; entranceTapT = 0; onRival(.enter); revision += 1; return }
        if curtainMode == .none { entranceT += dt }          // (the entrance's hold counts from the open curtain)
        if queuedPick != nil, preCount(turn: 0) == 0 { entranceTapT += dt }
        let arrived = s.rivals.indices.allSatisfy { rivalReady($0, false) }
        let maxT = Self.entranceMax + (curtainEnabled && preCount(turn: 0) == 0 ? 7 : 0)          // (he goes first: his walk from the row to the middle is part of the entrance)
        guard curtainMode == .none else { return }          // (the first turn starts once the curtain is open)
        if curtainEnabled, entranceT >= Self.curtainBeat, !playerWalkSent, preCount(turn: 0) == 0 { playerWalkSent = true; onRival(.playerAside(false)) }          // (he goes first: he stands in the row through the curtain and the beat, then walks up)
        if entranceT >= (curtainEnabled ? Self.curtainBeat : Self.entranceMin) && arrived && (lineFormed() || entranceT > maxT - 1) || entranceT > maxT || (queuedPick != nil && preCount(turn: 0) == 0 && entranceTapT >= 1.0 && (!curtainEnabled || lineFormed())) {
            if !arrived { onRival(.snap) }
            entranceDone = true
            revision += 1
        }
    }
    static let entranceMin: Float = 1.2, entranceMax: Float = 5.5
    /// After the curtain is fully open and the camera has settled on the Trick frame: the beat, everyone still in the row, before the first turn starts.
    static let curtainBeat: Float = 0.7

    // MARK: the rivals' turns

    /// The player's trick is over: each rival in turn walks up to the middle, shows the trick she rolled for this turn and steps back (his Jelbie waits aside).
    private func startRivals(pre: Bool) {
        guard var s = sim else { return }
        rivalRound = pre ? s.turns.count : max(s.turns.count - 1, 0)
        let q = turnQueue(rivalRound), p = min(preCount(turn: rivalRound), q.count)
        rivalQueue = pre ? Array(q.prefix(p)) : Array(q.dropFirst(p))
        if pre { s.rollRivalTurns(turn: rivalRound); sim = s; rivalPerformed = [] }          // (an entrant's turn is rolled the moment it is needed: it never depends on the player's, so the totals are the same whoever goes first)
        rivalPre = pre
        trickStage = .rivals
        rivalTurn = nil; rivalStep = .playerAway; rivalT = 0; playerCalled = false
        JLog.show("rivals start pre=\(pre) turn=\(rivalRound) entrants=\(rivalQueue.count)")
        onRival(.playerAside(true))          // (he steps back first; the first entrant sets off once he is clear of the middle)
        revision += 1
    }
    private func nextRival() {
        rivalT = 0
        if rivalQueue.isEmpty, chainsToNextTurn, let s = sim {          // the next turn opens with entrants: they follow at once (his Jelmiko stays aside: no walk back and out again)
            var s2 = s
            rivalRound = s.turns.count; preTurnDone = s.turns.count; rivalPre = true; rivalPerformed = []
            s2.rollRivalTurns(turn: rivalRound); sim = s2
            rivalQueue = Array(turnQueue(rivalRound).prefix(min(preCount(turn: rivalRound), turnQueue(rivalRound).count)))
        }
        guard !rivalQueue.isEmpty else {
            rivalTurn = nil; rivalStep = .playerBack
            if !playerCalled { playerCalled = true; onRival(.playerAside(false)) }
            JLog.show("player back (turn \(s0Turns))")
            revision += 1
            return
        }
        let i = rivalQueue.removeFirst()
        rivalTurn = i; rivalStep = .walkIn
        onRival(.walkIn(i))
        if let s = sim { A11yEvents.say("\(s.rivals[i].name) is up", .normal) }
        revision += 1
    }
    /// The turn's last entrant is done and the next turn opens with entrants too: they follow at once (his Jelmiko stays aside).
    private var chainsToNextTurn: Bool {
        guard !rivalPre, let s = sim, s.round == .trick, !s.tricksDone, !s.rivals.isEmpty else { return false }
        return preCount(turn: s.turns.count) > 0
    }
    private var s0Turns: Int { sim?.turns.count ?? -1 }
    /// show-perfect-r1: an entrant steps back. When she is the LAST of the turn (and no entrants follow), his Jelmiko is sent to the middle at the same moment: the walk back starts when her trick ends, not after her walk-out.
    private func beginWalkOut(_ i: Int) {
        rivalStep = .walkOut; rivalT = 0; onRival(.walkOut(i))
        // (show-line-r1 pass 3: his Jelmiko is sent for once she has left the middle, in `nextRival`, no longer at the same moment: they never cross on the way)
        revision += 1
    }
    private func tickRivals(dt: Float) {
        rivalT += dt
        switch rivalStep {
        case .playerAway:
            guard rivalT >= 0.3, rivalReady(nil, false) || rivalT > 0.9 else { return }
            nextRival()
        case .walkIn:
            guard let i = rivalTurn, rivalT >= 0.3, rivalReady(i, true) || rivalGiveUp(i) || rivalT > Self.walkInCap, lineFormed() || rivalT > Self.lineCap else { return }          // (the turn WAITS for her to arrive: no teleport; past the cap the line is formed by hand and she performs)
            if rivalT > Self.walkInCap, !rivalReady(i, true) || !lineFormed() { handoverSnaps += 1; JLog.show("entrant walk-in snapped after \(String(format: "%.1f", rivalT)) s"); onRival(.formLine) }
            startRivalPerform(i)
        case .perform:
            guard let i = rivalTurn, rivalT >= Self.rivalSeconds(rivalNow?.turn.trick ?? .sit) else { return }
            beginWalkOut(i)
        case .walkOut:
            guard rivalT >= 0.25, rivalT >= 0.55 || (rivalTurn.map { rivalReady($0, false) } ?? true) else { return }          // (the next entrant sets off while she is still stepping back: they leave and arrive on opposite sides)
            nextRival()
        case .playerBack:
            let there = rivalReady(nil, true) && lineFormed()
            guard rivalT >= 0.3, there || rivalGiveUp(nil) || rivalT > Self.playerBackCap else { return }          // (blocked past its own allowance: the line is formed by hand: "Your go" never waits on a body that cannot get there)
            if !there { handoverSnaps += 1; JLog.show("player walk-back snapped after \(String(format: "%.1f", rivalT)) s (gave up=\(rivalGiveUp(nil)))"); onRival(.formLine) }
            endRivals()
        }
    }
    /// How long the turn waits for an entrant to reach the middle (was 3.5 s, and she was put there when it ran out), and for his Jelmiko to come back (was 3 s): 2.5 s more each.
    /// The most a turn waits for the line to form (the keeper carries any body to its seat within ~3.5 s, so this is a safety net that is never meant to be reached).
    static let lineCap: Float = 10.0
    static let walkInCap: Float = 10.0, playerBackCap: Float = 7.0          // (hard ceilings only: each walk has its own allowance, `rivalGiveUp`)
    /// The entrant who is up after the one performing now (for the glue to start a far one walking early), nil at the end of the turn.
    var nextRivalUp: Int? { rivalQueue.first }
    /// The spotlight's state changed: the screens redraw (the light layer subscribes to `revision`).
    func nudge() { revision += 1 }
    static func rivalSeconds(_ t: VoiceTrick) -> Float { min(ShowTrickInfo.seconds(t), rivalPerformCap) }
    private func startRivalPerform(_ i: Int) {
        guard let n = rivalNow else { return }
        rivalStep = .perform; rivalT = 0
        rivalPerformed.insert(i)
        cue(n.turn.success ? .land : .flop)
        onRival(.perform(i, n.turn.trick, n.turn.success))
        if let s = sim {
            let t = n.turn
            A11yEvents.say("\(s.rivals[i].name): \(t.trick.title), \(t.success ? "\(t.points) points" : "a cute flop, \(t.points) points")", .normal)
        }
        revision += 1
    }
    /// The turn is over: his again (or the results, after the third).
    private func endRivals() {
        if !rivalPre { rivalPerformed = [] }
        rivalPre = false; playerCalled = false
        trickStage = .pick; rivalTurn = nil; rivalQueue = []; rivalT = 0
        if sim?.round == .results { settle() }
        revision += 1
    }
    /// "Skip": the rest of the rivals' tricks of this turn are settled (their points already count), the bodies snap to their spots and it is his turn.
    func skipRivals() {
        guard trickStage == .rivals else { return }
        onRival(.snap)
        JLog.show("Skip pre=\(rivalPre) turn=\(rivalRound)")
        A11yEvents.say("Skipped", .normal)
        if rivalPre { rivalPerformed.formUnion(turnQueue(rivalRound).prefix(preCount(turn: rivalRound))) }          // (the entrants before him are settled by Skip: their points count)
        endRivals()
    }
    /// A tap on the banner: only the rival under the lights is skipped (she steps back at once).
    func skipCurrentRival() {
        guard trickStage == .rivals, let i = rivalTurn, rivalStep == .walkIn || rivalStep == .perform else { return }
        beginWalkOut(i)
    }

    // MARK: results

    /// The placings are in: Drops by place, the record, the trophies, once.
    /// Places 1-3 win a cup (gold / silver / bronze) and get the win jingle; only 4th gets the lose one.
    static func jingleWins(place: Int) -> Bool { place <= 3 }

    private func settle() {
        guard !settled, let s = sim, let place = s.playerPlace else { return }
        settled = true
        JLog.show("results place=\(place)")
        earned = s.playerDrops
        wallet?.add(earned)
        awards = progress.record(rank: s.rank, place: place, theme: s.theme, character: character, burst: s.entrants.first(where: \.isPlayer)?.burst ?? false,
                                 perfectDance: s.perfectDance, hatTrick: s.hatTrick)
        if place <= 3 { onCup(character, s.rank, place) }
        cardAge = 0
        cue(.jingle(win: Self.jingleWins(place: place)))
        A11yEvents.say("\(playerName) placed \(A11yEvents.ordinal(place)) in the Jelly Show. \(earned) JellyCoins", .high)
        onResults(place)
        revision += 1
    }

    // MARK: per fixed step

    func tick(dt: Float) {
        switch phase {
        case .off: return
        case .fade: tickFade(dt: dt); return
        case .stage: break
        }
        if coachPending, helpersDisabled() { coachPending = false; coachWanted = false }          // (never wait on a card the player has turned off)
        if let due = coachDue, curtainMode == .none { coachDue = nil; offerCoach(due) }          // (the Trick card waits for the curtain to open: a card behind a shut curtain would hold the curtain shut)
        if coachPending { return }          // (the first Show's coach card holds everything, the way the race's card holds the countdown)
        tickCurtain(dt: dt)
        guard wipe == 0 else { return }
        guard let s = sim else { return }
        switch s.round {
        case .look:
            lookAge += dt
            if lookAge >= Self.lookSeconds, auto || !lookWaitsForTap { finishLook() }          // the judges have looked; a player taps "Start Dance Contest" (the dev auto-player and tests that set `lookWaitsForTap = false` go on by themselves)
        case .dance:
            tickDance(dt: dt)
            if auto, beat == .danced, dancedAge > Self.autoDoneHold { finishDance() }
        case .trick: tickTrick(dt: dt)
        case .results:
            if trickStage != .pick { tickTrick(dt: dt) } else { if !settled { settle() }; cardAge += dt; if auto, let h = autoHomeAfter, cardAge >= h { goHome() } }          // (the last turn's rivals still perform after the sim has its results)
        }
    }

    // MARK: fade (swaps under the white)

    private func tickFade(dt: Float) {
        switch fadeStage {
        case .out:
            wipe = min(1, wipe + dt / Self.fadeOut)
            if wipe >= 1 { fadeStage = .hold; holdT = 0 }
        case .hold:
            wipe = 1
            holdT += dt
            if !swapped {
                swapped = true
                cameraBlend = fadeDest == .stage ? 1 : 0
                onSwap(fadeDest)
            }
            if holdT >= Self.fadeHold { fadeStage = .in }
        case .in:
            wipe = max(0, wipe - dt / Self.fadeIn)
            if wipe <= 0 {
                if fadeDest == .stage { phase = .stage; clock = 0 } else { finishTrip() }
            }
        }
    }

    private func finishTrip() {
        let won = !forfeited && (sim?.playerWon ?? false)
        let id = playerID, again = againWanted
        phase = .off; leaving = false
        sim = nil
        trickStage = .pick; rivalTurn = nil; rivalQueue = []; rivalPerformed = []; rivalPre = false; preTurnDone = -1; queuedPick = nil; playerCalled = false; rivalStep = .walkIn; rivalRound = 0          // (a forfeit leaves no stale turn state behind)
        JLog.show("back in the room won=\(won) forfeited=\(forfeited)")
        onReturned(id, won, again)
        revision += 1
    }

    /// Hard stop (tests, the app leaving): everything back to the room at once.
    func abort() {
        guard phase != .off else { return }
        if cameraBlend > 0 || (swapped && fadeDest == .stage) { onSwap(.room) }
        cameraBlend = 0; wipe = 0; phase = .off; sim = nil; leaving = false; coachPending = false; curtain = 0; curtainMode = .none
        trickStage = .pick; rivalTurn = nil; rivalQueue = []; rivalPerformed = []; rivalPre = false; preTurnDone = -1; queuedPick = nil; playerCalled = false
        onDance(nil, false)
        revision += 1
    }
}
