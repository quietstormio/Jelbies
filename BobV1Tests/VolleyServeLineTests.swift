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

    func testHumanCanStandBehindTheLine() {
        var s = VolleySim(mode: .match(.sandcastle), mine: [VolleyStats(), VolleyStats()], seed: 1, firstServe: 0)
        toServeWait(&s)
        s.setStick(SIMD2(-1, 0))
        var k = 0
        while !s.serverBehindLine, k < 600 {
            let p = s.players[0]
            let step = min(abs(p.wantX - p.x), 0.02) * (p.wantX < p.x ? -1 : 1)
            s.setBody(0, x: p.x + step, z: p.z, lift: 0, top: 1.35, grounded: true); s.setCrown(0, SIMD3(p.x + step, 1.35, p.z))
            s.tick(dt: 1.0 / 60); _ = s.takeEvents(); k += 1
        }
        XCTAssertTrue(s.serverBehindLine, "the stick walks him out behind the line (wish \(s.players[0].wantX))")
        XCTAssertGreaterThanOrEqual(abs(s.players[0].wantX), T.serveBehind)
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
