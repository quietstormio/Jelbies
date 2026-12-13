//
//  AudioReadGateTests.swift
//  The tick's player-read gates (AudioReadGate.swift): with a fake player that counts reads, the reads per second drop, the crossfade starts on the SAME
//  tick as with a read on every tick (also across frame hitches), and the watchdog still restarts a dead deck (at most 0.5 s later).
//

import XCTest
@testable import BobV1

final class AudioReadGateTests: XCTestCase {
    /// A player whose playhead is the real (unclamped) time since it started; counts every read.
    private final class FakePlayer {
        var startedAt = 0.0, playing = true, reads = 0
        var wall = 0.0
        var isPlaying: Bool { reads += 1; return playing }
        var currentTime: Double { reads += 1; return wall - startedAt }
    }

    private struct Result { var crossfadeTicks: [Int]; var reads: Int; var seconds: Double }

    /// Runs the hub's crossfade-clock logic for `seconds` of wall time. `gated` = CrossfadeClockGate, else a read on every tick (the old tick).
    private func run(gated: Bool, hitches: [Int: Double], seconds: Double = 400) -> Result {
        var d = MusicDirector(length: { _ in 100 }, rand: { 0 })
        var gate = CrossfadeClockGate()
        let p = FakePlayer()
        var wall = 0.0, tick = 0, out: [Int] = [], lastTrack: MusicTrack?
        var inp = MusicInput(phase: .day)
        inp.playing = false
        while wall < seconds {
            var raw = 1.0 / 30
            if let h = hitches[tick] { raw = h }
            wall += raw; p.wall = wall
            let dt = min(raw, 0.25), clamped = raw > 0.25
            if let cur = d.current {
                let changed = cur != lastTrack; lastTrack = cur
                if !gated || gate.shouldRead(dt: dt, remaining: d.crossfadeIn, trackChanged: changed, clamped: clamped), p.isPlaying { d.syncElapsed(p.currentTime) }
            } else { lastTrack = nil }
            for e in d.update(dt: dt, input: inp) {
                if case .playTrack = e { out.append(tick); p.startedAt = wall }
            }
            tick += 1
        }
        return Result(crossfadeTicks: out, reads: p.reads, seconds: wall)
    }

    func testReadsPerSecondDropAndCrossfadeStartsOnTheSameTick() {
        let old = run(gated: false, hitches: [:])
        let new = run(gated: true, hitches: [:])
        XCTAssertGreaterThan(old.crossfadeTicks.count, 3)
        XCTAssertEqual(new.crossfadeTicks, old.crossfadeTicks, "the crossfade starts on the same tick")
        let oldRate = Double(old.reads) / old.seconds, newRate = Double(new.reads) / new.seconds
        print("AudioReadGate reads/s old \(oldRate) new \(newRate)")
        XCTAssertGreaterThan(oldRate, 30)
        XCTAssertLessThan(newRate, oldRate * 0.2)
    }

    func testCrossfadeTickUnchangedAcrossFrameHitches() {
        // stalls of 0.4 s to 2 s (longer than the 0.25 dt clamp) at many points, also just before the crossfade (97 s = tick 2910 on the first track)
        var h: [Int: Double] = [:]
        for (i, k) in [100, 777, 1500, 2400, 2700, 2850, 2895, 2905, 2915, 5000, 6300, 6350, 6360, 9000].enumerated() { h[k] = 0.4 + Double(i % 5) * 0.4 }
        let old = run(gated: false, hitches: h)
        let new = run(gated: true, hitches: h)
        XCTAssertEqual(new.crossfadeTicks, old.crossfadeTicks, "same tick for every crossfade even with stalls")
    }

    func testWatchdogStillRestartsADeadDeck() {
        func restartTick(gated: Bool, deadAt: Int) -> Int? {
            var wd = MusicWatchdog(), g = HeardGate()
            var alive = true
            for t in 0..<(30 * 20) {
                if t == deadAt { alive = false }
                let heard = gated ? g.heard(dt: 1.0 / 30, key: 1) { alive } : alive
                if wd.update(dt: 1.0 / 30, shouldPlay: true, isPlaying: heard) { return t }
            }
            return nil
        }
        for dead in [10, 17, 33, 61] {
            let o = restartTick(gated: false, deadAt: dead), n = restartTick(gated: true, deadAt: dead)
            XCTAssertNotNil(o); XCTAssertNotNil(n)
            XCTAssertEqual(Double(n! - o!) / 30, 0, accuracy: 0.5 + 1.0 / 30, "restart latency grows by at most 0.5 s")
            XCTAssertGreaterThanOrEqual(n!, o!)
        }
    }

    func testHeardGateReadsFalseEveryTickAndTrueTwiceASecond() {
        var g = HeardGate(); var reads = 0
        for _ in 0..<300 { _ = g.heard(dt: 1.0 / 30, key: 1) { reads += 1; return true } }
        XCTAssertLessThanOrEqual(reads, 21, "10 s of a heard deck: about 2 reads a second")
        reads = 0
        for _ in 0..<300 { _ = g.heard(dt: 1.0 / 30, key: 1) { reads += 1; return false } }
        XCTAssertGreaterThanOrEqual(reads, 300 - 16, "a not-heard answer is re-read every tick")
        // a changed key (room music vs scene) and an invalidate read at once
        _ = g.heard(dt: 0.01, key: 1) { true }; reads = 0
        _ = g.heard(dt: 0.01, key: 2) { reads += 1; return true }; XCTAssertEqual(reads, 1)
        g.invalidate(); _ = g.heard(dt: 0.01, key: 2) { reads += 1; return true }; XCTAssertEqual(reads, 2)
    }

    func testIntervalGateFiresTwiceASecond() {
        var g = IntervalGate(every: 0.5); var n = 0
        for _ in 0..<300 { if g.fire(dt: 1.0 / 30) { n += 1 } }
        XCTAssertTrue((19...21).contains(n))
    }
}
