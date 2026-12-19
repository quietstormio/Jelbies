//
//  CleanDayTests.swift
//  2026-12-12, the owner: "they get dirty too fast still. Let me get at least a day of clean after a bath, slow it down a little more".
//  After ANY wash: no dirt and the Glow kept for 48 game hours (two game days) x the tier's cleanMul (running, away, either clock mode), then dirt at 60% of the old rate.
//  Pure model: no room, no sim.
//

import XCTest
@testable import BobV1

@MainActor
final class CleanDayTests: XCTestCase {
    nonisolated(unsafe) static var keep: [AnyObject] = []
    final class Clock { var t = Date(timeIntervalSince1970: 1_800_000_000); func advance(_ s: TimeInterval) { t = t.addingTimeInterval(s) } }
    private func suite(_ n: String) -> UserDefaults { let d = UserDefaults(suiteName: "CleanDayTests.\(n)")!; d.removePersistentDomain(forName: "CleanDayTests.\(n)"); return d }
    private func washed(_ tier: WashTier = .plain) -> BlobGrime {
        let g = BlobGrime(persists: false); Self.keep.append(g)
        g.gameSecondsPerHour = { 60 }; g.sparkle = 1; g.dirt = 0; g.stampWash(tier); return g
    }
    private let roam: Float = 0.198, run: Float = 0.198 * 3          // measured roaming speed; a lively day moves 3x as far and exerts

    /// Real seconds (dt = 1) of the activity until dirt reaches `cleanBelow`; also the first second dirt rose at all.
    private func measure(_ g: BlobGrime, travelled: Float, exerting: Bool) -> (firstRise: Int, smudge: Int) {
        var t = 0, first = -1
        while g.dirt < GrimeTuning.cleanBelow && t < 400_000 { g.step(dt: 1, travelled: travelled, exerting: exerting); t += 1; if first < 0, g.dirt > 0 { first = t } }
        return (first, t)
    }

    func testStaysCleanForFortyEightGameHoursWhileRunning() {
        let g = washed()
        for _ in 0..<(48 * 60 - 1) { g.step(dt: 1, travelled: run, exerting: true) }
        XCTAssertEqual(g.dirt, 0); XCTAssertEqual(g.sparkle, 1, "the Glow is kept the whole day"); XCTAssertEqual(g.coat, .beautiful)
    }

    func testDirtStartsAfterTheDay() {
        let g = washed()
        for _ in 0..<(48 * 60 + 2) { g.step(dt: 1, travelled: roam) }
        let before = g.dirt
        for _ in 0..<600 { g.step(dt: 1, travelled: roam) }
        XCTAssertGreaterThan(g.dirt, before); XCTAssertLessThan(g.sparkle, 1, "the Glow fades again after the day")
    }

    func testRateAfterTheDayFollowsTheTuningMultiplier() {
        let g = washed()
        for _ in 0..<(48 * 60 + 2) { g.step(dt: 1, travelled: 0) }
        for _ in 0..<1000 { g.step(dt: 1, travelled: roam) }
        let old = 1000 * roam * GrimeTuning.dirtPerUnit        // today's gain for the same walk at a plain wash
        XCTAssertEqual(g.dirt / old, GrimeTuning.afterCleanDayMul, accuracy: 0.01); XCTAssertEqual(GrimeTuning.afterCleanDayMul, 0.6 / 2, accuracy: 1e-6, "12-18: half of the 12-12 rate")
    }

    func testFollowRealClockMakesTheDayFortyEightRealHours() {
        let g = washed(); g.gameSecondsPerHour = { 3600 }
        for _ in 0..<(48 * 60 * 60 - 60) { g.step(dt: 1, travelled: run, exerting: true) }          // 47 h 59 min: still clean
        XCTAssertEqual(g.dirt, 0)
        for _ in 0..<(2 * 3600) { g.step(dt: 1, travelled: run, exerting: true) }
        XCTAssertGreaterThan(g.dirt, 0)
    }

    func testGameClockAwayNeverSpendsTheDay() {
        let g = washed()          // game clock: it stands still while the app is closed
        for _ in 0..<(60 * 46) { g.step(dt: 1, travelled: run, exerting: true) }          // 46 game hours played
        g.applyAway(seconds: 12 * 3600); XCTAssertEqual(g.dirt, 0); XCTAssertEqual(g.sparkle, 1)
        g.applyAway(seconds: 30 * 3600); XCTAssertEqual(g.dirt, 0); XCTAssertEqual(g.cleanLeft, 2, accuracy: 0.01, "only played game hours were spent")
    }

    func testFollowRealClockAwaySpendsTheDayAtWallClockRate() {
        let g = washed(); g.awayCleanHoursPerSecond = { 1.0 / 3600 }
        g.applyAway(seconds: 47.5 * 3600); XCTAssertEqual(g.dirt, 0); XCTAssertEqual(g.sparkle, 1)
        g.applyAway(seconds: 0.5 * 3600 + 2 * 3600 * Double(0.05 / GrimeTuning.awayDirt))          // 30 min finish the day, then the time that gives 0.05 at the away rate (2 h before 12-18, 4 h now)
        XCTAssertEqual(g.dirt, 0.05, accuracy: 1e-4); XCTAssertEqual(g.cleanLeft, 0)
    }

    func testASkippedNightSpendsTheGameHoursItJumped() {
        let g = washed()
        g.applyAway(seconds: GameClockTuning.skippedNightAway, cleanHoursPerSecond: 9 / GameClockTuning.skippedNightAway)          // 22:00 -> 07:00
        XCTAssertEqual(g.dirt, 0); XCTAssertEqual(g.cleanLeft, 39, accuracy: 1e-6)
    }

    func testTheGuaranteeSurvivesARelaunch() {
        let d = suite("relaunch"), c = Clock(), key = GrimeTuning.defaultsKey + ".clean"
        let g = BlobGrime(persists: true, defaults: d, key: key, now: { c.t }); g.gameSecondsPerHour = { 60 }
        g.sparkle = 1; g.dirt = 0; g.stampWash(.plain)
        for _ in 0..<(10 * 60) { g.step(dt: 1, travelled: run, exerting: true) }          // 10 game hours in
        g.save()
        c.advance(3600)          // quit for an hour, relaunch (game clock: the day does not run while closed)
        let g2 = BlobGrime(persists: true, defaults: d, key: key, now: { c.t }); g2.gameSecondsPerHour = { 60 }; Self.keep += [g, g2]
        XCTAssertEqual(g2.dirt, 0); XCTAssertEqual(g2.cleanLeft, 48 - 10, accuracy: 0.05, "10 game hours played")
        XCTAssertEqual(g2.sparkle, 1)
    }

    func testAnOldSaveWithoutTheFieldHasNoGuaranteeAndDoesNotCrash() {
        let d = suite("old"), c = Clock(), key = GrimeTuning.defaultsKey + ".old"
        d.set(try! JSONEncoder().encode(["sparkle": Float(0.5), "distance": Float(0), "at": Float(c.t.timeIntervalSince1970), "dirt": Float(0)]), forKey: key)
        let g = BlobGrime(persists: true, defaults: d, key: key, now: { c.t }); Self.keep.append(g); g.gameSecondsPerHour = { 60 }
        XCTAssertEqual(g.cleanLeft, 0)
        g.step(dt: 1, travelled: roam); XCTAssertGreaterThan(g.dirt, 0, "no bath time saved = no guarantee")
        d.set(Data("{\"sparkle\":1}".utf8), forKey: key + ".junk")
        XCTAssertEqual(BlobGrime(persists: true, defaults: d, key: key + ".junk", now: { c.t }).cleanLeft, 0)
    }

    func testBetterWashesLastLongerInTheSameProportions() {
        var smudge: [Int] = []
        for tier in WashTier.allCases { let g = washed(tier); smudge.append(measure(g, travelled: roam, exerting: false).smudge) }
        for i in 1..<smudge.count { XCTAssertGreaterThan(smudge[i], smudge[i - 1], "\(smudge)") }
        for (i, tier) in WashTier.allCases.enumerated() { XCTAssertEqual(Double(smudge[i]) / Double(smudge[0]), Double(tier.cleanMul), accuracy: Double(tier.cleanMul) * 0.01, "\(tier)") }
    }

    func testAnExplicitMessStillDirtiesAndEndsTheDay() {
        let g = washed(); g.addDirt(0.2)
        XCTAssertEqual(g.dirt, 0.2, accuracy: 1e-6); XCTAssertEqual(g.cleanLeft, 0); XCTAssertEqual(g.sparkle, 0)
    }
}
