//
//  GameCare+Show.swift
//  The Jelly Show: the glue between the show (Show/ShowFlow.swift, ShowSim.swift) and the Jelbies of the room.
//
//  "Start show" sends the picked Jelbie to the stage. The other Jelbies' bodies are BORROWED as rival bodies (a colour tint on the same body, like the
//  race), standing either side of him; a rival with no body to borrow is a silhouette card on the screen. Bodies swap worlds only under the white fade.
//  On stage nobody roams: autonomy is off and room life is paused; tricks run as commanded idles (the voice tricks' moves), the dance as a looping
//  commanded idle, the celebration as the jump for joy. The stage keeps the room's floor, so the feet stand where they always do.
//

import Foundation
import QuartzCore
import UIKit
import simd

/// What GameCare keeps while a show trip is on: the room's Jelbies as the stage last gave them, who stands where, and the way home.
@MainActor
final class ShowBook {
    var actors: [JellyActor] = []
    /// Actor ids on the stage: the player's first, then the rival bodies (rival index k -> performers[k + 1]).
    var performers: [Int] = []
    /// First place came in: the player's body starts the win celebration as soon as the stage is set for the results (`tickShow`).
    var winPending = false
    /// Actor ids that wait off stage.
    var parked: [Int] = []
    var homes: [Int: SIMD2<Float>] = [:]
    var autonomy: [Int: Bool] = [:]
    var arena: [Int: Float] = [:]
    /// Rival body colours while they perform, by actor id.
    var palettes: [Int: Palette] = [:]
    /// The Dance round's step plan and its clock state (the player's body; Show/ShowDanceSteps.swift). nil = no dance round.
    var danceRun: ShowDanceRun?
    /// Seconds since the player's trick was asked for (the flop's wobble lands a beat later).
    var flopT: Float?
    /// Bodies that have turned to the crowd.
    var turned: Set<Int> = []
    /// The Look round's bow (the existing polite bow, eyes lowered: he looks his outfit over) has been asked for this show.
    var lookBowed = false
    /// Borrowed rival bodies (the park's visitor bodies, ids after the roster's) for the rivals the roster has no spare Jelbie for; gone when the trip is over.
    var extra: [JellyActor] = []
    var extraSpecs: [ParkVisitor] = []
    /// Rival index -> the actor id that plays her on the stage (always a borrowed visitor body; the player's other Jelmiko stay off stage). A rival without an entry is a silhouette card.
    var rivalBody: [Int: Int] = [:]
    /// What each borrowed rival body wears on the stage, by actor id (show-rivals-dress-r1; the shoes read it too).
    var rivalOutfits: [Int: [WearSlot: WearLook]] = [:]
    /// Seconds since a rival's flop began, by actor id (the wobble lands a beat later).
    var flops: [Int: Float] = [:]
    /// Where each walking body was sent (the player's Jelbie and the rivals), to know when it has arrived.
    var goals: [Int: SIMD2<Float>] = [:]
    /// The Trick round's stage is set (rivals at their rest spots).
    var trickSet = false
    /// Seconds until the entrants set off from the wing (they stand a moment after being placed there, so the feet are settled when the walk starts).
    var enterDelay: Float?
    /// show-line-r2: the late entrant's own set-off (`ShowStage.lateEntrantDelay` after the other two).
    var enterLate: Float?
    /// The spotlight (Show/ShowSpotlight.swift): which body is lit and how strongly.
    var spot = ShowSpotlightState()
    /// Walks to the middle that wait for the middle to be clear: (actor id, goal, seconds waited). A walker's goal is resolved round the bodies standing near it (the floor rules keep bodies apart),
    /// so a goal asked while the last performer is still leaving the middle lands beside it, and the next performer then did her whole turn off-centre (spotlight round).
    var pendingWalks: [(id: Int, to: SIMD2<Float>, waited: Float)] = []
    /// When a walker who stopped short was last asked again (CACurrentMediaTime), by actor id.
    var retryAt: [Int: Double] = [:]
    /// move-crowd-r2: the show's own game clock (s) for `retryAt`: the retries used the WALL clock, so how often a stopped walker was asked again depended on the machine's speed (a headless run faster than real time
    /// asked rarely: ShowLineTests' 21 s return; a loaded one often), and the real app on a slow frame waited longer.
    var gameClock: Double = 0
    /// Bodies that are on their way to the middle (a turn's walk), with the seconds walked so far and the allowance: the walk's length at the stage pace + 1.5 s.
    var heading: [Int: (age: Float, limit: Float)] = [:]
    /// Second legs of walks through the gate: actor id -> where he goes on to.
    var via: [Int: (at: SIMD2<Float>, final: SIMD2<Float>)] = [:]
    /// The line keeper (GameCare+ShowLine.swift): each body's leg and allowance, how long two bodies have touched, and how many bodies it has had to carry to their seats.
    var keep: [Int: ShowSeatKeep] = [:]
    var touchT: [Int: Float] = [:]
    var placements = 0
    /// show-stayhome-r1: the stage is up and the housemates are away from the room: hidden, not stepped, not ticked, exactly as they were (`showStaysHome`).
    var roomAway = false
    /// Show asked while the contestant is asleep: the trip starts once he is upright (only he is woken and waited for).
    var wait: (id: Int, rank: ShowRank?, seed: UInt64?, age: Float)?
    /// show-wardrobe-r1: the contestant is on his way to the stage (or on it): the Studio closing must not give the everyday outfit back yet; the way home does.
    var wardrobeHeld = false
    nonisolated deinit {}
}

extension GameCare {
    func wireShow() {
        show.wallet = bath.wallet
        show.onSwap = { [weak self] dest in self?.showSwap(dest) }
        show.onReturned = { [weak self] id, won, again in self?.showWelcomeHome(id, won: won, again: again) }
        show.onPerform = { [weak self] t, ok in self?.showPerform(t, success: ok) }
        show.onDance = { [weak self] d, on in self?.showDance(d, on: on) }
        show.onHit = { [weak self] g in self?.showHit(g) }
        show.onTap = { [weak self] foot in self?.showDanceTap(foot) }
        show.onResults = { [weak self] place in guard let self else { return }; self.bondEarn(.show, character: self.show.character, win: place == 1, story: ["tier": self.show.rank.title, "place": String(place)]); self.showCelebrate(place: place) }          // (+ the relationship)
        show.onCup = { [weak self] c, rank, place in self?.race.trophies.recordShowCup(character: c, rank: rank, place: place) }
        show.onBurst = { [weak self] in self?.showBurst() }
        show.onRival = { [weak self] cue in self?.showRivalCue(cue) }
        show.curtainEnabled = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil          // (the stage curtain between the dance and the Trick round; the unit tests keep the direct switch)
        show.curtainReduceMotion = { UIAccessibility.isReduceMotionEnabled }
        show.onCurtainOpen = {          // (light applause, once, as the curtain opens: low level, the mute / sound settings apply)
            let hub = AudioHub.shared, before = hub._playLog
            hub.play(.applause, volume: hub.settings.musicOn ? 0.6 : 1)
            #if targetEnvironment(simulator)
            if DevArgs.enabled { print("[applause] curtain open: played=\(hub._playLog.last == SFX.applause.rawValue && hub._playLog != before) musicOn=\(hub.settings.musicOn) volume=\(hub.settings.musicOn ? 0.6 : 1) x gain 0.3") }
            #endif
        }
        show.rivalReady = { [weak self] who, centre in self?.showArrived(who, atCentre: centre) ?? true }
        show.rivalGiveUp = { [weak self] who in self?.showWalkExpired(who) ?? false }
        show.lineFormed = { [weak self] in self?.showLineFormed() ?? true }
        let d = UserDefaults.standard
        #if DEBUG || JELBIES_DEV_ARGS || targetEnvironment(simulator)
        ShowSoakProbe.shared.configure(show: show)          // (show-soak-r1: dev arguments only)
        #endif
        if ShowCaptureArgs.auto(defaults: d) { show.auto = true }
        if DevArgs.enabled, d.object(forKey: "ShowHomeAfter") != nil { show.autoHomeAfter = Float(d.double(forKey: "ShowHomeAfter")) }
        // capture aid: -ShowRank puddle|pond|lagoon|ocean opens every rank up to it and picks it (dev arguments only: it writes Show progress)
        if let t = ShowCaptureArgs.rank(defaults: d) {
            for b in ShowRank.allCases where b.index < t.index { show.progress.record(rank: b, place: 1, theme: .bunnyPicnic, character: 0, burst: false, perfectDance: false, hatTrick: false) }
            show.progress.chosen = t
        }
    }

    /// Why a show cannot start for this Jelbie right now, in words for the lobby (nil = it can).
    func showBlocker(jelly id: Int) -> String? {
        guard jelly(id) != nil else { return "No such Jelmiko." }
        if show.active { return "A show is already on." }
        if showBook.wait != nil { return "Waking \(jelly(id)?.name ?? "your Jelmiko") up." }
        if race.active || raceWait != nil { return "\(jelly(id)?.name ?? "Your Jelmiko") is at Jelly Race." }
        if volley.active || volleyWork.wait != nil { return "\(jelly(id)?.name ?? "Your Jelmiko") is at the beach." }
        if trayOut || meal != nil || wanted != nil { return "A meal is out. Let \(jelly(id)?.name ?? "Your Jelmiko") finish first." }
        if bath.active { return "The clean-up is going on." }
        if focus.isActive || focus.phase != .roaming { return "\(jelly(id)?.name ?? "Your Jelmiko") is being cuddled. Let go and try again." }
        if voice.mode.phase != .idle || voice.voiceGoing || voice.comingNow { return "\(jelly(id)?.name ?? "Your Jelmiko") is listening to you." }
        if !raceBook.actors.isEmpty, !(raceBook.actors.indices.contains(id) && raceBook.actors[id].brain != nil) { return "\(jelly(id)?.name ?? "Your Jelmiko") is not in the room." }
        return nil
    }
    func canShow(jelly id: Int) -> Bool { showBlocker(jelly: id) == nil }

    /// What the player's Jelbie brings to the stage: his condition in every stat, his shine and lint, the dance he knows best, his learned tricks.
    func showPlayerInput(jelly id: Int) -> ShowPlayerInput {
        guard let p = jelly(id) else { return ShowPlayerInput() }
        var input = ShowPlayerInput(name: p.name)
        for t in WearTag.allCases { input.condition[t] = p.stats.condition(t.condition) }
        input.glow = p.grime.sparkle; input.dirt = p.grime.dirt
        input.dance = p.stats.bestDance
        for t in ShowTrickInfo.stageTricks where store.knows(t, character: p.character) { input.tricks[t] = 1 }          // what he knows: defaults + bought for him / for everyone
        input.care = showCare(jelly: id)
        return input
    }
    /// How well cared for he is, 0...1: the mean of his three needs (hunger, thirst, attention) and how clean he is. Lowers the chance a trick slips.
    func showCare(jelly id: Int) -> Float {
        guard let p = jelly(id) else { return 0.5 }
        let n = NeedKind.allCases.map { p.needs.level($0) }
        let all = n + [1 - p.grime.dirt]
        return min(max(all.reduce(0, +) / Float(all.count), 0), 1)
    }
    /// The tags of what he wears, by slot (the Look round scores the rank's slots).
    func showOutfitTags(jelly id: Int) -> [WearSlot: [WearTag]] {
        var o: [WearSlot: [WearTag]] = [:]
        for (s, l) in store.outfit(id) { o[s] = l.tags }
        return o
    }
    /// The Ready check of the lobby: an estimate of each round out of 100 for this Jelbie at `rank` (the dance and ring taps assumed decent).
    func showEstimate(jelly id: Int, rank: ShowRank, theme: ShowTheme) -> ShowScores {
        let p = showPlayerInput(jelly: id)
        let items = rank.slotOrder.compactMap { showOutfitTags(jelly: id)[$0] }
        var s = ShowScores()
        s.look = ShowScoring.look(outfit: ShowScoring.outfitMatch(items: items, slots: rank.slots, theme: theme), main: p.stat(theme.main), friend: p.stat(theme.friend), glow: p.glow, dirt: p.dirt)
        s.dance = ShowScoring.dance(accuracy: 0.7)
        // the three best tricks on his menu, each worth its points less the chance it slips into the flop
        let menu = ShowTrickInfo.menu(learned: p.tricks.keys)
        let worth: [Float] = menu.map { t in
            let d = ShowTrickInfo.difficulty(t), miss = ShowScoring.missChance(difficulty: d, care: p.care)
            let tb = Float(theme.trickBonus(ShowTrickInfo.tags(t)))
            return (1 - miss) * Float(ShowScoring.basePoints(difficulty: d, repeated: false)) + miss * Float(ShowTuning.flopPoints) + tb
        }
        s.trick = min(100, worth.sorted(by: >).prefix(ShowScoring.turns).reduce(0, +))
        return s
    }

    /// The show seed: `-ShowSeed n`, else from the clock (the rivals come from the day, the player's rolls from this).
    nonisolated(unsafe) static var showSeedListNext = 0
    static var showSeed: UInt64 {
        let d = UserDefaults.standard
        if d.object(forKey: "ShowSeed") != nil { return UInt64(max(d.integer(forKey: "ShowSeed"), 0)) }
        #if DEBUG || JELBIES_DEV_ARGS || targetEnvironment(simulator)
        if DevArgs.enabled, let l = d.string(forKey: "ShowSeedList") {          // show-soak-r1: `-ShowSeedList 3,17,40` = each show of this launch takes the next seed (round and round)
            let seeds = l.split(separator: ",").compactMap { UInt64($0) }
            if !seeds.isEmpty { defer { showSeedListNext += 1 }; return seeds[showSeedListNext % seeds.count] }
        }
        #endif
        return UInt64(Date().timeIntervalSince1970 * 1000) & 0xFFFFFF
    }
    /// The show's calendar day (`-ShowDay yyyymmdd` for captures).
    static var showDay: Int {
        let d = UserDefaults.standard
        if d.object(forKey: "ShowDay") != nil { return d.integer(forKey: "ShowDay") }
        return DayClock.shared.dayKey
    }

    /// Takes Jelbie `id` to the stage for a show at `rank` (the chosen rank by default).
    func startShow(jelly id: Int, rank: ShowRank? = nil, seed: UInt64? = nil) {
        if let why = showBlocker(jelly: id) { GameMessageCenter.shared.refuse(why); return }          // (never silent: UI/GameMessageCenter.swift)
        store.rememberEveryday(id); showBook.wardrobeHeld = true          // show-wardrobe-r1: the everyday outfit is kept until he is home (the Studio has done it already; a capture start has not)
        // show-stayhome-r1: only the contestant is woken and waited for; a housemate who sleeps stays asleep (he is hidden and unstepped while the stage is up, and back exactly as he was)
        let sleepers = raceBook.actors.filter { $0.id == id }.compactMap { $0.brain }.filter { $0.isSleeping }
        if !sleepers.isEmpty {
            for b in sleepers { b.commandedGoodnight = false; b.sleepWake(groggy: false, fast: true); b.sleepLocked = true }
            showBook.wait = (id, rank, seed, 0)
            for a in raceBook.actors { a.brain?.bedtimeLocked = true }          // (nobody is put to bed while he is being woken)
            return
        }
        beginShow(jelly: id, rank: rank, seed: seed)
    }

    private func beginShow(jelly id: Int, rank: ShowRank?, seed: UInt64?) {
        guard let prof = jelly(id) else { return }
        let r = rank.flatMap { show.progress.unlocked($0) ? $0 : nil } ?? show.progress.chosen
        select.cancel()
        cutWelcomeHome()
        queued.removeAll(); callRunning = false
        voice.cancel()
        if outingGate([id], cheer: false, again: { [weak self] in self?.beginShow(jelly: id, rank: rank, seed: seed) }) { return }          // he runs out of the room first
        let bodies = 1          // the stage has ONE roster body (the contestant); every rival is a borrowed visitor body, every other home Jelmiko waits off stage (showSwap)
        show.begin(playerID: id, name: prof.name, character: prof.character, input: showPlayerInput(jelly: id), rank: r, dayKey: Self.showDay, bodies: bodies, seed: seed ?? Self.showSeed)
        show.setOutfit(showOutfitTags(jelly: id))
    }
    /// The lobby's rank picker.
    @discardableResult
    func chooseShowRank(_ r: ShowRank) -> Bool {
        guard show.progress.unlocked(r) else { return false }
        show.progress.chosen = r
        return true
    }

    /// The body colour a Jelbie wears on the stage (nil = his own).
    func showPalette(for id: Int) -> Palette? { showBook.palettes[id] }
    /// The rival index of a stage body (nil = the player or nobody).
    func showRival(ofActor id: Int) -> Int? { showBook.performers.firstIndex(of: id).flatMap { $0 > 0 ? $0 - 1 : nil } }
    /// Rival indices that have a body on the stage (the rest are silhouette cards).
    var showRivalsWithBodies: Set<Int> { Set(showBook.rivalBody.keys) }
    /// How the camera frames the stage this frame (nil = not on stage).
    var showFrame: ShowFrame? { show.onStage ? show.frame : nil }
    /// A stage body: the player's or a rival's (the wardrobe hides on the rivals and the parked).
    func showHidesWear(_ id: Int) -> Bool { show.onStage && (id != show.playerID) }          // (on the stage only: a housemate keeps his wear through the fade out / in; he is hidden while away anyway)
    /// The Trick round shows the rivals' bodies only while the camera is on the wide shot: not while the player picks (the camera holds the contestant alone, big).
    var showRivalsVisible: Bool {
        show.round == .trick || (show.round == .results && show.trickStage != .pick)          // (they wait on the back marks behind the performer all through the round, in the same frame as his pick; the last turn's entrants play on after the sim has its results)
    }
    /// The actor id of the borrowed body that plays rival `i` on the stage (nil: she has none; the scoreboard strip draws her head picture on it).
    func showRivalBody(_ i: Int) -> Int? { showBook.rivalBody[i] }
    /// Only the contestant is ever drawn, plus the borrowed rival bodies while the wide Trick shot is on. The other Jelmiko at home wait off stage the whole Show.
    func showHides(_ id: Int) -> Bool {
        guard show.onStage, id != show.playerID else { return false }
        if showBook.extra.contains(where: { $0.id == id }) { return !showRivalsVisible }
        return true          // (a home Jelmiko that is not the contestant: parked, never drawn)
    }
    /// Is this roster body one of the home Jelmiko waiting off stage (for the light's box and the tests)?
    func showParked(_ id: Int) -> Bool { show.onStage && showBook.parked.contains(id) }
    /// show-stayhome-r1: while the stage is up every housemate who is not the contestant is away from the room: not drawn, not stepped, not ticked, so a sleeper sleeps on and a script waits.
    func showStaysHome(_ id: Int) -> Bool { showBook.roomAway && id < jellies.count && id != show.playerID }
    /// A housemate who stays home during any trip (race, show, beach): frozen exactly as he was (the stage skips his brain tick and his step).
    func tripFrozen(_ id: Int) -> Bool { raceHides(id) || showStaysHome(id) || volleyHides(id) }

    // MARK: world swaps (under the white)

    private func showSwap(_ dest: ShowFlow.Dest) {
        let book = showBook
        switch dest {
        case .stage:
            #if targetEnvironment(simulator)
            tripArriveStart("show")
            #endif
            let player = show.playerID
            book.performers = book.actors.indices.contains(player) ? [player] : []          // the one roster body on the stage: the contestant
            book.parked = book.actors.indices.filter { !book.performers.contains($0) }          // every other home Jelmiko stays home: hidden, not stepped, not ticked, never moved (show-stayhome-r1)
            book.roomAway = true
            book.palettes = [:]; book.homes = [:]; book.autonomy = [:]; book.arena = [:]; book.danceRun = nil; book.flopT = nil; book.turned = []; book.lookBowed = false
            book.flops = [:]; book.goals = [:]; book.rivalBody = [:]; book.trickSet = false; book.winPending = false; book.enterDelay = nil; book.enterLate = nil
            book.heading = [:]; book.via = [:]; book.pendingWalks = []; book.keep = [:]; book.touchT = [:]; book.retryAt = [:]          // (show-perfect-r1: a forfeited Show's walks never carry into the next one)
            let spots = ShowStage.spots(bodies: book.performers.count)
            for (k, aid) in book.performers.enumerated() where book.actors.indices.contains(aid) {
                let a = book.actors[aid]
                guard let brain = a.brain else { continue }
                book.homes[aid] = a.floor; book.autonomy[aid] = brain.autonomy; book.arena[aid] = a.sim.arenaRadius
                brain.abortAll(a.sim, a.skinner)
                brain.commandedIdle = nil; brain.commandedFlip = false; brain.commandedDecor = nil
                a.sim.arenaRadius = .infinity
                let onStage = k < book.performers.count
                a.sim.teleport(toXZ: spots[k])
                brain.currentPose(a.sim)
                a.skinner.jelly.reset()
                brain.autonomy = false
                brain.idleBlocked = true
                brain.restTimer = 0.4
                if onStage, k > 0, let s = show.sim, k - 1 < s.rivals.count { book.palettes[aid] = ShowRivalSource.palette(for: s.rivals[k - 1]) }
            }
            showSpawnExtras()
        case .room:
            showWardrobeHome()          // show-wardrobe-r1: under the white, the everyday outfit is back on before the room shows
            let c = VoiceCoordinator.comeSpot
            var taken: [SIMD2<Float>] = [c]
            book.roomAway = false
            let atHome = book.parked.filter { book.actors.indices.contains($0) }.map { book.actors[$0].floor }          // (housemates who never left: the contestant must not land on one)
            for aid in book.performers where book.actors.indices.contains(aid) {
                let a = book.actors[aid]
                guard let brain = a.brain else { continue }
                brain.abortAll(a.sim, a.skinner)
                brain.commandedIdle = nil
                let wall = book.arena[aid] ?? a.sim.arenaRadius
                if wall.isFinite, GameCamera.roamFloor != nil { a.sim.arenaCenter = GameCamera.arenaCenter; a.sim.arenaRadius = GameCamera.arenaRadius } else { a.sim.arenaRadius = wall }          // (the room's wall as it is NOW: the floor may have been rebuilt while his wall was lifted (a rotation, the rivals' first floor); the saved radius alone left the old wall under the new floor)
                var spot = aid == show.playerID ? c : (book.homes[aid] ?? Self.greetSpot(aid))
                if aid == show.playerID, atHome.contains(where: { simd_distance($0, spot) < 0.75 }) {
                    spot = [SIMD2<Float>(-1.6, 0.4), SIMD2(1.6, 0.4), SIMD2(0, -1.0), SIMD2(-1.8, -1.2)].first { s in !atHome.contains { simd_distance($0, s) < 1.2 } } ?? spot
                }
                if aid != show.playerID, taken.contains(where: { simd_distance($0, spot) < 1.5 }) {
                    spot = [SIMD2<Float>(-1.6, 0.4), SIMD2(1.6, 0.4), SIMD2(0, -1.0), SIMD2(-1.8, -1.2)].first { s in !taken.contains { simd_distance($0, s) < 1.5 } } ?? spot
                }
                spot = brain.fixed(spot)
                taken.append(spot)
                a.sim.teleport(toXZ: spot)
                brain.currentPose(a.sim)
                a.skinner.jelly.reset()
                brain.autonomy = book.autonomy[aid] ?? true
                brain.idleBlocked = false
                brain.restTimer = 2
            }
            book.performers = []; book.parked = []; book.palettes = [:]; book.danceRun = nil
            showRemoveExtras()
            book.flops = [:]; book.goals = [:]; book.rivalBody = [:]; book.trickSet = false; book.enterDelay = nil; book.enterLate = nil
            book.heading = [:]; book.via = [:]; book.pendingWalks = []; book.keep = [:]; book.touchT = [:]; book.turned = []; book.lookBowed = false; book.flopT = nil
        }
    }

    // MARK: the rivals' bodies (borrowed like the race's temporary rivals)

    /// Every rival gets a body for the Trick round: the player's spare Jelbies first (tinted, as in the dance), then the park's visitor bodies for the rest, named and
    /// tinted from the rival and given the species signature of her colour (the race's path, GameCare+Race.swift). They wait far off stage and are hidden until the Trick round.
    private func showSpawnExtras() {
        let book = showBook
        guard let s = show.sim, !book.actors.isEmpty else { return }
        let spare = max(book.performers.count - 1, 0)
        for k in 0..<min(spare, s.rivals.count) { book.rivalBody[k] = book.performers[k + 1] }
        let missing = s.rivals.count - spare
        guard missing > 0, book.extra.isEmpty, let spawn = parkBook.spawn else { return }
        let specs: [ParkVisitor] = (spare..<s.rivals.count).map { i in
            ParkVisitor(id: 9100 + i, name: s.rivals[i].name, colour: .cream, signature: LocalRivalSource.signature(forTint: s.rivals[i].tint), wear: nil, style: .balanced, blurb: "", greeting: "")
        }
        if guestBook.actor != nil { guestRemove() }          // (the guest's body is normally gone already: a trip puts it away first)
        let bodies = spawn(specs, specs.indices.map { SIMD2<Float>(40 + Float($0) * 3, 0) })
        guard bodies.count == specs.count, bodies.enumerated().allSatisfy({ $0.element.id == book.actors.count + $0.offset }) else { parkBook.clear?(); return }
        book.extra = bodies; book.extraSpecs = specs
        for (j, a) in bodies.enumerated() {
            a.sim.arenaRadius = .infinity
            a.sim.teleport(toXZ: Self.showFarSpot(j))
            a.brain?.currentPose(a.sim)
            a.brain?.autonomy = false; a.brain?.idleBlocked = true
            book.rivalBody[spare + j] = a.id
            book.palettes[a.id] = ShowRivalSource.palette(for: s.rivals[spare + j])
            book.rivalOutfits[a.id] = s.rivals[spare + j].outfit
        }
    }
    /// The borrowed bodies go (the swap home, under the white): looks put away, bodies hidden, nothing left behind.
    private func showRemoveExtras() {
        let book = showBook
        guard !book.extra.isEmpty else { return }
        for a in book.extra { a.brain?.abortAll(a.sim, a.skinner); visitorPutAway(a) }
        parkBook.clear?()
        let ids = Set(book.extra.map(\.id))
        book.palettes = book.palettes.filter { !ids.contains($0.key) }
        book.flops = book.flops.filter { !ids.contains($0.key) }
        book.goals = book.goals.filter { !ids.contains($0.key) }
        book.rivalOutfits = [:]
        book.extra = []; book.extraSpecs = []
    }
    static func showFarSpot(_ j: Int) -> SIMD2<Float> { SIMD2(40 + Float(j) * 3, 2) }
    /// The stage body of an actor id: the roster's, then the borrowed ones.
    private func showBody(_ aid: Int) -> JellyActor? {
        let book = showBook
        if book.actors.indices.contains(aid) { return book.actors[aid] }
        return book.extra.first { $0.id == aid }
    }
    private func rivalActor(_ i: Int) -> JellyActor? { showBook.rivalBody[i].flatMap { showBody($0) } }

    /// Puts a body at `p` at once (the walk's end, Skip, the Trick round's set), facing the crowd.
    private func showSnap(_ a: JellyActor, to p: SIMD2<Float>) {
        guard let b = a.brain else { return }
        b.abortAll(a.sim, a.skinner)
        b.pending = nil; b.interruptScript = false          // (show-skip-r1: `abortAll` leaves a walk that was asked but not yet started: it started after the snap and walked him off the spot. A snap cancels every walk of the body)
        b.commandedIdle = nil; b.commandedFlip = false
        showBook.keep[a.id] = nil
        a.sim.teleport(toXZ: p)
        b.currentPose(a.sim)
        a.skinner.jelly.reset()
        b.restTimer = 0.4
        if abs(b.yaw) > 0.25 { b.startTurn(to: 0, sim: a.sim) }
    }
    /// A walk to `p` (stepping, then a turn to the crowd): the goal is remembered to know when he is there.
    private func showWalk(_ a: JellyActor, to p: SIMD2<Float>) {
        guard let b = a.brain else { return }
        b.abortAll(a.sim, a.skinner)
        b.commandedIdle = nil; b.commandedFlip = false
        showBook.flops[a.id] = nil
        showBook.goals[a.id] = b.fixed(p)
        #if targetEnvironment(simulator)
        if DevArgs.enabled { let c = a.sim.centroid(); print(String(format: "[showturn] walk actor %d from (%.2f, %.2f) to (%.2f, %.2f) goal (%.2f, %.2f) t=%.3f", a.id, c.x, c.z, p.x, p.y, showBook.goals[a.id]!.x, showBook.goals[a.id]!.y, CACurrentMediaTime())) }
        #endif
        b.requestNow(.come(to: p + Self.settleOffset))          // (show-line-r1: a walker's body settles 0.15 further back (z) than the point it is sent to, measured at every seat: the walk is sent that much forward so the body RESTS on the seat)
    }
    static var settleOffset: SIMD2<Float> { ProcessInfo.processInfo.environment["SHOW_SETTLE_OFF"] == "1" ? .zero : SIMD2<Float>(0, 0.15) }          // (env switch for the proof only)
    /// On its side the near seat (-1.65, 0) stands 1.3 from the straight line between the gate and the left back seat: that walk bends through this point (0.3, -0.3) so it never brushes the one who sits there.
    /// move-crowd-r2: every back seat has one (the walk from the middle to the back-right seat (0.90, -1.40) passed the right near seat at 1.16 and stood held until the keeper carried it, 4 carries in 4 shows):
    /// a point on the middle line just behind the gate, 1.42+ from every seat in both orientations, so both legs (gate or middle -> point -> seat) keep the gap. Switch: env SHOWSEATWAY=0 / `-ShowSeatWay 0` = the old rule.
    private func seatWaypoint(_ seat: SIMD2<Float>) -> SIMD2<Float>? {
        GameCamera.aspect > 1 && seat.x < -0.5 && seat.y < Self.backRow ? SIMD2(0.3, -0.3) : nil
    }
    /// move-crowd-r2: the bodies on the stage now (performers + the borrowed rival bodies) but `id`, by their drawn centre.
    private func showOthers(except id: Int) -> [SIMD2<Float>] {
        let book = showBook
        let bodies = book.performers.compactMap { book.actors.indices.contains($0) ? book.actors[$0] : nil } + book.extra
        return bodies.filter { $0.id != id }.map { let c = $0.sim.centroid(); return SIMD2(c.x, c.z) }
    }
    /// show-line-r1 pass 4: the waypoint 1.3 straight in front of a seat of the row (|x| > 0.5) for a walk from it to the middle, or from the front back into it: the walker never slides across a neighbour's body on the screen.
    private func showRowStepOut(_ here: SIMD2<Float>, _ p: SIMD2<Float>) -> SIMD2<Float>? {
        guard GameCamera.aspect <= 1 else { return nil }
        let rowY = ShowStage.lineSeat(0, sideways: false).y, fwd: Float = 1.3
        if simd_distance(p, ShowStage.playerSpot) < 0.01, abs(here.y - rowY) < 0.5, abs(here.x) > 0.5 { return SIMD2(here.x, rowY + fwd) }
        if abs(p.y - rowY) < 0.3, abs(p.x) > 0.5, here.y > rowY + 1.0 { return SIMD2(p.x, rowY + fwd) }
        return nil
    }
    /// The straight walk a -> b passes every other body by `showLegGap` (a body standing on b itself does not count: it is a seat the keeper empties).
    private func showLegClear(_ a: SIMD2<Float>, _ b: SIMD2<Float>, _ others: [SIMD2<Float>]) -> Bool {
        let ab = b - a, l2 = max(simd_dot(ab, ab), 1e-6)
        for o in others {
            if simd_distance(o, b) < 0.5 { continue }
            let t = min(max(simd_dot(o - a, ab) / l2, 0), 1)
            if simd_distance(o, a + ab * t) < Self.showLegGap, simd_distance(o, a) > Self.showLegGap - 0.05 { return false }          // (a body already beside the start only has to be left)
        }
        return true
    }
    private static let showLegGap: Float = 1.5          // (round 3: 1.45 found no corner between the near seats 2.9 apart: the passage is 1.45 from each)
    /// One corner point (a coarse grid over the stage's middle) for a walk whose straight line passes a body closer than the gap: the shortest pair of clear legs. nil = the line is clear or no corner helps.
    private func showCorner(_ id: Int, from here: SIMD2<Float>, to p: SIMD2<Float>) -> SIMD2<Float>? {
        let others = showOthers(except: id)
        if showLegClear(here, p, others) { return nil }
        var best: (SIMD2<Float>, Float)?
        for ix in -7...7 { for iz in -5...10 {
            let w = SIMD2<Float>(Float(ix) * 0.2, Float(iz) * 0.2)
            guard simd_distance(w, here) > 0.5, simd_distance(w, p) > 0.5, !others.contains(where: { simd_distance($0, w) < Self.showLegGap }) else { continue }
            guard showLegClear(here, w, others), showLegClear(w, p, others) else { continue }
            let len = simd_distance(here, w) + simd_distance(w, p)
            if best == nil || len < best!.1 { best = (w, len) }
        } }
        return best?.0
    }
    nonisolated(unsafe) static var showGameClockOn: Bool = {
        if let e = ProcessInfo.processInfo.environment["SHOWGAMECLOCK"] { return e != "0" }
        if DevArgs.enabled, UserDefaults.standard.object(forKey: "ShowGameClock") != nil { return UserDefaults.standard.integer(forKey: "ShowGameClock") != 0 }
        return true
    }()
    nonisolated(unsafe) static var seatWayOn: Bool = {
        if let e = ProcessInfo.processInfo.environment["SHOWSEATWAY"] { return e != "0" }
        if DevArgs.enabled, UserDefaults.standard.object(forKey: "ShowSeatWay") != nil { return UserDefaults.standard.integer(forKey: "ShowSeatWay") != 0 }
        return true
    }()
    /// A walk between a seat and the middle (or between two seats): back seats are left and reached through the gate, so a walk never goes through a body that sits out. `via` holds where he goes on to.
    func showRoute(_ a: JellyActor, to p: SIMD2<Float>) {
        let book = showBook
        let c = a.sim.centroid(), here = SIMD2(c.x, c.z)
        let backHere = here.y < Self.backRow, backThere = p.y < Self.backRow, oneBack = backHere != backThere
        var length = simd_distance(here, p)
        if Self.seatWayOn, let w = showRowStepOut(here, p) {          // (show-line-r1 pass 4: out of / into an end seat the body steps straight toward the camera first, then goes across)
            book.via[a.id] = (w, p)
            length = simd_distance(here, w) + simd_distance(w, p)
            if simd_distance(p, ShowStage.playerSpot) < 0.01 { if book.heading[a.id] == nil { book.heading[a.id] = (0, length / Self.stagePace + 1.5) } } else { book.heading[a.id] = nil }
            showWalk(a, to: w)
            return
        }
        if Self.seatWayOn, let w = showCorner(a.id, from: here, to: p) {          // (move-crowd-r2: a walk whose straight line passes a body goes round it through one clear corner)
            book.via[a.id] = (w, p)
            length = simd_distance(here, w) + simd_distance(w, p)
            if simd_distance(p, ShowStage.playerSpot) < 0.01 { if book.heading[a.id] == nil { book.heading[a.id] = (0, length / Self.stagePace + 1.5) } } else { book.heading[a.id] = nil }
            showWalk(a, to: w)
            return
        }
        if oneBack && simd_distance(here, ShowStage.gate) > 0.5 && simd_distance(p, ShowStage.gate) > 0.5 {
            let first = backHere ? (seatWaypoint(here) ?? ShowStage.gate) : ShowStage.gate
            book.via[a.id] = (first, p)
            length = simd_distance(here, first) + simd_distance(first, ShowStage.gate) + simd_distance(ShowStage.gate, p)
            if simd_distance(p, ShowStage.playerSpot) < 0.01, book.heading[a.id] == nil { book.heading[a.id] = (0, length / Self.stagePace + 1.5) }
            showWalk(a, to: first)
            return
        }
        book.via[a.id] = nil
        if simd_distance(p, ShowStage.playerSpot) < 0.01 {          // a walk to the middle: its own allowance, counted from the first ask (a repeated ask keeps it)
            if book.heading[a.id] == nil { book.heading[a.id] = (0, length / Self.stagePace + 1.5) }
        } else { book.heading[a.id] = nil }
        showWalk(a, to: p)
    }
    /// The next leg of a walk through the gate: once he has stopped where the last leg ended he goes on (to the middle only when it is clear).
    private func tickVia() {
        let book = showBook
        for (id, leg) in book.via {
            let at = leg.at, final = leg.final
            guard let a = showBody(id), let b = a.brain else { book.via[id] = nil; continue }
            let c = a.sim.centroid()
            guard simd_distance(SIMD2(c.x, c.z), at) < 0.6 else {
                // show-perfect-r1: a walker that STOPPED short of the leg's end (held back by the one before her, or her steering gave up) waited here for good (she stood 1.1 from the middle and held the gate-side
                // walkers up): ask the leg again, at most every 0.6 s
                if b.pending == nil, !b.isWalkScript {
                    let now = Self.showGameClockOn ? book.gameClock : CACurrentMediaTime()
                    if now - (book.retryAt[id] ?? 0) > 0.6 { book.retryAt[id] = now; showWalk(a, to: at) }
                }
                continue
            }
            if b.pending != nil { continue }
            if case .walk = b.script { continue }
            var next = simd_distance(at, ShowStage.gate) < 0.6 ? (seatWaypoint(final) ?? final) : final
            if Self.seatWayOn, next == final, simd_distance(final, ShowStage.playerSpot) > 0.01, let w = showCorner(id, from: SIMD2(c.x, c.z), to: final) { next = w }          // (round 3: the gate -> back seat leg passed the near seat too: through the clear corner)
            if simd_distance(next, ShowStage.playerSpot) < 0.01, !middleClear(for: id) { continue }          // (the middle is still occupied: wait where he is)
            book.via[id] = next == final ? nil : (next, final)
            showWalk(a, to: next)
        }
    }
    /// Seconds of walking at the measured stage pace (~0.55 u/s: the turn to the camera and the wait behind the one before are in it).
    private static let stagePace: Float = 0.55
    private func showWalkExpired(_ who: Int?) -> Bool {
        guard let a = who.map({ rivalActor($0) }) ?? stageActor(0), let h = showBook.heading[a.id] else { return false }
        return h.age > h.limit
    }
    /// The stage's floor rule for a walk (instead of the room's visible floor, which clamped the wing marks onto the edge of the picture): the platform and the wings, nothing else.
    nonisolated static func showStageResolve(_ p: SIMD3<Float>) -> SIMD3<Float> { SIMD3(min(max(p.x, -9), 9), p.y, min(max(p.z, -2.4), 3.5)) }
    /// A walk to the middle starts once nobody else stands within `clearOf` of it (two body widths and a little: their skins never touch), and never before: no early start, no walking into anyone.
    private static let clearOf: Float = 3.0          // (show-line-r2: was 1.5. The waiting row's legs to the middle are rays out of it: two bodies on neighbouring rays, one leaving and one arriving, are 1.4+ apart only once the leaver is ~3 from the middle; every seat is 3.95+ from it, so a seated body never blocks)
    private func middleClear(for id: Int) -> Bool {
        let book = showBook
        let bodies = book.performers.compactMap { book.actors.indices.contains($0) ? book.actors[$0] : nil } + book.extra
        return !bodies.contains { b in
            guard b.id != id else { return false }
            let c = b.sim.centroid()
            return simd_distance(SIMD2(c.x, c.z), ShowStage.playerSpot) < Self.clearOf
        }
    }
    /// The back row stands behind this line; a body there starts for the middle by walking to the gate, which is free when nobody is within `clearOf` of it.
    private static let backRow: Float = -2.4          // (show-line-r2: the waiting row is ONE row at y -1.8 / -1.65, so no seat is a "back" seat: every walk to the middle is straight, no gate leg)
    private func spotClear(_ spot: SIMD2<Float>, radius: Float, for id: Int) -> Bool {
        let book = showBook
        let bodies = book.performers.compactMap { book.actors.indices.contains($0) ? book.actors[$0] : nil } + book.extra
        return !bodies.contains { b in
            guard b.id != id else { return false }
            if book.via[b.id] != nil, spot == ShowStage.gate { return true }          // (he is on his way through the gate: two bodies never meet there)
            let c = b.sim.centroid()
            return simd_distance(SIMD2(c.x, c.z), spot) < radius
        }
    }
    /// Free to set off: from the back row, the gate is free (nobody within 1.3 of it: the seats beside the middle are 1.45 off; the middle itself is waited for at the gate); from anywhere else, the middle is.
    private func setOffClear(_ a: JellyActor) -> Bool {
        let c = a.sim.centroid()
        return c.z < Self.backRow ? spotClear(ShowStage.gate, radius: 1.3, for: a.id) : middleClear(for: a.id)
    }
    private func showWalkWhenClear(_ a: JellyActor, to p: SIMD2<Float>) {
        let book = showBook
        if book.heading[a.id] != nil, simd_distance(p, ShowStage.playerSpot) < 0.01 { return }          // (already on her way: not restarted)
        book.pendingWalks.removeAll { $0.id == a.id }
        if setOffClear(a) { showRoute(a, to: p) } else {
            book.pendingWalks.append((a.id, p, 0))
            #if targetEnvironment(simulator)
            if DevArgs.enabled { let c = a.sim.centroid(); print(String(format: "[showturn] pending actor %d at (%.2f, %.2f) t=%.3f", a.id, c.x, c.z, CACurrentMediaTime())) }
            #endif
        }
    }
    private func tickPendingWalks(dt: Float) {
        let book = showBook
        guard show.trickStage == .rivals || show.trickEntering || (!book.via.isEmpty && book.trickSet) else { book.via = [:]; book.pendingWalks = []; return }          // (a body still on its way through the gate keeps its second leg when the rivals' part is over)          // (the rivals' part is over: no walk of it is left to go on)
        tickVia()
        guard !book.pendingWalks.isEmpty else { return }
        var rest: [(id: Int, to: SIMD2<Float>, waited: Float)] = []
        for w in book.pendingWalks {
            guard let a = showBody(w.id) else { continue }
            if setOffClear(a) {
                #if targetEnvironment(simulator)
                if DevArgs.enabled { print(String(format: "[showturn] waited %.2f s for the middle to clear (actor %d) t=%.3f", w.waited, w.id, CACurrentMediaTime())) }
                #endif
                showRoute(a, to: w.to)
            } else {
                rest.append((w.id, w.to, w.waited + dt))
                #if targetEnvironment(simulator)
                if DevArgs.enabled, Int(w.waited) != Int(w.waited + dt), Int(w.waited) % 3 == 2 {
                    let all = book.performers.compactMap { book.actors.indices.contains($0) ? book.actors[$0] : nil } + book.extra
                    print("[showturn] still waiting actor \(w.id) at \(a.sim.centroid()): " + all.map { "\($0.id)@\($0.sim.centroid().x),\($0.sim.centroid().z) via \(book.via[$0.id] != nil)" }.joined(separator: " "))
                }
                #endif
            }
        }
        book.pendingWalks = rest
    }
    /// The Trick round's stage: the rivals stand at their rest spots; after it they are back in the dance row (and the borrowed ones far off) for the results.
    private func showSetTrick(_ on: Bool) {
        let book = showBook
        book.trickSet = on
        guard let s = show.sim else { return }
        let row = ShowStage.spots(bodies: book.performers.count)
        for k in s.rivals.indices {
            guard let a = rivalActor(k) else { continue }
            if on { continue }          // (the entrants walk on from the wing: the flow's `.enter` cue places them)
            else if let idx = book.performers.firstIndex(of: a.id) { showSnap(a, to: row[idx]) }
            else if let j = book.extra.firstIndex(where: { $0.id == a.id }) { showSnap(a, to: Self.showFarSpot(j)) }
        }
        if let p = stageActor(0) { showSnap(p, to: on && show.curtainEnabled ? ShowStage.playerAside(sideways: GameCamera.aspect > 1) : ShowStage.playerSpot) }          // (show-line-r1 pass 3: behind the shut curtain he already stands in the row)
        if !on { book.goals = [:]; book.flops = [:]; book.enterDelay = nil; book.enterLate = nil; book.pendingWalks = []; book.heading = [:]; book.via = [:] }
    }
    /// The flow asks for the rivals' turn on the bodies.
    private func showRivalCue(_ cue: ShowFlow.RivalCue) {
        let book = showBook
        #if targetEnvironment(simulator)
        if DevArgs.enabled { print(String(format: "[showturn] %@ t=%.3f", "\(cue)", CACurrentMediaTime())) }          // (capture aid: the turn's clock, the same line in every build that is timed)
        #endif
        switch cue {
        case .playerAside(let aside):
            guard let a = stageActor(0) else { return }
            if aside { showRoute(a, to: ShowStage.playerAside(sideways: GameCamera.aspect > 1)) } else { showWalkWhenClear(a, to: ShowStage.playerSpot) }          // (the first entrant sets off once he is clear of the middle: set off together their paths cross)
        case .walkIn(let i):
            guard let a = rivalActor(i) else { return }
            showWalkWhenClear(a, to: ShowStage.playerSpot)
        case .perform(let i, let t, let ok):
            guard let a = rivalActor(i), a.brain != nil else { return }
            book.goals[a.id] = nil
            book.pendingWalks.removeAll { $0.id == a.id }; book.heading[a.id] = nil
            #if targetEnvironment(simulator)
            if DevArgs.enabled {          // (capture aid: she performs where she stands only when the turn's wait for her ran out; the light then goes to her)
                let here = a.sim.centroid(), away = simd_distance(SIMD2(here.x, here.z), ShowStage.playerSpot)
                if away > 0.8 { print(String(format: "[spotlight] cap: rival %d performs %.2f from the middle (the wait for her ran out)", i, away)) }
            }
            #endif
            showDoTrick(a, t, success: ok, others: a.id)
        case .walkOut(let i):
            guard let a = rivalActor(i) else { return }
            showRoute(a, to: ShowStage.rivalRest(i, sideways: GameCamera.aspect > 1))
        case .enter:
            guard let s = show.sim else { return }
            let side = GameCamera.aspect > 1          // (a phone on its side: the view is shifted, all three come from the left)
            // (show-line-r1 pass 2: the curtain is shut while they are placed: they are ALREADY in their row when it opens, no walk-on is seen. Without the curtain (tests) they still walk on from the wing.)
            if show.curtainEnabled { for k in s.rivals.indices { if let a = rivalActor(k) { showSnap(a, to: ShowStage.rivalRest(k, sideways: side)) } }; if let p = stageActor(0) { showSnap(p, to: ShowStage.playerAside(sideways: side)) }; book.enterDelay = nil; book.enterLate = nil; return }
            for k in s.rivals.indices { if let a = rivalActor(k) { showSnap(a, to: ShowStage.wingSpot(k, sideways: side, wide: PadLayout.isPad)) } }
            book.enterDelay = 0.25
            book.enterLate = nil
        case .formLine:          // (show-handover-r1) the backstop: a handover that has run past its ceiling puts every body that is not on its seat for this step ON it (a stall is impossible)
            let bodies = book.performers.compactMap { book.actors.indices.contains($0) ? book.actors[$0] : nil } + book.extra
            for a in bodies {
                guard let seat = showSeat(a.id) else { continue }
                let c = a.sim.centroid()
                if simd_distance(SIMD2(c.x, c.z), seat) >= Self.lineAt { showSnap(a, to: seat) }
                book.goals[a.id] = nil; book.heading[a.id] = nil; book.via[a.id] = nil; book.flops[a.id] = nil; book.keep[a.id] = nil
            }
            book.pendingWalks = []
            book.placements += 1
        case .snap:
            guard let s = show.sim else { return }
            book.enterDelay = nil; book.enterLate = nil
            for k in s.rivals.indices { if let a = rivalActor(k) { showSnap(a, to: ShowStage.rivalRest(k, sideways: GameCamera.aspect > 1)) } }
            if let p = stageActor(0) { showSnap(p, to: show.snapPlayerAside ? ShowStage.playerAside(sideways: GameCamera.aspect > 1) : ShowStage.playerSpot) }          // (show-skip-r1: Skip puts him where the next part needs him)
            book.goals = [:]; book.flops = [:]; book.pendingWalks = []; book.heading = [:]; book.via = [:]; book.retryAt = [:]
        }
    }
    /// Has the body got where it was sent (nil = the player's Jelbie; `atCentre` is only the flow's wording)? A body with no walk under way is there.
    private func showArrived(_ who: Int?, atCentre: Bool) -> Bool {
        let book = showBook
        let a = who.map { rivalActor($0) } ?? stageActor(0)
        if let a, book.pendingWalks.contains(where: { $0.id == a.id }) { return false }          // (still waiting for the middle to clear)
        guard let a, let b = a.brain else { return true }
        let c = a.sim.centroid()          // (the BODY's place, not the brain's: they differed by up to a metre while a walker was held back by the one before her)
        if atCentre {          // a turn at the middle: she must really be THERE (measured on the middle itself, whatever goal the floor rules gave the walk)
            if b.pending != nil { return false }
            if case .walk = b.script { return false }          // (still stepping; the turn to the camera after the walk is not waited for: it can take seconds)
            if simd_distance(SIMD2(c.x, c.z), ShowStage.playerSpot) < Self.arriveRadius { book.goals[a.id] = nil; book.heading[a.id] = nil; showArrivedLog(a, "middle", c); return true }
            let now = Self.showGameClockOn ? showBook.gameClock : CACurrentMediaTime()          // she stopped short (held back by the one leaving, or pushed off it): ask again, at most every 0.6 s
            if now - (book.retryAt[a.id] ?? 0) > 0.6 { book.retryAt[a.id] = now; showRoute(a, to: ShowStage.playerSpot) }
            return false
        }
        guard let g = book.goals[a.id] else { return true }
        if b.pending != nil { return false }
        if case .walk = b.script { return false }
        if simd_distance(SIMD2(c.x, c.z), g) < Self.arriveRadius { book.goals[a.id] = nil; showArrivedLog(a, "mark", c); return true }
        let now = Self.showGameClockOn ? showBook.gameClock : CACurrentMediaTime()
        if now - (book.retryAt[a.id] ?? 0) > 0.6 { book.retryAt[a.id] = now; if Self.seatWayOn, book.via[a.id] == nil { showRoute(a, to: g) } else { showWalk(a, to: g) } }          // (move-crowd-r2: the retry goes round a body too)
        return false
    }
    private static let arriveRadius: Float = 0.45
    private func showArrivedLog(_ a: JellyActor, _ via: String, _ c: SIMD3<Float>) {
        #if targetEnvironment(simulator)
        if DevArgs.enabled { print(String(format: "[showturn] arrived actor %d (%@) %.2f from the middle t=%.3f", a.id, via, simd_distance(SIMD2(c.x, c.z), ShowStage.playerSpot), CACurrentMediaTime())) }
        #endif
    }

    // MARK: the bodies' acts

    private func stageActor(_ k: Int) -> JellyActor? {
        let book = showBook
        guard book.performers.indices.contains(k), book.actors.indices.contains(book.performers[k]) else { return nil }
        return book.actors[book.performers[k]]
    }

    /// The player's Jelbie does the trick (the voice tricks' moves); a flop is the move cut short into a wobble.
    private func showPerform(_ t: VoiceTrick, success: Bool) {
        guard let a = stageActor(0) else { return }
        showDoTrick(a, t, success: success, others: a.id)
    }
    /// A body does `t` (the same moves for the player and the rivals). The others on the stage watch: a giggle at a flop, a happy face at a landing.
    private func showDoTrick(_ a: JellyActor, _ t: VoiceTrick, success: Bool, others skip: Int) {
        guard let b = a.brain else { return }
        let player = a.id == stageActor(0)?.id
        b.abortAll(a.sim, a.skinner)
        if t == .flip { b.commandedFlipFail = !success; b.commandedFlip = true }
        else if let k = VoiceCoordinator.idleKind(for: t) {
            if ShowTrickInfo.ownsFlop.contains(t) { b.idleState.trickFailNext = !success; b.commandedIdle = k }          // (a move with its own fail variant: no cut-short wobble on top of it)
            else if success { b.commandedIdle = k } else { b.commandedIdle = k; if player { showBook.flopT = 0 } else { showBook.flops[a.id] = 0 } }
        }
        b.commandedDizzyEnd = t == .dizzySpin && success          // (a spin that ends in the dizzy wobble; a flop is the usual cut-short wobble)
        if success { b.face(.excited, hold: 1.2) } else { b.face(.worried, hold: 1.4) }
        var watchers: [JellyActor] = showBook.performers.compactMap { showBody($0) }
        watchers += showBook.extra
        for r in watchers where r.id != skip {
            guard let rb = r.brain else { continue }
            rb.face(success ? .happy : .oh, hold: 1.2)
        }
    }
    /// The Dance round begins (`on`) or is over: he STEPS to the song's beats (Show/ShowDanceSteps.swift: a step on every beat, the step-touch between other phrases), standing the whole round.
    /// `d` (the dance he learned: Sway, Bop, Twirl) is no longer used by the show: Sway sat down, and the steps are the same for every contestant (`bestDance` stays in the save).
    private func showDance(_ d: DanceID?, on: Bool) {
        let book = showBook
        if on {
            let song = show.danceSong
            book.danceRun = ShowDanceRun(phrases: ShowDancePlan.phrases(rank: show.rank, lastBeat: song.lastBeat, seed: show.sim?.seed ?? 0), lively: ShowDancePlan.lively(show.rank),
                                         period: song.grid.period, firstBeat: song.grid.firstBeat,
                                         prompts: song.prompts(show.dancePattern).map { (time: song.time(ofSlot: $0.slot), side: ShowDancePlan.side(forFoot: $0.foot)) })
            for aid in book.performers where book.actors.indices.contains(aid) { book.actors[aid].brain?.face(.happy, hold: 3) }
        } else {
            book.danceRun = nil
            for aid in book.performers where book.actors.indices.contains(aid) {
                guard let b = book.actors[aid].brain else { continue }
                showDanceStop(b)
                if b.idleState.kind != nil, !b.idleState.yielding { b.idleState.yielding = true; b.idleState.yieldT = 0 }
            }
        }
    }
    /// His stepping script ends once the step in the air has landed (the normal end of a step-in-place: feet together, heading where it was).
    private func showDanceStop(_ b: BlobBrain) {
        guard b.danceDrive != nil else { return }
        b.danceDrive = nil; b.armDirW = 0; b.armWalkWant = 0
        if case .stepInPlace = b.script { b.script = .stepInPlace(t: 1, dur: 0) }
    }
    /// Per fixed step while the dance round runs: start the next beat's step so that its foot plants on the beat (the song's own clock, `show.danceNow()`).
    private func showDanceStep(_ a: JellyActor, _ b: BlobBrain) {
        let book = showBook
        guard var run = book.danceRun, !run.finished else { return }
        defer { book.danceRun = run }
        if show.beat == .danced || show.round != .dance { run.finished = true; showDanceStop(b); return }
        guard show.beat == .dancing else { return }
        if b.danceDrive == nil { b.danceDrive = DanceStepDrive() }
        if case .none = b.script, b.idleState.kind == nil { b.startStepping(seconds: 1e9, sim: a.sim) }          // (after the turn to the crowd, or a reaction that took the body for a moment)
        guard case .stepInPlace = b.script else { return }
        b.danceStep(&run, now: show.danceNow())
    }
    /// An L / R press during the dance: his foot on that side steps (the scheduled step of the prompt answers it, else a quick step at once).
    private func showDanceTap(_ foot: Int) {
        guard showBook.danceRun != nil else { return }
        showBook.danceRun?.press = (ShowDancePlan.side(forFoot: foot), show.danceNow())
    }
    /// A Perfect / Good / Slip: the player's face and blush follow the beat.
    private func showHit(_ g: DrillGrade) {
        guard let a = stageActor(0), let b = a.brain else { return }
        switch g {
        case .perfect: b.blushBump(hold: 0.8, peak: 0.6); b.face(.joyArc, hold: 0.5); showBook.danceRun?.accentPending = true          // (a stomp on the next step)
        case .good: b.face(.happy, hold: 0.4)
        case .miss: b.face(.oh, hold: 0.5); b.jellyKick = max(b.jellyKick, 1.2)
        }
    }
    private func showBurst() {
        guard let a = stageActor(0), let b = a.brain else { return }
        b.blushBump(hold: 3, peak: 0.9)
        touchPlay?.spawnHeart(now: CACurrentMediaTime())
    }
    /// The results are in: the player's Jelbie jumps for joy and blushes; the rivals react (a bounce for a winner, a giggle for the rest).
    private func showCelebrate(place: Int) {
        let book = showBook
        for (k, aid) in book.performers.enumerated() where book.actors.indices.contains(aid) {
            let a = book.actors[aid]
            guard let b = a.brain else { continue }
            b.abortAll(a.sim, a.skinner)
            if k == 0 {
                if place == 1 { book.winPending = true }          // (first place: the win celebration, BlobBrain+Win.swift; started in tickShow once the Trick round's snap back to the podium spot has run, which cuts anything started this tick)
                b.commandedIdle = .joy
                if place == 1 { b.proudStrutCue() }          // (batch-2 emote: a chest-out strut when he is next free)
                b.blushBump(hold: 3.5, peak: place == 1 ? 0.9 : 0.7)
                b.face(place <= 2 ? .excited : .happy, hold: 2.5)
                b.postEvent(.joyJump)
            } else {
                b.commandedIdle = place == 1 ? .bounce : .giggle
                b.face(place == 1 ? .happy : .joyArc, hold: 2)
            }
        }
        if place == 1 { touchPlay?.spawnHeart(now: CACurrentMediaTime()) }
    }

    // MARK: per fixed step (the stage calls it every step, with every Jelbie)

    #if targetEnvironment(simulator)
    nonisolated(unsafe) static var startShowFrames = 0
    /// Capture aid (dev arguments, simulator only): `-StartShow 1` starts the Show for Jelmiko 0 once housemate #1 has slept for 10 s (use with `-RaceDepartSetup asleep` and its marker file).
    private func startShowCaptureAid(_ actors: [JellyActor]) {
        guard DevArgs.enabled, UserDefaults.standard.integer(forKey: "StartShow") != 0, !show.active, showBook.wait == nil, actors.count > 1, let b1 = actors[1].brain, b1.isSleeping else { return }
        Self.startShowFrames += 1
        if Self.startShowFrames == 600 { startShow(jelly: 0, rank: .puddle, seed: Self.showSeed) }
    }
    #endif

    func tickShow(_ actors: [JellyActor], dt: Float) {
        showBook.gameClock += Double(dt)
        showBook.actors = actors
        #if targetEnvironment(simulator)
        startShowCaptureAid(actors)
        #endif
        #if targetEnvironment(simulator)
        tripArriveTick("show", actors + showBook.extra, dt: dt)          // (park-arrive-r2 capture aid: Park/ParkSlideProbe.swift)
        #endif
        if show.active, actors.indices.contains(show.playerID) { actors[show.playerID].brain?.sleepLocked = true }          // (the contestant only: a housemate is never touched)
        if var w = showBook.wait {          // the contestant is rolling up: start once he is upright (a housemate who sleeps does not hold the show up)
            w.age += dt
            let sleeping = actors.filter { $0.id == w.id && ($0.brain?.isSleeping ?? false) }
            if w.age > 1.5 && w.age.truncatingRemainder(dividingBy: 1) < dt { for a in sleeping { a.brain?.sleepWake(groggy: false, fast: true) } }
            if w.age > 8 { for a in sleeping { if let b = a.brain { b.abortAll(a.sim, a.skinner); b.idleReset(a.skinner) } } }
            if sleeping.isEmpty || w.age > 8.5 { showBook.wait = nil; beginShow(jelly: w.id, rank: w.rank, seed: w.seed) } else { showBook.wait = w }
        }
        if !(forfeitAsk && show.canPause) { show.tick(dt: dt) }          // (the "Go home?" card holds the stage still, except the dance: the song's own clock runs on)
        showSpotStep(dt: dt)
        tickPendingWalks(dt: dt)
        tickShowLine(dt: dt)
        for k in showBook.heading.keys { showBook.heading[k]?.age += dt }
        guard show.active, show.onStage else { return }
        #if targetEnvironment(simulator)
        showLineProbeTick(dt: dt)
        #endif
        let book = showBook
        for (a, v) in zip(book.extra, book.extraSpecs) {          // the borrowed rival bodies: held like the others, their species art on
            guard let b = a.brain else { continue }
            b.idleBlocked = true; b.autonomy = false
            let shod = !showHides(a.id) && book.rivalOutfits[a.id]?[.feet] != nil
            if b.shoesWorn != shod { b.shoesWorn = shod }          // (her shoes keep the beans out, as the player's do)
            if showHides(a.id) { visitorPutAway(a) } else {
                let pw = PerfProbe.begin()
                visitorLook(a, v, dt: dt, outfit: book.rivalOutfits[a.id])
                PerfProbe.end("wardrobe.tick", pw)
            }          // (a hidden entrant's wings / tail / spikes are hidden with her body)
        }
        // the Trick round's stage: the rivals to their rest spots when it begins, back to the row when it is over
        let inTrick = show.round == .trick || (show.round == .results && show.trickStage != .pick)
        if inTrick != book.trickSet, show.wipe == 0 { showSetTrick(inTrick) }
        if book.winPending, show.wipe == 0, !book.trickSet, let aid = book.performers.first, actors.indices.contains(aid), let b = actors[aid].brain {          // (first place: after the snap, so nothing cuts it; a tap on Done / Again cuts it with the rest of the stage)
            book.winPending = false
            b.abortAll(actors[aid].sim, actors[aid].skinner)
            b.commandedIdle = nil
            b.winCheer = true
            b.commandedIdle = .joy
            fireGrandChampionConfetti()          // (the same falling burst as the race win)
        }
        if let d = book.enterDelay {          // the walk-on: the entrants set off from the wing a moment after they were placed there
            if d - dt <= 0 {
                book.enterDelay = nil
                if let s = show.sim { for k in s.rivals.indices where k != ShowStage.lateEntrant { if let a = rivalActor(k) { showRoute(a, to: ShowStage.rivalRest(k, sideways: GameCamera.aspect > 1)) } }; if s.rivals.indices.contains(ShowStage.lateEntrant) { book.enterLate = ShowStage.lateEntrantDelay } }
            } else { book.enterDelay = d - dt }
        }
        if let l = book.enterLate {          // (show-line-r2: the third entrant sets off a moment after the other two, so her path to the far end of the row never meets theirs)
            if l - dt <= 0 {
                book.enterLate = nil
                if let a = rivalActor(ShowStage.lateEntrant) { showRoute(a, to: ShowStage.rivalRest(ShowStage.lateEntrant, sideways: GameCamera.aspect > 1)) }
            } else { book.enterLate = l - dt }
        }
        for (aid, f0) in book.flops {          // a rival's cute flop: the move is cut short after a beat and she wobbles
            guard let a = showBody(aid), let b = a.brain else { book.flops[aid] = nil; continue }
            let f = f0 + dt
            if f > 0.9 { book.flops[aid] = nil; b.abortAll(a.sim, a.skinner); b.jellyKick = max(b.jellyKick, 2.4); b.face(.worried, hold: 1) } else { book.flops[aid] = f }
        }
        for (k, aid) in book.performers.enumerated() where actors.indices.contains(aid) {
            let a = actors[aid]
            guard let b = a.brain else { continue }
            b.idleBlocked = true
            b.autonomy = false
            // face the crowd once the stage is up (a stepping turn to heading 0, toward the camera), once per body
            if show.phase == .stage, show.wipe == 0, !book.turned.contains(aid), b.idleState.kind == nil, case .none = b.script {
                book.turned.insert(aid)
                if abs(b.yaw) > 0.25 { b.startTurn(to: 0, sim: a.sim) }
                if k == 0, show.round == .look { b.face(.happy, hold: 2.5) }          // the walk-on: a pleased pose for the judges
            }
            if k == 0, show.round == .look, show.phase == .stage, show.wipe == 0, !show.coachPending, !book.lookBowed, book.turned.contains(aid), b.idleState.kind == nil, case .none = b.script {
                book.lookBowed = true; b.commandedIdle = .politeBow          // (a short "look me over" moment from the existing polite bow: head dip, eyes lowered; the button works throughout)
            }
            if k == 0 { showDanceStep(a, b) }          // the Dance round: a step on every beat
            if k == 0, var f = book.flopT {               // the cute flop: the move is cut short after a beat and he wobbles
                f += dt
                if f > 0.9 { book.flopT = nil; b.abortAll(a.sim, a.skinner); b.jellyKick = max(b.jellyKick, 2.4); b.face(.worried, hold: 1) } else { book.flopT = f }
            }
        }
    }

    // MARK: welcome home

    /// Back in the room: a 1st is celebrated like a race win (everybody bounces); "Show again" reopens the lobby.
    func showWelcomeHome(_ id: Int, won: Bool, again: Bool) {
        showWardrobeHome()          // (idempotent: the swap home did it already)
        if won { RatingPrompt.shared.noteHappy() }          // a happy moment for the rating ask (Start/RatingPrompt.swift)
        let book = raceBook
        book.returner = id; book.won = won; book.homeAge = 0; book.returnerHopped = false; book.celebrated = false
        greetPending = Set((0..<max(jellies.count, 1)).filter { $0 != id && $0 > 0 && selectBrain($0)?.isSleeping != true })          // (a housemate who slept through the show sleeps on)
        greetOthers = [:]
        bubbleHub.greetClock = 0; bubbleHub.greetHearts = [:]
        if id != 0, selectBrain(0)?.isSleeping != true { greeting = true; greetHop = false; queued = [.come(to: greetSpotNow(0))] }
        if again { requestTown(.studio) }
    }
}

/// The Show capture arguments (-ShowAuto, -ShowRank): read only where dev arguments are on.
nonisolated enum ShowCaptureArgs {
    static func auto(devArgs: Bool = DevArgs.enabled, defaults: UserDefaults = .standard) -> Bool { devArgs && defaults.object(forKey: "ShowAuto") != nil }
    static func rank(devArgs: Bool = DevArgs.enabled, defaults: UserDefaults = .standard) -> ShowRank? {
        guard devArgs, let r = defaults.string(forKey: "ShowRank") else { return nil }
        return ShowRank(rawValue: r.lowercased())
    }
}

// MARK: - the show wardrobe (show-wardrobe-r1)

extension GameCare {
    /// The player starts getting `id` ready (the Studio opened on him, or he was picked in it): his everyday outfit is remembered before the first change.
    func showWardrobeReady(_ id: Int) {
        let fresh = !store.hasEveryday
        store.rememberEveryday(id)
        if fresh { store.prefillShowOutfit(id) }          // show-flow-r1: no re-dressing chore: his last Show outfit is on when the lobby opens
    }
    /// The Studio is left without a show (back, another Jelmiko picked, the Town closed): everyday outfits back on. While the contestant is on his way to the stage nothing moves.
    func showWardrobeLeaveLobby() {
        guard !showBook.wardrobeHeld else { return }
        showWardrobeHome()
    }
    /// The way home (the show is over, forfeited or aborted): everyday outfits back on, once. Every picture of him shows them again.
    func showWardrobeHome() {
        showBook.wardrobeHeld = false
        guard store.hasEveryday else { return }
        store.restoreEveryday()
        for a in raceBook.actors { outfitSeen[a.id] = Self.outfitSig(outfit(a.id)) }          // (no "new outfit" admiring for what is only the old outfit coming back)
    }
}

#if DEBUG || JELBIES_DEV_ARGS || targetEnvironment(simulator)
// show-soak-r1: read-only accessors for the soak probe (Dev/ShowSoakProbe.swift).
extension GameCare {
    /// The player's stage body: its floor point and how far from the middle.
    func soakPlayerFloor() -> SIMD2<Float>? {
        guard let a = stageActor(0) else { return nil }
        let c = a.sim.centroid(); return SIMD2(c.x, c.z)
    }
    /// The walk gates of the body that `who` names (nil = the player): pending walk, brain pending / walking, goal, heading age / limit, walk expired, and the line keeper.
    func soakWalkGates(_ who: Int?) -> String {
        let book = showBook
        guard let a = who.map({ showBook.rivalBody[$0].flatMap { id in book.actors.indices.contains(id) ? book.actors[id] : book.extra.first { $0.id == id } } }) ?? stageActor(0), let b = a.brain else { return "nobody" }
        var walking = false
        if case .walk = b.script { walking = true }
        let h = book.heading[a.id]
        return "pw=\(book.pendingWalks.contains { $0.id == a.id } ? 1 : 0) pend=\(b.pending != nil ? 1 : 0) walk=\(walking ? 1 : 0) goal=\(book.goals[a.id] != nil ? 1 : 0) head=\(h.map { String(format: "%.1f/%.1f", $0.age, $0.limit) } ?? "-") exp=\(showWalkExpired(who) ? 1 : 0) keep=\(book.keep[a.id]?.gliding == true ? "glide" : "-")"
    }
    /// Every ShowBook field as "label=count or value" (collections by count): the probe diffs it against the one taken at home before the first show.
    func soakShowBookDump() -> [String: String] {
        var out: [String: String] = [:]
        for ch in Mirror(reflecting: showBook).children {
            guard let l = ch.label else { continue }
            let m = Mirror(reflecting: ch.value)
            switch m.displayStyle {
            case .collection, .dictionary, .set: out[l] = "n=\(m.children.count)"
            case .optional: out[l] = m.children.isEmpty ? "nil" : "some"
            default:
                if ch.value is Bool || ch.value is Int || ch.value is String { out[l] = "\(ch.value)" } else { out[l] = "·" }
            }
        }
        return out
    }
    /// The room bodies' trip-sensitive state: autonomy, idle block, the wall.
    func soakRoomBodies() -> [String: String] {
        var out: [String: String] = [:]
        for a in raceBook.actors { if let b = a.brain { out["actor\(a.id)"] = "auto=\(b.autonomy ? 1 : 0) idleBlocked=\(b.idleBlocked ? 1 : 0) arenaFinite=\(a.sim.arenaRadius.isFinite ? 1 : 0)" } }
        return out
    }
    var soakWardrobeHeld: Bool { showBook.wardrobeHeld }
    /// Every rival body's walk bookkeeping (index: gates, the second leg it is on, the seat it is sent to).
    func soakRivalGates() -> String {
        guard let s = show.sim else { return "" }
        return s.rivals.indices.map { i -> String in
            let id = showBook.rivalBody[i]
            let via = id.flatMap { showBook.via[$0] } != nil ? 1 : 0
            let retry = id.flatMap { showBook.retryAt[$0] }.map { String(format: "%.1f", showBook.gameClock - $0) } ?? "-"
            return "r\(i)[\(soakWalkGates(i)) via=\(via) retryAgo=\(retry)]"
        }.joined(separator: " ")
    }
    /// Every stage body: actor id (p = the player's), its distance from the middle, and the walk bookkeeping; whether the middle is clear for the player; the pending walks (id, seconds waited).
    func soakFloors() -> String {
        let book = showBook
        let bodies = book.performers.compactMap { book.actors.indices.contains($0) ? book.actors[$0] : nil } + book.extra
        let who = bodies.map { b -> String in
            let c = b.sim.centroid()
            return String(format: "%@%d:%.1f", b.id == show.playerID ? "P" : "r", b.id, simd_distance(SIMD2(c.x, c.z), ShowStage.playerSpot))
        }.joined(separator: " ")
        let pid = show.playerID
        return who + " | clearForP=\(middleClear(for: pid) ? 1 : 0) pw=[" + book.pendingWalks.map { String(format: "%d@%.1f", $0.id, $0.waited) }.joined(separator: ",") + "]"
    }
}
#endif
