//
//  ParkLoveTests.swift
//  A park visit never leaves a Jelmiko with less love than he came with (12-18): the trip clock's step on the way home is topped back up to the starting level.
//

import XCTest
@testable import BobV1

@MainActor
final class ParkLoveTests: XCTestCase {
    func testTripClockLowersLoveButParkLoveRestoresIt() {
        for start in [Float(1.0), 0.95, 0.8, 0.5, 0.36, 0.1] {
            let n = BlobNeeds(persists: false)
            n.gain(.attention, 1)          // up to full, then set down to `start`
            n.gain(.attention, start - 1)
            XCTAssertEqual(n.level(.attention), start, accuracy: 1e-5)
            n.applyInAppTime(seconds: TripClockTuning.outAway)          // what `tripReturned` does
            let after = n.level(.attention)
            XCTAssertLessThanOrEqual(after, start + 1e-6)
            ParkLove.keepAtLeast(n, start)
            XCTAssertGreaterThanOrEqual(n.level(.attention), start - 1e-5, "start \(start)")
        }
    }

    func testKeepAtLeastNeverLowersLove() {
        let n = BlobNeeds(persists: false)
        n.gain(.attention, 1)
        ParkLove.keepAtLeast(n, 0.4)
        XCTAssertEqual(n.level(.attention), 1, accuracy: 1e-5, "love higher than the start stays")
    }

    func testFullLoveJelmikoWouldHaveDroppedWithoutTheGuard() {
        let n = BlobNeeds(persists: false)
        n.gain(.attention, 1)
        n.applyInAppTime(seconds: TripClockTuning.outAway)
        XCTAssertLessThan(n.level(.attention), 1, "the trip clock alone takes love off a full Jelmiko (the gap the guard closes)")
    }
}
