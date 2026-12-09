//
//  SignatureAutoVisitTableTests.swift
//  A measuring table (no pass / fail on the numbers): the chance of seeing at least one signature move on its own in a visit that starts from a fresh brain,
//  by visit length (3 / 5 / 10 minutes), by Jelmiko count (1 / 3), by hour (midday / 21:00 / 01:00) and mood. One-second steps of the urge clock, 200 visits per cell, each visit its own seed.
//  An upper bound for a real room: the rig has no bedtime, no walking, no other idles in the way.
//

import XCTest
import simd
import QuartzCore
@testable import BobV1

@MainActor
final class SignatureAutoVisitTableTests: XCTestCase {
    private var simNow: Double = 0
    override func setUp() { super.setUp(); EmoteFeetTests.reset(); simNow = 0; SigMoves.lastHouseholdStart = -1e9; SigMoves.clock = { [unowned self] in self.simNow } }
    override func tearDown() { SigMoves.clock = { CACurrentMediaTime() }; SigMoves.lastHouseholdStart = -1e9; EmoteFeetTests.reset(); super.tearDown() }

    /// The night values the stage sets (MelonStage.swift:789) for an hour of the day.
    static func night(hour: Double) -> (night: Float, deep: Float) { (Float(DayBlend(hour: hour).night), (hour >= 23 || hour < 6) ? 1 : 0) }

    func testVisitTable() {
        let species = [JellyRoster.cocoaID, JellyRoster.berryID, JellyRoster.rubyID]
        let rigs = species.map { sp -> MotionRig in
            let r = WaveInterruptTests.rig(JellyRoster.feature(sp))
            r.brain.species = sp; r.brain.autonomy = true; r.brain.homeRoom = true; r.brain.anticsEnabled = false
            return r
        }
        var lines: [String] = []
        for old in [true, false] {
        SigMoves.old = old; defer { SigMoves.old = false }
        for (hourName, hour) in [("midday", 12.0), ("21:00", 21.0), ("01:00", 1.0)] {
            let nv = Self.night(hour: hour)
            for mood in [IdleMood.okay, .happy] {
                for n in [1, 3] {
                    var cells: [String] = []
                    for minutes in [3, 5, 10] {
                        var seen = 0, moves = 0
                        for v in 0..<200 {
                            let g = Array(rigs.prefix(n))
                            for (i, r) in g.enumerated() {
                                r.brain.seed = UInt64(v + 1) &* 0x9E3779B97F4A7C15 &+ UInt64(i) &* 7919
                                r.brain.sigUrge = .greatestFiniteMagnitude; r.brain.sigKey = nil; r.brain.idleMood = mood; r.brain.idleNight = nv.night; r.brain.idleDeepNight = nv.deep
                                r.brain.socialOthers = { g.map(\.brain) }
                                if r.brain.idleState.kind != nil { r.brain.idleFinish(r.skinner) }
                            }
                            SigMoves.lastHouseholdStart = -1e9
                            var any = false
                            for t in 0..<(minutes * 60) {
                                simNow = Double(v) * 100_000 + Double(t)
                                for r in g {
                                    r.brain.sigAutoCount(1)
                                    if r.brain.sigAutoMaybeStart(r.sim) { any = true; moves += 1; r.brain.idleFinish(r.skinner) }
                                }
                            }
                            if any { seen += 1 }
                        }
                        cells.append("\(minutes) min: \(Int((Double(seen) / 2).rounded())) % (\(String(format: "%.2f", Double(moves) / 200)) moves)")
                    }
                    lines.append("[table] \(old ? "OLD" : "NEW") \(hourName) night \(String(format: "%.2f", nv.night)) deep \(nv.deep) mood \(mood) Jelmiko \(n): " + cells.joined(separator: " | "))
                }
            }
        }
        }
        for l in lines { print(l) }
        if let out = ProcessInfo.processInfo.environment["SIGTABLE_OUT"] { try? lines.joined(separator: "\n").write(toFile: out, atomically: true, encoding: .utf8) }
    }
}

/// Proof that the old switch reaches the test host (`TEST_RUNNER_SIGAUTO_OLD=1` on xcodebuild arrives as `SIGAUTO_OLD=1` in the host): run alone, it prints the value the process started with.
@MainActor
final class SignatureAutoSwitchProbeTests: XCTestCase {
    func testPrintTheSwitchTheHostStartedWith() {
        print("[switch] env SIGAUTO_OLD=\(ProcessInfo.processInfo.environment["SIGAUTO_OLD"] ?? "unset") SigMoves.old=\(SigMoves.old) autoFirst=\(SigMoves.autoFirst) autoGap=\(SigMoves.autoGap)")
    }
}
