//
//  VolleyFlow.swift
//  The whole Jelly Volleyball trip as one state machine (ParkTrip style): the white fade out, the swap to the beach while it is opaque, the fade in, the match,
//  the results card, and the same fade home. It owns no bodies: GameCare+Volley.swift does the swaps and ticks `sim`.
//  Also here: the one-time settlement (Drops, the tier unlocks, ribbons and trophies in the TrophyBook).
//

import Foundation
import QuartzCore
import Observation

/// What the screen needs of the match, republished only when it changes.
struct VolleyUI: Equatable {
    var phase: VolleyPhase = .intro
    var score = [0, 0]
    var serveTeam = 0
    var waitingToServe = false
    var humanServes = false
    /// The human server stands behind his back line (the toss is allowed).
    var serveBehind = false
    var rally = 0
    var airborne = false
    /// The touch counter: 0 empty, 1 filled, 2 filled by a Perfect touch (your side's possession only).
    var touchDots: [Int] = []
    var controlled = 0
    var hitLabel = "Hit"
    /// The button is dimmed: a tap now would do nothing (VolleySim.hitDimmed).
    var hitDim = false
    var fxSerial = 0, fxText = "", fxTone = 0
    var serveMeter: Float = -1
    var serveSweet: Float = 0.8, serveHalf: Float = 0.05
    var combo = false
    var calls: [Int] = []
}

@MainActor
@Observable
final class VolleyFlow {
    enum Phase { case off, goOut, hold, arriveIn, playing, leaveOut, leaveHold, leaveIn }
    enum Dest { case beach, home }

    private(set) var phase: Phase = .off
    private(set) var wipe: Float = 0
    var book = VolleyBook(persists: ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil)
    @ObservationIgnored var sim: VolleySim?
    /// CACurrentMediaTime when the sim last stepped (to date a touch against the sim state).
    @ObservationIgnored var lastStepMedia: Double = 0
    private(set) var ui = VolleyUI()
    private(set) var mode: VolleyMode = .match(.sandcastle)
    var playerID = 0
    var playerCharacter = 0
    /// The relationship hook: (character, won) when a match is settled and the player really played.
    var onBond: ((Int, Bool) -> Void)?
    var playerName = ""
    var partnerName = ""
    /// The teammate's character when he is one of the player's own (nil: a Park friend filling in, or no teammate).
    var partnerCharacter: Int?
    var opponentNames: [String] = []
    /// Results.
    var earned = 0
    var awards = TrophyAwards()
    var unlockedNow: VolleyTier?
    private(set) var gain = VolleyStats(speed: 0, power: 0, hops: 0, timing: 0)
    private(set) var settled = false
    /// The player went home in the middle (Race/ForfeitHome.swift): nothing is settled.
    private(set) var forfeited = false
    /// Volleyball Upgrade points this match gave (3 / 2 / 1), and his balance after; 0 until settled.
    var pointsEarned = 0
    var pointsAfter = 0
    /// The teammate (one of the player's own Jelmiko) earns the same points; nil when the teammate is a Park friend or nobody.
    var pointsMate: (name: String, after: Int)?
    private var pointsGiven = false
    @ObservationIgnored var upgrades: UpgradeBook?
    private(set) var cueSerial = 0
    /// The player's team won the match and the win music is on (owner 11-22: the race win's jingle + confetti, at the win; GameCare+Volley applyVolley): the court track steps out for the jingle (`musicScene`).
    private(set) var winMusic = false
    /// The win jingle: the race's own (Race/RaceFlow.swift `jingle`, AudioHub.playJingle(.win): results_win_2).
    @ObservationIgnored var jingle: (Bool) -> Void = { AudioHub.shared.playJingle($0 ? .win : .lose) }
    /// The match was won: the results music (the court track fades out, the jingle plays once). Once per match.
    func celebrateWin() {
        guard !winMusic else { return }
        winMusic = true
        jingle(true)
    }
    var toast: String?
    @ObservationIgnored var toastT: Float = 0
    @ObservationIgnored var holdFrames = 0
    @ObservationIgnored var onSwap: (Dest) -> Void = { _ in }
    @ObservationIgnored var trophies: TrophyBook?
    @ObservationIgnored var wallet: DropsWallet?
    @ObservationIgnored var assistFactor: Float = 1
    @ObservationIgnored var started = 0
    /// World positions (x, crown y, z) of the court's players, refreshed every step (not observed: the screen reads them per frame for the double-tap and the call bubbles).
    @ObservationIgnored var bodyPos: [SIMD3<Float>] = []
    @ObservationIgnored var callUntil: [Int: Double] = [:]
    @ObservationIgnored var onSwitchTap: (Int) -> Void = { _ in }
    /// Names of the human's team (the controlled one is announced when control moves).
    var teamNames: [String] = []
    static let fadeOut: Float = 0.45, fadeIn: Float = 0.5, holdSteps = 3
    nonisolated deinit {}

    var active: Bool { phase != .off }
    var inScene: Bool {
        switch phase { case .hold, .arriveIn, .playing, .leaveOut: return true; default: return false }
    }
    var hidesDecor: Bool { inScene }
    var cameraBlend: Float { inScene ? 1 : 0 }
    var tier: VolleyTier { if case .match(let t) = mode { return t }; return book.chosen }
    var showsCard: Bool { phase == .playing && sim?.phase == .over }
    var live: Bool { phase == .playing && sim != nil && sim?.phase != .over && !coachPending }
    /// The first-match card is up (the five steps) and holds the match until the last Next: nothing is served, no input reaches the court. Only a player who has not seen it.
    private(set) var coachPending = false
    private(set) var coachStep = 0
    /// Whether this match shows the card (tests set it; the app: not a unit-test host). EVERY match shows it: neither the "seen once" flag nor "Disable Helpers" hides it (it has a Skip).
    @ObservationIgnored var coachNeeded: () -> Bool = { ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil && !VolleyFlow.noCoachAid }
    /// Simulator-only capture aid (volley-ledger-r1): `-VolleyNoCoach 1` starts the match without the first-match card, so a recording needs no tap. Never on a phone.
    static let noCoachAid: Bool = {
        #if targetEnvironment(simulator)
        return UserDefaults.standard.bool(forKey: "VolleyNoCoach")
        #else
        return false
        #endif
    }()
    @ObservationIgnored var coachSeen: () -> Void = { TipBook.shared.markSeen("volleycoach") }
    static let coachSteps = 5
    /// "Next": the next rule; after the last one the card goes, the flag is written and the match starts.
    func advanceCoach() {
        guard coachPending else { return }
        if coachStep + 1 < Self.coachSteps { coachStep += 1; return }
        coachPending = false; coachSeen(); refreshUI()
    }
    /// Disable > Yes on the card: the card goes, the match starts (the flag is written like after the last Next).
    func skipCoach() {
        guard coachPending else { return }
        coachPending = false; coachSeen(); refreshUI()
    }
    var hasResults: Bool { sim?.phase == .over }

    func begin(mode m: VolleyMode, playerID id: Int, character: Int, name: String, sim s: VolleySim) {
        guard phase == .off else { return }
        mode = m; playerID = id; playerCharacter = character; playerName = name
        sim = s; ui = VolleyUI()
        earned = 0; awards = TrophyAwards(); unlockedNow = nil; gain = VolleyStats(speed: 0, power: 0, hops: 0, timing: 0); settled = false; forfeited = false; pointsEarned = 0; pointsAfter = 0; pointsMate = nil; pointsGiven = false; cueSerial = 0; winMusic = false
        phase = .goOut; wipe = 0; holdFrames = 0; started += 1
        coachStep = 0; coachPending = coachNeeded()
    }

    func goHome() {
        guard phase == .playing else { return }
        phase = .leaveOut
    }

    /// A forfeit can be asked: the match is on and not over.
    var canForfeit: Bool { phase == .playing && sim != nil && !hasResults && !forfeited }

    /// "Go home" in the middle of the match: the usual way home with no settlement (no Drops, ribbon, trophy, stats or court unlock).
    func forfeit() {
        guard canForfeit else { return }
        forfeited = true; settled = true
        phase = .leaveOut
    }

    func say(_ s: String) { toast = s; toastT = 0 }

    func step(dt: Float) {
        if toast != nil { toastT += dt; if toastT > 3 { toast = nil } }
        switch phase {
        case .off, .playing: break
        case .goOut:
            wipe = min(wipe + dt / Self.fadeOut, 1)
            if wipe >= 1 { phase = .hold; holdFrames = 0; onSwap(.beach) }
        case .hold:
            holdFrames += 1
            if holdFrames >= Self.holdSteps { phase = .arriveIn }
        case .arriveIn:
            wipe = max(wipe - dt / Self.fadeIn, 0)
            if wipe <= 0 { phase = .playing }
        case .leaveOut:
            wipe = min(wipe + dt / Self.fadeOut, 1)
            if wipe >= 1 { phase = .leaveHold; holdFrames = 0; onSwap(.home) }
        case .leaveHold:
            holdFrames += 1
            if holdFrames >= Self.holdSteps { phase = .leaveIn }
        case .leaveIn:
            wipe = max(wipe - dt / Self.fadeIn, 0)
            if wipe <= 0 { phase = .off; sim = nil; wipe = 0 }
        }
    }

    func refreshUI() {
        guard let s = sim else { if ui != VolleyUI() { ui = VolleyUI() }; return }
        var u = VolleyUI()
        u.phase = s.phase; u.score = s.score; u.serveTeam = s.server
        u.waitingToServe = s.waitingToServe; u.humanServes = s.waitingToServe && s.servingPlayer == s.controlled
        u.serveBehind = s.tapTosses          // (the same condition the tap uses: after the stall guard a tap tosses, so the button is lit and the prompt is the serve line)
        u.rally = s.rallyHits
        u.airborne = s.players.indices.contains(s.controlled) ? !s.players[s.controlled].grounded : false
        u.controlled = s.controlled
        u.hitLabel = s.hitLabel; u.hitDim = s.hitDimmed
        if s.possession == 0 { u.touchDots = (0..<VolleyTuning.maxTouches).map { $0 < s.touchLog.count ? (s.touchLog[$0] == .perfect ? 2 : 1) : 0 } }
        else { u.touchDots = [] }
        u.fxSerial = s.fxSerial; u.fxText = s.fxText; u.fxTone = s.fxTone
        if let m = s.serveMeter { u.serveMeter = (m * 200).rounded() / 200; u.serveSweet = s.serveSweet.center; u.serveHalf = s.serveSweet.half } else { u.serveMeter = -1 }
        u.combo = s.comboFlash > 0
        let nowT = CACurrentMediaTime()
        u.calls = callUntil.filter { $0.value > nowT }.keys.sorted()
        if u != ui { ui = u }
    }

    /// The points row's two lines (one Jelmiko: as before; two: "+3 each" and both totals).
    var pointsTitle: String { "Jelly Volleyball points  +\(pointsEarned)" + (pointsMate != nil ? " each" : "") }
    var pointsDetail: String {
        guard let m = pointsMate else { return "\(playerName) now has \(pointsAfter) to spend" }
        return pointsAfter == m.after ? "\(playerName) and \(m.name) each have \(pointsAfter) to spend" : "\(playerName) and \(m.name) now have \(pointsAfter) and \(m.after) to spend"
    }

    /// Upgrade points for the result, once per match (a second call changes nothing).
    func awardPoints(win: Bool?, closeLoss: Bool) {
        guard !pointsGiven, let up = upgrades else { return }
        pointsGiven = true
        pointsEarned = UpgradeTuning.volleyPoints(win: win, closeLoss: closeLoss)
        up.add(pointsEarned, .volley, character: playerCharacter)
        pointsAfter = up.points(.volley, character: playerCharacter)
        // two on a team: the teammate (if one of the player's own) earns the full amount too
        if let m = partnerCharacter, m != playerCharacter {
            up.add(pointsEarned, .volley, character: m)
            pointsMate = (partnerName, up.points(.volley, character: m))
        }
    }

    /// The match is over: Drops, unlocks, ribbons and gains, once.
    func settle() {
        guard !settled, !forfeited, let s = sim, s.phase == .over else { return }
        settled = true
        switch mode {
        case .match(let t):
            let win = s.humanTeamWon
            // a loss only pays (and only counts toward the close-loss unlock and Upgrade points) when the player really played
            let played = win || s.humanPlayed
            let close = played && s.closeLoss
            earned = played ? Int((Float(VolleyTuning.drops(win: win, tier: t)) * assistFactor).rounded(.down)) : 0
            wallet?.add(earned)
            unlockedNow = book.finishMatch(character: playerCharacter, tier: t, win: win, closeLoss: close)
            if played { awardPoints(win: win, closeLoss: close); onBond?(playerCharacter, win) }          // (the relationship, GameCare+Bond.swift)
            if win, let tb = trophies { awards = tb.recordVolleyWin(character: playerCharacter, tier: t, name: playerName, partner: partnerName.isEmpty ? nil : (partnerCharacter, partnerName)) }          // (two winners: the asked Jelmiko and his teammate)
            A11yEvents.say(win ? "You won \(s.score[0]) to \(s.score[1]). \(earned) JellyCoins" : "They won \(s.score[1]) to \(s.score[0]). \(earned) JellyCoins", .high)
            if awards.showsRibbonRow { A11yEvents.say("New ribbon!", .normal) }
            for tr in awards.trophies { A11yEvents.say("New trophy! \(tr.title)", .normal) }
            if !awards.trophies.isEmpty { AudioHub.shared.play(.sparkle, volume: 0.9) }          // (the same sparkle the combo cheer uses; the trophy now stands on the home shelf)
        }
        cueSerial += 1
    }
}

extension TrophyBook {
    /// A beach volleyball match was won on `tier`: the ribbon for the first win there, then the 5 / 10 / 25 win trophies.
    /// A match has two winners: `partner` (nil = no teammate recorded, e.g. old callers) is the teammate, one of the player's own Jelmiko (`character` set) or a Park friend (`character` nil).
    /// Both own winners get the win on their shelf (so the trophy shows on both Profiles); the first win on a court also writes the two names (`VolleyPair`). The returned awards are the asked Jelmiko's.
    @discardableResult
    func recordVolleyWin(character c: Int, tier: VolleyTier, name: String = "", partner: (character: Int?, name: String)? = nil, now: Date = Date()) -> TrophyAwards {
        let pair = partner.map { VolleyPair(asked: c, askedName: name, mate: $0.character, mateName: $0.name) }
        let a = creditVolley(character: c, tier: tier, pair: pair, now: now)
        if let m = partner?.character, m != c { _ = creditVolley(character: m, tier: tier, pair: pair, now: now) }
        return a
    }

    private func creditVolley(character c: Int, tier: VolleyTier, pair: VolleyPair?, now: Date) -> TrophyAwards {
        var a = TrophyAwards(place: 1)
        var s = shelf(character: c)
        var w = s.volleyWins ?? [:]
        a.newRibbon = (w[tier.rawValue] ?? 0) == 0
        // The pair is written when this court's trophy has none yet: the first win on the court, or an older one-winner trophy (saved before two winners) on its NEXT win here, which keeps its
        // original date and now reads both names. A trophy that already has a pair keeps it for good (a later win with someone else never changes it). Other courts are never touched.
        if let pair, s.volleyPairs?[tier.rawValue] == nil { var m = s.volleyPairs ?? [:]; m[tier.rawValue] = pair; s.volleyPairs = m }
        w[tier.rawValue, default: 0] += 1
        s.volleyWins = w
        s.stamp("volley.\(tier.rawValue)", now)
        func grant(_ t: Trophy) { if !s.has(t) { s.earned.append(t.id); a.trophies.append(t); s.stamp("trophy.\(t.id)", now) } }
        grant(.volleyFirst(tier))
        for m in Trophy.volleyMilestones where s.volleyTotal >= m.wins { grant(m.trophy) }
        setShelf(s, character: c)
        return a
    }
}

extension Trophy {
    static func volleyFirst(_ t: VolleyTier) -> Trophy { Trophy(id: "vfirst.\(t.rawValue)", title: "\(t.title) Jelly Volleyball winner", detail: "First Jelly Volleyball win at \(t.title)") }
    static let volley5 = Trophy(id: "vwins5", title: "Jelly Volleyball: 5 Wins", detail: "Won 5 Jelly Volleyball matches")
    static let volley10 = Trophy(id: "vwins10", title: "Jelly Volleyball: 10 Wins", detail: "Won 10 Jelly Volleyball matches")
    static let volley25 = Trophy(id: "vwins25", title: "Jelly Volleyball: 25 Wins", detail: "Won 25 Jelly Volleyball matches")
    static let volleyMilestones: [(wins: Int, trophy: Trophy)] = [(5, volley5), (10, volley10), (25, volley25)]
    static var allVolley: [Trophy] { VolleyTier.allCases.map(volleyFirst) + volleyMilestones.map(\.trophy) }
}
