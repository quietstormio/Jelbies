//
//  StuckSoakRig.swift
//  stuck-soak-r1 (2026-12-09): MEASURE ONLY. One deterministic headless HOME ROOM that runs the way the app's stage does: GameCare (meals, Come, Play, toys),
//  the stage's wiring (peers snapshot, keepApart with the diners' quiet gap, walk board, event bus), the stage's stand-aside rules (`makeRoom` / `clearWay` every 0.25 s),
//  the StuckWatchdog, the per-step order of `MelonStage.hopTick`, and the per-brain room flags of `bobTick` / `otherTick`.
//  NOT run (the app runs them, the rig does not): skinning and the contact profiles (`ContactField.build`; keepApart then uses its spring only), the audio hub, the weather / storm,
//  race / cafe / volley / park / groomer / show ticks, masks / wear refresh, touch input, HUD button cut-outs of the roaming floor, camera focus, `BobV1Tests`-less real frame pacing.
//  Every line of the event log is `t<TAB>kind<TAB>body<TAB>detail`, t = game seconds of the rig.
//

import XCTest
import simd
@testable import BobV1

struct SoakRNG {
    var s: UInt64
    init(_ seed: UInt64) { s = seed &* 0x9E3779B97F4A7C15 &+ 0x1234567 }
    mutating func next() -> UInt64 { s &+= 0x9E3779B97F4A7C15; var z = s; z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9; z = (z ^ (z >> 27)) &* 0x94D049BB133111EB; return z ^ (z >> 31) }
    mutating func unit() -> Float { Float(next() >> 40) / Float(1 << 24) }
    mutating func range(_ a: Float, _ b: Float) -> Float { a + (b - a) * unit() }
    mutating func int(_ n: Int) -> Int { Int(next() % UInt64(max(n, 1))) }
    mutating func chance(_ p: Float) -> Bool { unit() < p }
}

@MainActor
final class SoakRoom {
    let care: GameCare
    var actors: [JellyActor] = []
    let count: Int
    let landscape: Bool
    let seed: UInt64
    var peerSnapshot: [(pos: SIMD2<Float>, walking: Bool)] = []
    let walkBoard = WalkBoard()
    let bus = ReactionBus()
    let watchdog = StuckWatchdog()
    var aside = [Float](repeating: 0, count: JellyRoster.maxCount)
    var asideClock: Float = 0
    var t: Float = 0
    var tickNo = 0
    var out: [String] = []
    var musicOn = false
    var earsOn = false
    var reactor: EarsReactor?
    var observers: [() -> Void] = []
    var prevStuck = [Float](repeating: 0, count: 12)
    var prevReplans = 0, prevGiveUps = 0
    var wdReplanByBody = [Int](repeating: 0, count: 12), wdGiveUpByBody = [Int](repeating: 0, count: 12)
    var savedHour: Double?
    var pace = true
    var ciWritten: Double = -1000, ciVirtual: Double?
    nonisolated(unsafe) static var keep: [AnyObject] = []

    func ev(_ kind: String, _ body: Int, _ detail: String) { out.append(String(format: "%.3f\t%@\t%d\t%@", t, kind, body, detail)) }

    init(count: Int, landscape: Bool, seed: UInt64, roster: [Int] = [0, 1, 3]) {
        self.count = count; self.landscape = landscape; self.seed = seed
        savedHour = DayClock.shared.forcedHour; DayClock.shared.forcedHour = 12
        BlobBrain.pickBudgetSeconds = .infinity
        let aspect: Float = landscape ? 956.0 / 440.0 : 440.0 / 956.0
        GameCamera.homeRailCutouts = false
        GameCamera.configureRoom(count: count); _ = GameCamera.camera(aspect: aspect); GameCamera.aspect = aspect
        _ = GameCamera.refreshRoam(aspect: aspect)
        RoomLayout.dynamicBoxes = []; RoomLayout.apply(RoomCatalog.home)
        let suite = UserDefaults(suiteName: "StuckSoak.\(UUID().uuidString)")!
        care = GameCare(jellyCount: count, roster: Array(roster.prefix(count)), persistent: false, defaults: suite)
        let sm = buildSimMesh(), rm = buildRenderMesh()
        let emb = embed(simRest: sm.rest, tets: sm.tets, verts: rm.rest)
        let spots = JellyRoster.spawnSpots(count: count)
        actors = (0..<count).map { id in
            let a = JellyActor(id: id, name: JellyRoster.names[id], simMesh: sm, renderMesh: rm, embedding: emb, appearance: .berry, firmness: 0.95, damping: 0.45, spawn: spots[id])
            a.reset(drop: 0.35, shift: count > 1)
            let b = BlobBrain.forGame()
            b.demo = nil; b.runMoveDemo = nil
            b.seed = seed &+ UInt64(id) &* 7
            b.attach(renderMesh: rm, synchronous: true)
            care.wireWorld(b, isBob: id == 0)
            a.brain = b
            a.profile = care.jelly(id); a.care = care
            a.sim.arenaCenter = GameCamera.arenaCenter; a.sim.arenaRadius = GameCamera.arenaRadius
            return a
        }
        for a in actors { for _ in 0..<240 { a.sim.step() }; a.brain?.currentPose(a.sim) }
        peerSnapshot = actors.map { (pos: $0.floor, walking: false) }
        for a in actors { wireRoster(a) }
        bus.brains = { [unowned self] in self.actors.compactMap(\.brain) }
        for a in actors { a.profile?.needs.set(.attention, 0.9) }
        Self.keep.append(care); Self.keep.append(contentsOf: actors)
        SigMoves.clock = { [unowned self] in 1000 + Double(self.t) }
        PlayerPresence.lastCheckIn = -1000
        MealTrace.sink = { [unowned self] line in if !line.hasPrefix("pos ") { self.ev("mt", -1, line) } }
    }

    func teardown() {
        MealTrace.sink = nil
        SigMoves.clock = { CACurrentMediaTime() }
        DayClock.shared.forcedHour = savedHour
        BlobBrain.pickBudgetSeconds = BlobBrain.defaultPickBudgetSeconds
        DecorField.shared.clear()
        GameCamera.endPark(count: 3); _ = GameCamera.camera(aspect: 440.0 / 956.0)
        GameCamera.configureRoom(count: 1); GameCamera.clearRoam(); RoomLayout.apply(RoomCatalog.home)
    }

    /// `MelonStage.wireRoster`, for the home room with several bodies.
    func wireRoster(_ a: JellyActor) {
        guard let b = a.brain else { return }
        let id = a.id
        b.feature = JellyRoster.feature(slot: id)
        guard count > 1 else { return }
        b.steerID = id
        b.board = walkBoard
        b.bus = bus
        b.peerGap = MelonController.jellyGap
        b.socialOthers = { [unowned self, weak b] in self.actors.compactMap(\.brain).filter { $0 !== b } }
        b.onSocial = { _ in }
        b.peers = { [unowned self] in self.peerSnapshot.enumerated().filter { $0.offset != id }.map { (id: $0.element.walking ? $0.offset : Int.max / 2, pos: $0.element.pos) } }
        let floorRules = b.resolve
        b.resolve = { [unowned self, weak b] p, r in
            guard !self.peerSnapshot.isEmpty, b?.socialBook.passThrough != true else { return floorRules(p, r) }
            return floorRules(MelonController.keepApart(floorRules(p, r), id: id, peers: self.peerSnapshot, gap: self.care.groupGap ?? (b?.inCloseSocial == true ? MelonController.jellyGap * SocialTuning.closeGapFactor : nil), partners: b?.contactPartnerIDs() ?? [], quiet: self.care.group.quietPeers(of: id)), r)
        }
    }

    var roomWatched: Bool { !care.focus.isActive && !care.trayOut && !care.bath.active && !care.select.isSelecting }

    func sleepForced(_ a: JellyActor) -> Bool {
        care.focus.isActive || care.trayOut || (care.bath.active && a.id == care.bath.targetID) || care.select.isSelecting || care.select.confirmed == a.id
    }

    /// One fixed step, in the order of `MelonStage.hopTick` + the stage's step loop.
    func tick() {
        let dt = actors[0].sim.stepDt
        if let a = actors.first(where: { !($0.brain?.feetWarm ?? true) && ($0.brain?.hasRenderMesh ?? false) }) { a.brain?.warmFeet(a.sim, a.skinner) }
        BlobBrain.stepProbeBudget = BlobBrain.probesPerStep
        // publishPeers + the walk board
        if count > 1 {
            for i in actors.indices { peerSnapshot[i] = (pos: actors[i].floor, walking: actors[i].isWalking) }
            if WalkBoard.publishOn {
                walkBoard.advance(dt: dt)
                for i in actors.indices { if let b = actors[i].brain, b.board === walkBoard { walkBoard.tickBody(b, pos: peerSnapshot[i].pos) } }
            }
            // makeRoom / clearWay every 0.25 s
            asideClock += dt
            if asideClock >= 0.25 { MelonController.makeRoom(snapshot: peerSnapshot, brains: actors.map(\.brain), cooldown: &aside, dt: asideClock); asideClock = 0 }
            // the watchdog
            watchdog.tick(pos: peerSnapshot, brains: actors.map(\.brain), dt: dt)
            noteWatchdog()
        }
        // the sim-clock "check-in" gate (see RoomWatchTests: RW_PACE): the idle check-in reads the wall clock otherwise
        if pace {
            let real = CACurrentMediaTime(), V = Double(t) * 0.56 + 9
            PlayerPresence.last = real - V
            if PlayerPresence.lastCheckIn != ciWritten { ciVirtual = V }
            if let cv = ciVirtual { PlayerPresence.lastCheckIn = real - (V - cv) } else { PlayerPresence.lastCheckIn = -1000 }
            ciWritten = PlayerPresence.lastCheckIn
        }
        // bobTick
        if let a = actors.first, let b = a.brain, b.enabled {
            roomFlags(b, bob: true)
            b.tick(sim: a.sim, skinner: a.skinner, dt: dt, touched: false)
            a.skinner.jelly.tick(brain: b, sim: a.sim, dt: dt)
            care.tick(brain: b, renderer: nil, dt: dt, sim: a.sim)
        }
        // Ears (the sound reactions), when a scenario plays music
        if earsOn, let rc = reactor { rc.update(care: care); rc.tick(jellies: actors.compactMap { a in a.brain.map { EarsReactor.Jelly(id: a.id, brain: $0, sim: a.sim) } }, dt: dt, now: Double(t)) }
        // otherTick + tickOthers (only with more than one body, as the stage)
        if count > 1 {
            for a in actors.dropFirst() {
                guard let b = a.brain, b.enabled else { continue }
                roomFlags(b, bob: false)
                b.tick(sim: a.sim, skinner: a.skinner, dt: dt, touched: false)
                a.skinner.jelly.tick(brain: b, sim: a.sim, dt: dt)
            }
            care.tickOthers(actors, dt: dt)
        }
        care.tickDecor(dt: dt)
        care.tickPlay(actors, dt: dt)
        // the stage's step loop
        var sims: [SoftBody] = []
        for a in actors where a.updateSleep(forceAwake: sleepForced(a)) { sims.append(a.sim) }
        JellyParallel.step(sims)
        for a in actors { a.brain?.refitBeans(a.sim, a.skinner) }
        care.refreshHeld(actors: actors, renderer: nil)
        t += dt; tickNo += 1
        for o in observers { o() }
    }

    func roomFlags(_ b: BlobBrain, bob: Bool) {
        b.amplitude = 1
        b.idleNight = DayClock.shared.nightFactor; b.idleMorning = DayClock.shared.morningFactor; b.idleDeepNight = DayClock.shared.deepNightFactor
        b.sleepEnabled = true; b.anticsEnabled = true; b.watching = roomWatched; b.musicPlaying = musicOn
        b.homeRoom = !care.trayOut && !care.bath.active
        if bob {
            b.idleMood = care.mood
            b.idleBlocked = ((care.focus.isActive && care.focusGroup.includes(0)) || care.trayOut || care.bath.active || care.play.ballGame) && !b.commanded
            b.focusPaused = false
        }
    }

    /// Per-body watchdog events from the totals: a body whose stuck clock crossed 2 s / 3 s on a tick that raised the re-plan / give-up totals.
    func noteWatchdog() {
        let dr = watchdog.replans - prevReplans, dg = watchdog.giveUps - prevGiveUps
        for i in 0..<min(count, 12) {
            let s = watchdog.stuck[i]
            if dr > 0, s >= StuckWatchdog.replanAt, prevStuck[i] < StuckWatchdog.replanAt { wdReplanByBody[i] += 1; ev("wd-replan", i, String(format: "stuck=%.2f", s)) }
            if dg > 0, s >= StuckWatchdog.giveUpAt, prevStuck[i] < StuckWatchdog.giveUpAt { wdGiveUpByBody[i] += 1; ev("wd-giveup", i, String(format: "stuck=%.2f", s)) }
            prevStuck[i] = s
        }
        if dr > 0 && !(0..<min(count, 12)).contains(where: { watchdog.stuck[$0] >= StuckWatchdog.replanAt && watchdog.stuck[$0] < StuckWatchdog.replanAt + 0.05 }) { ev("wd-replan", -1, "unattributed x\(dr)") }
        prevReplans = watchdog.replans; prevGiveUps = watchdog.giveUps
    }

    func run(_ s: Float, until: (() -> Bool)? = nil) { let n = Int(s * 60); for _ in 0..<n { tick(); if let until, until() { break } } }

    func writeLog(_ path: String, append: Bool = false) {
        let text = out.joined(separator: "\n") + "\n"
        if append, let h = FileHandle(forWritingAtPath: path) { h.seekToEndOfFile(); h.write(text.data(using: .utf8)!); h.closeFile() }
        else { try? text.write(toFile: path, atomically: true, encoding: .utf8) }
        out.removeAll(keepingCapacity: true)
    }

    func floorHeader() {
        var s = "floor"
        if let rf = GameCamera.roamFloor {
            s += String(format: " minZ=%.3f maxZ=%.3f", rf.minZ, rf.maxZ)
            var z = rf.minZ
            var pts: [String] = []
            while z <= rf.maxZ + 0.001 { pts.append(String(format: "%.2f:%.2f", z, rf.halfWidth(at: z))); z += (rf.maxZ - rf.minZ) / 12 }
            s += " hw=" + pts.joined(separator: ",")
        } else { s += " none" }
        ev("floor", -1, s + " landscape=\(landscape) count=\(count) homeSeats=\(DiningGroup.homeSeats)")
    }
}
