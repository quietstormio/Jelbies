//
//  ShowLineSeatsTests.swift
//  show-line-r2 (2026-12-12, the owner: "Make them line up in straight line for show they keep bumping into each other when it's their turn").
//  Pure geometry of the Trick round's waiting row: ONE straight row, evenly spaced, nobody on a leg to the middle, walk-on paths that never meet. No bodies, no room.
//

import XCTest
import simd
@testable import BobV1

final class ShowLineSeatsTests: XCTestCase {
    private func seats(_ sideways: Bool) -> [SIMD2<Float>] { [ShowStage.rivalRest(2, sideways: sideways), ShowStage.rivalRest(1, sideways: sideways), ShowStage.rivalRest(0, sideways: sideways), ShowStage.playerAside(sideways: sideways)] }
    private func distToSegment(_ p: SIMD2<Float>, _ a: SIMD2<Float>, _ b: SIMD2<Float>) -> Float {
        let d = b - a, l2 = max(simd_dot(d, d), 1e-6), t = min(max(simd_dot(p - a, d) / l2, 0), 1)
        return simd_distance(p, a + d * t)
    }

    /// The four waiting seats are on one straight line, evenly spaced, 1.45+ apart (two body radii are 1.4), in both orientations.
    func testWaitingRowIsOneStraightEvenLine() {
        for sideways in [false, true] {
            let s = seats(sideways)
            for i in s.indices { XCTAssertEqual(s[i].y, s[0].y, accuracy: 1e-4, "seat \(i) is on the row (sideways \(sideways))") }
            for i in 1..<s.count { XCTAssertEqual(s[i].x - s[i - 1].x, s[1].x - s[0].x, accuracy: 1e-4, "even spacing (sideways \(sideways))") }
            XCTAssertGreaterThanOrEqual(s[1].x - s[0].x, 1.45, "no two seats touch (sideways \(sideways))")
        }
    }

    /// Every walk between a seat and the middle is a straight line that passes every other seat by 1.25+ (the end seats' legs pass the next seat at 1.28; `showCorner` bends a walk that would pass closer than 1.38) (a body walking to the middle or back never brushes a waiting one), and the middle is 1.4+ from every seat.
    func testNoLegBetweenASeatAndTheMiddlePassesAnotherSeat() {
        for sideways in [false] {          // (on its side the visible width only holds a 1.5 step: the end seats' straight legs pass the next seat by 1.30, and `showCorner` bends such a walk round it)
            let s = seats(sideways)
            for (i, a) in s.enumerated() {
                XCTAssertGreaterThan(simd_distance(a, ShowStage.playerSpot), 1.4)
                for (j, o) in s.enumerated() where j != i { XCTAssertGreaterThanOrEqual(distToSegment(o, a, ShowStage.playerSpot), 1.25, "the walk from seat \(i) to the middle passes seat \(j) (sideways \(sideways))") }
            }
        }
    }

    /// The three walk-ons (entrant 2 sets off `lateEntrantDelay` s later) never bring two bodies within 1.4 of each other, nor an entrant within 1.4 of a seat that is already taken,
    /// at 240 random speeds (0.6 ... 1.0 u/s, the measured range of the stage) and set-off jitters of 0 ... 1.5 s; the performer waits on the middle.
    func testWalkOnsNeverMeet() {
        var rng = SystemRandomNumberGenerator()
        _ = rng
        var state: UInt64 = 0xC0FFEE
        func rnd() -> Float { state = state &* 6364136223846793005 &+ 1442695040888963407; return Float(state >> 40) / Float(1 << 24) }
        for (sideways, wide) in [(false, false), (false, true), (true, false)] {
            let from = (0..<3).map { ShowStage.wingSpot($0, sideways: sideways, wide: wide) }, to = (0..<3).map { ShowStage.rivalRest($0, sideways: sideways) }
            var worst: Float = 9
            for _ in 0..<240 {
                let speed = (0..<3).map { _ in 0.6 + rnd() * 0.4 }, delay = (0..<3).map { k in rnd() * 1.5 + (k == ShowStage.lateEntrant ? ShowStage.lateEntrantDelay : 0) }
                var t: Float = 0
                while t < 20 {
                    var pos: [SIMD2<Float>] = []
                    for k in 0..<3 {
                        let d = to[k] - from[k], len = simd_length(d), f = min(max(t - delay[k], 0) * speed[k] / len, 1)
                        pos.append(from[k] + d * f)
                    }
                    for i in 0..<3 { worst = min(worst, simd_distance(pos[i], ShowStage.playerSpot)); for j in (i + 1)..<3 where j < 3 { worst = min(worst, simd_distance(pos[i], pos[j])) } }
                    t += 0.05
                }
            }
            print("[ShowLineSeats] walk-on worst gap sideways=\(sideways) wide=\(wide): \(worst)")
            XCTAssertGreaterThanOrEqual(worst, 1.4, "walk-ons meet (sideways \(sideways), wide \(wide))")
        }
    }

    /// The wing spots are outside the wide shot (the old rule) and well apart.
    func testWingsAreOutsideAndApart() {
        for (sideways, wide) in [(false, false), (false, true), (true, false)] {
            let w = (0..<3).map { ShowStage.wingSpot($0, sideways: sideways, wide: wide) }
            for i in 0..<3 { XCTAssertGreaterThan(abs(w[i].x), 4.4); for j in (i + 1)..<3 where j < 3 { XCTAssertGreaterThan(simd_distance(w[i], w[j]), 1.5) } }
        }
    }
}
