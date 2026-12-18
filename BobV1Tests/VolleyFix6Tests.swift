//
//  VolleyFix6Tests.swift
//  Six reviewed bugs in the volleyball rules (volley-play-r1, the fix round): the eaten tap, the serve button's labels, the stall-guard serve, the accessibility movement help, the old play.
//

import XCTest
import simd
@testable import BobV1

@MainActor
final class VolleyFix6Tests: XCTestCase {
    private typealias T = VolleyTuning

    // MARK: 1 · the partner-is-up rule

    /// A rally with the opponents' ball falling toward the player's court. Player 0 is the human (standing, 0.8 m from the landing spot), player 1 his partner `dx` m from it in `act`.
    private func rally(partner act: VolleyAct, actT: Float, dx: Float = 0.2, grounded: Bool = false, lastHit: Int = 2) -> VolleySim {
        var s = VolleySim(mode: .match(.sandcastle), mine: [VolleyStats(), VolleyStats()], seed: 3, firstServe: 1)
        s.debugRally(possession: 1, touches: 1)
        s.debugTouches([0, 1], last: lastHit)
        s.debugBall(pos: SIMD2(-0.6, 3.2), vel: SIMD2(-1.4, -0.5), z: 0)
        let tH = s.timeToHeight(1.55)!
        let land = SIMD2(s.xAfter(tH), s.zAfter(tH))
        s.setBody(0, x: land.x - 0.8, z: land.y, lift: 0, top: 1.35, grounded: true)
        s.setBody(1, x: land.x + dx, z: land.y, lift: grounded ? 0 : 0.3, top: 1.35, grounded: grounded)
        s.debugAct(1, act, t: actT)
        s.debugAct(0, .stand, t: 0)
        return s
    }

    func testTapIsLeftToAPartnerWhoIsRisingInARealJumpUnderTheBall() {
        var s = rally(partner: .jump, actT: 0.2)
        XCTAssertTrue(s.tapDeferred); XCTAssertTrue(s.hitDimmed, "the button must not promise a hit")
        s.tap()
        XCTAssertEqual(s.players[0].act, .stand, "the partner has it: the tap leaves it to him")
    }

    func testTapActsWhenThePartnerIsBlockingDivingOrNotUnderTheBall() {
        for act in [VolleyAct.block, .dive, .spike] {
            var s = rally(partner: act, actT: 0.2)
            XCTAssertFalse(s.tapDeferred, "\(act)"); XCTAssertFalse(s.hitDimmed)
            s.tap()
            XCTAssertNotEqual(s.players[0].act, .stand, "a partner in \(act) does not take the tap away")
        }
        var far = rally(partner: .jump, actT: 0.2, dx: 1.0)          // (a jump only reaches 0.6)
        XCTAssertFalse(far.tapDeferred); far.tap()
        XCTAssertNotEqual(far.players[0].act, .stand, "a jump 1 m from the ball cannot play it: the tap acts")
        var late = rally(partner: .jump, actT: T.crouch + T.airTime(apex: T.apex(hops: 0.35)) * 0.5 + 0.2)          // (past the top: coming down)
        XCTAssertFalse(late.tapDeferred); late.tap()
        XCTAssertNotEqual(late.players[0].act, .stand, "a partner who is already coming down does not take it")
        var last = rally(partner: .jump, actT: 0.2, lastHit: 1)          // (he touched it last: he may not touch it again)
        XCTAssertFalse(last.tapDeferred); last.tap()
        XCTAssertNotEqual(last.players[0].act, .stand, "the last hitter cannot take the ball again")
    }

    // MARK: 2 · the serve jump never reads "Spike"

    /// Ticks (every body held where it stands) until the serve wait begins.
    private func toServeWait(_ s: inout VolleySim) {
        var k = 0
        while s.phase != .serveWait, k < 600 {
            for i in 0..<4 { s.setBody(i, x: s.players[i].x, z: s.players[i].z, lift: 0, top: 1.35, grounded: true); s.setCrown(i, SIMD3(s.players[i].x, 1.35, s.players[i].z)) }
            s.tick(dt: 1.0 / 60); _ = s.takeEvents(); k += 1
        }
        XCTAssertEqual(s.phase, .serveWait)
    }

    func testOwnServeJumpNeverReadsSpike() {
        var s = VolleySim(mode: .match(.sandcastle), mine: [VolleyStats(), VolleyStats()], seed: 5, firstServe: 0)
        toServeWait(&s)
        XCTAssertEqual(s.servingPlayer, 0)
        s.setBody(0, x: -T.serveX, z: 0, lift: 0, top: 1.35, grounded: true)
        s.tap(); XCTAssertEqual(s.phase, .rally)
        var k = 0, jumped = false, airTicks = 0
        while s.lastHit < 0, s.phase == .rally, k < 400 {
            let x = s.players[0].x
            let jumping = s.players[0].act == .jump
            s.setBody(0, x: x, z: 0, lift: jumping ? 0.4 : 0, top: 1.35, grounded: !jumping); s.setCrown(0, SIMD3(x, 1.35, 0))
            if s.hitLabel == "Serve!", !jumped { s.tap(); jumped = true; XCTAssertEqual(s.players[0].act, .jump) }
            else if jumped, s.lastHit < 0 { airTicks += 1; XCTAssertNotEqual(s.hitLabel, "Spike", "tick \(k): the serve jump reads Spike"); XCTAssertNotEqual(s.hitLabel, "Block") }
            s.tick(dt: 1.0 / 60); _ = s.takeEvents(); k += 1
        }
        XCTAssertTrue(jumped); XCTAssertGreaterThan(airTicks, 5, "the serve jump lasted")
    }
}
