//
//  GameCare+Volley.swift
//  Jelly Volleyball's glue: the Jelbies of the room (and the visitors who play against them) as the four players of VolleySim, the trip to the beach and back
//  (under the white fade, like the park), the per-step feed of where the soft bodies are and the application of the sim's events to them, the ball as animating
//  decor, and the player's input. The match rules are VolleySim; the moves are BlobBrain+Volley.swift; the trip is VolleyFlow.
//

import Foundation
import QuartzCore
import UIKit
import simd

/// What GameCare keeps while the volleyball trip is on.
@MainActor
final class VolleyWork {
    var wait: (id: Int, mode: VolleyMode, age: Float)?
    var roster: [JellyActor] = []
    /// The bodies of players 0...3 (the human, his partner, the two opponents).
    var players: [JellyActor] = []
    var participants: Set<Int> = []
    /// The borrowed bodies (opponents, and a Park friend filling in as partner) with their specs: their species signature (spikes, wings) is ticked every step (visitorLook).
    var visitors: [(actor: JellyActor, spec: ParkVisitor)] = []
    var homes: [Int: SIMD2<Float>] = [:]
    var autonomy: [Int: Bool] = [:]
    var arena: [Int: Float] = [:]
    var partnerID: Int?
    var ballShown = false
    var lastScore = [0, 0]
    var pendingSeed: UInt64 = 0
    var ambT: Float = 0
    var demoT: Float = 0
    var rotated = false
    var demoStage = 0
    var rollSeen = 0
    var demoPos = SIMD2<Float>.zero
    var demoTeam = 0
    var slowLeft: Float = 0
    /// Recent ball centres (the trail) and sand puffs (x, z, age seconds, size).
    var trail: [SIMD3<Float>] = []
    var puffs: [(x: Float, z: Float, age: Float, size: Float)] = []
    var nudge: Float = 0
    /// The serve pan (GameCamera.beachServePan): eased toward the server while the serve is not yet struck, back to 0 right after (VolleyScene.swift, "the serve frame").
    var servePan: Float = 0, serveLift: Float = 0, servePanVel: Float = 0, serveLiftVel: Float = 0
    /// Capture aid (simulator): the receivers' worst margin and the camera's peak speed from the strike to the net.
    var logRecvMin: Float = 9, logPeakSpeed: Float = 0, logInSince: Float = -1
    var demoStage2 = -1
    var serveLog = 0, struckAt: Float = 0
    /// 1 -> 0 over a third of a second after a double-tap switch: the control ring swells and the arrow lifts.
    var switchPop: Float = 0
    var captureDone = false
    var gapMin = [Float](repeating: .infinity, count: 2), gapWindow = [Float](repeating: .infinity, count: 2), gapTick = 0
    var gapNote = ["", ""]
    nonisolated deinit {}
}

extension GameCare {
    func wireVolley() {
        volley.onSwap = { [weak self] dest in self?.volleySwap(dest) }
        volley.trophies = race.trophies
        volley.wallet = bath.wallet
        volley.upgrades = upgrades
        volley.onBond = { [weak self] c, won in self?.bondEarn(.volley, character: c, win: won, story: ["tier": self?.volley.tier.title ?? ""]) }
        #if targetEnvironment(simulator)
        if VolleyDev.bool(forKey: "VolleyToys"), store.placedDecor.isEmpty {          // capture aid: `-VolleyToys 1` puts a few toys in the room (to see they stay home)
            for k in [DecorKind.soccerball, .drum, .beachball, .plushbear] { store.grant(k.storeID); _ = store.place(k.storeID) }
        }
        #endif
    }

    func volleyHides(_ id: Int) -> Bool { volley.inScene && id < jellies.count && !volleyWork.participants.contains(id) }

    /// show-stayhome-r1: the Jelmiko who go to the beach for this ask: the one asked and, in a match, his partner. Only they are woken and waited for; every other housemate stays home untouched.
    func volleyGoing(_ id: Int, mode: VolleyMode) -> Set<Int> {
        var going: Set<Int> = [id]
        if case .match = mode, let p = volleyPartner(for: id) { going.insert(p.id) }
        return going
    }

    // MARK: asking

    /// The teammate of `id` in a match: the one chosen in the lobby (`VolleyBook.partner`, a character) while he is still in the room and is not `id`, else the first other Jelbie; nil when alone.
    func volleyPartner(for id: Int) -> JellyProfile? {
        if let c = volley.book.partner, let p = jellies.first(where: { $0.character == c && $0.id != id }) { return p }
        return jellies.first { $0.id != id }
    }

    /// The Jelbie sitting out of the team of `id` and his partner: only with three Jelbies. A lobby swap button trades a tile's Jelbie with him; with one or two there is none (no button).
    func volleyBench(for id: Int) -> JellyProfile? {
        guard jellies.count >= 3 else { return nil }
        let p = volleyPartner(for: id)
        return jellies.first { $0.id != id && $0.id != p?.id }
    }

    /// The player's real Park friends (a Pal or better with any of his Jelbies), the closest first: the highest level, then the most points. At most `n`.
    func closestParkFriends(_ n: Int) -> [ParkVisitor] {
        #if targetEnvironment(simulator)
        if let seed = VolleyDev.string(forKey: "ParkFriendSeed").flatMap({ Int($0) }), let c = jellies.first?.character {          // capture aid: `-ParkFriendSeed N` makes Park visitor N a Pal of the first Jelbie
            parkBook.add(points: ParkTuning.palAt + 5, visitor: seed, character: c)
        }
        #endif
        let chars = jellies.map(\.character)
        func best(_ v: ParkVisitor) -> (ParkFriendLevel, Float) {
            let pts = chars.map { v.points(with: $0) }.max() ?? 0
            return (ParkFriendLevel.of(pts), pts)
        }
        let friends = parkBook.visitors.filter { $0.mergedInto == nil && $0.species == nil && best($0).0 >= .pal }
        return Array(friends.sorted { let a = best($0), b = best($1); return a.0 != b.0 ? a.0 > b.0 : a.1 != b.1 ? a.1 > b.1 : $0.id < $1.id }.prefix(n))
    }

    /// Who plays beside a lone Jelbie: his closest real Park friend; nil when he has none (then Volleyball is locked).
    func volleyParkFriend() -> ParkVisitor? { closestParkFriends(1).first }

    /// The stock pool with each visitor's CURRENT name from the Park book (matched by id), so a visitor is called the same on the Friends page and in the match.
    /// The stock name stays only when the book has no entry for that id. A twin merged into another record is left out (its name is the other visitor's now).
    static func volleyOpponentPool(stock: [ParkVisitor], book: [ParkVisitor]) -> [ParkVisitor] {
        let byID = Dictionary(book.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        return stock.compactMap { v in
            guard let b = byID[v.id] else { return v }
            if b.mergedInto != nil { return nil }
            var x = v; x.name = b.name; return x
        }
    }

    static let volleyNeedsPartner = "Jelly Volleyball needs a partner. Go to the Park and make a friend!"
    /// A match needs two on the team: another Jelbie, or a Park friend. nil = fine (or not a lone Jelbie).
    func volleyPartnerBlocker(jelly id: Int) -> String? {
        volleyPartner(for: id) == nil && volleyParkFriend() == nil ? Self.volleyNeedsPartner : nil
    }

    /// `match`: also the partner rule.
    func volleyBlocker(jelly id: Int, match: Bool = false) -> String? {
        guard jelly(id) != nil else { return "No such Jelmiko." }
        if volley.active || volleyWork.wait != nil { return "A match is already on." }
        if race.active || raceWait != nil { return "\(jelly(id)?.name ?? "Your Jelmiko") is at Jelly Race." }
        if show.active || showBook.wait != nil { return "\(jelly(id)?.name ?? "Your Jelmiko") is at the Jelly Show." }
        if cafe.active || park.active { return "\(jelly(id)?.name ?? "Your Jelmiko") is out already." }
        if trayOut || meal != nil || wanted != nil { return "A meal is out. Let \(jelly(id)?.name ?? "Your Jelmiko") finish first." }
        if bath.active { return "The clean-up is going on." }
        if focus.isActive || focus.phase != .roaming { return "\(jelly(id)?.name ?? "Your Jelmiko") is being cuddled. Let go and try again." }
        if voice.mode.phase != .idle || voice.voiceGoing || voice.comingNow { return "\(jelly(id)?.name ?? "Your Jelmiko") is listening to you." }
        if !raceBook.actors.isEmpty, !(raceBook.actors.indices.contains(id) && raceBook.actors[id].brain != nil) { return "\(jelly(id)?.name ?? "Your Jelmiko") is not in the room." }
        if match, let m = volleyPartnerBlocker(jelly: id) { return m }
        return nil
    }
    func canVolley(jelly id: Int) -> Bool { volleyBlocker(jelly: id) == nil }

    #if targetEnvironment(simulator)
    nonisolated(unsafe) static var startVolleyPending = VolleyDev.integer(forKey: "StartVolley") != 0
    nonisolated(unsafe) static var startVolleyFrames = 0
    #endif

    func startVolley(jelly id: Int, mode: VolleyMode, seed: UInt64? = nil) {
        if let why = volleyBlocker(jelly: id) { GameMessageCenter.shared.refuse(why); return }          // (never silent: UI/GameMessageCenter.swift)
        if case .match = mode, let why = volleyPartnerBlocker(jelly: id) { GameMessageCenter.shared.refuse(why); return }          // no teammate (no other Jelbie, no Park friend): no match
        select.cancel(); cutWelcomeHome(); queued.removeAll(); callRunning = false
        voice.cancel()
        let going = volleyGoing(id, mode: mode)
        let sleepers = raceBook.actors.filter { going.contains($0.id) }.compactMap { $0.brain }.filter { $0.isSleeping }
        let s = seed ?? UInt64(Date().timeIntervalSince1970 * 1000) & 0xFFFFFF
        if !sleepers.isEmpty {
            for b in sleepers { b.commandedGoodnight = false; b.sleepWake(groggy: false, fast: true) }
            volleyWork.wait = (id, mode, 0)
            volleyWork.pendingSeed = s
            for b in sleepers { b.sleepLocked = true }
            for a in raceBook.actors { a.brain?.bedtimeLocked = true }          // (nobody is put to bed while they are being woken)
            return
        }
        beginVolley(jelly: id, mode: mode, seed: s)
    }

    /// The player's stats for the match about to start: the saved ones plus the chosen Upgrade power-up (one Bag food, used up; zoomies foods lift Speed, focus foods Timing, for this match only).
    /// A chosen food that is no longer in the Bag is quietly dropped (and the choice cleared).
    func volleyStartStats(_ prof: JellyProfile) -> VolleyStats {
        let base = volley.book.stats(character: prof.character)
        guard let id = upgrades.chosen(.volley, character: prof.character) else { return base }
        if let item = StoreCatalog.item(id), item.perk?.raceOnly == true, store.use(id) { return base.boosted(by: item.perk) }
        upgrades.choose(nil, .volley, character: prof.character)
        return base
    }

    private func beginVolley(jelly id: Int, mode: VolleyMode, seed: UInt64) {
        guard let prof = jelly(id) else { return }
        var going = [id]
        if case .match = mode, let p = volleyPartner(for: id) { going.append(p.id) }
        if outingGate(going, cheer: false, again: { [weak self] in self?.beginVolley(jelly: id, mode: mode, seed: seed) }) { return }          // they run out of the room first
        let w = volleyWork
        w.pendingSeed = seed
        var partner: JellyProfile?
        if case .match = mode { partner = volleyPartner(for: id) }
        w.partnerID = partner?.id
        var mine = [volleyStartStats(prof)]
        if let p = partner { mine.append(volleyStartStats(p)) }          // (the partner's own chosen power-up counts too)
        var sim = VolleySim(mode: mode, mine: mine, seed: seed, firstServe: 0)
        let assist = A11ySettings.shared.raceAssist
        sim.ballSpeedScale = (volley.book.slowBall || A11ySettings.shared.reduceMotion) ? 0.72 : 1
        sim.autoMove = assist == .oneButton || assist == .auto
        sim.autoJump = A11ySettings.shared.autoJump || assist == .auto          // (auto-hit assist: hits go off at Good timing)
        sim.autoSwitch = volley.book.autoSwitch || sim.autoMove          // (one-button mode always switches for you)
        sim.wideWindow = sim.autoMove || A11ySettings.shared.relaxedTiming          // (a wider Perfect window)
        GameCare.volleySlowScale = 1
        volley.assistFactor = assist == .auto ? 0.5 : 1
        volley.trophies = race.trophies
        volley.wallet = bath.wallet
        volley.partnerName = partner?.name ?? ""
        volley.partnerCharacter = partner?.character
        volley.teamNames = [prof.name, partner?.name ?? ""]
        volley.begin(mode: mode, playerID: id, character: prof.character, name: prof.name, sim: sim)
    }

    // MARK: input

    /// The floating joystick: x toward the screen's right (+x on the court), y toward the camera (+z), magnitude 0...1.
    /// Where the steered body stands on the sand (the stick's mapping is solved there); the middle of his half when there is none.
    private func controlledFloor() -> SIMD2<Float> {
        let i = volley.ui.controlled
        return volley.bodyPos.indices.contains(i) ? SIMD2(volley.bodyPos[i].x, volley.bodyPos[i].z) : SIMD2(-2, 0)
    }
    func volleyStick(_ v: SIMD2<Float>) { guard volley.live else { return }; volley.sim?.setStick(Self.volleyScreenToCourtAt(v, floor: controlledFloor())) }
    /// A 2D input on the SCREEN (x right, y down) becomes a court vector (x along the net line toward the rival, z toward the screen's bottom edge at azimuth 0) for a camera at `azimuth`
    /// (GameCamera.beachViewAzimuth: the eye sits at (sin az, cos az) of the target, so screen-right is (cos az, -sin az) on the court and screen-down, toward the eye, is (sin az, cos az)).
    /// The diagonal view (az about -35 degrees, portrait phone / iPad) is rotated; the side view (a phone held sideways, az 13 degrees) is the old mapping on purpose (identity), so it plays as before.
    /// Pure and static: the capture aid and the tests call it too. Length is kept (a rotation), so a full stick stays full and the aim never reaches further than before.
    ///
    /// ELEVATION (`el`, radians; pi / 2 = looking straight down = no foreshortening, the old behaviour): a camera that looks along the sand at an angle draws a step toward / away from it only
    /// sin(el) as long on the screen as the same step sideways, so a plain rotation sends a 45-degree push 20 to 30 degrees off. The depth part of the screen push is divided by sin(el) first
    /// (and the length restored), so the body's spot moves toward the pushed screen direction on the screen itself, whichever of the eight ways the thumb goes.
    nonisolated static func volleyScreenToCourt(_ v: SIMD2<Float>, azimuth az: Float, elevation el: Float = .pi / 2) -> SIMD2<Float> {
        guard az < -0.3 else { return v }
        var w = v
        let len = simd_length(v), k = max(sinf(el), 0.2)
        if len > 1e-5, k < 0.999 { w = SIMD2(v.x, v.y / k); w *= len / simd_length(w) }
        let c = cosf(az), sn = sinf(az)
        return SIMD2(w.x * c + w.y * sn, -w.x * sn + w.y * c)
    }
    /// The same mapping measured on the REAL camera instead of assumed: the screen push `v` is turned into the court step that moves the spot `floor` toward `v` ON THE SCREEN, by projecting a short step
    /// along the court's x and z from there (GameCamera.screenPoint: perspective, elevation and the drift all included) and solving for the step that lands on `v`. Length is kept (a full stick stays full).
    /// The side view (azimuth > -0.3) keeps the plain identity, and so does any shape the projection cannot solve (nothing on the screen, a flat view): the rotation above is the fallback.
    static func volleyScreenToCourtAt(_ v: SIMD2<Float>, floor: SIMD2<Float>) -> SIMD2<Float> {
        let az = GameCamera.beachViewAzimuth, el = GameCamera.beachViewElevation
        guard GameCamera.beachOn, az < -0.3 else { return v }
        let fallback = volleyScreenToCourt(v, azimuth: az, elevation: el)
        let len = simd_length(v)
        guard len > 1e-5 else { return v }
        let size = CGSize(width: CGFloat(GameCamera.aspect) * 1000, height: 1000), e: Float = 0.3
        guard let p0 = GameCamera.screenPoint(floor: floor, size: size), let px = GameCamera.screenPoint(floor: floor + SIMD2(e, 0), size: size),
              let pz = GameCamera.screenPoint(floor: floor + SIMD2(0, e), size: size) else { return fallback }
        let ax = Float(px.x - p0.x) / e, ay = Float(px.y - p0.y) / e, bx = Float(pz.x - p0.x) / e, by = Float(pz.y - p0.y) / e          // (screen pixels per court unit: columns of the 2x2 Jacobian)
        let det = ax * by - bx * ay
        guard abs(det) > 1e-3 else { return fallback }
        var g = SIMD2((by * v.x - bx * v.y) / det, (-ay * v.x + ax * v.y) / det)
        let gl = simd_length(g)
        guard gl > 1e-6, gl.isFinite else { return fallback }
        g *= len / gl
        return g
    }
    /// The Hit button went down (serves / tosses on his serve; otherwise bump, set, spike, dig or block by the situation).
    /// `touched`: when the finger landed (the event's own time), so the grade is taken at the touch and not at the next sim step.
    func volleyTap(touched: Date? = nil) {
        guard volley.live else { return }
        var lag: Float = 0
        if let touched, volley.lastStepMedia > 0 {
            let touchMedia = CACurrentMediaTime() - Date().timeIntervalSince(touched)
            lag = Float(touchMedia - volley.lastStepMedia)      // + : the touch came after the last step, so the ball has moved on since
        }
        volley.sim?.tap(lag: lag)
    }
    /// A swipe on the Hit button: where the hit is aimed (nil: auto-aim to the open spot).
    func volleyAim(_ a: SIMD2<Float>?) { guard volley.live else { return }; volley.sim?.setAim(a.map { simd_clamp(Self.volleyScreenToCourtAt($0, floor: SIMD2(1.7, 0)), SIMD2(repeating: -1), SIMD2(repeating: 1)) }) }          // (the thumb's way on the screen = the ball's way on the court; see volleyScreenToCourt)
    /// Spoken only: who won the point ("Berry and Moss"; "you" / "them" if the names are not known).
    func volleyPointNames(_ team: Int) -> String {
        let raw = team == 0 ? [volley.playerName, volley.partnerName] : volley.opponentNames
        let n = raw.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        return n.isEmpty ? (team == 0 ? "you" : "them") : n.joined(separator: " and ")
    }
    /// Double-tap on one of your two Jelbies.
    func volleySwitch(to i: Int) { guard volley.live else { return }; volley.sim?.switchTo(i, manual: true); volley.refreshUI() }

    // MARK: the world swaps (under the white)

    private func volleySwap(_ dest: VolleyFlow.Dest) {
        let w = volleyWork
        switch dest {
        case .beach:
            w.roster = raceBook.actors
            guard !w.roster.isEmpty else { return }
            let pid = volley.playerID
            var parts: [Int] = [pid]
            if let p = w.partnerID { parts.append(p) }
            w.participants = Set(parts)
            w.homes = [:]; w.autonomy = [:]; w.arena = [:]
            for a in w.roster where w.participants.contains(a.id) {          // (a housemate who stays home is never touched: no abort, no autonomy change, no new spot)
                guard let b = a.brain else { continue }
                w.homes[a.id] = a.floor; w.autonomy[a.id] = b.autonomy; w.arena[a.id] = a.sim.arenaRadius
                b.abortAll(a.sim, a.skinner)
                b.commandedIdle = nil; b.commandedDecor = nil; b.commandedFlip = false
                b.autonomy = false
            }
            RoomLayout.apply(RoomCatalog.beach)
            GameCamera.configureBeach()
            VolleyDrive.viewAzimuth = GameCamera.beachViewAzimuth          // (the camera in use is the beach's from this step on: the bodies stand at its heading through the arrive fade and the coach card, not at the side view's)
            syncDecor()
            // the visitors: the opponents (and a partner when the Jelbie plays alone)
            var bodies: [JellyActor] = [w.roster[pid]]
            var names: [String] = []
            if case .match = volley.mode {
                var rng = ParkRandom(w.pendingSeed &+ 77)
                let friend = volleyParkFriend()
                var pool = Self.volleyOpponentPool(stock: ParkPool.all(reserved: ParkBook.reservedNames()), book: parkBook.visitors).filter { $0.id != friend?.id && $0.species == nil }
                for i in stride(from: pool.count - 1, to: 0, by: -1) { pool.swapAt(i, Int(rng.next() % UInt64(i + 1))) }
                let specs = (w.partnerID == nil ? friend.map { [$0] } ?? [] : []) + Array(pool.prefix(2))
                let vis = parkBook.spawn?(specs, specs.indices.map { SIMD2<Float>(40 + Float($0) * 3, 0) }) ?? []
                w.visitors = zip(vis, specs).map { ($0.0, $0.1) }
                if let p = w.partnerID { bodies.append(w.roster[p]) } else if let v = vis.first { bodies.append(v) }
                let opp = w.partnerID == nil ? Array(vis.dropFirst()) : vis
                bodies.append(contentsOf: opp.prefix(2))
                names = specs.suffix(2).map(\.name)
                if w.partnerID == nil, let s = specs.first { volley.partnerName = s.name }
            }
            volley.opponentNames = names
            w.players = bodies
            for (i, a) in bodies.enumerated() {
                let team = i / 2
                let x = VolleyTuning.startX[min(i, 3)]
                let z = VolleyTuning.startZ[min(i, 3)]
                a.sim.arenaRadius = .infinity
                rehome(a, at: SIMD2(x, z))
                a.brain?.volleyBegin(sim: a.sim, skinner: a.skinner, x: x, z: z, side: team == 0 ? 1 : -1)
                a.skinner.jelly.reset()
            }
            w.lastScore = [0, 0]
        case .home:
            VolleyDrive.viewAzimuth = VolleyDrive.defaultAzimuth
            GameCare.volleySlowScale = 1; w.slowLeft = 0
            for a in w.players { a.brain?.volleyEnd(sim: a.sim, skinner: a.skinner) }
            for v in w.visitors { visitorPutAway(v.actor) }
            w.visitors = []
            parkBook.clear?()
            RoomLayout.apply(RoomCatalog.def(store.currentRoom))
            GameCamera.endBeach(count: max(jellies.count, 1))
            if GameCamera.refreshRoam(aspect: GameCamera.aspect) != nil {
                for a in w.roster where (w.arena[a.id] ?? a.sim.arenaRadius).isFinite { a.sim.arenaCenter = GameCamera.arenaCenter; a.sim.arenaRadius = GameCamera.arenaRadius }
            }
            syncDecor()
            var taken: [SIMD2<Float>] = []
            let atHome = w.roster.filter { !w.participants.contains($0.id) }.map(\.floor)          // (housemates who never left: nobody lands on one)
            for a in w.roster where w.participants.contains(a.id) {
                guard let brain = a.brain else { continue }
                var spot = w.homes[a.id] ?? Self.greetSpot(a.id)
                if atHome.contains(where: { simd_distance($0, spot) < 0.75 }) {
                    spot = [SIMD2<Float>(-1.6, 0.4), SIMD2(1.6, 0.4), SIMD2(0, -1.0), SIMD2(-1.8, -1.2)].first { s in !atHome.contains { simd_distance($0, s) < 1.2 } && !taken.contains { simd_distance($0, s) < 1.5 } } ?? spot
                }
                if taken.contains(where: { simd_distance($0, spot) < 1.5 }) {
                    spot = [SIMD2<Float>(-1.6, 0.4), SIMD2(1.6, 0.4), SIMD2(0, -1.0), SIMD2(-1.8, -1.2)].first { s in !taken.contains { simd_distance($0, s) < 1.5 } } ?? spot
                }
                spot = brain.fixed(spot)
                taken.append(spot)
                rehome(a, at: spot)
                brain.autonomy = w.autonomy[a.id] ?? true
                brain.idleBlocked = false
                brain.restTimer = 2
                a.sim.arenaRadius = w.arena[a.id] ?? a.sim.arenaRadius
            }
            w.participants = []; w.players = []
        }
    }

    // MARK: per fixed step

    func tickVolley(_ actors: [JellyActor], dt: Float) {
        let w = volleyWork
        if volley.active { VolleyDrive.viewAzimuth = GameCamera.beachOn ? GameCamera.beachViewAzimuth : VolleyDrive.defaultAzimuth; if GameCamera.beachOn { VolleyTuning.designAz = GameCamera.beachViewAzimuth } }          // (before every early return below: the arrive fade, the coach card and "Go home?" stand at the heading of the camera in use)
        #if targetEnvironment(simulator)
        if Self.startVolleyPending, !volley.active, w.wait == nil {          // capture aid: `-StartVolley 1` match
            Self.startVolleyFrames += 1
            if Self.startVolleyFrames > 120 {
                if let why = volleyBlocker(jelly: 0, match: true) { if focus.isActive, Self.startVolleyFrames % 240 == 0 { release() }          // (capture aid: a close-up held from the launch is let go)
                    if Self.startVolleyFrames % 120 == 0 { volleyAidLog("STARTVOLLEY blocked: \(why)\n") } }          // (retries every step until the room allows it)
                else {
                    Self.startVolleyPending = false
                    startVolley(jelly: 0, mode: .match(VolleyDev.string(forKey: "VolleyTier").flatMap(VolleyTier.init(rawValue:)) ?? volley.book.chosen), seed: UInt64(max(VolleyDev.integer(forKey: "VolleySeed"), 1)))
                }
            }
        }
        #endif
        if var wt = w.wait {
            wt.age += dt
            let going = volleyGoing(wt.id, mode: wt.mode)
            let sleeping = actors.filter { going.contains($0.id) && ($0.brain?.isSleeping ?? false) }
            if wt.age > 1.5, wt.age.truncatingRemainder(dividingBy: 1) < dt { for a in sleeping { a.brain?.sleepWake(groggy: false, fast: true) } }
            if wt.age > 8 { for a in sleeping { if let b = a.brain { b.abortAll(a.sim, a.skinner); b.idleReset(a.skinner) } } }
            if sleeping.isEmpty || wt.age > 8.5 { w.wait = nil; beginVolley(jelly: wt.id, mode: wt.mode, seed: w.pendingSeed) } else { w.wait = wt }
        }
        volley.step(dt: dt)
        guard volley.active else { return }
        for a in actors where volleyGoing(volley.playerID, mode: volley.mode).contains(a.id) { a.brain?.sleepLocked = true }          // (the players only: a housemate is never touched)
        guard volley.inScene, var s = volley.sim, !w.players.isEmpty else { return }
        for v in w.visitors { visitorLook(v.actor, v.spec, dt: dt) }          // (their species signature every step: serve waits, between points, the results)
        // the ambience under the music
        w.ambT += dt
        if w.ambT > 1 { w.ambT = 0; AudioHub.shared.beachAmbience(volley.phase != .leaveOut) }
        if volley.phase != .playing {
            for (i, a) in w.players.enumerated() where i < s.players.count { a.brain?.volleyWant(x: s.players[i].x, z: s.players[i].z, speed: s.players[i].stats.speed); s.setCrown(i, volleyCrown(a)) }
            s.placeBallOnHead()          // (under the fade the ball already rests on the first server's head: it never hangs in the air)
            volley.sim = s
            return
        }
        #if targetEnvironment(simulator)
        if volley.coachPending, VolleyDev.string(forKey: "VolleyDemo") != nil { volley.skipCoach() }          // capture aid: a demo run needs no card
        #endif
        if volley.coachPending { return }          // the first-match card holds the match still, like the race's card holds its countdown
        if forfeitAsk { return }          // the "Go home?" card holds the match still (ball, score, clocks)
        // where the soft bodies are
        #if targetEnvironment(simulator)
        var faceLogNow = false          // measuring aid `-VolleyFaceLog 1` (with `-VolleyAidLog <path>`): every player's heading, 4 times a second
        if VolleyDev.bool(forKey: "VolleyFaceLog"), Date().timeIntervalSince1970 - GameCare.faceLogLast >= 0.25 { faceLogNow = true; GameCare.faceLogLast = Date().timeIntervalSince1970 }
        #endif
        for (i, a) in w.players.enumerated() where i < s.players.count {
            guard let b = a.brain else { continue }
            let sb = a.sim, c = sb.centroid()
            var top: Float = 0
            s.setSamples(i) { arr in
                arr.removeAll(keepingCapacity: true)
                var p = 0
                while p < sb.n { let y = sb.x[3 * p + 1]; arr.append(SIMD2(sb.x[3 * p], y)); top = max(top, y); p += 4 }
            }
            s.setBody(i, x: c.x, z: c.z, lift: max(0, c.y - sb.restCentroid.y), top: top, grounded: b.volley.phase != .air, yaw: b.yaw)
            s.setCrown(i, volleyCrown(a))
            #if targetEnvironment(simulator)
            if b.volley.finished, BlobBrain.spikeLogOn { BlobBrain.aidFile(String(format: "MOVEEND p%d team%d act %@ block %d hit %d wallclock %.3f", i, s.players[i].team, "\(s.players[i].act)", b.volley.block ? 1 : 0, b.volley.hit ? 1 : 0, Date().timeIntervalSince1970) + "\n") }          // (measuring aid with -VolleyHitLog: every jump / dive that ends, and whether the ball was touched in it; the misses)
            #endif
            #if targetEnvironment(simulator)
            if faceLogNow {
                let pl = s.players[i], bp = s.ball.pos, bz = s.ball.z, hd = b.volley.vis
                func off(_ t: Float) -> Float { abs(atan2f(sinf(hd - t), cosf(hd - t))) }
                let net: Float = pl.x < 0 ? .pi / 2 : -.pi / 2, bl = atan2f(bp.x - pl.x, bz - pl.z)
                BlobBrain.aidFile(String(format: "FACE t%.2f p%d team%d x%.2f z%.2f head%.0f offNet%.0f offBall%.0f OFFCOURT%d\n", Date().timeIntervalSince1970, i, pl.team, pl.x, pl.z, hd * 180 / .pi, off(net) * 180 / .pi, off(bl) * 180 / .pi, off(net) > .pi / 2 && off(bl) > .pi / 2 ? 1 : 0))
            }
            #endif
            if b.volley.finished { s.bodyDone(i) }
            else if b.volley.phase == .ground, s.players[i].act != .stand, s.players[i].actT > 0.3 { s.bodyDone(i) }
        }
        for team in 0..<2 where w.players.count >= 4 && s.players.count >= 4 && VolleyTuning.keepApart {          // each Jelbie knows where his partner's body is (his steps, jumps and dives keep clear of it)
            let a = team * 2, b = a + 1
            w.players[a].brain?.volley.mate = SIMD2(s.players[b].x, s.players[b].z)
            w.players[b].brain?.volley.mate = SIMD2(s.players[a].x, s.players[a].z)
        }
        #if targetEnvironment(simulator)
        volleyDemo(&s)
        volleyGapAid(s)
        if VolleyDev.object(forKey: "VolleyLandscape") != nil, !w.rotated {          // capture aid: `-VolleyLandscape 1` the court on its side, `0` upright again
            w.rotated = true
            (UIApplication.shared.connectedScenes.first as? UIWindowScene)?.requestGeometryUpdate(.iOS(interfaceOrientations: VolleyDev.bool(forKey: "VolleyLandscape") ? .landscapeRight : .portrait))
        }
        #endif
        s.tick(dt: dt)
        let events = s.takeEvents()
        for (i, a) in w.players.enumerated() where i < s.players.count {
            a.brain?.volleyWant(x: s.players[i].wantX, z: s.players[i].wantZ, speed: s.players[i].stats.speed)
            a.brain?.volley.restYaw = s.players[i].faceGoal ?? VolleySim.restYaw(team: s.players[i].team)          // (he looks at the ball while it is his to play)
            a.brain?.volley.taking = s.taker.indices.contains(s.players[i].team) && s.taker[s.players[i].team] == i
            a.brain?.volley.holding = s.ballOnHead && i == s.servingPlayer          // (the server stands steady while the serve ball rests on his head: no ready bounce, no planting dip)
        }
        for e in events { applyVolley(e, &s) }
        #if targetEnvironment(simulator)
        if BlobBrain.spikeLogOn, s.rollSerial != w.rollSeen { w.rollSeen = s.rollSerial; volleyAidLog(String(format: "ROLL p%d why %@ clock %.3f ball(%.2f,%.2f,%.2f) lastKind %@ lastHitBy p%d\n", s.lastRollPlayer, s.lastRollWhy, s.clock, s.lastRollBall.x, s.lastRollBall.y, s.lastRollBall.z, "\(s.lastKind)", s.lastHit)) }
        #endif
        let flight = s.ballFlight()          // (one ball flight a step, shared by every body's plan)
        for (i, a) in w.players.enumerated() where i < s.players.count {          // (the contact plan: where and when the ball meets each body that has begun a move; refreshed every step)
            guard let b = a.brain else { continue }
            b.volley.serving = s.lastHit < 0 && i == s.servingPlayer && s.phase == .rally
            if s.players[i].cooldown <= 0, s.players[i].act != .stand, var pl = s.predictContact(i, flight: flight) { if let old = b.volley.plan, old.kind == pl.kind { pl.eta0 = old.eta0 }; b.volley.plan = pl } else { b.volley.plan = nil }          // (a standing body's plan stays off here: the standing hits are another branch's)
        }
        // the slow beat of a match-point spike (real time: 0.6 s at 0.3x)
        if w.slowLeft > 0 { w.slowLeft -= dt / max(GameCare.volleySlowScale, 0.1); if w.slowLeft <= 0 { GameCare.volleySlowScale = 1 } }
        volley.bodyPos = w.players.enumerated().compactMap { i, a in i < s.players.count ? SIMD3(s.players[i].x, s.players[i].top, s.players[i].z) : nil }
        volley.sim = s
        volley.lastStepMedia = CACurrentMediaTime()
        // juice state: the trail of a fast ball, ageing sand puffs, the camera's drift toward the action
        let reduce = A11ySettings.shared.reduceMotion
        if hypot(s.ball.vel.x, s.ball.vel.y) > 5.5, s.phase == .rally, !reduce { w.trail.append(SIMD3(s.ball.pos.x, s.ball.pos.y, s.ball.z)); if w.trail.count > 6 { w.trail.removeFirst() } }
        else if !w.trail.isEmpty { w.trail.removeFirst() }
        for k in w.puffs.indices { w.puffs[k].age += dt }
        w.puffs.removeAll { $0.age > 0.6 }
        let want: Float = reduce ? 0 : max(-0.2, min(0.2, s.ball.pos.x * 0.05))
        w.nudge += (want - w.nudge) * min(1, dt * 1.5)
        w.switchPop = max(0, w.switchPop - dt * 3)
        GameCamera.beachNudge = w.nudge
        // the serve frame: until the serve is struck the camera slides sideways just enough to keep the server, his ring and his tossed ball (and, in the rival's serve, our own two Jelmiko) inside the picture, and slides back as a smooth spring right after the strike, well before the ball reaches the net.
        // Reduce Motion: the same frame as a CUT (the fixed slide, in and out in one frame; no slide), and the rally picture is the same one as everybody's.
        let panWant: Float = GameCamera.beachServePanWant(sim: s, aspect: GameCamera.aspect, still: reduce)
        #if targetEnvironment(simulator)
        let oldPan = w.servePan
        #endif
        GameCamera.beachServeApply(&w.servePan, vel: &w.servePanVel, want: panWant, dt: dt, cut: reduce)
        #if targetEnvironment(simulator)
        if VolleyDev.object(forKey: "VolleyAidLog") != nil, s.lastHit < 0, s.phase == .serveWait || s.phase == .rally, Int(s.clock * 2) != w.demoStage2 {          // capture aid: the server's real spot and the pan, twice a second until the serve is struck
            w.demoStage2 = Int(s.clock * 2); let sp = s.players[s.servingPlayer]
            volleyAidLog(String(format: "SERVEFRAME t=%.1f server %d x %.2f z %.2f nudge %.3f want %.3f pan %.3f aspect %.3f\n", s.clock, s.servingPlayer, sp.x, sp.z, w.nudge, panWant, w.servePan, GameCamera.aspect))
        }
        #endif
        #if targetEnvironment(simulator)
        if VolleyDev.object(forKey: "VolleyAidLog") != nil {          // capture aid: when the serve is struck and when the served ball is over the net, with the pan then
            if w.serveLog == 0, s.lastHit >= 0, s.rallyHits <= 1 { w.serveLog = 1; w.struckAt = s.clock; w.logRecvMin = 9; w.logPeakSpeed = 0; w.logInSince = -1; volleyAidLog(String(format: "SERVEFRAME struck t=%.2f team %d pan %.3f lift %.3f\n", s.clock, s.players[s.servingPlayer].team, w.servePan, w.serveLift)) }
            else if w.serveLog == 1, abs(s.ball.pos.x) < 0.3 { w.serveLog = 2; volleyAidLog(String(format: "SERVEFRAME net t=%.2f (%.2f s after the strike) pan %.4f lift %.4f vel %.3f peakspeed %.2f u/s receivers worst margin %.1f%% fully in at %.2f s\n", s.clock, s.clock - w.struckAt, w.servePan, w.serveLift, w.servePanVel, w.logPeakSpeed, w.logRecvMin * 100, w.logInSince)) }
            if s.phase == .pointPause || s.phase == .serveWait || s.phase == .intro { w.serveLog = 0 }
        }
        #endif
        let liftWant: Float = GameCamera.beachServeLiftWant(sim: s, aspect: GameCamera.aspect, still: reduce)
        GameCamera.beachServeApply(&w.serveLift, vel: &w.serveLiftVel, want: liftWant, dt: dt, cut: reduce)
        GameCamera.beachServePan = w.servePan; GameCamera.beachServeLift = w.serveLift
        #if targetEnvironment(simulator)
        if VolleyDev.object(forKey: "VolleyAidLog") != nil, w.serveLog == 1 {          // capture aid: from the strike to the net, how far the receivers are inside the frame and how fast the camera slides
            let who: [GameCamera.BodySpot] = s.players.indices.filter { s.players[$0].team != s.players[s.servingPlayer].team }.map { (s.players[$0].x, s.players[$0].z, false) }
            let corners = GameCamera.beachCornerMargin(aspect: GameCamera.aspect, x: s.players[s.servingPlayer].team == 0 ? 3.0 : -3.0)
            let m = GameCamera.beachSideMargins(who, aspect: GameCamera.aspect)
            w.logRecvMin = min(w.logRecvMin, m.left, m.right, corners); w.logPeakSpeed = max(w.logPeakSpeed, abs(w.servePan - oldPan) / max(dt, 0.001))
            if w.logInSince < 0, min(m.left, m.right) >= 0 { w.logInSince = s.clock - w.struckAt }
        }
        #endif
        GameCamera.beachRallyStep(inPlay: s.phase == .rally && !reduce, dt: dt)          // rally framing study (-VolleyCam e / f, simulator only; no effect otherwise)
        if s.phase == .over { volley.settle() }
        volley.refreshUI()
    }

    /// The top of a body's head as the serve ball sees it (world x, y, z): the highest point of the soft skin (the middle of the points within 2 cm of it, so it does not jitter between
    /// particles), or the top of the hat when one is worn (the highest point of what the wardrobe drew for him last frame, over the same axis). Every particle is read, not every fourth.
    func volleyCrown(_ a: JellyActor) -> SIMD3<Float> {
        let sb = a.sim
        var top = -Float.infinity
        for p in 0..<sb.n { top = max(top, sb.x[3 * p + 1]) }
        var sum = SIMD2<Float>.zero, n: Float = 0
        for p in 0..<sb.n where sb.x[3 * p + 1] > top - 0.02 { sum += SIMD2(sb.x[3 * p], sb.x[3 * p + 2]); n += 1 }
        let skin = SIMD3<Float>(sum.x / max(n, 1), top, sum.y / max(n, 1))
        if let hat = volleyHatTop(a.id), hat > skin.y { return SIMD3(skin.x, hat, skin.z) }
        return skin
    }

    /// The top of the hat Jelly `id` wears, from the last wardrobe frame's boxes (one per Jelly that had something drawn, in body order). nil when he wears no hat.
    func volleyHatTop(_ id: Int) -> Float? {
        guard wardrobe.shown(id, .head) != nil else { return nil }
        var k = 0
        for i in 0..<id { if let s = wardrobe.slot(i), s.items.values.contains(where: { $0.scale > 0.001 && $0.look != nil }) || s.bib != nil { k += 1 } }
        let b = wardrobe.lastBounds
        return b.indices.contains(k) ? b[k].hi.y : nil
    }

    private func applyVolley(_ e: VolleyEvent, _ s: inout VolleySim) {
        let w = volleyWork
        func body(_ i: Int) -> JellyActor? { w.players.indices.contains(i) ? w.players[i] : nil }
        let now = CACurrentMediaTime()
        #if targetEnvironment(simulator)
        if VolleyDev.object(forKey: "VolleyLog") != nil { print("VOLLEYEV \(e)") }
        #endif
        switch e {
        case .jump(let i, let dx, let dz, let apex, let block): if let a = body(i) { a.brain?.volleyJump(sim: a.sim, dx: dx, dz: dz, apex: apex, block: block) }
        case .spike(let i):
            body(i)?.brain?.volleySpike()
            #if targetEnvironment(simulator)
            body(i)?.brain?.volley.trigClock = s.clock
            #endif
        case .face(let i, let yaw): body(i)?.brain?.volley.faceYaw = yaw
        case .dive(let i, let dir):
            if let a = body(i) { a.brain?.volleyDive(sim: a.sim, dir: dir) }
            if s.players.indices.contains(i) { w.puffs.append((s.players[i].x + dir * 0.5, s.players[i].z, 0, 1.0)) }
        case .serveToss: AudioHub.shared.play(.whistle, volume: 0.35, rate: 1.3)
        case .contact(let i, let kind, let quality, let point, let normal, let speed):
            guard let a = body(i) else { return }
            #if targetEnvironment(simulator)
            if let b = a.brain, s.players.indices.contains(i) {          // measuring aid: where the ball was from the hitter's heading when the touch began (0 = dead ahead, 180 = behind his back)
                let d = SIMD2(s.contactBall.x - s.players[i].x, s.contactBall.z - s.players[i].z), l = simd_length(d)
                let ang = l < VolleyTuning.overheadRadius ? 0 : acosf(max(-1, min(1, simd_dot(VolleySim.forward(b.yaw), d / l)))) * 180 / .pi
                volleyAidLog(String(format: "TOUCH p%d %@ angle %.0f off %.2f t %.2f\n", i, "\(kind)", ang, l, s.clock))
            }
            #endif
            #if targetEnvironment(simulator)
            if BlobBrain.spikeLogOn, let b = a.brain, s.players.indices.contains(i) {
                let pre = s.contactBall, post = SIMD3(s.ball.pos.x, s.ball.pos.y, s.ball.z)
                b.spikeLogHit(sim: a.sim, pre: pre, post: post, extra: String(format: "p%d team%d depth %.3f act %@ kind %@ q %@ trig->hit %.3f moveT %.3f actT %.3f planEta %.3f planEta0 %.3f planErr %.3f planPred %d src %@ out(%.2f,%.2f,%.2f) pre(%.2f,%.2f,%.2f) tf %.2f tgt(%.2f,%.2f) wallclock %.3f", i, s.players[i].team, abs(pre.z - s.players[i].z), "\(s.players[i].act)", "\(kind)", "\(quality)", s.clock - b.volley.trigClock, s.players[i].moveT, s.players[i].actT, Float(b.volley.plan?.eta ?? -1.0), Float(b.volley.plan?.eta0 ?? -1.0), Float(b.volley.plan.map { simd_length($0.point - pre) } ?? -1.0), (b.volley.plan?.predicted ?? false) ? 1 : 0, s.lastHitZone ? "ZONE" : "samples", s.ball.vel.x, s.ball.vel.y, s.ball.vz, pre.x, pre.y, pre.z, s.solvedTF, s.solvedTarget.x, s.solvedTarget.y, Date().timeIntervalSince1970))
            }
            if BlobBrain.spikeLogOn, w.players.count >= 4, s.players.indices.contains(i) {          // measuring aid: body to body at the hit, the hitter and his team-mate (soft-body centres and the sim's own spots, x-z, in world units; a body is ~1.1 wide)
                let m = i ^ 1, ca = w.players[i].sim.centroid(), cm = w.players[m].sim.centroid()
                volleyAidLog(String(format: "MATES p%d team%d kind %@ act %@ mateAct %@ soft %.3f simspot %.3f wallclock %.3f\n", i, s.players[i].team, "\(kind)", "\(s.players[i].act)", "\(s.players[m].act)", hypotf(ca.x - cm.x, ca.z - cm.z), hypotf(s.players[i].x - s.players[m].x, s.players[i].z - s.players[m].z), Date().timeIntervalSince1970))
            }
            #endif
            a.brain?.volleyImpact(sim: a.sim, kind: kind, quality: quality, ball: point + normal * VolleyTuning.ballR * 0.65, normal: normal, speed: speed)
            let big = kind == .spike || kind == .block
            AudioHub.shared.play(big ? .volleySpike : .volleyBonk, jelly: a.id, x: point.x, volume: min(1.1, 0.6 + speed * 0.08))
            if i == s.controlled { touchPlay?.haptics.transient(now: now, intensity: big ? 0.9 : quality == .perfect ? 0.8 : 0.6, sharpness: big ? 0.7 : 0.4) }
        case .perfectTap(let i):
            if i == s.controlled {
                AudioHub.shared.play(.select, volume: 0.55, rate: 2.0)
                touchPlay?.haptics.transient(now: now, intensity: 0.9, sharpness: 0.9)
            }
        case .switched(let to, let auto):
            AudioHub.shared.play(.select, volume: 0.5, rate: 1.4)
            touchPlay?.haptics.transient(now: now, intensity: 0.45, sharpness: 0.6)
            let name = volley.teamNames.indices.contains(to) && !volley.teamNames[to].isEmpty ? volley.teamNames[to] : "your teammate"
            A11yEvents.say("Control switched to \(name)", .normal)
            if !auto {          // a double-tap switch: the ring swells over him (no hop: a jump pressed right after the switch must be accepted)
                w.switchPop = 1
            }
        case .call(let i):
            AudioHub.shared.play(.select, volume: 0.35, rate: 1.9)
            volley.callUntil[i] = now + 1.1
        case .feedback(let text, let tone):
            if tone == 1 || tone == 3 { A11yEvents.say(text, .low) }
        case .combo:
            AudioHub.shared.play(.sparkle, volume: 0.9)
            touchPlay?.haptics.transient(now: now, intensity: 1.0, sharpness: 0.8)
        case .slowMo:
            if !A11ySettings.shared.reduceMotion { GameCare.volleySlowScale = 0.3; w.slowLeft = 0.6 }
        case .touchCount(let team, let count):
            if team == 0 { A11yEvents.say("Touch \(count) of 3", .low) }
        case .fault: AudioHub.shared.play(.whistle, volume: 0.5)
        case .bounce(let x):
            AudioHub.shared.play(.volleyLand, x: x, volume: 0.6)
            w.puffs.append((x, s.ball.z, 0, 0.7))
        case .net:
            #if targetEnvironment(simulator)
            if BlobBrain.spikeLogOn { volleyAidLog(String(format: "NETHIT clock %.3f ball(%.2f,%.2f,%.2f)\n", s.clock, s.ball.pos.x, s.ball.pos.y, s.ball.z)) }
            #endif
            AudioHub.shared.play(.wobble, volume: 0.5)
        case .point(let team, let out):
            #if targetEnvironment(simulator)
            if BlobBrain.spikeLogOn { volleyAidLog(String(format: "POINT team %d out %d clock %.3f ball(%.2f,%.2f,%.2f) lastKind %@ lastHitBy p%d touches %d\n", team, out ? 1 : 0, s.clock, s.ball.pos.x, s.ball.pos.y, s.ball.z, "\(s.lastKind)", s.lastHit, s.rallyHits)) }
            #endif
            AudioHub.shared.play(.volleyPoint)
            AudioHub.shared.play(.whistle, volume: 0.5)
            for (i, a) in w.players.enumerated() where i / 2 == 1 - team { a.brain?.volleySad() }          // (the team that lost the point sags a little; the winners cheer on `.cheer`)
            A11yEvents.say(String(format: "%@%@. %d to %d.", "Point to \(volleyPointNames(team))", out ? ", out" : "", s.score[0], s.score[1]), .high)
        case .cheer(let team):
            for (i, a) in w.players.enumerated() where i / 2 == team { a.brain?.volleyCheer(sim: a.sim) }
        case .serveReady(let p):
            if p < 2 { A11yEvents.say("Your serve. Tap Hit to toss, tap again at the top", .normal) }
        case .matchOver(let winner):
            if winner == 0 { volley.celebrateWin(); fireGrandChampionConfetti() }          // a win: the race win's results jingle + confetti burst (same calls as GameCare+Race.swift:426); a loss stays as it was
        }
    }

    // MARK: the ball (animating decor)

    func refreshVolleyBall(_ room: RoomRenderer) -> Bool {
        let w = volleyWork
        guard volley.inScene, let s = volley.sim else {
            if w.ballShown { room.setDecorActive(RoomMesh()); w.ballShown = false }
            return false
        }
        let b = RoomMeshBuilder()
        b.material = .plain
        func add(_ m: RoomMesh) {
            let off = UInt32(b.mesh.vertices.count)
            b.mesh.vertices.append(contentsOf: m.vertices); b.mesh.indices.append(contentsOf: m.indices.map { $0 + off })
        }
        VolleyBallMesh.shadow(x: s.ball.pos.x, z: s.ball.z, height: s.ball.pos.y, into: b)
        if let r = s.ring, s.phase == .rally, !s.hitDimmed { VolleyBallMesh.timingRing(r, time: s.clock, into: b) }          // (no closing ring while a tap is left to his partner: it would promise a hit)
        add(VolleyBallMesh.build(centre: SIMD3(s.ball.pos.x, s.ball.pos.y, s.ball.z), spin: s.ball.spin))
        if !w.trail.isEmpty { VolleyBallMesh.trail(w.trail, into: b) }
        for pf in w.puffs { VolleyBallMesh.puff(x: pf.x, z: pf.z, age: pf.age / 0.6, size: pf.size, into: b) }
        // the control ring under the Jelbie you steer, and an arrow over him
        if s.phase != .over, s.players.indices.contains(s.controlled) {
            let p = s.players[s.controlled]
            VolleyBallMesh.controlMark(x: p.x, z: p.z, top: p.top, time: s.clock, pop: w.switchPop, into: b)
        }
        room.setDecorActive(b.mesh)
        w.ballShown = true
        return true
    }
}

extension GameCare {
    /// Capture aid (the simulator only): `-VolleySlow 0.15` slows the court's time; `-VolleyDemo rally|bonk|spike|dig|serve|cheer|sprint` plays one move over and over for the review sheet.
    nonisolated(unsafe) static let volleyTimeScale: Float = { let v = Float(VolleyDev.double(forKey: "VolleySlow")); return v > 0 ? v : 1 }()
    /// The match-point slow beat (0.3 for a moment), multiplied into the court's time.
    nonisolated(unsafe) static var volleySlowScale: Float = 1

    #if targetEnvironment(simulator)
    /// Where the capture aids print: the file named by `-VolleyAidLog <path>` (appended to), else stderr.
    func volleyAidLog(_ line: String) {
        if let path = VolleyDev.string(forKey: "VolleyAidLog") {
            if !FileManager.default.fileExists(atPath: path) { FileManager.default.createFile(atPath: path, contents: nil) }
            if let h = FileHandle(forWritingAtPath: path) { h.seekToEndOfFile(); h.write(Data(line.utf8)); try? h.close() }
        } else { FileHandle.standardError.write(Data(line.utf8)) }
    }

    /// Capture aid: `-VolleyGap 1` tracks the least centre-to-centre distance of each team's two real soft bodies (a body is ~1.1 wide) and prints it every 2 s, with the
    /// wall-clock time of each second's closest moment when it is under 1.8 (to find the frames in a screen recording).
    func volleyGapAid(_ sim: VolleySim) {
        guard VolleyDev.bool(forKey: "VolleyGap"), volley.bodyPos.count >= 4 else { return }
        let w = volleyWork
        for team in 0..<2 {
            let a = volley.bodyPos[team * 2], b = volley.bodyPos[team * 2 + 1]
            let d = hypotf(a.x - b.x, a.z - b.z)
            w.gapMin[team] = min(w.gapMin[team], d)
            if d < w.gapWindow[team], sim.players.count >= 4 {
                let p = sim.players[team * 2], q = sim.players[team * 2 + 1]
                w.gapNote[team] = "acts \(p.act)/\(q.act) bodies (\(a.x), \(a.z)) (\(b.x), \(b.z)) wants (\(p.wantX), \(p.wantZ)) (\(q.wantX), \(q.wantZ)) phase \(sim.phase)"
            }
            w.gapWindow[team] = min(w.gapWindow[team], d)
        }
        w.gapTick += 1
        if w.gapTick % 60 == 0 {
            for team in 0..<2 where w.gapWindow[team] < 1.8 { volleyAidLog("VOLLEYCLOSE t=\(Date().timeIntervalSince1970) team=\(team) d=\(w.gapWindow[team]) \(w.gapNote[team])\n") }
            w.gapWindow = [.infinity, .infinity]
        }
        if w.gapTick % 120 == 0 { volleyAidLog("VOLLEYGAP min ours=\(w.gapMin[0]) theirs=\(w.gapMin[1]) (body width 1.1)\n") }
    }

    func volleyDemo(_ s: inout VolleySim) {
        guard let k = VolleyDev.string(forKey: "VolleyDemo"), s.players.indices.contains(s.controlled) else { return }
        let w = volleyWork
        let p = s.players[s.controlled]
        switch k {
        case "rally":          // both teams play themselves (the assists), for the review frames
            s.autoMove = true; s.autoJump = true
            if s.waitingToServe, s.servingPlayer == s.controlled { s.tap() }          // (his own serve: toss, then the serve at the top)
            if s.phase == .rally, p.act == .stand, let r = s.ring, abs(r.tau - r.lead) < 0.03, s.hitLabel == "Serve!" { s.tap() }
        case "servewalk":          // walks out behind the line and waits there with the ball (capture mode)
            break          // (nothing to do: the player walks out behind the line by himself and waits there with the ball)
        case "sideout":          // `-VolleyDemo sideout`: they win the first point, we win the second: the serve comes back to us and our partner walks out to the line (capture mode)
            if s.waitingToServe, s.servingPlayer == s.controlled, s.serverBehindLine { s.tap() }
            if s.phase == .rally, s.clock - w.demoT > 1.5 { w.demoT = s.clock; if s.score == [0, 0] { s.forcePoint(team: 1) } else if s.score == [0, 1] { s.forcePoint(team: 0) } }
        case "serveblock":          // the player stays inside his court: the toss is refused (capture mode)
            if Int(s.clock * 4) != w.demoStage { w.demoStage = Int(s.clock * 4); volleyAidLog(String(format: "SERVEBLOCK t=%.2f phase=%@ controlled=%d server=%d x=%.2f behind=%d assisted=%d/%d\n", s.clock, "\(s.phase)", s.controlled, s.servingPlayer, s.players[s.servingPlayer].x, s.serverBehindLine ? 1 : 0, s.autoMove ? 1 : 0, s.autoJump ? 1 : 0)) }
            if s.phase == .intro || s.waitingToServe { s.setStick(abs(p.x) > 2.45 ? SIMD2(1, 0) : .zero) }          // (steps in from the back line and stands inside the court)
            if s.waitingToServe, s.servingPlayer == s.controlled { s.tap() }
        case "stickproof":          // `-VolleyDemo stickproof`: four screen drags (right, left, up, down; 1.0 s each, 0.6 s rest between) through the SAME transform the real stick uses; the ball is held high over the rivals' court so the player is free in the rally; logs how far he moved on the court and on the screen
            if s.phase != .rally { s.debugRally(possession: 1, touches: 2) }
            s.debugBall(pos: SIMD2(2.5, 6), vel: .zero, z: 0)
            if s.controlled == s.servingPlayer { s.switchTo(1 - s.controlled, manual: true) }          // (the server stays under his toss until the ball is struck; the partner is free)
            let tt = s.clock.truncatingRemainder(dividingBy: 6.4), seg = Int(tt / 1.6), drag = tt - Float(seg) * 1.6 < 1.0
            let drags: [SIMD2<Float>] = [SIMD2(1, 0), SIMD2(-1, 0), SIMD2(0, -1), SIMD2(0, 1)]          // (screen: x right, y down)
            let az = VolleyDrive.viewAzimuth
            s.setStick(drag ? Self.volleyScreenToCourtAt(drags[seg], floor: SIMD2(p.x, p.z)) : .zero)
            if drag, w.demoStage != seg + 1 { w.demoStage = seg + 1; w.demoPos = SIMD2(p.x, p.z) }
            if !drag, w.demoStage == seg + 1 {
                w.demoStage = 0
                let d = SIMD2(p.x - w.demoPos.x, p.z - w.demoPos.y)
                let sz = CGSize(width: 440, height: 956)          // (the REAL projection of the body's spot before and after the drag, through the camera in use: the direction on the screen, not the rotation the line below assumes)
                if let q0 = GameCamera.screenPoint(floor: w.demoPos, size: sz), let q1 = GameCamera.screenPoint(floor: SIMD2(p.x, p.z), size: sz) {
                    let want = drags[seg], dx = Float(q1.x - q0.x), dy = Float(q1.y - q0.y)
                    var e = abs(atan2f(want.y, want.x) - atan2f(dy, dx)); if e > .pi { e = 2 * .pi - e }
                    volleyAidLog(String(format: "STICKREAL %@ el %.1f real screen move (%.1f, %.1f) px, wanted direction (%.0f, %.0f), off by %.1f deg\n", ["drag right", "drag left", "drag up", "drag down"][seg], GameCamera.beachViewElevation * 180 / .pi, dx, dy, want.x, want.y, e * 180 / .pi))
                }
                volleyAidLog(String(format: "STICKPROOF %@ t %.2f az %.3f phase %@ act %@ moved on the court (%.2f, %.2f) = on the screen: right %.2f down %.2f\n", ["drag right", "drag left", "drag up", "drag down"][seg], s.clock, az, "\(s.phase)", "\(p.act)", d.x, d.y, d.x * cosf(az) - d.y * sinf(az), d.x * sinf(az) + d.y * cosf(az)))
            }
        case "aimproof":          // `-VolleyDemo aimproof`: the four thumb slides on Hit through the real aim transform: where the aimed ball goes on the court (VolleySim.aimTarget: x 0.95 per unit, z 0.9) and on the screen
            if s.clock - w.demoT > 0.5 {
                w.demoT = s.clock
                let az = VolleyDrive.viewAzimuth
                for (n, t) in [("slide right", SIMD2<Float>(1, 0)), ("slide left", SIMD2(-1, 0)), ("slide up", SIMD2(0, -1)), ("slide down", SIMD2(0, 1))] {
                    let a = simd_clamp(Self.volleyScreenToCourtAt(t, floor: SIMD2(1.7, 0)), SIMD2(repeating: -1), SIMD2(repeating: 1))
                    let d = SIMD2(0.95 * a.x, 0.9 * a.y)
                    volleyAidLog(String(format: "AIMPROOF %@ aim (%.2f, %.2f) ball goes court (%.2f, %.2f) on screen: right %.2f down %.2f\n", n, a.x, a.y, d.x, d.y, d.x * cosf(az) - d.y * sinf(az), d.x * sinf(az) + d.y * cosf(az)))
                }
            }
        case "bonk", "spike":
            guard s.phase == .rally else { return }
            let b = s.ball
            s.setStick(SIMD2(max(-1, min(1, (b.pos.x - p.x) / 0.9)), max(-1, min(1, (b.z - p.z) / 0.9))))
            if p.act == .stand, let r = s.ring, abs(r.tau - r.lead) < 0.03 { s.tap() }
        case "spikeset":          // capture aid: `-VolleyDemo spikeset` throws a high set to a net player every 5 s and he spikes it (`-VolleyDemoTeam 0|1|2`: our side with the player's own taps, theirs by the computer, alternating; `-VolleyTapOffset s` taps that many seconds early (-) or late (+) of the ideal moment; `-VolleyTier tidal` so the rivals attack)
            guard s.phase != .intro else { return }
            if s.clock - w.demoT > 5 || w.demoT > s.clock || (s.phase != .rally && s.clock - w.demoT > 1.5) {          // (a point ended: the next set comes at once; the score is wiped so the match never ends)
                w.demoT = s.clock; w.demoStage += 1
                s.score = [0, 0]; s.winner = nil
                let want = VolleyDev.object(forKey: "VolleyDemoTeam") == nil ? 0 : VolleyDev.integer(forKey: "VolleyDemoTeam")
                w.demoTeam = want == 2 ? w.demoStage % 2 : want
                let sd: Float = w.demoTeam == 0 ? -1 : 1
                let k = Float(w.demoStage % 5) - 2
                let bx = w.demoTeam == 0 ? max(-1.9, min(-0.95, p.x + 0.8)) : sd * (1.25 + 0.18 * k)
                s.debugRally(possession: w.demoTeam, touches: 2)
                s.debugBall(pos: SIMD2(bx, 3.0 + 0.12 * k), vel: .zero, z: w.demoTeam == 0 ? max(-0.6, min(0.6, p.z)) : 0.2 * k)
            }
            if w.demoTeam == 1, VolleyDev.bool(forKey: "VolleyBlock"), s.phase == .rally {          // capture aid: `-VolleyBlock 1` with `-VolleyDemoTeam 1`: the player stands at the net and blocks the rivals' spike (taps when the button says Block)
                s.setStick(SIMD2(max(-1, min(1, (-0.9 - p.x) / 0.5)), max(-1, min(1, (s.ball.z - p.z) / 0.5))))
                if s.hitLabel == "Block", p.act == .stand, s.ring.map({ $0.tau - $0.lead < 0.017 }) ?? true { s.tap() }
            }
            if w.demoTeam == 0, s.phase == .rally {
                let b = s.ball
                let tx = s.ring?.x ?? b.pos.x, tz = s.ring?.z ?? b.z
                s.setStick(SIMD2(max(-1, min(1, (tx - p.x) / 0.9)), max(-1, min(1, (tz - p.z) / 0.9))))
                let off = Float(VolleyDev.double(forKey: "VolleyTapOffset"))
                if p.act == .stand, let r = s.ring, r.tau - r.lead - off < 0.017 { s.tap() }
                if VolleyDev.object(forKey: "VolleyTap2") != nil, p.act == .jump, !p.grounded, !p.spikePlanned, p.actT > 0.15 + Float(VolleyDev.double(forKey: "VolleyTap2")) { s.tap() }
            }
        case "dig":
            guard s.phase == .rally else { return }
            if !w.ballShown || s.clock - w.demoT > 4.5 { w.demoT = s.clock; w.demoStage = 0 }
            if w.demoStage == 0, p.act == .stand, s.clock - w.demoT > 0.2 { s.debugBall(pos: SIMD2(p.x + 0.9, 1.5), vel: SIMD2(-0.1, -0.5), z: p.z); w.demoStage = 1 }
            if w.demoStage == 1, s.ball.pos.y < 1.2, p.act == .stand { s.tap(); w.demoStage = 2 }
        case "serve":
            if s.waitingToServe, s.servingPlayer == s.controlled { if s.serverBehindLine { s.tap() } }
            if s.phase == .rally, p.act == .stand, let r = s.ring, abs(r.tau - r.lead) < 0.03 { s.tap() }
        case "win", "lose":          // `-VolleyDemo win|lose`: the player's team (or the other) takes every point at once, so the match ends within seconds
            if s.waitingToServe, s.servingPlayer == s.controlled { if s.serverBehindLine { s.tap() } }
            if s.phase == .rally, s.clock - w.demoT > 1.2 { w.demoT = s.clock; s.forcePoint(team: k == "win" ? 0 : 1) }
        case "cheer":
            if s.waitingToServe, s.servingPlayer == s.controlled { if s.serverBehindLine { s.tap() } }
            if s.phase == .rally, s.clock - w.demoT > 3 { w.demoT = s.clock; s.forcePoint(team: 0) }
        default: break
        }
    }
    #endif
}

#if targetEnvironment(simulator)
extension GameCare { nonisolated(unsafe) static var faceLogLast: Double = 0 }
#endif
