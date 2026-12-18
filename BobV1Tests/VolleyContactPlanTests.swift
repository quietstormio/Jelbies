//
//  VolleyContactPlanTests.swift
//  The contact plan (VolleySim.predictContact): where and when the ball will meet a body that has begun a move. A standing body has no plan; for a jumping body the predicted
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

    func testAStandingBodyHasNoPlan() {
        var s = VolleySim(mode: .match(.sandcastle), mine: [VolleyStats(), VolleyStats()], seed: 1, firstServe: 0)
        s.debugRally(possession: 0, touches: 1)
        feed(&s)
        XCTAssertNil(s.predictContact(0))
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
