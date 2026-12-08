//
//  EarsLineUpTests.swift
//  dance-lineup-r1: after 8 s of steady music the dancers walk (the plain locked walk) into a formation and go on dancing there: one = the centre, two = side by side,
//  three = a row across with the two at the sides slightly in front of the middle one. Dancing in place stays first and unchanged; `lineUpAfter = nil` (`-EarsLineUp 0`) is today's dance.
//  The rigs are the home room (`homeRoom = true`) with their own spot provider (the game's floor is a set of globals other suites change).
//

import XCTest
import simd
@testable import BobV1

@MainActor
final class EarsLineUpTests: XCTestCase {
    typealias Room = EarsReactorTests.Room
    nonisolated(unsafe) static var keep: [AnyObject] = []
    private let bpm: Float = 110

    /// The formation on the room's own furniture (the walk's goal is pushed off solids, so a spot must be free floor).
    static func floorSpots(_ n: Int, reach: (SIMD2<Float>) -> Bool = { _ in true }) -> [SIMD2<Float>] { EarsLineUp.spots(count: n, free: { FreeFloor.isFree($0, radius: EarsLineUp.bodyRadius) && reach($0) }, halfWidth: { _ in 3.2 }) }
    private func room(_ n: Int, home: Bool = true) -> Room {
        let r = Room(count: n); Self.keep.append(r)
        for (i, q) in r.rigs.enumerated() {
            q.brain.wanderRect = (SIMD2(-3.2, -1), SIMD2(3.2, 4)); q.brain.wanderRectWide = q.brain.wanderRect
            q.brain.homeRoom = home
            q.brain.resolve = { p, _ in p }          // (the walk ends exactly where it is asked to: the game's floor rules are other tests')
            let st = SIMD2<Float>((Float(i) - Float(n - 1) / 2) * 1.4, 0.3 + Float(i % 2) * 0.5)
            q.brain.px = st.x; q.brain.pz = st.y; q.sim.teleport(toXZ: st); q.brain.currentPose(q.sim); q.run(0.3)
        }
        r.reactor.lineUpSpots = { n, _, _ in Self.floorSpots(n) }
        return r
    }
    private func feed(_ room: Room, _ seconds: Double, anchor: Double, each: (() -> Void)? = nil) {
        var left = seconds
        while left > 0 {
            let step = min(0.5, left)
            room.run(step, each: each)
            room.handle(.musicBeat(EarBeat(bpm: bpm, anchor: anchor, strength: 3)))
            left -= step
        }
    }
    private func pos(_ room: Room) -> [SIMD2<Float>] { room.rigs.map { GameCare.floorPos($0.brain, $0.sim) } }
    private func start(_ room: Room) -> Double {
        let anchor = room.now + 0.2
        room.handle(.musicStarted(EarBeat(bpm: bpm, anchor: anchor, strength: 3)))
        return anchor
    }
    private func minGap(_ p: [SIMD2<Float>]) -> Float {
        var m = Float.infinity
        for a in 0..<p.count { for b in (a + 1)..<max(p.count, a + 1) { m = min(m, simd_distance(p[a], p[b])) } }
        return m
    }

    // MARK: the spots

    func testSpotsForOneTwoAndThree() {
        let free: (SIMD2<Float>) -> Bool = { _ in true }, hw: (Float) -> Float = { _ in 3.2 }
        let one = EarsLineUp.spots(count: 1, free: free, halfWidth: hw)
        XCTAssertEqual(one.count, 1); XCTAssertEqual(one[0].x, 0, accuracy: 1e-5)
        let two = EarsLineUp.spots(count: 2, free: free, halfWidth: hw)
        XCTAssertEqual(two.count, 2)
        XCTAssertEqual(two[0].y, two[1].y, accuracy: 1e-5, "side by side")
        XCTAssertEqual(two[0].x, -two[1].x, accuracy: 1e-5)
        XCTAssertGreaterThanOrEqual(simd_distance(two[0], two[1]), EarsLineUp.minGap - 1e-4)
        let three = EarsLineUp.spots(count: 3, free: free, halfWidth: hw)
        XCTAssertEqual(three.count, 3)
        XCTAssertLessThan(three[0].x, three[1].x); XCTAssertLessThan(three[1].x, three[2].x)
        XCTAssertEqual(three[0].y, three[2].y, accuracy: 1e-5, "the two at the sides on one line")
        XCTAssertEqual(three[0].y - three[1].y, EarsDance.lineUpBack, accuracy: 1e-5, "the sides are in front (toward the camera), the middle behind")
        XCTAssertEqual(three[0].x + three[2].x, 2 * three[1].x, accuracy: 1e-5)
        for (a, b) in [(0, 1), (1, 2), (0, 2)] { XCTAssertGreaterThanOrEqual(simd_distance(three[a], three[b]), EarsLineUp.minGap - 1e-4) }
    }

    /// The portrait 17 Pro Max room floor, by the code's own arithmetic (see the commit message): centre half width hw(z) = 2.74 - 0.115 (z - 1.8); the game's edge margin is 0.1.
    private let portraitHW: (Float) -> Float = { 2.74 - 0.115 * ($0 - 1.8) }

    func testPortraitFloorTakesTheNormalRowForThreeTwoAndOne() {
        let free: (SIMD2<Float>) -> Bool = { _ in true }
        for n in 1...3 {
            let s = EarsLineUp.spots(count: n, edge: 0.1, free: free, halfWidth: portraitHW)
            XCTAssertEqual(s.count, n, "\(n) fit on the portrait floor")
            XCTAssertTrue(EarsLineUp.gapsOK(s))
            for p in s { XCTAssertLessThanOrEqual(abs(p.x), portraitHW(p.y) - 0.1 + 1e-4) }
        }
        let three = EarsLineUp.spots(count: 3, edge: 0.1, free: free, halfWidth: portraitHW)
        XCTAssertEqual(three[0].y - three[1].y, EarsDance.lineUpBack, accuracy: 1e-5, "the normal row: sides 0.3 in front")
        XCTAssertGreaterThanOrEqual(three[2].x - three[0].x, 2 * 1.6 - 1e-4)
    }

    func testNarrowFloorsGetTheTighterRowThenTheVForThree() {
        let free: (SIMD2<Float>) -> Bool = { _ in true }
        // |x| <= 1.5: the normal row (needs 1.6) does not fit; the tight one does, the middle 0.45 ... 0.9 behind
        let tight = EarsLineUp.spots(count: 3, edge: 0.1, free: free, halfWidth: { _ in 1.6 })
        XCTAssertEqual(tight.count, 3)
        let back = tight[0].y - tight[1].y
        XCTAssertGreaterThan(back, EarsDance.lineUpBack + 0.1); XCTAssertLessThanOrEqual(back, 0.9 + 1e-4)
        XCTAssertTrue(EarsLineUp.gapsOK(tight)); XCTAssertEqual(tight[0].y, tight[2].y, accuracy: 1e-5)
        for p in tight { XCTAssertLessThanOrEqual(abs(p.x), 1.5 + 1e-4) }
        // |x| <= 1.0: not even the tight row (needs 1.33): the V, the middle 1.1 ... 1.4 behind
        let v = EarsLineUp.spots(count: 3, edge: 0.1, free: free, halfWidth: { _ in 1.1 })
        XCTAssertEqual(v.count, 3)
        XCTAssertGreaterThan(v[0].y - v[1].y, 0.9); XCTAssertTrue(EarsLineUp.gapsOK(v))
        for p in v { XCTAssertLessThanOrEqual(abs(p.x), 1.0 + 1e-4) }
        // |x| <= 0.8: the narrowest V
        let v2 = EarsLineUp.spots(count: 3, edge: 0.1, free: free, halfWidth: { _ in 0.92 })
        XCTAssertEqual(v2.count, 3); XCTAssertTrue(EarsLineUp.gapsOK(v2))
        // narrower than that: nothing (nobody moves)
        XCTAssertEqual(EarsLineUp.spots(count: 3, edge: 0.1, free: free, halfWidth: { _ in 0.8 }), [])
    }

    func testNarrowFloorsForTwoAndOne() {
        let free: (SIMD2<Float>) -> Bool = { _ in true }
        let abreast = EarsLineUp.spots(count: 2, edge: 0.1, free: free, halfWidth: { _ in 1.0 })
        XCTAssertEqual(abreast.count, 2); XCTAssertEqual(abreast[0].y, abreast[1].y, accuracy: 1e-5, "abreast while the floor allows")
        let diag = EarsLineUp.spots(count: 2, edge: 0.1, free: free, halfWidth: { _ in 0.6 })
        XCTAssertEqual(diag.count, 2, "a diagonal pair on a very narrow floor")
        XCTAssertTrue(EarsLineUp.gapsOK(diag)); XCTAssertGreaterThan(abs(diag[0].y - diag[1].y), 0.5)
        for p in diag { XCTAssertLessThanOrEqual(abs(p.x), 0.5 + 1e-4) }
        let one = EarsLineUp.spots(count: 1, edge: 0.1, free: free, halfWidth: { _ in 0.3 })
        XCTAssertEqual(one.count, 1); XCTAssertEqual(one[0].x, 0, accuracy: 1e-5)
        XCTAssertEqual(EarsLineUp.spots(count: 2, edge: 0.1, free: free, halfWidth: { _ in 0.3 }), [])
    }

    func testNoFormationThatFitsGivesNoSpots() {
        XCTAssertEqual(EarsLineUp.spots(count: 3, free: { _ in false }, halfWidth: { _ in 3.2 }), [])
        XCTAssertEqual(EarsLineUp.spots(count: 3, free: { _ in true }, halfWidth: { _ in 1.5 }), [], "too narrow for a row of three")
        let half = EarsLineUp.spots(count: 2, free: { $0.x > 0 }, halfWidth: { _ in 3.2 })
        XCTAssertTrue(half.isEmpty || half.allSatisfy { $0.x > 0 }, "one side blocked: nothing half-placed")
    }

    func testAssignmentNeverCrosses() {
        var g = SystemRandomNumberGenerator()
        func cross(_ a: SIMD2<Float>, _ b: SIMD2<Float>, _ c: SIMD2<Float>, _ d: SIMD2<Float>) -> Bool {
            func o(_ p: SIMD2<Float>, _ q: SIMD2<Float>, _ r: SIMD2<Float>) -> Float { (q.x - p.x) * (r.y - p.y) - (q.y - p.y) * (r.x - p.x) }
            return o(a, b, c) * o(a, b, d) < 0 && o(c, d, a) * o(c, d, b) < 0
        }
        for n in [2, 3] {
            let spots = Self.floorSpots(n)
            for _ in 0..<500 {
                let from = (0..<n).map { _ in SIMD2<Float>(Float.random(in: -2.8...2.8, using: &g), Float.random(in: -1...3.5, using: &g)) }
                let pick = EarsLineUp.assign(from: from, to: spots)
                XCTAssertEqual(Set(pick).count, n)
                for a in 0..<n { for b in (a + 1)..<n { XCTAssertFalse(cross(from[a], spots[pick[a]], from[b], spots[pick[b]]), "paths cross: \(from) -> \(pick)") } }
            }
        }
    }

    // MARK: the reactor

    func testNobodyMovesBeforeEightSeconds() {
        for n in [1, 2, 3] {
            let r = room(n); let anchor = start(r)
            let p0 = pos(r)
            feed(r, 7.5, anchor: anchor)
            XCTAssertTrue(r.reactor.placing.isEmpty, "\(n): no walk yet")
            XCTAssertEqual(r.reactor.lineUp, .waiting)
            for (a, b) in zip(p0, pos(r)) { XCTAssertLessThan(simd_distance(a, b), 0.5, "\(n): dancing in place") }
        }
    }

    func testTheyWalkIntoTheFormationFaceTheCameraAndDanceThere() {
        for n in [1, 2, 3] {
            let r = room(n); let anchor = start(r)
            feed(r, 8.5, anchor: anchor)
            XCTAssertEqual(r.reactor.lineUp, .active, "\(n): the formation is on after 8 s")
            let spots = Self.floorSpots(n)
            var smallest = Float.infinity
            feed(r, 16, anchor: anchor) { smallest = min(smallest, self.minGap(self.pos(r))) }
            XCTAssertTrue(r.reactor.placing.isEmpty, "\(n): everybody is placed")
            let p = pos(r)
            // everybody is on one of the spots (within a step or two of dancing) and nobody shares one
            var used = Set<Int>()
            for q in p {
                let k = spots.indices.min { simd_distance(spots[$0], q) < simd_distance(spots[$1], q) }!
                XCTAssertLessThan(simd_distance(spots[k], q), 0.5, "\(n): on a spot \(p) vs \(spots)"); used.insert(k)
            }
            XCTAssertEqual(used.count, n)
            if n > 1 { XCTAssertGreaterThanOrEqual(smallest, 1.2, "\(n): nobody comes close to anyone on the way (\(smallest))") }
            for q in r.rigs { XCTAssertLessThan(abs(wrapAngle(q.brain.yaw - q.brain.faceCameraYaw())), 0.5, "\(n): faces the camera") }
            XCTAssertEqual(r.reactor.freed, 0, "\(n): nobody had to be freed")
            let ev0 = r.reactor.events
            feed(r, 4, anchor: anchor)
            for i in 0..<n { XCTAssertGreaterThan(r.reactor.events[i, default: 0], ev0[i, default: 0] + 2, "\(n): \(i) dances (plants) at the spot") }
            XCTAssertTrue(r.reactor.skips.isEmpty, "\(n): no beat missed after the walk \(r.reactor.skips)")
            XCTAssertTrue(r.reactor.isDancing)
        }
    }

    func testTheMiddleOneOfThreeStandsBehind() {
        let r = room(3); let anchor = start(r)
        feed(r, 8.5 + 16, anchor: anchor)
        let p = pos(r).sorted { $0.x < $1.x }
        XCTAssertGreaterThan(p[0].y - p[1].y, 0.15); XCTAssertGreaterThan(p[2].y - p[1].y, 0.15)
        XCTAssertEqual(r.reactor.log.filter { $0.contains("formation") }.count, 1)
    }

    func testTimerRestartsWhenTheMusicDropsAndComesBackInTheTail() {
        let r = room(2); var anchor = start(r)
        feed(r, 5, anchor: anchor)
        r.handle(.musicStopped)
        r.run(1.0)
        anchor = r.now + 0.2
        r.handle(.musicStarted(EarBeat(bpm: bpm, anchor: anchor, strength: 3)))      // back inside the 2.5 s tail
        feed(r, 7, anchor: anchor)
        XCTAssertEqual(r.reactor.lineUp, .waiting, "7 s after the music came back: not yet")
        feed(r, 2, anchor: anchor)
        XCTAssertEqual(r.reactor.lineUp, .active)
    }

    func testASleeperIsLeftOutAndAvoided() {
        let r = room(3)
        var avoided: [[SIMD2<Float>]] = []
        r.reactor.lineUpSpots = { n, avoid, _ in avoided.append(avoid); return Self.floorSpots(n) }
        r.nap(1)
        let anchor = start(r)
        for _ in 0..<(9 * 2) { r.run(0.5, brains: false); r.handle(.musicBeat(EarBeat(bpm: bpm, anchor: anchor, strength: 3))) }
        XCTAssertEqual(Set(r.reactor.placing.keys), [0, 2], "the napper is not placed")
        XCTAssertEqual(avoided.first?.count, 1, "his place is kept clear")
    }

    func testReservedAndHeldDancersAreLeftOut() {
        let r = room(3)
        let anchor = start(r)
        r.rigs[2].brain.reserved = true
        feed(r, 8.5, anchor: anchor)
        XCTAssertEqual(Set(r.reactor.placing.keys).subtracting([0, 1]), [])
        XCTAssertNil(r.reactor.placing[2])
    }

    func testSwitchOffIsTodaysDance() {
        let r = room(3); r.reactor.lineUpAfter = nil
        let anchor = start(r); let p0 = pos(r)
        feed(r, 22, anchor: anchor)
        XCTAssertTrue(r.reactor.placing.isEmpty); XCTAssertEqual(r.reactor.lineUp, .waiting)
        for (a, b) in zip(p0, pos(r)) { XCTAssertLessThan(simd_distance(a, b), 0.5) }
    }

    func testNotInTheHomeRoomNobodyMoves() {
        let r = room(2, home: false); let anchor = start(r)
        feed(r, 14, anchor: anchor)
        XCTAssertEqual(r.reactor.lineUp, .waiting); XCTAssertTrue(r.reactor.placing.isEmpty)
    }

    func testASpotTheWalkCannotReachIsNeverUsed() {
        let r = room(3); r.reactor.lineUpSpots = { n, _, _ in Self.floorSpots(n, reach: { _ in false }) }
        let anchor = start(r)
        feed(r, 10, anchor: anchor)
        XCTAssertEqual(r.reactor.lineUp, .noFit)
    }

    func testTheReactorGivesTheProviderTheFloorsOwnReachRule() {
        let r = room(2)
        var answers: [Bool] = []
        r.reactor.lineUpSpots = { n, _, reach in answers = [reach(SIMD2(0, 1.8)), reach(SIMD2(40, 1.8))]; return Self.floorSpots(n) }
        let anchor = start(r)
        feed(r, 8.5, anchor: anchor)
        XCTAssertEqual(answers.count, 2, "the provider was handed the reach rule"); XCTAssertEqual(answers.last, false, "a point far outside the floor cannot be walked to")
    }

    func testNoFormationThatFitsMeansNobodyMoves() {
        let r = room(3); r.reactor.lineUpSpots = { _, _, _ in [] }
        let anchor = start(r); let p0 = pos(r)
        feed(r, 14, anchor: anchor)
        XCTAssertEqual(r.reactor.lineUp, .noFit); XCTAssertTrue(r.reactor.placing.isEmpty)
        XCTAssertEqual(r.reactor.log.filter { $0.contains("no formation") }.count, 1, "logged once")
        for (a, b) in zip(p0, pos(r)) { XCTAssertLessThan(simd_distance(a, b), 0.5) }
    }

    /// A session whose first dance is the turning one (dance 3) lines up too, faces the camera and keeps the beat.
    func testALineUpDuringTheTurningDance() {
        let r = room(3)
        for _ in 0..<2 { _ = start(r); r.run(0.5); r.handle(.musicStopped); r.run(EarsDance.tail + 1) }
        let anchor = start(r)
        XCTAssertEqual(r.reactor.firstDance, 2)
        feed(r, 8.5 + 18, anchor: anchor)
        XCTAssertEqual(r.reactor.lineUp, .active); XCTAssertTrue(r.reactor.placing.isEmpty)
        for q in r.rigs { XCTAssertLessThan(abs(wrapAngle(q.brain.yaw - q.brain.faceCameraYaw())), 0.5, "faces the camera in the formation") }
        XCTAssertEqual(r.reactor.freed, 0)
        let spots = Self.floorSpots(3)
        for q in pos(r) { XCTAssertLessThan(spots.map { simd_distance($0, q) }.min()!, 0.5) }
    }

    func testMusicStopsOnTheWayTheyFinishTheWalkAndGoBackToLife() {
        let r = room(3); let anchor = start(r)
        feed(r, 9, anchor: anchor)
        XCTAssertFalse(r.reactor.placing.isEmpty, "mid-walk")
        r.handle(.musicStopped)
        r.run(EarsDance.tail + 1)
        XCTAssertFalse(r.reactor.isDancing); XCTAssertTrue(r.reactor.placing.isEmpty)
        for q in r.rigs { XCTAssertFalse(q.brain.ears.dancing); if case .goTo? = q.brain.pending { XCTFail("a request is left") } }
    }
}
