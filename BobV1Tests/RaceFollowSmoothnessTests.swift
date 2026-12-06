//
//  RaceFollowSmoothnessTests.swift  (pre-install pass on the merged tree, TEST ONLY)
//  The follow camera at 60 Hz along Wave, Tsunami and Whirlpool for a racer at a steady 0.9 u/s with a rival 1 u ahead and one 1 u behind: per frame the change of the eye direction (deg),
//  the bank (deg) and the target (u), using RaceFollowPose.aim and the smoothing the stage applies (GameCare.raceFollow: book.follow = book.follow.smoothed(toward: want, dt)).
//  The Whirlpool's largest per-frame change may be at most 1.25 times the larger of Wave's and Tsunami's.
//

import XCTest
import simd
@testable import BobV1

final class RaceFollowSmoothnessTests: XCTestCase {
    struct Peak { var v: Float = 0, s: Float = 0 }
    struct Result { var eye = Peak(), bank = Peak(), target = Peak(), eyeX = Peak(), bankX = Peak(), targetX = Peak(); var links: [(String, Peak, Peak, Peak)] = [] }

    static func run(_ course: RaceCourse, links: [(String, Float, Float)] = []) -> Result {
        var res = Result()
        var linkPeaks = links.map { ($0.0, Peak(), Peak(), Peak()) }
        let dt: Float = 1.0 / 60, speed: Float = 0.9
        func racers(_ s: Float) -> [RaceFollowPose.Racer] {
            let ahead = min(course.length, s + 1), behind = max(0, s - 1)
            return [RaceFollowPose.Racer(pos: course.lanePoint(RaceTuning.playerLane, at: s), s: s, isPlayer: true),
                    RaceFollowPose.Racer(pos: course.lanePoint(2, at: ahead), s: ahead, isPlayer: false),
                    RaceFollowPose.Racer(pos: course.lanePoint(0, at: behind), s: behind, isPlayer: false)]
        }
        var s: Float = 0
        var cur = RaceFollowPose.aim(course: course, racers: racers(s))
        while s < course.length {
            s += speed * dt
            let want = RaceFollowPose.aim(course: course, racers: racers(s))
            let nxt = cur.smoothed(toward: want, dt: dt)
            let c = max(-1, min(1, simd_dot(cur.toEye, nxt.toEye)))
            let eye = acosf(c) * 180 / .pi, bank = abs(nxt.bank - cur.bank) * 180 / .pi, tgt = simd_length(nxt.target - cur.target)
            if eye > res.eye.v { res.eye = Peak(v: eye, s: s) }
            if bank > res.bank.v { res.bank = Peak(v: bank, s: s) }
            if tgt > res.target.v { res.target = Peak(v: tgt, s: s) }
            if s < course.length - RaceFollowPose.finishEase {          // excluding the finish push (the last 10 u)
                if eye > res.eyeX.v { res.eyeX = Peak(v: eye, s: s) }
                if bank > res.bankX.v { res.bankX = Peak(v: bank, s: s) }
                if tgt > res.targetX.v { res.targetX = Peak(v: tgt, s: s) }
            }
            for (i, l) in links.enumerated() where s >= l.1 - 1.5 && s <= l.2 + 1.5 {
                if eye > linkPeaks[i].1.v { linkPeaks[i].1 = Peak(v: eye, s: s) }
                if bank > linkPeaks[i].2.v { linkPeaks[i].2 = Peak(v: bank, s: s) }
                if tgt > linkPeaks[i].3.v { linkPeaks[i].3 = Peak(v: tgt, s: s) }
            }
            cur = nxt
        }
        res.links = linkPeaks
        return res
    }

    func testWhirlpoolCameraIsNoJerkierThanWaveAndTsunami() {
        let wp = RaceCourse.whirlpool
        var starts: [Float] = [0]
        for seg in wp.segments { starts.append(starts.last! + seg.length) }
        let links = [(2, "link1 (segment 2)"), (10, "link2 (segment 10)")].map { ($0.1, starts[$0.0], starts[$0.0 + 1]) }
        print("CAMSMOOTH whirlpool links: \(links.map { "\($0.0) arc \($0.1)...\($0.2)" })")
        let wave = Self.run(RaceCourse.wave), tsu = Self.run(RaceCourse.tsunami), whi = Self.run(wp, links: links)
        func line(_ n: String, _ r: Result, len: Float) {
            print(String(format: "CAMSMOOTH %@ (length %.1f): max eye %.4f deg/frame at s=%.2f; max bank %.4f deg/frame at s=%.2f; max target %.5f u/frame at s=%.2f", n, len, r.eye.v, r.eye.s, r.bank.v, r.bank.s, r.target.v, r.target.s))
        }
        line("wave", wave, len: RaceCourse.wave.length); line("tsunami", tsu, len: RaceCourse.tsunami.length); line("whirlpool", whi, len: wp.length)
        for l in whi.links {
            print(String(format: "CAMSMOOTH whirlpool %@: max eye %.4f deg at s=%.2f; max bank %.4f deg at s=%.2f; max target %.5f u at s=%.2f", l.0, l.1.v, l.1.s, l.2.v, l.2.s, l.3.v, l.3.s))
        }
        for (n, r) in [("wave", wave), ("tsunami", tsu), ("whirlpool", whi)] {
            print(String(format: "CAMSMOOTH EXCLUDING last 10 u, %@: max eye %.4f deg at s=%.2f; max bank %.4f deg at s=%.2f; max target %.5f u at s=%.2f", n, r.eyeX.v, r.eyeX.s, r.bankX.v, r.bankX.s, r.targetX.v, r.targetX.s))
        }
        for l in whi.links {
            print(String(format: "CAMSMOOTH link %@ / max(wave, tsunami) (whole course): eye %.3f, bank %.3f, target %.3f", l.0, l.1.v / max(wave.eye.v, tsu.eye.v), l.2.v / max(wave.bank.v, tsu.bank.v), l.3.v / max(wave.target.v, tsu.target.v)))
        }
        let eyeRef = max(wave.eye.v, tsu.eye.v), bankRef = max(wave.bank.v, tsu.bank.v), tgtRef = max(wave.target.v, tsu.target.v)
        print(String(format: "CAMSMOOTH ratios whirlpool / max(wave, tsunami): eye %.3f, bank %.3f, target %.3f", whi.eye.v / eyeRef, whi.bank.v / bankRef, whi.target.v / tgtRef))
        XCTAssertLessThanOrEqual(whi.eye.v, 1.25 * eyeRef, "eye direction per frame")
        XCTAssertLessThanOrEqual(whi.bank.v, 1.25 * bankRef, "bank per frame")
        XCTAssertLessThanOrEqual(whi.target.v, 1.25 * tgtRef, "target per frame")
    }
}
