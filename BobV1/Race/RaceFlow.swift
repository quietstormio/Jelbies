//
//  RaceFlow.swift
//  The Race button's whole trip, as one state machine (no bodies of its own; GameCare+Race.swift wires it to the Jellies):
//
//      off -> fade to white -> [swap to the track] -> fade in -> 3-2-1-GO -> race -> finish -> placings card
//          -> (Back home) fade to white -> [swap to the room] -> fade in -> off, and the welcome home starts.
//
//  The swaps happen only while the white is fully opaque (like the clean-up). The race itself is `RaceSim`; this class adds the transition,
//  the cues (countdown beeps, GO, finish), and the one-time settlement at the placings: Drops into the wallet and the waddle growth.
//

import Foundation
import Observation
import simd

@MainActor
@Observable
final class RaceFlow {
    enum Phase: Equatable { case off, fade, racing }
    enum Dest { case track, room }
    enum FadeStage { case out, hold, `in` }

    private(set) var phase: Phase = .off
    /// The course the next race is on (Race/RaceCourse.swift). The Track panel's picker sets it; `progress` says which are open.
    var courseTier: CourseTier {
        get { progress.chosen }
        set { progress.chosen = newValue }
    }
    /// What has been won on each course, the unlocks, and the chosen course (saved outside tests).
    var progress = CourseProgress(persists: ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil)
    /// Ribbons and trophies per Jelbie (Trophies/TrophyBook.swift), saved outside tests; `playerCharacter` is the racing Jelbie's character id (set by the glue).
    var trophies = TrophyBook(persists: ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil)
    var playerCharacter = 0
    /// The relationship hook: (character, won) when a finished race is settled.
    var onBond: ((Int, Bool) -> Void)?
    /// What the finished race earned him (the results card says "New ribbon!" / "Trophy!").
    var awards = TrophyAwards()
    /// The course of the race under way (the chosen one when none is).
    var course: RaceCourse { sim?.course ?? RaceCourse.course(courseTier) }
    /// 0...1 white overlay opacity (the view draws it).
    private(set) var wipe: Float = 0
    /// The track is shown instead of the room (0 / 1: snapped under the white, never blended on screen).
    @ObservationIgnored private(set) var cameraBlend: Float = 0
    /// The race (nil when off). Not observed (it changes every step); the view reads `ui`.
    @ObservationIgnored var sim: RaceSim?
    /// What the view needs of the race, republished only when it changes.
    var ui = RaceUI()
    /// Bumped on every countdown number / GO / finish so the view can animate each (the numbers themselves are in `sim`).
    var cueSerial = 0
    /// Seconds the placings card has been up.
    var cardAge: Float = 0
    /// What the player earned and gained, once settled.
    var earned = 0
    /// Race points the Upgrade menu gave for this finish (3 / 2 / 1), and his balance after; 0 until settled.
    var pointsEarned = 0
    var pointsAfter = 0
    /// A course this race opened (the placings card says so), nil when none.
    var unlockedNow: CourseTier?
    /// Rivals of this race (names / tints / stats), for the lane labels and the body colours.
    private(set) var rivals: [Rival] = []
    var playerName = ""
    private(set) var playerID = 0
    /// How many races have been started (tests).
    private(set) var started = 0
    /// The result song. 1st: `.win` the moment the player crosses the line; 2nd / 3rd: `.winChill` the same moment (no confetti); a later place or no finish: the lose / win jingle at the results (settle).
    /// The second argument is how long to wait before the song starts (0 = now): a first place waits for the finish effect (`RaceWinAudio`).
    @ObservationIgnored var jingle: (Jingle, TimeInterval) -> Void = { AudioHub.shared.playJingle($0, after: $1) }
    /// Drops a song still waiting for its start (the race screen is going).
    @ObservationIgnored var jingleCancel: () -> Void = { AudioHub.shared.cancelPendingJingle() }
    /// The result song already started at the finish line (settle never plays a second one).
    @ObservationIgnored private(set) var finishJingleFired = false
    /// The first-time race tip card is up and holds the countdown until the player closes it (Got it). Only a pull race the player has not seen the card of (TipBook "race").
    private(set) var tutorialPending = false
    /// This race showed the first-time card (set at the race start, stays true after Got it, cleared by the next start): the countdown hint would repeat the card, so it stays away.
    private(set) var tutorialThisRace = false
    /// Whether this race shows the card (tests set it; the app: not a unit-test host). EVERY pull race shows it: neither the "seen once" flag nor "Disable Helpers" hides a game's how-to card (it has a Skip).
    @ObservationIgnored var tutorialNeeded: () -> Bool = { ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil }
    @ObservationIgnored var tutorialSeen: () -> Void = { TipBook.shared.markSeen("race") }
    /// "Got It": the card goes, the flag is written, the countdown starts.
    func dismissTutorial() {
        guard tutorialPending else { return }
        tutorialPending = false; tutorialSeen(); introT = 0; refreshUI()
    }
    /// "Skip" on the card: the card goes and the race starts like one that never had a card (the countdown hint comes back).
    func skipTutorial() {
        guard tutorialPending else { return }
        tutorialThisRace = false; dismissTutorial()
    }
    @ObservationIgnored private var finishedThisStep = false

    /// Which song the player's finish place gets at the line (nil = none at the line: 4th or later keep today's jingle at the results).
    nonisolated static func finishJingle(place: Int) -> Jingle? { place == 1 ? .win : (place == 2 || place == 3 ? .winChill : nil) }

    @ObservationIgnored private(set) var fadeDest: Dest = .track
    @ObservationIgnored private(set) var fadeStage: FadeStage = .out
    @ObservationIgnored var holdT: Float = 0
    @ObservationIgnored var swapped = false
    @ObservationIgnored var settled = false
    /// The player went home in the middle (Race/ForfeitHome.swift): nothing is settled and the trip is not a win.
    @ObservationIgnored private(set) var forfeited = false
    @ObservationIgnored private(set) var swapLog: [(wipe: Float, dest: Dest)] = []
    @ObservationIgnored var leaving = false
    @ObservationIgnored var introT: Float = 0

    /// Where the world swaps happen (GameCare+Race.swift): called with the white opaque.
    @ObservationIgnored var onSwap: (Dest) -> Void = { _ in }
    /// The trip is over and the room is back (`won`: the player placed first): the welcome home.
    @ObservationIgnored var onReturned: (_ playerID: Int, _ won: Bool) -> Void = { _, _ in }
    /// The finish that wins the LAST unwon course (TrophyAwards.completesSet): the room throws confetti over the results.
    @ObservationIgnored var onSetComplete: () -> Void = {}
    /// Money and stats: set by the care glue (the wallet and the player's JellyStats).
    @ObservationIgnored var wallet: DropsWallet?
    @ObservationIgnored var stats: JellyStats?
    /// The Upgrade points book (race points by place); with the player's CHARACTER (`playerCharacter`).
    @ObservationIgnored var upgrades: UpgradeBook?
    /// The cue hooks (AudioHub names; tests count them).
    @ObservationIgnored var cue: (RaceCue) -> Void = { AudioHub.shared.raceCue($0) }

    // capture / test aids
    /// -RaceAuto <taps per second>: the player's two buttons are tapped for him, alternately, at that rate.
    @ObservationIgnored var autoRate: Float?
    /// The finish ribbon's break (Race/RaceRibbon.swift): the sim clock when the first racer's front reached the tape, and the x of his lane. Render-only; cleared with each race.
    @ObservationIgnored var ribbonBreak: (clock: Float, x: Float)?
    /// Lane -> sim clock at which that lane's racer touched the tape (each one cuts it at his body).
    @ObservationIgnored var ribbonTouch: [Int: Float] = [:]
    @ObservationIgnored var autoT: Float = 0
    @ObservationIgnored var jumpAidT: Float = 0          // (-RaceJumpEvery capture aid)
    @ObservationIgnored private var autoFoot = 0
    /// -RaceAuto also sends him home by himself this long after the card appears.
    @ObservationIgnored var autoReturnAfter: Float?
    @ObservationIgnored var rivalSource: RivalSource = LocalRivalSource()
    /// The control the next race runs with: the pull-back-and-release hop in the app, the two foot buttons in a unit-test host (so the old suites still run the taps race).
    /// `-RaceControl taps` / `-RaceControl pull` always wins (tests set it before `startRace`).
    @ObservationIgnored var control: RaceControl = RaceFlow.defaultControl()
    /// `-RaceControl` (UserDefaults string) first; with none: taps when the process is a unit-test host, pull otherwise.
    nonisolated static func defaultControl(defaults: UserDefaults = .standard, environment: [String: String] = ProcessInfo.processInfo.environment, devArgs: Bool = DevArgs.enabled) -> RaceControl {
        if devArgs, let c = defaults.string(forKey: "RaceControl"), let k = RaceControl(rawValue: c) { return k }
        return environment["XCTestConfigurationFilePath"] != nil ? .taps : .pull
    }
    /// Pull control: the player's `.hop` / `.trip` events so far this race (the chrome's pops read them).
    @ObservationIgnored private var hopCount = 0
    @ObservationIgnored private var bonkCount = 0
    @ObservationIgnored private var lastHopGrade: RaceHopGrade?
    /// The thumb demo is shown in this race (the player's first three pull races; a counter in UserDefaults, not written in a unit-test host).
    private(set) var pullDemoThisRace = false
    /// The one-button assist's pull (a perfect hop in the middle of the green).
    static let assistPull: Float = 0.74
    /// Where the last rivals met are kept (nil = no memory).
    @ObservationIgnored var recentRivals: UserDefaults? = .standard
    /// The input assist this trip runs with (A11ySettings at the start; Accessibility/PlayAssist.swift).
    var assist: RaceAssist = .off
    /// Seconds of white (fade out / hold / fade in).
    static let fadeOut: Float = 0.45, fadeHold: Float = 0.25, fadeIn: Float = 0.5
    /// Seconds he stands on the track before the numbers start.
    static let introPause: Float = 0.5

    init() {}
    nonisolated deinit {}

    // MARK: queries

    var active: Bool { phase != .off }
    /// The track is on screen (or about to be): the renderer draws it and the HUD is the race's.
    var trackVisible: Bool { cameraBlend > 0 }
    var racing: Bool { phase == .racing && wipe == 0 }
    /// Drops this trip has paid.
    var earnedDropsForTest: Int { earned }
    /// The foot buttons are live.
    var buttonsLive: Bool { racing && ui.live }
    var showsCountdown: Bool { phase == .racing && ui.phase == .countdown && cameraBlend > 0 }
    var showsGo: Bool { phase == .racing && ui.go }
    var showsCard: Bool { phase == .racing && ui.phase == .results && !leaving && cameraBlend > 0 && !holdsCard }
    // MARK: the win hold (first place only)
    /// Seconds since the player crossed the line FIRST (nil = no hold: 2nd / 3rd place and every other race show the card exactly when the results are in).
    var winHoldT: Float?
    /// The celebration has been seen running / has ended / a tap asked for the card.
    var winMoveSeen = false
    var winMoveEnded = false
    static let winHoldMax: Float = 3.0
    /// The results card waits for the winner's celebration (at most `winHoldMax` s after the finish; a tap brings it at once).
    var holdsCard: Bool { guard let t = winHoldT else { return false }; return !winMoveEnded && t < Self.winHoldMax }
    func startWinHold() { winHoldT = 0; winMoveSeen = false; winMoveEnded = false }
    func skipWinHold() { winMoveEnded = true }
    /// GameCare reports every step whether the player's celebration is running; once it has run and stopped the card may come.
    func noteWinMove(active: Bool) { guard winHoldT != nil, !winMoveEnded else { return }; if active { winMoveSeen = true } else if winMoveSeen { winMoveEnded = true } }
    /// The race has results (the card is up or the way home has started).
    var hasResults: Bool { sim?.phase == .results }

    /// What the track screens play (Audio/SceneMusic.swift): the race music, the final stretch near the line; silence at the results
    /// (a jingle plays) and on the way home.
    var musicScene: MusicScene {
        guard phase != .off, cameraBlend > 0, !(phase == .fade && fadeDest == .room) else { return .none }
        guard let s = sim else { return .none }
        if s.phase == .results || s.racers[0].finished { return .results }
        if s.phase == .countdown { return .race }
        return s.racers.map(\.dist).max().map { $0 >= s.course.length - RaceTuning.finalStretch } == true ? .raceFinal : .race
    }

    // MARK: start

    /// "Race": player `id` goes to the track with `rivals` (made by the rival source) on `course` (the chosen one by default; a locked one falls back
    /// to the highest open course: the runner's own since 2026-11-16, see CourseProgress). Ignored while a trip is running.
    func begin(playerID id: Int, name: String, player playerStats: RacerStats, playerTint: SIMD3<Float>, rivalCount: Int, seed: UInt64, boost: RaceBoost = .none, course tier: CourseTier? = nil) {
        guard phase == .off else { return }
        var player = playerStats
        var t = tier ?? courseTier
        if !progress.unlocked(t) { t = progress.highestOpen }          // (the lobby's CoursePicker has bound the runner: one he has not opened falls back to his highest open course)
        // a short memory of the last rivals met: the stock source skips them, and this race's rivals join the list (other sources are used as they are)
        var source = rivalSource
        if var local = source as? LocalRivalSource, let d = recentRivals { local.recent = RivalMemory.load(d); source = local }
        var rs = source.rivals(count: rivalCount, player: player, playerTint: playerTint, seed: seed, tier: t)
        // capture aid (developer arguments only): -RaceForcePlace n makes the first n-1 rivals unbeatable and the rest standing still, so the player's place is n (simulator proof of the 2nd / 3rd place strips)
        if DevArgs.enabled, UserDefaults.standard.object(forKey: "RaceForcePlace") != nil {
            let p = UserDefaults.standard.integer(forKey: "RaceForcePlace")
            if p > 1 { player = RacerStats(waddle: 0.3, focus: 0.3) }          // (the player is slow too, so the first n-1 rivals really beat him)
            for k in rs.indices { rs[k].stats = k < p - 1 ? RacerStats(waddle: 1, focus: 1) : RacerStats(waddle: 0, focus: 0) }
        }
        if source is LocalRivalSource, let d = recentRivals { RivalMemory.remember(rs.map(\.name), in: d) }
        rivals = rs; playerName = name; playerID = id
        sim = RaceSim(player: player, playerName: name, rivals: rs, seed: seed, playerBoost: boost, course: RaceCourse.course(t), control: control)
        ui = RaceUI()
        phase = .fade; fadeDest = .track; fadeStage = .out; holdT = 0; swapped = false; leaving = false
        winHoldT = nil; winMoveSeen = false; winMoveEnded = false
        settled = false; forfeited = false; finishJingleFired = false; finishedThisStep = false; earned = 0; pointsEarned = 0; pointsAfter = 0; cardAge = 0; introT = 0; cueSerial = 0; autoT = 0; autoFoot = 0; unlockedNow = nil; awards = TrophyAwards()
        applyAssistAtStart()
        sim?.autoJumpPlayer = assist == .auto || A11ySettings.shared.autoJump          // (the hands-free run clears the hurdles for him)
        hopCount = 0; bonkCount = 0; lastHopGrade = nil; pullDemoThisRace = false
        if control == .pull {
            let d = UserDefaults.standard, n = d.integer(forKey: "race.pullDemoSeen")
            pullDemoThisRace = n < 3
            if ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil { d.set(n + 1, forKey: "race.pullDemoSeen") }
        }
        if control == .pull {
            if (assist == .forgiving || A11ySettings.shared.relaxedTiming), let w = sim?.playerZoneWiden { sim?.playerZoneWiden = max(w, 0.12) }          // (a wider green)
            if assist == .auto { sim?.autoHopPlayer = true }          // (he hops by himself; the Cheer button as today)
        }
        if control == .pull, autoRate != nil { sim?.autoHopPlayer = true }          // (capture aid: with -RaceAuto the model plays the pull player)
        tutorialPending = control == .pull && autoRate == nil && tutorialNeeded()          // (the -RaceAuto capture player never waits on a card)
        tutorialThisRace = tutorialPending
        if control == .pull { refreshUI() }          // (so the pull chrome, not the foot buttons, is up from the first frame of the fade-in)
        started += 1
    }

    /// "Back home" on the placings card.
    func goHome() {
        guard phase == .racing, hasResults, !leaving else { return }
        leaving = true; jingleCancel()
        phase = .fade; fadeDest = .room; fadeStage = .out; holdT = 0; swapped = false
    }

    /// A forfeit can be asked: the race is live (the track is up, no white, no results yet, not already on the way home).
    var canForfeit: Bool { phase == .racing && wipe == 0 && cameraBlend > 0 && !hasResults && !leaving && !forfeited }

    /// "Go home" in the middle of the race: the usual fade home with no settlement (no Drops, trophy, points or stats) and no win.
    func forfeit() {
        guard canForfeit else { return }
        forfeited = true; settled = true; leaving = true; jingleCancel()
        phase = .fade; fadeDest = .room; fadeStage = .out; holdT = 0; swapped = false
    }

    /// The player lets go of the pull (pull control only): the model stores it and the hop leaves inside `tick`.
    @discardableResult
    func release(pull: Float) -> RaceRelease {
        guard buttonsLive, control == .pull else { return .ignored }
        let o = sim?.playerRelease(pull: pull) ?? .ignored
        refreshUI()
        return o
    }

    /// The one-button assist's Hop (and the keyboard): a release in the middle of the green.
    @discardableResult
    func hopAssist() -> RaceRelease { release(pull: Self.assistPull) }

    /// A tap of the player's foot button (0 left, 1 right). Ignored in a pull race.
    @discardableResult
    func tap(foot: Int) -> RaceTapModel.Outcome {
        guard buttonsLive, control == .taps else { return .ignored }
        let o = sim?.playerTap(foot: foot) ?? .ignored
        refreshUI()
        return o
    }

    /// The Jump button: the take-off waits for his feet to be planted, and a bar reached in the middle of the flight is cleared (Race/Hurdles.swift).
    @discardableResult
    func jump() -> Bool {
        guard buttonsLive, control == .taps else { return false }
        let ok = sim?.playerJump() ?? false
        if ok { refreshUI() }
        return ok
    }

    /// The body's measured progress for racer `i` (units from the start line).
    func setMeasured(_ i: Int, dist: Float) { sim?.setMeasured(i, dist: dist) }

    // MARK: per fixed step

    /// Advances the trip; returns the race events of this step for the glue to put on the bodies. `bodyFree(i)` / `bodyReady(i)`: see RaceSim.tick.
    func tick(dt: Float, bodyFree: (Int) -> Bool, bodyReady: (Int) -> Bool, bodyBetween: (Int) -> Bool = { _ in true }) -> [RaceEvent] {
        switch phase {
        case .off: return []
        case .fade: tickFade(dt: dt); return []
        case .racing: break
        }
        guard sim != nil, wipe == 0 else { return [] }
        if winHoldT != nil { winHoldT! += dt }
        if tutorialPending { refreshUI(); return [] }          // (the card waits for the player: no countdown, no clock)
        if sim!.phase == .countdown, introT < Self.introPause { introT += dt; return [] }
        if control == .taps, let r = autoRate ?? autoAssistRate, buttonsLive {
            autoT += dt
            while autoT >= 1 / max(r, 0.1) { autoT -= 1 / max(r, 0.1); _ = tap(foot: autoFoot); autoFoot = 1 - autoFoot }
        }
        // capture aid: -RaceJumpEvery <seconds of race time> presses the Jump button on its own (a hurdle jump in the first seconds of the run, not after the long walk to the first bar)
        let every = DevArgs.enabled ? UserDefaults.standard.double(forKey: "RaceJumpEvery") : 0
        if control == .taps, every > 0, buttonsLive, sim!.phase == .running { jumpAidT += dt; if jumpAidT >= Float(every) { jumpAidT = 0; _ = jump() } }
        sim!.tick(dt: dt, bodyFree: bodyFree, bodyReady: bodyReady, bodyBetween: bodyBetween)
        let ev = sim!.takeEvents()
        finishedThisStep = false
        for e in ev { handle(e) }
        if finishedThisStep { playFinishJingle() }
        if sim!.phase == .results {
            cardAge += dt
            if let a = autoReturnAfter, cardAge >= a { goHome() }
        }
        refreshUI()
        return ev
    }

    func refreshUI() {
        guard let s = sim else { if ui != RaceUI() { ui = RaceUI() }; return }
        var u = RaceUI()
        u.phase = s.phase
        u.countdown = s.countdownNumber
        u.go = s.goFlashing
        u.live = (s.phase == .running || s.phase == .finishing) && !s.racers[0].finished
        u.stalled = s.phase != .countdown && s.racers[0].stalled && u.live && s.clock > 1.2
        u.stumbling = s.racers[0].tap.stumbling
        u.tripped = s.racers[0].tap.tripped
        u.inTurn = u.live && s.inTurn(0)
        u.course = s.course.tier
        u.hasHurdles = s.course.hasHurdles
        u.pull = s.control == .pull
        if u.pull {
            let t = s.pullTuning
            u.zoneLo = t.zoneA - s.playerZoneWiden          // (the same edges `RacePullTuning.shot` grades with)
            u.zoneHi = t.zoneB + 0.5 * s.playerZoneWiden
            u.pullMin = t.minPull
            u.pullMax = t.pullMax
            u.hopSerial = hopCount
            u.hopGrade = lastHopGrade
            u.streak = s.pullState(0).streak
            u.bonkSerial = bonkCount
        }
        if u.hasHurdles, u.live {
            let r = s.racers[0]
            u.hurdleAhead = r.nextHurdle < s.course.hurdles.count && s.course.hurdles[r.nextHurdle] - r.dist < HurdleTuning.hintAhead && !r.inJump
        }
        u.placings = s.placings
        u.earned = earned
        u.pointsEarned = pointsEarned
        u.pointsAfter = pointsAfter
        u.playerName = playerName
        u.playerPlace = s.playerPlace
        if u != ui { ui = u }
    }

    /// Test seam: every race event of the step, in order (the tests read the hop / landed / trip events the glue consumes).
    @ObservationIgnored var eventTap: ((RaceEvent) -> Void)?

    func handle(_ e: RaceEvent) {
        eventTap?(e)
        announceRace(e)
        if control == .pull {
            switch e {
            case .hop(let r, _, _, _, _, let grade, _) where r == RaceSim.playerIndex: hopCount += 1; lastHopGrade = grade
            case .trip(let r) where r == RaceSim.playerIndex: bonkCount += 1
            default: break
            }
        }
        switch e {
        case .countdown: cueSerial += 1; cue(.countdownBeep)
        case .go: cueSerial += 1; cue(.go)
        case .finished(let r, _): if r == RaceSim.playerIndex { cue(.finish); finishedThisStep = true }
        case .results: settle()
        default: break
        }
    }

    /// The player crossed the line this step: his result song starts NOW (after the step's events, so a rival over the line in the same tick is counted: the same rule as the win celebration).
    private func playFinishJingle() {
        guard !finishJingleFired, !forfeited, !leaving, let s = sim, s.playerFinished, var place = s.racers[RaceSim.playerIndex].place else { return }
        if place == 1, !s.playerLeadsAtFinish { place = 2 }
        guard let j = Self.finishJingle(place: place) else { return }
        finishJingleFired = true
        jingle(j, RaceWinAudio.jingleDelay)          // (1st, 2nd, 3rd: the finish effect plays alone, the song follows it)
    }

    /// The placings are in: Drops and Upgrade points by place, once.
    private func settle() {
        guard !settled, let s = sim else { return }
        settled = true
        earned = assistedDrops(s.playerDrops)
        // only a player who crossed the line is paid and ranked: an idle player (no taps) is placed behind the finishers but earns nothing
        if s.playerFinished, let place = s.playerPlace {
            wallet?.add(earned)
            stats?.afterRace(place: place)
            onBond?(playerCharacter, place == 1)          // (the relationship, GameCare+Bond.swift)
            if let up = upgrades {          // Upgrade points by place (once: `settled` guards the whole block)
                pointsEarned = UpgradeTuning.racePoints(place: place)
                up.add(pointsEarned, .race, character: playerCharacter)
                pointsAfter = up.points(.race, character: playerCharacter)
            }
            let open = progress.unlockedTiers
            progress.record(tier: s.course.tier, place: place)
            awards = trophies.recordRace(character: playerCharacter, tier: s.course.tier, place: place)
            unlockedNow = progress.unlockedTiers.first { !open.contains($0) }
            if !finishJingleFired { jingle(place <= 2 || !awards.trophies.isEmpty ? .win : .lose, 0) }          // (1st / 2nd / 3rd already had theirs at the line)
            if awards.completesSet { onSetComplete() }
        }
        announceRaceResult()
        if awards.showsRibbonRow { A11yEvents.say("New ribbon!", .normal) }
        for t in awards.trophies { A11yEvents.say("Trophy! \(t.title)", .normal) }
        cueSerial += 1
        refreshUI()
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
                swapLog.append((wipe, fadeDest))
                cameraBlend = fadeDest == .track ? 1 : 0
                onSwap(fadeDest)
            }
            if holdT >= Self.fadeHold { fadeStage = .in }
        case .in:
            wipe = max(0, wipe - dt / Self.fadeIn)
            if wipe <= 0 {
                if fadeDest == .track { phase = .racing; introT = 0 }
                else { finishTrip() }
            }
        }
    }

    private func finishTrip() {
        let won = !forfeited && (sim?.playerWon ?? false)
        let id = playerID
        phase = .off; leaving = false; jingleCancel()
        sim = nil
        onReturned(id, won)
    }

    /// Hard stop (tests, the app leaving): everything back to the room at once.
    func abort() {
        guard phase != .off else { return }
        if cameraBlend > 0 || swapped && fadeDest == .track { onSwap(.room) }
        tutorialPending = false; cameraBlend = 0; wipe = 0; phase = .off; sim = nil; leaving = false; winHoldT = nil; jingleCancel()
    }
}

/// The three race sound cues (AudioHub maps them to existing effects for now; dedicated sounds are added later under the same names).
enum RaceCue: Equatable { case countdownBeep, go, finish }

/// The first-place sounds at the line (owner 12-09: "the music and another sound effect play at the same time ... play the winning sound effect first then the music").
/// The finish effect (`race_finish_N`) plays alone; the win song (`results_win_2`) starts when it is over, plus a small gap.
nonisolated enum RaceWinAudio {
    /// The longest `race_finish_N` take (race_finish_1 = 2.019 s, race_finish_2 = 1.856 s; the whole file, tail included: a test checks it against the bundle).
    static let finishEffectLength: TimeInterval = 2.02
    static let gap: TimeInterval = 0.15
    /// Seconds from the line (where the effect starts) to the win song's start.
    static var jingleDelay: TimeInterval {
        if DevArgs.enabled, UserDefaults.standard.bool(forKey: "RaceWinNoDelay") { return 0 }          // (capture aid, developer arguments only: the old timing, for a before / after take)
        return finishEffectLength + gap
    }
}

/// What the race view draws (republished only when it changes).
struct RaceUI: Equatable {
    var phase: RacePhase?
    var countdown = 0
    var go = false
    var live = false
    var stalled = false
    var stumbling = false
    var tripped = false
    /// The player is in a bend (the "ease off" hint).
    var inTurn = false
    var course: CourseTier = .puddle
    /// The course has hurdles (the Jump button shows), and the next bar is close ahead (the "Jump!" hint).
    var hasHurdles = false
    var hurdleAhead = false
    /// The race runs with the pull control (no foot buttons).
    var pull = false
    /// Pull control: the player's green zone this race, the weakest accepted pull and the end of the scale (RacePullTuning).
    var zoneLo: Float = 0.7
    var zoneHi: Float = 0.92
    var pullMin: Float = 0.15
    var pullMax: Float = 1.1
    /// Pull control: the player's hops / trips so far (counters the pops watch), the grade of his last hop, his perfect streak.
    var hopSerial = 0
    var hopGrade: RaceHopGrade?
    var streak = 0
    var bonkSerial = 0
    var placings: [RacePlacing] = []
    var earned = 0
    var pointsEarned = 0
    var pointsAfter = 0
    var playerName = ""
    var playerPlace: Int?
}
