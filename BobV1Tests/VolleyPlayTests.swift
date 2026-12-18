//
//  VolleyPlayTests.swift
//  How Jelly Volleyball PLAYS (volley-play-r1): prints the measuring table and pins the rules the work puts in. Seeded matches of the pure sim against the scripted players of VolleyHarness.
//

import XCTest
import simd
@testable import BobV1

@MainActor
final class VolleyPlayTests: XCTestCase {
    /// `TEST_RUNNER_VOLLEY_N` matches a cell (default 60; the ordinary script always plays at least 400).
    func testPlayTable() {
        let n = Int(ProcessInfo.processInfo.environment["VOLLEY_N"] ?? "") ?? 60
        print("VOLLEYPLAY n=\(n)\n" + VolleyPlayRig.table(n: n))
    }

    func testComputerServeFaults() {
        let want = Int(ProcessInfo.processInfo.environment["VOLLEY_SERVES"] ?? "") ?? 500
        print("VOLLEYSERVES\n" + VolleyPlayRig.serveFaults(want: want))
    }

    // MARK: 1 · the computer's serve

    /// No computer serve is thrown away: over 500+ seeded serves a court, none would land in the net body, none on the server's own side, none over the tape; the ones that would land out are the
    /// serve's own tiny fault chance (3 percent on the first two courts, 2 on the last two), and no serve is left unstruck.
    func testComputerServeIsStruckAndLandsIn() {
        for t in VolleyTier.allCases {
            let r = VolleyPlayRig.serveStats(tier: t, want: 2000)
            let out = Float(r.intent["out", default: 0]) / Float(r.serves)
            XCTAssertEqual(r.never, 0, "\(t.title): serves never struck")
            XCTAssertEqual(r.intent["net", default: 0], 0, "\(t.title): serves into the net")
            XCTAssertEqual(r.intent["own side", default: 0], 0, "\(t.title): serves on the server's own side")
            XCTAssertEqual(r.intent["tape", default: 0], 0, "\(t.title): serves over the tape")
            XCTAssertLessThanOrEqual(out, VolleySim.serveFault(t) + 0.012, "\(t.title): \(out * 100)% would land out")
            print("VOLLEYSERVE \(t.title) \(r.serves) serves, untouched out \(out * 100)%, \(r.intent)")
        }
    }
}
