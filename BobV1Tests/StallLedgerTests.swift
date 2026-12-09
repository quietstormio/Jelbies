//
//  StallLedgerTests.swift
//  stuck-measure-r1: the stall ledger (StallLedger.swift) classifies what it should, and costs next to nothing.
//  (a) a blocked walker names its blocker, (b) a yield wait is `waiting`, (c) a give-up followed by the same request is ONE chain that never arrived,
//  (d) a plain idle stand is `rest` and writes no row, (e) an unobstructed walk gives no episode, (f) the cost per frame with three bodies.
//

import XCTest
import simd
@testable import BobV1

@MainActor
final class StallLedgerTests: XCTestCase {
    nonisolated(unsafe) static var keep: [AnyObject] = []          // (a lab must outlive the test: freeing one aborts, as RoomWatchTests keeps its own)
    override func setUp() {
        StallLedger.shared.reset(); StallLedger.store = true; StallLedger.writeFile = false; StallLedger.on = true
        StallLedger.shared.sceneOverride = "test"
    }
    override func tearDown() {
        StallLedger.on = false; StallLedger.store = false; StallLedger.writeFile = true; StallLedger.shared.sceneOverride = nil; StallLedger.shared.reset()
    }

    /// Three real brains in the lab; none of them is ticked here, the test sets their fields and feeds the ledger by hand (60 Hz).
    private func hand() -> (SocialTests.Lab, BlobBrain, BlobBrain, BlobBrain) {
        StallLedger.on = false
        let lab = SocialTests.Lab(n: 3, positions: SocialTests.starts, quiet: true, seed: 5)
        StallLedger.on = true
        Self.keep.append(lab)
        let a = lab.rigs[0].brain, o = lab.rigs[1].brain, c = lab.rigs[2].brain
        a.px = 0; a.pz = 0; o.px = 0; o.pz = 0.9; c.px = 6; c.pz = -6
        return (lab, a, o, c)
    }
    private func feed(_ bs: [BlobBrain], frames: Int) { for _ in 0..<frames { for b in bs { StallLedger.shared.sample(b, dt: 1.0 / 60) } } }

    func testBlockedWalkerNamesItsBlocker() {
        let (lab, a, o, c) = hand(); _ = lab
        a.script = .walk(target: SIMD2(0, 3), then: .none); a.activity = .walking; a.steerStall = 2
        feed([a, o, c], frames: 150)
        StallLedger.shared.finish()
        let e = StallLedger.shared.rows.filter { $0.hasPrefix("E\t") }
        XCTAssertEqual(e.count, 1, "one blocked episode: \(StallLedger.shared.rows)")
        XCTAssertTrue(e.first?.contains("\tblocked\t") ?? false)
        XCTAssertTrue(e.first?.contains("id=1 ") ?? false, "names the blocker body 1: \(e.first ?? "")")
        XCTAssertTrue(StallLedger.shared.stats.keys.contains { $0.hasPrefix("blocked|") && $0.hasSuffix("|still") })
    }

    func testYieldWaitIsWaiting() {
        let (lab, a, o, c) = hand(); _ = lab
        a.script = .walk(target: SIMD2(0, 3), then: .none); a.activity = .walking; a.heldByPeer = true; a.steerWait = 1
        feed([a, o, c], frames: 150)
        StallLedger.shared.finish()
        let e = StallLedger.shared.rows.filter { $0.hasPrefix("E\t") }
        XCTAssertEqual(e.count, 1)
        XCTAssertTrue(e.first?.contains("\twaiting\t") ?? false, "\(e.first ?? "")")
        XCTAssertTrue(e.first?.contains("peerHold") ?? false)
        a.heldByPeer = false; a.steerWait = 0; a.yieldT = 0.5
    }

    func testGiveUpThenSameRequestIsOneChainNeverArrived() {
        let (lab, a, o, c) = hand(); _ = lab
        let dest = SIMD2<Float>(0, 3)
        a.script = .walk(target: dest, then: .none); a.activity = .walking; a.steerStall = 2
        feed([a, o, c], frames: 150)
        StallLedger.event(.giveUp, who: a.steerID, why: "steerGiveUp")
        a.script = .none; a.activity = .idle; a.steerStall = 0
        feed([a, o, c], frames: 60)
        a.script = .walk(target: dest + SIMD2(0.1, 0), then: .none); a.activity = .walking; a.steerStall = 2          // the same place again (within 0.5 u)
        feed([a, o, c], frames: 150)
        StallLedger.shared.finish()
        let ch = StallLedger.shared.rows.filter { $0.hasPrefix("C\t") }
        XCTAssertEqual(ch.count, 1, "one chain: \(StallLedger.shared.rows)")
        XCTAssertTrue(ch.first?.contains("never arrived") ?? false)
        XCTAssertTrue(ch.first?.contains("episodes=2") ?? false, "\(ch.first ?? "")")
        XCTAssertEqual(StallLedger.shared.chainsNever, 1)
        XCTAssertTrue(StallLedger.shared.rows.contains { $0.contains("gaveUp:steerGiveUp") }, "the give-up is named in how it ended")
    }

    func testPlainStandIsRestAndWritesNoRow() {
        let (lab, a, o, c) = hand(); _ = lab
        feed([a, o, c], frames: 300)
        StallLedger.shared.finish()
        XCTAssertTrue(StallLedger.shared.rows.isEmpty, "\(StallLedger.shared.rows)")
        XCTAssertTrue(StallLedger.shared.stats.keys.contains { $0.hasPrefix("rest|") })
        XCTAssertEqual(StallLedger.shared.sec[.blocked] ?? 0, 0)
    }

    func testUnobstructedWalkGivesNoEpisode() throws {
        GameCamera.configureRoom(count: 1, option: .A, wide: 2); _ = GameCamera.camera(aspect: 440 / 956); _ = GameCamera.refreshRoam(aspect: 440 / 956)
        RoomLayout.dynamicBoxes = []; RoomLayout.apply(RoomCatalog.home)
        defer { GameCamera.configureRoom(count: 1); GameCamera.clearRoam(); RoomLayout.apply(RoomCatalog.home) }
        StallLedger.on = false
        let start = JellyRoster.spawnSpots(count: 1)[0]
        let lab = SocialTests.Lab(n: 1, positions: [start], quiet: true, seed: 9)
        Self.keep.append(lab)
        let b = lab.rigs[0].brain
        b.homeRoom = true
        StallLedger.shared.reset(); StallLedger.on = true
        var lo = SIMD2<Float>(-3, -3), hi = SIMD2<Float>(3, 3)
        if let f = GameCamera.roamFloor { lo = f.bounds.min; hi = f.bounds.max }
        let mid = (lo + hi) / 2
        let toMid = mid - b.position
        let goal = b.position + (simd_length(toMid) > 0.1 ? simd_normalize(toMid) : SIMD2(0, 1)) * min(1.5, max(simd_length(toMid), 0.8))
        b.requestNow(.goTo(goal))
        var closest = Float.greatestFiniteMagnitude
        for _ in 0..<(60 * 8) { lab.tick(watching: false); closest = min(closest, simd_distance(b.position, goal)) }
        print("[stallledger-walk] closest \(closest) end \(simd_distance(b.position, goal))")
        StallLedger.shared.finish()
        let eps = StallLedger.shared.rows.filter { $0.hasPrefix("E\t") }
        XCTAssertTrue(eps.isEmpty, "no blocked / waiting / other episode on an open floor: \(eps)")
        XCTAssertLessThan(closest, 0.5, "the walk arrived (closest approach; he may walk on afterwards)")
    }

    func testCostPerFrameWithThreeBodies() {
        let (lab, a, o, c) = hand(); _ = lab
        a.script = .walk(target: SIMD2(0, 3), then: .none); a.activity = .walking
        StallLedger.shared.finish()
        let n = 100_000
        let t0 = CACurrentMediaTime()
        for i in 0..<n {
            if i % 50 == 0 { c.px += 0.05 }          // (one body moves now and then: the rings, the still test and the open / close all run)
            StallLedger.shared.sample(a, dt: 1.0 / 60); StallLedger.shared.sample(o, dt: 1.0 / 60); StallLedger.shared.sample(c, dt: 1.0 / 60)
        }
        let us = (CACurrentMediaTime() - t0) / Double(n) * 1e6
        print("[stallledger] cost \(String(format: "%.3f", us)) microseconds per frame with three bodies (\(n) frames)")
        MotionLog.write("STALLLEDGER cost \(String(format: "%.3f", us)) us per frame, three bodies, \(n) frames")
        XCTAssertLessThan(us, 20, "negligible per frame")
    }
}
