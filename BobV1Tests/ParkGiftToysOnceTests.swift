//
//  ParkGiftToysOnceTests.swift
//  The Park's gift roll never offers a toy the player already has; an empty bag still can be given the soccer ball.
//

import XCTest
@testable import BobV1

final class ParkGiftToysOnceTests: XCTestCase {
    func testOwnedSoccerBallIsNeverGifted() {
        var rng = SystemRandomNumberGenerator()
        let id = DecorKind.soccerball.storeID
        for nicer in [false, true] { for _ in 0..<2000 {
            let g = ParkGifts.pick(owns: { _ in false }, count: { $0.id == id ? 1 : 0 }, nicer: nicer, using: &rng)
            XCTAssertNotEqual(g?.id, id)
        } }
    }
    func testNoToyOwnedIsEverGifted() {
        var rng = SystemRandomNumberGenerator()
        let have: Set<String> = [DecorKind.soccerball.storeID, DecorKind.blocks.storeID, DecorKind.drum.storeID]
        for _ in 0..<2000 {
            let g = ParkGifts.pick(owns: { _ in false }, count: { have.contains($0.id) ? 2 : 0 }, nicer: Bool.random(), using: &rng)
            if let g { XCTAssertFalse(have.contains(g.id)) }
        }
    }
    func testEmptyBagCanStillGetTheSoccerBall() {
        var rng = SystemRandomNumberGenerator()
        var seen = false
        for _ in 0..<4000 where !seen { seen = ParkGifts.pick(owns: { _ in false }, count: { _ in 0 }, nicer: false, using: &rng)?.id == DecorKind.soccerball.storeID }
        XCTAssertTrue(seen)
    }
    func testEverythingOwnedNeverGivesAToy() {
        var rng = SystemRandomNumberGenerator()
        for _ in 0..<500 {
            let g = ParkGifts.pick(owns: { _ in true }, count: { _ in 1 }, nicer: Bool.random(), using: &rng)
            XCTAssertNotEqual(g?.kind, .decor, "foods are still given; a toy never is when all are owned")
        }
    }
}
