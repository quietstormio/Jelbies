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
}
