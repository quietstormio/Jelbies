//
//  VolleyContactPlanTests.swift
//  The contact plan (VolleySim.predictContact): where and when the ball will meet a body that has begun a move. A standing body has a plan only when a hit is coming; for a jumping body the predicted
//  time is the real time of the hit (a kinematic body on the same jump arc the plan assumes, so this checks the ball's flight, the reach test and the step bookkeeping).
//

import XCTest
import simd
@testable import BobV1

final class VolleyContactPlanTests: XCTestCase {
    private typealias T = VolleyTuning

    private func feed(_ s: inout VolleySim) {
        for i in 0..<4 {
            let p = s.players[i]
            var lift: Float = 0
            if p.act != .stand {
                let apex = T.apex(hops: p.stats.hops), air = T.airTime(apex: apex)
                let age = p.moveT - T.crouch
                if age > 0, age < air { let u = age / air; lift = apex * 4 * u * (1 - u) }
            }
            let top = T.bodyTop + lift
            s.setBody(i, x: p.x, z: p.z, lift: lift, top: top, grounded: lift == 0)
            s.setCrown(i, SIMD3(p.x, top, p.z))
            s.setSamples(i) { a in
                a.removeAll()
                for k in 0..<24 { let t = Float(k) / 24 * 2 * .pi; a.append(SIMD2(p.x + 0.55 * cosf(t), 0.65 + lift + 0.65 * sinf(t))) }
            }
        }
    }

    /// A standing body has a plan only when the ball on its present flight will be counted as a hit on him; the plan's time is the real hit's time.
    func testAStandingBodyHasAPlanOnlyWhenAHitIsComing() {
        var s = VolleySim(mode: .match(.sandcastle), mine: [VolleyStats(), VolleyStats()], seed: 1, firstServe: 0)
        s.debugRally(possession: 0, touches: 1)
        feed(&s)
        s.debugBall(pos: SIMD2(2.5, 3.0), vel: .zero, z: 0)          // (falling on the other court, nowhere near him)
        XCTAssertNil(s.predictContact(0, horizon: 1.5), "no ball coming: no plan")
        let p0 = s.players[0]
        s.debugBall(pos: SIMD2(p0.x, 2.6), vel: .zero, z: p0.z)          // (about to land on his head)
        guard let plan = s.predictContact(0, horizon: 1.5) else { return XCTFail("a ball about to land on him has a plan") }
        XCTAssertTrue(plan.predicted)
        XCTAssertGreaterThan(plan.eta, 0.2)
        var real: Float?
        let t0 = s.clock
        for _ in 0..<(60 * 3) where real == nil {
            feed(&s)
            s.tick(dt: 1.0 / 60)
            for e in s.takeEvents() { if case .contact(let i, let kind, _, _, _, _) = e, i == 0 { real = s.clock - t0; XCTAssertEqual(kind, plan.hit) } }
        }
        guard let r = real else { return XCTFail("the ball hit him") }
        XCTAssertEqual(r, plan.eta, accuracy: 0.12)
    }

    /// A body of about 546 samples (the real soft body's every-fourth-particle list) for the cost measurement.
    private func feedDense(_ s: inout VolleySim) {
        for i in 0..<4 {
            let p = s.players[i]
            var lift: Float = 0
            if p.act != .stand {
                let apex = T.apex(hops: p.stats.hops), air = T.airTime(apex: apex)
                let age = p.moveT - T.crouch
                if age > 0, age < air { let u = age / air; lift = apex * 4 * u * (1 - u) }
            }
            let top = T.bodyTop + lift
            s.setBody(i, x: p.x, z: p.z, lift: lift, top: top, grounded: lift == 0)
            s.setCrown(i, SIMD3(p.x, top, p.z))
            s.setSamples(i) { a in
                a.removeAll()
                for k in 0..<546 { let r = sqrtf((Float(k) + 0.5) / 546), t = Float(k) * 2.39996; a.append(SIMD2(p.x + 0.55 * r * cosf(t), 0.65 + lift + 0.65 * r * sinf(t))) }
            }
        }
    }

    /// The plans for four bodies every step of a long rally: distance tests per step and microseconds per step, pruned (shipping) against the plain scan.
    func testPlanCostIsPruned() {
        func run(prune: Bool) -> (tests: Float, us: Float) {
            VolleySim.planPrune = prune; VolleySim.planTests = 0
            var steps = 0, spent: Double = 0
            for k in 0..<6 {
                var s = VolleySim(mode: .match(.shore), mine: [VolleyStats(), VolleyStats()], seed: UInt64(50 + k), firstServe: 0)
                s.autoJump = true; s.autoMove = true
                s.debugRally(possession: 0, touches: 1)
                s.debugBall(pos: SIMD2(-1.2, 3.2), vel: .zero, z: 0)
                var n = 0
                while n < 60 * 20, s.phase == .rally {
                    feedDense(&s)
                    s.tick(dt: 1.0 / 60)
                    _ = s.takeEvents()
                    let t0 = CFAbsoluteTimeGetCurrent()
                    let fl = s.ballFlight()
                    for i in 0..<4 { _ = s.predictContact(i, flight: fl) }
                    spent += CFAbsoluteTimeGetCurrent() - t0
                    n += 1; steps += 1
                }
            }
            VolleySim.planPrune = true
            return (Float(VolleySim.planTests) / Float(max(steps, 1)), Float(spent / Double(max(steps, 1)) * 1e6))
        }
        let plain = run(prune: false), pruned = run(prune: true)
        print(String(format: "PLANCOST tests per step plain %.0f pruned %.0f; microseconds per step (4 bodies + one flight) plain %.1f pruned %.1f", plain.tests, pruned.tests, plain.us, pruned.us))
        XCTAssertLessThan(pruned.tests, plain.tests / 4 + 1)
    }

    func testPredictedContactTimeIsTheRealHitTime() {
        var hits = 0, within = 0
        var worst: Float = 0
        for k in 0..<40 {
            var s = VolleySim(mode: .match(.sandcastle), mine: [VolleyStats(), VolleyStats()], seed: UInt64(10 + k), firstServe: 0)
            s.autoJump = true; s.autoMove = true
            s.debugRally(possession: 0, touches: 1 + k % 2)
            let bx = -1.0 - 0.1 * Float(k % 7)
            s.debugBall(pos: SIMD2(bx, 3.0 + 0.05 * Float(k % 5)), vel: .zero, z: 0.1 * Float(k % 3))
            var who = -1, planned: VolleyContactPlan?, t0: Float = 0
            var steps = 0
            while steps < 60 * 6, s.phase == .rally {
                feed(&s)
                s.tick(dt: 1.0 / 60)
                for e in s.takeEvents() {
                    if case .contact(let i, let kind, _, _, _, _) = e, i == who, let p = planned, kind != .block {
                        hits += 1
                        let err = abs((s.clock - t0) - p.eta)
                        worst = max(worst, err)
                        if err <= 0.12 { within += 1 }
                        steps = Int.max / 2
                    }
                }
                if steps >= Int.max / 4 { break }
                for i in 0..<4 where planned == nil && s.players[i].act != .stand && s.players[i].team == 0 {
                    if let p = s.predictContact(i), p.predicted { who = i; planned = p; t0 = s.clock }
                }
                steps += 1
            }
        }
        XCTAssertGreaterThan(hits, 10, "enough plans met a real hit to judge")
        XCTAssertGreaterThanOrEqual(Float(within), 0.8 * Float(hits), "the plan's time is the hit's time within 0.12 s for most hits (worst \(worst) s, \(within) of \(hits))")
    }
}
