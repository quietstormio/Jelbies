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

    // MARK: 3 · the stall-guard serve lands where it is aimed

    /// One serve by a server whose body is held at |x| = `x` (he cannot get behind the line): the sim's final aim point and where the ball would land untouched. nil when it was never struck.
    private func stalledServe(x: Float, seed: UInt64) -> (aim: SIMD2<Float>, kind: String, land: SIMD2<Float>?)? {
        var s = VolleySim(mode: .match(.shore), mine: [VolleyStats(), VolleyStats()], seed: seed, firstServe: Int(seed % 2))
        var bodies = (0..<4).map { VolleyKBody(x: T.startX[$0], z: T.startZ[$0], side: $0 < 2 ? 1 : -1) }
        let held = s.servingPlayer          // (he is held from the first frame: the body is kinematic, so it must be where the sim thinks it is)
        var tapped = false
        for _ in 0..<(60 * 20) {
            for i in 0..<4 {
                if i == held, bodies[i].ph == .ground { bodies[i].x = (i < 2 ? -1 : 1) * x; bodies[i].z = 0 }
                bodies[i].step(1.0 / 60)
                s.setBody(i, x: bodies[i].x, z: bodies[i].z, lift: bodies[i].lift, top: bodies[i].top, grounded: bodies[i].grounded, yaw: bodies[i].yaw)
                if i == held { let smp = bodies[i].samples(); s.setSamples(i) { $0 = smp } }
                if bodies[i].finished { s.bodyDone(i) }
            }
            if held == 0 {          // (the human server: the toss tap, then the serve tap at the top)
                if s.phase == .serveWait, s.serverMayToss { s.tap() }
                else if s.hitLabel == "Serve!", let r = s.ring, !tapped, r.tau - r.lead <= 0.03 { s.tap(); tapped = true }
            }
            s.tick(dt: 1.0 / 60)
            for e in s.takeEvents() {
                switch e {
                case .jump(let i, let dx, let dz, let apex, let blk): bodies[i].jump(dx: dx, dz: dz, apex: apex, block: blk)
                case .contact(let i, let kind, _, _, _, _) where kind == .serve:
                    XCTAssertEqual(i, held)
                    let r = VolleyHarness.untouchedLandingPoint(s, serverTeam: i / 2)
                    return (s.solvedTarget, r.kind, r.at)
                default: break
                }
            }
        }
        return nil
    }

    func testStalledServeLandsWhereItIsAimed() {
        var shares: [Float: Float] = [:]
        for x: Float in [3.65, 3.2, 2.6, 2.0] {          // (3.65 = the serve spot behind the line, for the reference)
            var n = 0, ins = 0, worst: Float = 0, sum: Float = 0
            for k in 0..<200 {
                guard let r = stalledServe(x: x, seed: 4000 + UInt64(k) * 7919) else { XCTFail("x=\(x) seed \(k): never struck"); continue }
                guard let land = r.land else { continue }
                let err = simd_distance(land, r.aim)
                worst = max(worst, err); sum += err; n += 1
                if r.kind == "in" { ins += 1 }
            }
            shares[x] = Float(ins) / Float(max(n, 1))
            print(String(format: "VOLLEYSTALL x=%.2f serves %d worst error %.3f mean %.3f in-share %.3f", x, n, worst, sum / Float(max(n, 1)), shares[x]!))
            XCTAssertGreaterThan(n, 150, "x=\(x)")
            XCTAssertLessThan(worst, 0.15, "x=\(x): a serve landed \(worst) m from where it was aimed")
        }
        for x: Float in [3.2, 2.6, 2.0] { XCTAssertEqual(shares[x]!, shares[3.65]!, accuracy: 0.04, "x=\(x): the share of serves that land in differs from a serve from behind the line") }
    }

    // MARK: 4 · "Jump for me over hurdles" does not take the walking away

    /// The four combinations of the movement assist and the jump assist.
    private let combos: [(move: Bool, jump: Bool)] = [(false, false), (false, true), (true, false), (true, true)]

    func testStickDrivesThePlayerWheneverMovementAssistIsOff() {
        for c in combos {
            var s = VolleySim(mode: .match(.sandcastle), mine: [VolleyStats(), VolleyStats()], seed: 9, firstServe: 1)
            s.autoMove = c.move; s.autoJump = c.jump
            s.debugRally(possession: 1, touches: 0)
            s.debugBall(pos: SIMD2(2.5, 3.0), vel: SIMD2(0.3, 1.0), z: 0)          // (a ball high over the other court: nothing to do but walk)
            s.setBody(0, x: -2.0, z: 0, lift: 0, top: 1.35, grounded: true)
            s.setStick(SIMD2(0, 1))
            for _ in 0..<3 { s.tick(dt: 1.0 / 60); _ = s.takeEvents() }
            let pushed = s.players[0].wantZ - s.players[0].z
            // movement assist off: the stick always drives him, whatever the jump assist says. Movement assist on with the jump assist off keeps the shipped One-Button rule (a thumb on the stick
            // still steers him); with both on he is a computer player and the stick is not read.
            if !c.move || !c.jump { XCTAssertGreaterThan(pushed, 0.5, "movement assist \(c.move), jump assist \(c.jump): the stick must drive him (wish moved \(pushed) m)") }
            else { XCTAssertLessThan(pushed, 0.5, "both assists on: he plays himself, the stick is not read (wish moved \(pushed) m)") }
        }
    }

    /// Kinematic stand-in body: steps `i` toward its wish at a walking pace.
    private func walk(_ s: inout VolleySim, _ i: Int, speed: Float = 1.2) {
        let p = s.players[i]
        let dx = p.wantX - p.x, dz = p.wantZ - p.z, d = simd_length(SIMD2(dx, dz))
        let l = min(d, speed / 60), k: Float = d > 1e-4 ? l / d : 0
        s.setBody(i, x: p.x + dx * k, z: p.z + dz * k, lift: 0, top: 1.35, grounded: true); s.setCrown(i, SIMD3(p.x + dx * k, 1.35, p.z + dz * k))
    }

    func testServeLineIsReachedByWalkingInEveryCombination() {
        for c in combos {
            var s = VolleySim(mode: .match(.sandcastle), mine: [VolleyStats(), VolleyStats()], seed: 1, firstServe: 0)
            s.autoMove = c.move; s.autoJump = c.jump
            var k = 0, reached: Float?, waitStart: Float?
            while k < 60 * 12 {
                for i in 0..<4 { walk(&s, i) }
                if s.phase == .serveWait, waitStart == nil { waitStart = s.clock }
                if s.phase == .serveWait || s.phase == .rally, reached == nil, s.serverBehindLine { reached = s.clock }
                if s.phase == .serveWait, s.serverMayToss, s.serverBehindLine { s.tap() }
                if s.phase == .rally { break }
                s.tick(dt: 1.0 / 60); _ = s.takeEvents(); k += 1
            }
            XCTAssertEqual(s.phase, .rally, "move \(c.move) jump \(c.jump): the serve never started")
            XCTAssertNotNil(reached, "move \(c.move) jump \(c.jump): he never got behind the line")
            XCTAssertLessThan((reached ?? 99) - (waitStart ?? 0), T.serveStallSeconds - 1, "move \(c.move) jump \(c.jump): he walked to the line by himself, not by the stall guard (reached \(reached ?? -1), wait began \(waitStart ?? -1))")
        }
    }

    func testAFullMatchCanBePlayedInEveryCombination() {
        for c in combos {
            let m = VolleyHarness.play(tier: .sandcastle, seed: 61, profile: .ordinary, autoMove: c.move, autoJump: c.jump)
            XCTAssertLessThan(m.seconds, 390, "move \(c.move) jump \(c.jump): the match did not finish")
            XCTAssertGreaterThanOrEqual(max(m.score[0], m.score[1]), T.pointsToWin, "move \(c.move) jump \(c.jump): score \(m.score)")
            XCTAssertGreaterThan(m.hServes, 0, "move \(c.move) jump \(c.jump): the player never served")
            XCTAssertEqual(m.hServeWhiffs, 0, "move \(c.move) jump \(c.jump)")
        }
    }

    // MARK: 5 · the serve button and prompt follow the condition the tap uses

    func testServeButtonAndPromptFollowWhatTheTapDoes() {
        var s = VolleySim(mode: .match(.sandcastle), mine: [VolleyStats(), VolleyStats()], seed: 5, firstServe: 0)
        toServeWait(&s)
        var checked = 0, lit = 0, dimmed = 0
        for k in 0..<(60 * 8) {
            guard s.phase == .serveWait else { break }
            s.setBody(0, x: -1.0, z: 0, lift: 0, top: 1.35, grounded: true)          // (held in front of the line: only the stall guard can start the serve)
            XCTAssertEqual(s.hitLabel, "Toss", "tick \(k): the serve label, never Hit")
            XCTAssertEqual(s.hitDimmed, !s.serverMayToss, "tick \(k): the button is dimmed exactly when a tap will not toss")
            if s.serverMayToss { lit += 1 } else { dimmed += 1 }
            checked += 1
            s.tick(dt: 1.0 / 60); _ = s.takeEvents()
        }
        XCTAssertGreaterThan(dimmed, 300); XCTAssertGreaterThan(lit, 10, "the stall guard ran out and the button lit up")
        XCTAssertGreaterThan(checked, 0)
    }

    // MARK: 6 · `-VolleyOld 1` is the shipped play

    func testOldPlayIsTheShippedRulesForTheServeButtonAndLabels() {
        VolleyTuning.old = true
        defer { VolleyTuning.old = false }
        var s = VolleySim(mode: .match(.sandcastle), mine: [VolleyStats(), VolleyStats()], seed: 5, firstServe: 0)
        toServeWait(&s)
        XCTAssertEqual(s.servingPlayer, 0)
        for k in 0..<(60 * 10) {
            s.setBody(0, x: -1.0, z: 0, lift: 0, top: 1.35, grounded: true)          // (held in front of the line, for longer than the 8 s the computer's server waits)
            XCTAssertEqual(s.hitLabel, "Toss"); XCTAssertTrue(s.hitDimmed, "tick \(k)")
            XCTAssertFalse(s.tapTosses)
            s.tap()
            if s.phase != .serveWait { break }
            s.tick(dt: 1.0 / 60); _ = s.takeEvents()
        }
        XCTAssertGreaterThan(s.phaseT, 9.0, "he stayed in the serve wait: the player never tosses from in front of the line, whatever the wait")
        XCTAssertEqual(s.phase, .serveWait)
        // the label in the air is the shipped one: Spike, with no Hit / own-serve exception
        var r = rally(partner: .stand, actT: 0)
        r.setBody(0, x: r.players[0].x, z: r.players[0].z, lift: 0.4, top: 1.35, grounded: false); r.debugAct(0, .jump, t: 0.05)
        XCTAssertEqual(r.hitLabel, "Spike")
        XCTAssertFalse(r.tapDeferred, "the partner-is-up rule is not in the old play")
    }
}
