//
//  GameCare+CafeCrowd.swift
//  cafe-busy-r1: the café's other customers on their bodies (the schedule is Cafe/CafeCrowd.swift). Park-visitor bodies, made once per visit as a pool of four, parked far off the floor
//  until their group's turn. 1-2 tables are already seated when the player arrives; every 20...45 s a group (a pair or one customer) walks in from the entrance side with a soft door bell,
//  picks a free table, sits with a cup, stays 40...90 s and leaves the same way (the bell again). One group walks at a time, paths go round every seated body and table, followers wait
//  until the one ahead is 1.6 u away. A seated pair talks in place with the shared conversation (quiet voices); a single customer just sits. No customer ever uses the player's table.
//  Nothing new is persisted. Dev aids (dev arguments only): `-CafeSeed n`, `-CafeTable k` (the player's table), `-CafeCalmOff 1` (the old after-the-meal behaviour, for the A/B).
//

import Foundation
import simd

/// A customers' table of this visit: the ends table, two places facing each other (the far one first), and what sits at it.
final class CafeCustomerTable {
    let slot: Int
    let centre: SIMD2<Float>
    let table: DiningSet
    var stands: [SIMD2<Float>] = [], yaws: [Float] = [], placeOf: [Int] = []
    var door: SIMD2<Float> = .zero
    /// 2 = a pair may sit (both ends reachable at the keep-apart gap), 1 = one customer at the near end, 0 = unused this visit.
    var capacity = 2
    /// cafe-lively-r1: the table is set up when its group is due and cleared when the group has left (the DiningSet is absent in between).
    var out: Bool { table.phase != .absent && table.phase != .poofing }
    var setUps = 0, clears = 0
    init(slot: Int, centre: SIMD2<Float>, table: DiningSet) { self.slot = slot; self.centre = centre; self.table = table }
    nonisolated deinit {}
}

final class CafeMember {
    enum State { case waiting, walking, seated, out }
    let actor: JellyActor
    let visitor: ParkVisitor
    var index: Int
    var state: State = .waiting
    var path: [SIMD2<Float>] = []
    var stuck: Float = 0
    var waitT: Float = 0
    var replan = false, replans = 0
    /// The waypoint last handed to goTo and how long ago; walks of the proximity guard.
    var reqWp: SIMD2<Float>?
    var reqT: Float = 0
    var guards = 0
    var guardAt: Float = -9
    /// The room's own resolve while the walk runs on the open (side-less) one; when the walk began; how long he has been (nearly) standing mid-route; stops counted.
    var savedResolve: ((SIMD3<Float>, Float) -> SIMD3<Float>)?
    var startedAt: Float = -9
    var slowT: Float = 0
    var slowCounted = false
    var prevPos: SIMD2<Float> = .zero
    var nudges = 0, spawn: SIMD2<Float> = .zero
    var warm = false, idleT: Float = 0
    var lastPos: SIMD2<Float> = .zero
    var held = false
    /// cafe-lively-r1: the seated life (a sip now and then, a look round, a glance at the player's table): when the next one starts, whether a sip runs, and his own random stream.
    var lifeT: Float = 0, sipping = false, sipDone = false, sipT: Float = 0, sipStartedAt: Float = 0
    var life = CafeChatRNG()
    var sips = 0, glances = 0, looks = 0, sipGulps = 0, sipSkips = 0
    var mouthMin: Float = .infinity
    var sipEndedAt: Float = -99
    /// body-to-cup gap (world units, negative = the body is inside the cup): worst while seated at rest, worst during the current sip.
    var gapRest: Float = .infinity, gapSip: Float = .infinity
    init(actor: JellyActor, visitor: ParkVisitor, index: Int) { self.actor = actor; self.visitor = visitor; self.index = index }
    nonisolated deinit {}
}

final class CafeLiveGroup {
    let id: Int
    let table: CafeCustomerTable
    var members: [CafeMember] = []
    var phase: CafeCrowdGroup.Phase
    var chat: CafeChatState
    var belled = false
    init(id: Int, table: CafeCustomerTable, phase: CafeCrowdGroup.Phase) { self.id = id; self.table = table; self.phase = phase; chat = CafeChatState(seed: UInt64(id) &* 0x9E3779B1 &+ 17) }
    nonisolated deinit {}
}

/// Everything the crowd keeps for one visit.
@MainActor
final class CafeCrowdState {
    var crowd: CafeCrowd?
    var tables: [CafeCustomerTable] = []
    var live: [Int: CafeLiveGroup] = [:]
    var pool: [CafeMember] = []
    var seed: UInt64 = 1
    var playerTable = -1
    var clock: Float = 0
    // numbers for the log and the proof
    var preseated = 0, entered = 0, left = 0, bells = 0, enterBells = 0, exitBells = 0, bellsPlayed = 0
    var minWalk: Float = .infinity, minAll: Float = .infinity, nextLog: Float = 0
    var tablesUsed: [Int] = []
    /// round 3: the closest approach split in two (a customer to the player's bodies / a customer to another customer), and the visible stops (speed under 0.15 u/s for 0.3 s mid-route).
    var minPlayer: Float = .infinity, minCust: Float = .infinity
    var hesitations = 0, guardReplans = 0
    func reset() { crowd = nil; tables = []; live = [:]; pool = []; clock = 0; preseated = 0; entered = 0; left = 0; bells = 0; bellsPlayed = 0; enterBells = 0; exitBells = 0; minWalk = .infinity; minAll = .infinity; nextLog = 0; tablesUsed = []; minPlayer = .infinity; minCust = .infinity; hesitations = 0; guardReplans = 0 }
    nonisolated deinit {}
}

extension CafeTuning {
    /// Customer bodies on screen at most (the player's own come on top: three + four = seven). Measured nowhere on a device yet.
    static let maxCustomerBodies = CafeCrowd.poolBodies
}

extension GameCare {
    /// A walking or seated customer keeps this far from every seated body: the room's keep-apart gap is `MelonController.jellyGap` (1.4), under which the stage pushes bodies apart and asks the free one to step aside,
    /// so a customer passing at 1.1 moved the player's Jelmiko (seen in the real app). 1.65 keeps every pass clear of that.
    static let crowdMinGap: Float = 1.65
    /// Dev capture aids.
    static var cafeSeedArg: UInt64? { DevArgs.enabled ? UserDefaults.standard.string(forKey: "CafeSeed").flatMap { UInt64($0) } : nil }
    static var cafeTableArg: Int? { DevArgs.enabled ? UserDefaults.standard.string(forKey: "CafeTable").flatMap { Int($0) } : nil }
    static var cafeCalmOff: Bool { DevArgs.enabled && UserDefaults.standard.integer(forKey: "CafeCalmOff") != 0 }

    /// The player's table for this visit: weighted from the candidates that are clear and on screen (`-CafeTable k` forces one). nil = none fits (the old first-clear fallback).
    static func cafePlayerTable(landscape: Bool, seed: UInt64, clear: (SIMD2<Float>) -> Bool) -> Int? {
        if let k = cafeTableArg, CafeTables.playerTables(landscape: landscape).indices.contains(k) { return k }
        var rng = CafeChatRNG(seed: seed &* 0xA24BAED4963EE407 &+ 3)
        return CafeTables.pickPlayer(landscape: landscape, roll: rng.next(), allowed: clear)
    }

    static func crowdLog(_ s: @autoclosure () -> String) {
        #if targetEnvironment(simulator)
        NSLog("[cafecrowd] %@", s())
        #endif
    }

    /// Is any part of a body standing at `p` (radius 0.8, height 1.4) inside the camera frame? The camera's own projection, for the view's aspect (`GameCamera.screenPoint`).
    static func crowdBodyVisible(_ p: SIMD2<Float>) -> Bool {
        let size = CGSize(width: CGFloat(GameCamera.aspect) * 1000, height: 1000)
        for dx in [Float(-0.8), 0, 0.8] { for dz in [Float(-0.5), 0, 0.5] { for y in [Float(0.05), 0.7, 1.45] {
            if let q = GameCamera.screenPoint(floor: SIMD2(p.x + dx, p.y + dz), y: y, size: size), q.x >= 0, q.x <= size.width, q.y >= 0, q.y <= size.height { return true }
        } } }
        return false
    }
    /// The entrance, worked out with the camera: portrait = past the right edge of the screen at the door's depth, landscape (the right wall is ON screen there, no door art) = past the BOTTOM edge,
    /// toward the camera, at the door's x. The first point found where no part of a body shows, plus a margin.
    static func crowdEntry(for door: SIMD2<Float>) -> SIMD2<Float> {
        if GameCamera.aspect >= 1 {
            var z = max(door.y, 2.0)
            while z < 9, crowdBodyVisible(SIMD2(door.x, z)) { z += 0.1 }
            return SIMD2(door.x, z + 1.0)          // (a whole body-width of margin: the body check is generous but a walker that waits here for a second must not show a corner)
        }
        var x = max(door.x, 2.5)
        while x < 12, crowdBodyVisible(SIMD2(x, door.y)) { x += 0.1 }
        return SIMD2(min(x + 1.0, 4.3), door.y)          // (the room's own side wall stops a walk at x 4.3: a goTo past it is clamped back, the walker stalled there. 4.3 is already off the frame at the café's depths)
    }
    /// The way in, from the entrance toward the room (a unit vector): west from the right edge in portrait, away from the camera in landscape.
    static func crowdInward() -> SIMD2<Float> { GameCamera.aspect >= 1 ? SIMD2(0, -1) : SIMD2(-1, 0) }

    /// The table's footprint (the ends table's mesh, +-0.55 x +-0.6, with a little margin) as a floor rectangle half-size.
    static let customerTableHalf = SIMD2<Float>(0.65, 0.7)
    /// One customer table at its normal (player's) size, set out at once and empty, with ONE guest's place directly behind it facing the camera (the ends table's middle place: the same look as the
    /// player's own group). nil when the table or the guest's place does not fit the floor, the furniture or the player's group.
    func cafeMakeCustomerTable(slot: Int, at t: SIMD2<Float>, landscape: Bool) -> CafeCustomerTable? {
        let book = cafeBook
        let table = DiningSet()
        table.registersCollider = false
        table.tableSkin = { n in FoodMeshes.mesh(id: n == 3 ? "cafetable_ends" : "cafetable_\(n)") }
        let saved = (DiningLayout.ends, DiningLayout.sideX, DiningLayout.reachFood, DiningLayout.endsYaw)
        DiningLayout.ends = true; DiningLayout.sideX = 1.3; DiningLayout.reachFood = false; DiningLayout.endsYaw = DiningLayout.cafeEndsYaw
        AudioHub.hushTableSetup = true
        table.spawn(serving: CafePlate.emptyTable, n: 3, bobAt: SIMD2(99, 99), forcedOrigin: t)
        table.update(dt: 3); table.puffs.reset()
        AudioHub.hushTableSetup = false
        (DiningLayout.ends, DiningLayout.sideX, DiningLayout.reachFood, DiningLayout.endsYaw) = saved
        let place = table.layout.places[0]
        let stand = t + place.rel + SIMD2(0, GameCare.eatCloser)
        let player = Array(book.stands.values)
        func onFloor(_ p: SIMD2<Float>, radius: Float, slack: Float) -> Bool {
            let q = GameCamera.constrain(SIMD3(p.x, 0, p.y), radius: radius, lowPropScale: RoomLayout.lowPropRadiusScale)
            return simd_distance(SIMD2(q.x, q.z), p) < slack
        }
        let half = Self.customerTableHalf
        let corners = [SIMD2(-half.x, -half.y), SIMD2(half.x, -half.y), SIMD2(-half.x, half.y), SIMD2(half.x, half.y)].map { t + $0 }
        let boxHit: (SIMD2<Float>, SIMD2<Float>) -> Bool = { c, h in RoomCatalog.cafe.allBoxes.contains { b in abs(c.x - b.centre.x) < b.halfExtents.x + h.x && abs(c.y - b.centre.z) < b.halfExtents.z + h.y } }
        let why: [(String, Bool)] = [
            ("player", player.allSatisfy { simd_distance($0, stand) >= Self.pairMargin && simd_distance($0, t) >= 1.5 } && simd_distance(stand, book.origin) >= 2.2 && simd_distance(t, book.origin) >= 2.6),
            ("range", abs(stand.x) <= 4.0 && abs(t.x) <= 3.2 && stand.y > -3.6 && t.y + half.y < 6.4),
            ("standFloor", onFloor(stand, radius: 0.55, slack: 0.2)),          // (a place the floor rules would push him off cannot take a sip: the mouth would miss the straw)
            ("tableFloor", corners.allSatisfy { onFloor($0, radius: 0.1, slack: 0.3) }),
            ("furniture", !boxHit(stand, SIMD2(0.3, 0.3)) && !boxHit(t, half + SIMD2(0.1, 0.1))),
        ]
        guard why.allSatisfy(\.1) else {
            table.reset()
            Self.crowdLog("table slot \(slot) at \(t) does not fit: \(why.filter { !$0.1 }.map(\.0)) stand (\(stand.x),\(stand.y))")
            return nil
        }
        table.puffs.reset()
        let door = CafeTables.door(landscape: landscape, table: t)
        let ct = CafeCustomerTable(slot: slot, centre: t, table: table)
        ct.stands = [stand, stand]; ct.yaws = [place.yaw, place.yaw]; ct.placeOf = [0, 0]          // (one guest: the member index 1 and 0 both name the one place)
        ct.door = door
        ct.capacity = CafeTables.capacity(table: t, stands: [stand], door: door, bodies: player, origin: book.origin, tables: CafeTables.customerTables(landscape: landscape), gap: Self.crowdMinGap)
        guard ct.capacity >= 1 else { table.reset(); Self.crowdLog("table slot \(slot) at \(t) has no clear way in (capacity 0)"); return nil }
        table.reset()          // (set out after the capacity pass, `crowdSetUpTable`, and kept out for the visit)
        book.extraTables.append(table); book.extraFrames.append(nil)
        return ct
    }

    /// Sets a customer's table out: `quiet` = already there (full size, no puff, no sound); else it grows in over about one second, without a puff or a sound (the door bell is the cue).
    func crowdSetUpTable(_ ct: CafeCustomerTable, quiet: Bool) {
        guard ct.table.phase == .absent else { return }
        let t = ct.table
        let saved = (DiningLayout.ends, DiningLayout.sideX, DiningLayout.reachFood, DiningLayout.endsYaw)
        DiningLayout.ends = true; DiningLayout.sideX = 1.3; DiningLayout.reachFood = false; DiningLayout.endsYaw = DiningLayout.cafeEndsYaw
        AudioHub.hushTableSetup = true
        t.timeScale = quiet ? 1 : 0.25
        t.spawn(serving: CafePlate.emptyTable, n: 3, bobAt: SIMD2(99, 99), forcedOrigin: ct.centre)
        if quiet { t.update(dt: 3) }
        t.puffs.reset()
        AudioHub.hushTableSetup = false
        (DiningLayout.ends, DiningLayout.sideX, DiningLayout.reachFood, DiningLayout.endsYaw) = saved
        ct.setUps += 1
    }
    /// cafe-tables-r1: a customer table stays out for the whole visit (the owner: tables "keep appearing and disappearing"): when its group is out of the door only the cups go, the empty table stays.
    func crowdClearCups(_ ct: CafeCustomerTable) {
        guard ct.table.phase == .present || ct.table.phase == .popping else { return }
        AudioHub.hushTableSetup = true
        ct.table.restock(serving: CafePlate.emptyTable)
        ct.table.puffs.reset()
        AudioHub.hushTableSetup = false
        ct.clears += 1
    }

    private func crowdDiscs(for group: CafeLiveGroup?, excluding me: CafeMember?, landscape: Bool) -> [CafeRoute.Disc] {
        let book = cafeBook, cs = book.crowd
        var d: [CafeRoute.Disc] = book.stands.values.map { .init(c: $0, r: Self.crowdMinGap) }
        d.append(.init(c: book.origin, r: 1.0))
        for t in cs.tables { d.append(.init(c: t.centre, r: 0.85)) }
        for g in cs.live.values {
            for m in g.members where m !== me && m.state == .seated {
                d.append(.init(c: Self.floorPos(m.actor.brain!, m.actor.sim), r: Self.crowdMinGap))
            }
        }
        return d
    }

    /// Where a customer waits, far off the floor.
    private func crowdParkSpot(_ k: Int) -> SIMD2<Float> { SIMD2(40 + Float(k) * 3, 0) }

    private func crowdBell(_ g: CafeLiveGroup, entering: Bool) {
        let before = AudioHub.shared._playLog
        AudioHub.shared.play(.cafeDoorBell)
        let cs = cafeBook.crowd
        if AudioHub.shared._playLog.last == SFX.cafeDoorBell.rawValue, AudioHub.shared._playLog != before { cs.bellsPlayed += 1 }          // (the played path: a muted / gated play never counts)
        cs.bells += 1; if entering { cs.enterBells += 1 } else { cs.exitBells += 1 }
        Self.crowdLog(String(format: "t=%.1f BELL %@ group %d (bells %d)", cs.clock, entering ? "in" : "out", g.id, cs.bells))
    }

    /// Once per step during the café (replaces the old regulars' tick).
    func tickCafeCrowd(_ actors: [JellyActor], dt: Float) {
        let book = cafeBook, cs = book.crowd
        let landscape = GameCamera.aspect >= 1
        // 1. make the pool and the tables once the world is ready
        if book.regularsPending {
            guard guestBook.actor == nil, parkBook.spawn != nil, !actors.isEmpty, actors.allSatisfy({ $0.brain != nil }) else { return }
            book.regularsPending = false
            cs.reset(); book.guests.reset()
            let cast = cafeRegularCast(count: CafeTuning.maxCustomerBodies)
            guard !cast.isEmpty, let bodies = parkBook.spawn?(cast, cast.indices.map { crowdParkSpot($0) }), bodies.count == cast.count else { return }
            parkBook.actors = bodies; parkBook.cast = cast.map(\.id)
            book.regulars = bodies; book.regularVisitors = cast
            for (k, (a, v)) in zip(bodies, cast).enumerated() {
                a.sim.arenaRadius = .infinity
                guard let b = a.brain else { continue }
                b.autonomy = false; b.idleBlocked = true
                cs.pool.append(CafeMember(actor: a, visitor: v, index: k))
            }
            // cafe-tables-r1: the first three candidate spots that fit, each at least 2.6 from the others (a portrait phone may fit only two good ones: two, never a squeezed third)
            for c in CafeTables.customerTables(landscape: landscape) where cs.tables.count < 3 {
                guard cs.tables.allSatisfy({ simd_distance($0.centre, c) >= 2.6 }) else { continue }
                if let t = cafeMakeCustomerTable(slot: cs.tables.count, at: c, landscape: landscape) { cs.tables.append(t) }
            }
            // cafe-lively-r1: a table's seats must stay reachable when every OTHER table's seats are taken: capacities again with those bodies in the way; a table with none is dropped
            let playerBodies = Array(book.stands.values)
            for t in cs.tables {
                let others = cs.tables.filter { $0 !== t }.flatMap(\.stands)
                t.capacity = CafeTables.capacity(table: t.centre, stands: Array(t.stands.prefix(1)), door: t.door, bodies: playerBodies + others, origin: book.origin, tables: CafeTables.customerTables(landscape: landscape), gap: Self.crowdMinGap)
                if t.capacity == 0 { Self.crowdLog("table at \(t.centre) dropped: its seats are walled in when the other tables are taken") }
            }
            cs.tables.removeAll { $0.capacity == 0 }
            for t in cs.tables { crowdSetUpTable(t, quiet: true) }          // (cafe-tables-r1: every customer table is out from the start of the visit (already there under the white fade) and stays until the fade home)
            // the crowd indexes the tables that fit
            var crowd = CafeCrowd(slots: cs.tables.count, capacity: cs.tables.map(\.capacity), bodies: cs.pool.count, seed: cs.seed)
            for g in crowd.seatInitial() { cafeCrowdStart(g, seated: true, landscape: landscape) }
            cs.preseated = crowd.groups.count
            cs.crowd = crowd
            Self.crowdLog("visit seed=\(cs.seed) aspect=\(landscape ? "landscape" : "portrait") playerTable=\(cs.playerTable) at \(book.origin) tables=\(cs.tables.map { $0.centre }) preseated=\(cs.preseated) pool=\(cs.pool.count)")
            return
        }
        guard cs.crowd != nil else { return }
        cs.clock += dt
        for m in cs.pool { visitorLook(m.actor, m.visitor, dt: dt); m.actor.brain?.autonomy = false; m.actor.brain?.idleBlocked = true }
        // 2. the schedule: entrances and exits (only while the player's visit is on, not in the cheer's first seconds)
        let events = cs.crowd?.tick(dt: dt) ?? []
        for e in events {
            switch e {
            case .enter(let g): cafeCrowdStart(g, seated: false, landscape: landscape); cs.entered += 1
            case .leave(let id): cafeCrowdLeave(id, landscape: landscape)
            }
        }
        // 3. the bodies
        for g in cs.live.values { tickCrowdGroup(g, dt: dt, landscape: landscape) }
        for t in book.extraTables { t.update(dt: dt) }
        // 4. the closest approach (any customer walking vs anybody)
        // (the closest-approach stats are only ever printed by crowdLog, which prints in the simulator only: a device build skips the scan)
        #if targetEnvironment(simulator)
        crowdMeasure(actors)
        #endif
        if cs.clock >= cs.nextLog {
            cs.nextLog += 10
            Self.crowdLog(String(format: "STATUS t=%.0f seed=%llu playerTable=%d preseated=%d entered=%d left=%d bells=%d played=%d groups=%d minWalkApproach=%.2f minCustomerGap=%.2f toPlayer=%.2f toCustomer=%.2f hesit=%d guards=%d tablesUsed=%@", cs.clock, cs.seed, cs.playerTable, cs.preseated, cs.entered, cs.left, cs.bells, cs.bellsPlayed, cs.live.count, cs.minWalk, cs.minAll, cs.minPlayer, cs.minCust, cs.hesitations, cs.guardReplans, "\(cs.tablesUsed)"))
        }
    }

    /// A group takes its table: seated at once (already there) or the first member appears at the entrance with the bell.
    private func cafeCrowdStart(_ cg: CafeCrowdGroup, seated: Bool, landscape: Bool) {
        let cs = cafeBook.crowd
        guard cs.tables.indices.contains(cg.slot) else { return }
        let table = cs.tables[cg.slot]
        let chosen = cg.bodies.filter { cs.pool.indices.contains($0) }.map { cs.pool[$0] }
        guard chosen.count == cg.size, chosen.allSatisfy({ m in !cs.live.values.contains { $0.members.contains { $0 === m } } }) else { Self.crowdLog("group \(cg.id): bodies \(cg.bodies) not free"); return }
        let g = CafeLiveGroup(id: cg.id, table: table, phase: seated ? .seated : .arriving)
        for (k, m) in chosen.enumerated() { m.index = cg.size == 1 ? 1 : k;          // (one customer sits at the NEAR end)
             m.state = seated ? .seated : .waiting; m.replan = false; m.replans = 0; m.waitT = 0; m.guards = 0; m.reqWp = nil
             m.life = CafeChatRNG(seed: UInt64(cg.id) &* 7919 &+ UInt64(m.actor.id) &* 104729 &+ 11); m.lifeT = m.life.range(2, 6); m.sipping = false; m.sipDone = false; m.gapRest = .infinity; m.sipEndedAt = -99; m.sips = 0; m.glances = 0; m.looks = 0; m.sipSkips = 0
             g.members.append(m) }
        cs.live[cg.id] = g
        crowdSetUpTable(table, quiet: seated)
        cs.tablesUsed.append(table.slot)
        if seated {
            for m in g.members {
                let b = m.actor.brain!
                rehome(m.actor, at: b.fixed(table.stands[m.index]))          // (where the room's own floor rules put his stand: the sip request then finds him on it)
                b.startTurn(to: table.yaws[m.index], sim: m.actor.sim)
                b.reserved = true; b.mealFaceYaw = table.yaws[m.index]
            }
            crowdSetCups(g, quiet: true)
        }
        Self.crowdLog(String(format: "t=%.1f %@ group %d size %d table slot %d%@", cs.clock, seated ? "PRESEATED" : "ENTER", g.id, cg.size, table.slot, seated ? String(format: " stay %.0f", cg.stay) : ""))
    }

    private func cafeCrowdLeave(_ id: Int, landscape: Bool) {
        guard let g = cafeBook.crowd.live[id] else { return }
        g.phase = .leaving
        let door = Self.crowdEntry(for: g.table.door)
        g.members.sort { simd_distance(g.table.stands[$0.index], door) < simd_distance(g.table.stands[$1.index], door) }          // (the one nearer the door first)
        for m in g.members { m.state = .waiting; m.path = []; m.held = false; m.replan = false; m.replans = 0; m.guards = 0; m.reqWp = nil
            if m.sipping { m.sipping = false; m.actor.brain?.onFinished = nil; m.actor.brain?.chatPoseClear() } }
        crowdSetCups(g, quiet: true)          // (the straws rest while he walks out; the cup goes with the table)
        g.belled = false
        Self.crowdLog(String(format: "t=%.1f LEAVE group %d", cafeBook.crowd.clock, id))
    }

    func crowdSetCups(_ g: CafeLiveGroup, quiet: Bool) {
        let drinks: [CafeTreatID] = [.cocoa, .latte, .juice]
        var picks: [Int: CafeTreatID] = [:], active = Set<Int>()
        for m in g.members where m.state == .seated || (g.phase == .leaving && m.state != .out) { let pl = g.table.placeOf[m.index]; picks[pl] = drinks[(m.index + m.actor.id) % drinks.count]; if m.sipping { active.insert(pl) } }
        AudioHub.hushTableSetup = quiet
        g.table.table.restock(serving: picks.isEmpty ? CafePlate.emptyTable : Self.guestSips(picks, active: active))
        g.table.table.puffs.reset()
        AudioHub.hushTableSetup = false
    }

    /// A route from `from` to `to` clear of every seated body and table, the widest berth that has a way through (the room's side is open: x up to the off-screen entrance).
    private func crowdRoute(_ g: CafeLiveGroup, _ m: CafeMember, from: SIMD2<Float>, to: SIMD2<Float>, landscape: Bool) -> [SIMD2<Float>] {
        let zMax = max(2.9, from.y + 0.3, to.y + 0.3)
        let base = crowdDiscs(for: g, excluding: m, landscape: landscape)
        for extra in [Float(0.5), 0.3, 0.1, 0.0] {
            let discs = base.map { d -> CafeRoute.Disc in
                let near = min(simd_distance(d.c, from), simd_distance(d.c, to))
                return .init(c: d.c, r: max(min(d.r + extra, near - 0.02), min(d.r, near - 0.02)))
            }
            let r = CafeRoute.path(from: from, to: to, discs: discs, inside: { $0.x >= -3.9 && $0.x <= 12 && $0.y > -3.8 && $0.y < zMax })
            if !r.isEmpty { return r }
        }
        return []
    }
    /// The walk may run past the screen's side (as the home guest's exit does); the furniture still counts. `crowdClose` gives him the room's own rules back.
    private func crowdOpen(_ m: CafeMember) {
        guard m.savedResolve == nil, let b = m.actor.brain else { return }
        m.savedResolve = b.resolve
        m.actor.sim.arenaRadius = .infinity
        b.resolve = { p, r in
            var q = GameCamera.constrain(p, radius: r, lowPropScale: RoomLayout.lowPropRadiusScale, openSides: true)
            if p.z > q.z { q.z = p.z }          // (landscape: the way in is past the front (camera) edge, below the roaming floor's front)
            return q
        }
    }
    private func crowdClose(_ m: CafeMember) {
        guard let b = m.actor.brain, let r = m.savedResolve else { return }
        b.resolve = r; m.savedResolve = nil
    }

    private func tickCrowdGroup(_ g: CafeLiveGroup, dt: Float, landscape: Bool) {
        let book = cafeBook, cs = book.crowd
        // the entrance is worked out NOW: the café camera is still settling when the tables are made (the visible width at that moment was narrower than a minute later, which put the
        // "off screen" entrance on screen in the logs of round 4)
        let door = Self.crowdEntry(for: g.table.door)
        // each member in turn
        for (i, m) in g.members.enumerated() {
            guard let b = m.actor.brain else { continue }
            let pos = Self.floorPos(b, m.actor.sim)
            let idleNow = b.commandedIdle == nil && b.idleState.kind == nil && { if case .none = b.script { return true } else { return false } }() && (b.activity == .idle || b.activity == .lookingAround || b.activity == .steppingInPlace)
            switch m.state {
            case .out: continue
            case .seated:
                if g.phase != .leaving { b.reserved = true; b.mealFaceYaw = g.table.yaws[m.index]; crowdSeatedLife(g, m, dt: dt) }
                continue
            case .waiting:
                // the follower of a pair starts about a second after the one ahead, once that one is 1.2 u on (never shoulder to shoulder); the first starts at once
                if i > 0 {
                    let a = g.members[i - 1]
                    if a.state == .waiting { continue }
                    if !m.warm, g.phase == .arriving, a.state == .walking { m.warm = true; b.abortAll(m.actor.sim, m.actor.skinner); b.commandedIdle = nil }          // (an abort leaves the brain resting 2-4 s and a goTo asked in that rest is dropped: the rest runs out here, off the floor, before he is asked to walk)
                    if a.state == .walking {
                        let ap = Self.floorPos(a.actor.brain!, a.actor.sim)
                        let ref = g.phase == .leaving ? g.table.stands[a.index] : door
                        // coming in, the one ahead must be fully ON the floor (0.6 u inside the visible edge) and 1.3 u from the entrance before the next appears; going out, 1.3 u from his seat
                        let onFloor = g.phase == .leaving || (Self.crowdBodyVisible(ap) && simd_distance(ap, door) > 2.2)
                        if cs.clock - a.startedAt < 1.0 || simd_distance(ap, ref) < 2.6 || !onFloor { continue }          // (1.8: the room's keep-apart gap is 1.4: a body appearing 1.3 behind him shoved the leader, which slowed it near x 3.3 in round 4)
                    }
                }
                let from = m.replan ? pos : (g.phase == .leaving ? g.table.stands[m.index] : door)
                let to = g.phase == .leaving ? door : g.table.stands[m.index]
                var route = crowdRoute(g, m, from: from, to: to, landscape: landscape)
                if !route.isEmpty {
                    let inward = Self.crowdInward()
                    let along = simd_dot(g.phase == .arriving ? (to - from) : (from - to), inward)          // (how far the seat lies in from the entrance, along the way in)
                    if g.phase == .arriving, !m.replan, along > 3.4 {          // one straight, continuous walk in: a lead point well inside the floor, then the route from there
                        let lead = from + inward * 2.4
                        if CafeRoute.clearLine(from, lead, base: crowdDiscs(for: g, excluding: m, landscape: landscape), gap: Self.crowdMinGap - 0.2) {
                            let rest = crowdRoute(g, m, from: lead, to: to, landscape: landscape)
                            if !rest.isEmpty { route = [lead] + rest }
                        }
                    } else if g.phase == .leaving, !m.replan, along > 3.4 {          // out the same way: the last leg is a straight walk out of the entrance
                        let leadOut = to + inward * 2.4          // (2.4 u inside the entrance: the last leg is straight)
                        let pre = crowdRoute(g, m, from: from, to: leadOut, landscape: landscape)
                        if !pre.isEmpty { route = pre + [to] }
                    }
                    // a leaver stands facing his table-mate: the turn toward the way out is spread over the first steps (a point 0.9 u off his seat, half way round) instead of a turn on the spot
                    if g.phase == .leaving, !m.replan, let first = route.first {
                        let want = atan2f(first.x - from.x, first.y - from.y)
                        let turn = Self.wrapAngle(want - b.yaw)
                        if abs(turn) > 0.9 {
                            let mid = b.yaw + turn * 0.5
                            let bp = from + SIMD2(sinf(mid), cosf(mid)) * 0.9
                            let clearOfTable = simd_distance(bp, g.table.centre) > 0.8
                            let clearOfBodies = (Array(book.stands.values) + g.members.filter { $0 !== m }.map { Self.floorPos($0.actor.brain!, $0.actor.sim) }).allSatisfy { simd_distance($0, bp) > 1.4 }
                            if clearOfTable && clearOfBodies { route.insert(bp, at: 0) }
                        }
                    }
                    route = CafeRoute.rounded(from: from, path: route)
                }
                if route.isEmpty {          // no way round the seated bodies yet: he waits (off the floor when coming in) and looks again; after 10 s he is simply seated
                    m.waitT += dt
                    if g.phase == .arriving, m.waitT > 10 { m.path = [to]; m.state = .walking; m.stuck = 6.1; rehome(m.actor, at: to); if i == 0 { crowdBell(g, entering: true); g.belled = true }; Self.crowdLog("no route for member \(m.actor.id): seated directly") }
                    else if g.phase == .leaving, m.waitT > 10 { m.path = [door]; m.state = .walking; m.stuck = 0 }
                    continue
                }
                m.waitT = 0
                m.path = route
                crowdOpen(m)          // (the walk runs past the screen's side: the entrance and the exit lie off screen)
                if g.phase == .arriving, !m.replan {          // (he appears off screen at the entrance, the bell rings once for the group)
                    rehome(m.actor, at: door)
                    if let f = route.first { b.yaw = atan2f(f.x - door.x, f.y - door.y) }          // (he already faces the way he walks: no turn before the first step)
                    Self.crowdLog(String(format: "ENTRY member %d appears at (%.2f,%.2f) bodyVisible=%d, first point (%.2f,%.2f)", m.actor.id, door.x, door.y, Self.crowdBodyVisible(door) ? 1 : 0, route.first?.x ?? 0, route.first?.y ?? 0))
                    b.restTimer = 0; b.reserved = false; b.mealFaceYaw = nil
                }
                // round 4 (found with the stall log): a body that has sat or been parked can be left in a rest the brain will not walk out of ("idle, script none, restTimer 2-3 s" with a goTo asked and ignored,
                // until an abort and a fresh ask). So every walk starts the way the re-ask did: abort, no commanded idle, then the goTo.
                if !m.warm { b.abortAll(m.actor.sim, m.actor.skinner) }
                b.commandedIdle = nil; b.restTimer = 0; m.warm = false
                m.state = .walking; m.stuck = 0; m.lastPos = g.phase == .arriving && !m.replan ? door : pos; m.prevPos = m.lastPos; m.replan = false
                b.crowd.cafeCurve = Self.cafeCornerOn          // (move-crowd-r3: the whole walk, not only after the first corner)
                m.startedAt = cs.clock; m.slowT = 0; m.slowCounted = false; m.spawn = m.lastPos; m.nudges = 0
                if g.phase == .leaving { b.reserved = false; b.mealFaceYaw = nil }
            case .walking:
                // yield: a follower stops while the one ahead of it in this group is closer than 1.15
                var hold = false
                for (j, o) in g.members.enumerated() where j < i && o.state == .walking {
                    if simd_distance(Self.floorPos(o.actor.brain!, o.actor.sim), pos) < 1.4 { hold = true }
                }
                // a visible stop mid-route: speed under 0.15 u/s for 0.3 s, not at the start (1.5 s: a turn on the spot before the first step is not a stop) and not within 0.8 u of the end of the path
                let speed = dt > 0 ? simd_distance(pos, m.prevPos) / dt : 1
                m.prevPos = pos
                // a goTo asked while the brain was resting is dropped (idle, script none, nothing moves, on or off screen): ask again with the rest cleared, after half a second, six times at most
                if idleNow, speed < 0.05, m.path.first != nil { m.idleT += dt } else { m.idleT = 0 }
                if m.idleT > 0.5, m.nudges < 6, let wp = m.path.first, simd_distance(pos, wp) > 0.45 {
                    m.nudges += 1; m.idleT = 0
                    b.commandedIdle = nil; b.restTimer = 0
                    m.reqWp = wp; m.reqT = 0; b.requestNow(.goTo(wp))
                    Self.crowdLog("member \(m.actor.id) did not set off: asked again (\(m.nudges))")
                }
                let lastPt = m.path.last ?? pos
                let onScreen = Self.crowdBodyVisible(pos)          // (the camera's own frame: the round-4 check by x was wrong)
                if speed < 0.15, onScreen, cs.clock - m.startedAt > 1.5, simd_distance(pos, lastPt) > 0.8 {
                    m.slowT += dt
                    if m.slowT > 0.3, !m.slowCounted {
                        m.slowCounted = true; cs.hesitations += 1
                        let fx = m.path.first.map { b.fixed($0) }
                        let others = g.members.filter { $0 !== m }.map { o in String(format: "m%d %@ (%.2f,%.2f)", o.actor.id, "\(o.state)", Self.floorPos(o.actor.brain!, o.actor.sim).x, Self.floorPos(o.actor.brain!, o.actor.sim).y) }.joined(separator: "; ")
                        Self.crowdLog(String(format: "t=%.1f HESITATION(visible) member %d at (%.2f,%.2f) held=%d idleNow=%d act=%@ script=%@ restT=%.2f path=%@ firstWpResolved=%@ reqWp=%@ others=[%@]", cs.clock, m.actor.id, pos.x, pos.y, hold ? 1 : 0, idleNow ? 1 : 0, "\(b.activity)", String("\(b.script)".prefix(60)), b.restTimer, m.path.map { String(format: "(%.2f,%.2f)", $0.x, $0.y) }.joined(separator: ">"), fx.map { String(format: "(%.2f,%.2f)", $0.x, $0.y) } ?? "-", m.reqWp.map { String(format: "(%.2f,%.2f)", $0.x, $0.y) } ?? "-", others))
                        do {          // (move-crowd-r3 diagnosis: why the walker is slow: held by a body on its leg, a turn on the spot, a wait, the nearest body)
                            var nd: Float = 9, nw = ""
                            for (k, o) in book.actors.enumerated() { if let ob = o.brain, ob !== b { let d = simd_distance(Self.floorPos(ob, o.sim), pos); if d < nd { nd = d; nw = "actor \(k) id \(o.id) act \(ob.activity)" } } }
                            for og in cs.live.values { for om in og.members where om !== m { let d = simd_distance(Self.floorPos(om.actor.brain!, om.actor.sim), pos); if d < nd { nd = d; nw = "member \(om.actor.id) \(om.state)" } } }
                            Self.crowdLog(String(format: "t=%.1f HESITWHY member %d heldByPeer=%d steerWait=%.2f yieldT=%.2f route=%d spotTurn=%d feetActive=%d planFails=%d stall=%.2f nearest=%.2f (%@) job=%@", cs.clock, m.actor.id, b.heldByPeer ? 1 : 0, b.steerWait, b.yieldT, b.route.count, b.peerClock - b.spotTurnClock < 0.6 ? 1 : 0, b.feet.active ? 1 : 0, b.planFails, b.steerStall, nd, nw, "\(String(describing: b.job))"))
                        }
                    }
                } else if speed >= 0.15 { m.slowT = 0; m.slowCounted = false }
                if hold { if !m.held { m.held = true; b.requestNow(.goTo(pos)) }; continue }
                m.held = false
                // no progress for 4 s (a walk that pushes against something counts too): a new route from here, twice; then he is simply set at the end of his path
                if simd_distance(pos, m.lastPos) < 0.01 { m.stuck += dt } else { m.stuck = 0; m.lastPos = pos }
                if m.stuck > 4, m.replans < 2 {
                    m.replans += 1; m.replan = true; m.state = .waiting; m.waitT = 0; m.stuck = 0
                    b.requestNow(.goTo(pos))
                    Self.crowdLog("member \(m.actor.id) stopped at \(pos): new route (\(m.replans))")
                    continue
                } else if m.stuck > 6, let last = m.path.last {
                    Self.crowdLog("member \(m.actor.id) stuck at \(pos), placed at \(last)")
                    rehome(m.actor, at: last); m.path = [last]; m.stuck = 0
                    continue
                }
                m.reqT += dt
                // the proximity guard: never nearer than 1.6 u to a player's body or a seated customer. A new route is planned from here and followed at once, without stopping (three times at most).
                var nearest: Float = .infinity, who = ""
                for a in book.actors where book.stands[a.id] != nil { if let ob = a.brain { let d = simd_distance(Self.floorPos(ob, a.sim), pos); if d < nearest { nearest = d; who = "player \(a.id)" } } }
                var playerNear = nearest
                var custNear: Float = .infinity
                for og in cs.live.values where og !== g { for om in og.members where om.state == .seated { let d = simd_distance(Self.floorPos(om.actor.brain!, om.actor.sim), pos); if d < custNear { custNear = d; if d < nearest { who = "seated customer \(om.actor.id)" } } } }
                nearest = min(playerNear, custNear)
                // (the player's bodies: 1.6; another table's seated customers: 1.3; his own table's mates never)
                if playerNear < 1.6 || custNear < 1.3, m.guards < 3, cs.clock - m.guardAt > 2, let goal = m.path.last {
                    m.guards += 1; m.guardAt = cs.clock; cs.guardReplans += 1
                    let route = crowdRoute(g, m, from: pos, to: goal, landscape: landscape)
                    Self.crowdLog(String(format: "member %d is %.2f from %@ at (%.2f,%.2f): new route %@ (guard %d)", m.actor.id, nearest, who, pos.x, pos.y, route.isEmpty ? "none" : "followed", m.guards))
                    if let first = route.first { m.path = route; m.reqWp = first; m.reqT = 0; b.requestNow(.goTo(first)) }
                    continue
                }
                // a waypoint that is not the last is taken while he is still walking (0.6 u before it): the next leg starts without a stop
                if let wp = m.path.first, m.path.count > 1, simd_distance(pos, wp) < 0.8 {
                    m.path.removeFirst()
                    if let n = m.path.first { m.reqWp = n; m.reqT = 0; crowdRetarget(b, n) }
                    continue
                }
                guard idleNow else { continue }
                if let wp = m.path.first {
                    let lastLeg = m.path.count == 1
                    let d = simd_distance(pos, wp)
                    // he walked to this spot and stopped short of it (the walkable floor clamps it): that counts as there
                    let stoppedShort = m.reqWp == wp && m.reqT > 0.8
                    // leaving: the last leg is the entrance, off screen: he walks all the way out, never vanishes at his seat
                    let atDoor = g.phase == .leaving && lastLeg && (d < 0.6 || (stoppedShort && d < 2.0))
                    if atDoor { m.path.removeAll(); crowdArrived(g, m, landscape: landscape); continue }
                    if d < (lastLeg && g.phase == .arriving ? 0.15 : 0.45) || (stoppedShort && (!lastLeg || d < 0.9)) {          // (cafe-lively-r1: a customer walks right up to his seat: 0.45 off it he could stand half in his cup)
                        m.path.removeFirst(); m.reqWp = nil
                        if let n = m.path.first { m.reqWp = n; m.reqT = 0; b.requestNow(.goTo(n)) } else { crowdArrived(g, m, landscape: landscape) }
                    } else if m.reqWp != wp { m.reqWp = wp; m.reqT = 0; b.requestNow(.goTo(wp)) }
                } else { crowdArrived(g, m, landscape: landscape) }
            }
        }
        // the door bell goes with the door: coming in, when the first one shows on screen; going out, when the first one has left the frame (the way in is long when it runs past the camera's edge)
        if g.phase == .arriving, !g.belled, g.members.contains(where: { $0.state == .walking && Self.crowdBodyVisible(Self.floorPos($0.actor.brain!, $0.actor.sim)) }) { crowdBell(g, entering: true); g.belled = true }
        if g.phase == .leaving, !g.belled, g.members.contains(where: { $0.state == .walking && !Self.crowdBodyVisible(Self.floorPos($0.actor.brain!, $0.actor.sim)) && simd_distance(Self.floorPos($0.actor.brain!, $0.actor.sim), g.table.stands[$0.index]) > 2.0 }) { crowdBell(g, entering: false); g.belled = true }
        // the group's phase
        if g.phase == .arriving, g.members.allSatisfy({ $0.state == .seated }) {
            g.phase = .seated; cs.crowd?.seated(g.id)
            Self.crowdLog(String(format: "t=%.1f SEATED group %d", cs.clock, g.id))
        }
        if g.phase == .leaving, g.members.allSatisfy({ $0.state == .out }) {
            cs.live[g.id] = nil; cs.crowd?.gone(g.id); cs.left += 1
            crowdClearCups(g.table)
            Self.crowdLog(String(format: "t=%.1f GONE group %d bodies %@ table slot %d emptied, stays out (out=%d) restCupGap=%.3f", cs.clock, g.id, "\(g.members.map { $0.actor.id })", g.table.slot, g.table.out ? 1 : 0, g.members.map(\.gapRest).min() ?? 0))
            return
        }
        // a seated pair talks in place
        if g.phase == .seated, g.members.count == 2, g.members.allSatisfy({ $0.state == .seated }), !g.members.contains(where: { $0.sipping }) {          // (the talk waits while one takes a sip)
            let seats = g.members.map { m in CafeChatSeat(id: m.actor.id, brain: m.actor.brain!, sim: m.actor.sim, skinner: m.actor.skinner, stand: g.table.stands[m.index], yaw: g.table.yaws[m.index]) }
            let voices = Dictionary(uniqueKeysWithValues: g.members.map { ($0.actor.id, Self.regularVoiceCharacter($0.visitor)) })
            tickCafeChat(seats, state: g.chat, dt: dt, leanScale: 0) { s, v in AudioHub.shared.chirp(character: voices[s.id] ?? 0, v, quiet: true) }
        }
    }

    /// move-crowd-r2 (café corners): the next leg of a customer's path. Asked with `requestNow` every corner was the end of one walk (an abort, the momentum dropped) and the start of the next from a stand
    /// (a turn on the spot for anything over 29 degrees): a visible stop at every corner. Now the running walk is re-aimed in place (same job, same step), and the customer's goTo may curve, so the corner is
    /// walked round. Anything else (no walk running, a request pending) asks as before. Switch: env CAFECORNER=0 / `-CafeCorner 0` = the old ask.
    private func crowdRetarget(_ b: BlobBrain, _ n: SIMD2<Float>) {
        if Self.cafeCornerOn, b.pending == nil, case .walk(_, let then) = b.script, case .goTo? = b.job {
            b.crowd.cafeCurve = true
            b.job = .goTo(n); b.script = .walk(target: n, then: then)
            b.route = []; b.stuckT = 0; b.bestDist = .infinity; b.steerStall = 0; b.steerWait = 0
            return
        }
        b.requestNow(.goTo(n))
    }
    nonisolated(unsafe) static var cafeCornerOn: Bool = {
        if let e = ProcessInfo.processInfo.environment["CAFECORNER"] { return e != "0" }
        if DevArgs.enabled, UserDefaults.standard.object(forKey: "CafeCorner") != nil { return UserDefaults.standard.integer(forKey: "CafeCorner") != 0 }
        return true
    }()

    private func crowdArrived(_ g: CafeLiveGroup, _ m: CafeMember, landscape: Bool) {
        guard let b = m.actor.brain else { return }
        b.crowd.cafeCurve = false
        let cs = cafeBook.crowd
        crowdClose(m)
        if g.phase == .leaving {
            m.state = .out
            if !g.belled { crowdBell(g, entering: false); g.belled = true }
            if let k = cs.pool.firstIndex(where: { $0 === m }) { rehome(m.actor, at: crowdParkSpot(k)) }
            b.reserved = false; b.mealFaceYaw = nil
        } else {
            m.state = .seated
            b.startTurn(to: g.table.yaws[m.index], sim: m.actor.sim)
            b.reserved = true; b.mealFaceYaw = g.table.yaws[m.index]
            crowdSetCups(g, quiet: false)
        }
    }

    private func crowdMeasure(_ actors: [JellyActor]) {
        let cs = cafeBook.crowd, book = cafeBook
        var players: [SIMD2<Float>] = []
        for a in actors where book.stands[a.id] != nil { if let b = a.brain { players.append(Self.floorPos(b, a.sim)) } }
        var custs: [(p: SIMD2<Float>, walking: Bool)] = []
        for m in cs.pool {
            guard let b = m.actor.brain else { continue }
            let p = Self.floorPos(b, m.actor.sim)
            if p.x > 30 { continue }
            custs.append((p, m.state == .walking))
        }
        var loP: Float = .infinity, loC: Float = .infinity
        for c in custs { for p in players { loP = min(loP, simd_distance(c.p, p)) } }
        for i in custs.indices { for j in custs.indices where j > i { loC = min(loC, simd_distance(custs[i].p, custs[j].p)) } }
        cs.minPlayer = min(cs.minPlayer, loP); cs.minCust = min(cs.minCust, loC)
        let lo = min(loP, loC)
        if lo < cs.minAll { cs.minAll = lo }
        if custs.contains(where: { $0.walking }) { if lo < cs.minWalk { cs.minWalk = lo } }
    }

    /// The visit's customers leave with the café (under the white): tables gone, bodies put away.
    func cafeCrowdLeave() {
        let cs = cafeBook.crowd
        for m in cs.pool { crowdClose(m) }
        CafeCalmProbe.shared.summary("FINAL"); CafeCalmProbe.shared.reset()
        if cs.crowd != nil {
            Self.crowdLog(String(format: "SUMMARY seed=%llu playerTable=%d preseated=%d entered=%d left=%d bells=%d played=%d (in %d out %d) minWalkApproach=%.2f minCustomerGap=%.2f toPlayer=%.2f toCustomer=%.2f hesit=%d tablesUsed=%@ clock=%.0f", cs.seed, cs.playerTable, cs.preseated, cs.entered, cs.left, cs.bells, cs.bellsPlayed, cs.enterBells, cs.exitBells, cs.minWalk, cs.minAll, cs.minPlayer, cs.minCust, cs.hesitations, "\(cs.tablesUsed)", cs.clock))
        }
        cs.reset()
    }
}
