//
//  VolleyServeLineTests.swift
//  A serve starts only from behind the server's own back line: a toss from inside the court is refused (human and computer), allowed from behind, and the computer's serve spot is behind it.
//

import XCTest
import simd
@testable import BobV1

final class VolleyServeLineTests: XCTestCase {
    private typealias T = VolleyTuning

    /// Ticks the sim with every body held at (or walked toward) `xs`, until the serve wait begins.
    private func toServeWait(_ s: inout VolleySim) {
        var k = 0
        while s.phase != .serveWait, k < 600 {
            for i in 0..<4 { s.setBody(i, x: s.players[i].x, z: s.players[i].z, lift: 0, top: 1.35, grounded: true); s.setCrown(i, SIMD3(s.players[i].x, 1.35, s.players[i].z)) }
            s.tick(dt: 1.0 / 60); _ = s.takeEvents(); k += 1
        }
        XCTAssertEqual(s.phase, .serveWait)
    }

    func testHumanTossIsRefusedInsideTheCourtAndAllowedBehindTheLine() {
        var s = VolleySim(mode: .match(.sandcastle), mine: [VolleyStats(), VolleyStats()], seed: 1, firstServe: 0)
        toServeWait(&s)
        XCTAssertEqual(s.servingPlayer, s.controlled)
        XCTAssertLessThan(abs(s.players[0].x), T.serveBehind, "he starts inside his court")
        XCTAssertFalse(s.serverBehindLine)
        s.tap()
        XCTAssertEqual(s.phase, .serveWait, "no toss from inside the court")
        s.setBody(0, x: -(T.serveBehind - 0.02), z: 0, lift: 0, top: 1.35, grounded: true)          // (just on the line: still not behind it)
        s.tap()
        XCTAssertEqual(s.phase, .serveWait, "on the line is not behind it")
        s.setBody(0, x: -T.serveX, z: 0, lift: 0, top: 1.35, grounded: true)
        XCTAssertTrue(s.serverBehindLine)
        s.tap()
        XCTAssertEqual(s.phase, .rally, "behind the line the toss goes")
    }

    /// Kinematic body stand-in: steps `i` toward its wish at a walking pace.
    private func walk(_ s: inout VolleySim, _ i: Int, speed: Float = 1.2) {
        let p = s.players[i]
        let d = p.wantX - p.x, step = max(-speed / 60, min(speed / 60, d))
        s.setBody(i, x: p.x + step, z: p.z, lift: 0, top: 1.35, grounded: true); s.setCrown(i, SIMD3(p.x + step, 1.35, p.z))
    }

    func testHumanServerWalksBehindTheLineByHimself() {
        var s = VolleySim(mode: .match(.sandcastle), mine: [VolleyStats(), VolleyStats()], seed: 1, firstServe: 0)
        var k = 0, reachedAt: Float?, tossedWhileInside = false
        var waitStart: Float?
        while k < 60 * 6 {
            for i in 0..<4 { walk(&s, i) }
            if s.phase == .serveWait, waitStart == nil { waitStart = s.clock }
            let wasInside = !s.serverBehindLine
            if s.phase == .serveWait {
                s.tap()          // (spamming the button the whole time: refused until he is out)
                if s.phase == .rally, wasInside { tossedWhileInside = true }
                if s.phase == .rally { break }
            }
            s.tick(dt: 1.0 / 60); _ = s.takeEvents(); k += 1
            if s.serverBehindLine, reachedAt == nil { reachedAt = s.clock }
        }
        XCTAssertFalse(tossedWhileInside, "no toss from inside the court")
        guard let t = reachedAt else { return XCTFail("he never reached the line with no stick input") }
        XCTAssertLessThanOrEqual(t - (waitStart ?? 0), 2.0, "within 2 s of the serve wait (reached at \(t))")
        XCTAssertEqual(s.phase, .rally, "and then the toss went")
    }

    func testStickStillOverridesTheAutoWalkButNoTossBeforeTheLine() {
        var s = VolleySim(mode: .match(.sandcastle), mine: [VolleyStats(), VolleyStats()], seed: 1, firstServe: 0)
        for _ in 0..<150 { for i in 0..<4 { walk(&s, i) }; s.setStick(SIMD2(1, 0)); s.tick(dt: 1.0 / 60); _ = s.takeEvents() }          // (thumb toward the net the whole time)
        XCTAssertEqual(s.phase, .serveWait)
        XCTAssertFalse(s.serverBehindLine)
        s.tap()
        XCTAssertEqual(s.phase, .serveWait)
    }

    func testComputerServesFromBehindItsBackLine() {
        var s = VolleySim(mode: .match(.sandcastle), mine: [VolleyStats(), VolleyStats()], seed: 1, firstServe: 1)
        var tossX: Float?
        var k = 0
        while tossX == nil, k < 60 * 20 {
            for i in 0..<4 {
                let p = s.players[i]
                let d = p.wantX - p.x
                let nx = p.x + max(-0.02, min(0.02, d))
                s.setBody(i, x: nx, z: p.z, lift: 0, top: 1.35, grounded: true); s.setCrown(i, SIMD3(nx, 1.35, p.z))
            }
            s.tick(dt: 1.0 / 60)
            for e in s.takeEvents() { if case .serveToss(let i) = e { tossX = s.players[i].x } }
            k += 1
        }
        guard let x = tossX else { return XCTFail("the computer tossed") }
        XCTAssertGreaterThanOrEqual(abs(x), T.serveBehind, "tossed from x=\(x)")
        XCTAssertGreaterThan(x, 0, "on its own end")
        XCTAssertLessThan(abs(T.serveX), T.standLimit)
    }

    func testComputerFrontSlotServerAlsoWalksBehindTheLineWithoutTheFallback() {
        var s = VolleySim(mode: .match(.sandcastle), mine: [VolleyStats(), VolleyStats()], seed: 1, firstServe: 0)
        s.debugRally(possession: 0, touches: 1)
        s.forcePoint(team: 1)          // (side out to them: their second server, who starts at the front slot)
        var tossX: Float?
        var k = 0
        var phaseTAtToss: Float = 0
        while tossX == nil, k < 60 * 30 {
            for i in 0..<4 {
                let p = s.players[i]
                let d = p.wantX - p.x
                let nx = p.x + max(-0.02, min(0.02, d))
                s.setBody(i, x: nx, z: p.z, lift: 0, top: 1.35, grounded: true); s.setCrown(i, SIMD3(nx, 1.35, p.z))
            }
            s.tick(dt: 1.0 / 60)
            for e in s.takeEvents() { if case .serveToss(let i) = e { tossX = s.players[i].x; phaseTAtToss = s.phaseT; XCTAssertEqual(i, 3, "the second server") } }
            k += 1
        }
        guard let x = tossX else { return XCTFail("the computer tossed") }
        XCTAssertGreaterThanOrEqual(abs(x), T.serveBehind, "tossed from x=\(x)")
        XCTAssertGreaterThan(x, 0, "on its own end")
        XCTAssertLessThan(phaseTAtToss, 8, "he got there on his own, not by the soft-lock fallback")
        XCTAssertLessThan(abs(T.serveX), T.standLimit)
    }
}
