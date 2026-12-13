//
//  VolleyCoachTests.swift
//  The first Jelly Volleyball match shows the four-step rules card once: the match is held until the last Next, the flag is written then, and a later match has no card.
//

import XCTest
@testable import BobV1

@MainActor
final class VolleyCoachTests: XCTestCase {
    private func flow(_ book: TipBook) -> VolleyFlow {
        let f = VolleyFlow()
        f.coachNeeded = { !book.isSeen("volleycoach") }
        f.coachSeen = { book.markSeen("volleycoach") }
        return f
    }
    private func start(_ f: VolleyFlow) {
        f.begin(mode: .match(.sandcastle), playerID: 0, character: 0, name: "Bob", sim: VolleySim(mode: .match(.sandcastle), mine: [VolleyStats(), VolleyStats()], seed: 1, firstServe: 0))
    }

    func testCardShowsOnTheFirstMatchOnlyAndHoldsItUntilTheLastNext() {
        let name = "VolleyCoachTests.\(UUID().uuidString)"
        let d = UserDefaults(suiteName: name)!; defer { d.removePersistentDomain(forName: name) }
        let book = TipBook(defaults: d)
        let f = flow(book)
        XCTAssertEqual(VolleyHelp.rows.count, VolleyFlow.coachSteps)
        start(f)
        XCTAssertTrue(f.coachPending, "first match: the card is up")
        XCTAssertEqual(f.coachStep, 0)
        XCTAssertFalse(f.live, "held: no input reaches the court")
        for k in 1..<VolleyFlow.coachSteps { f.advanceCoach(); XCTAssertEqual(f.coachStep, k); XCTAssertTrue(f.coachPending); XCTAssertFalse(book.isSeen("volleycoach"), "not remembered before the last step") }
        f.advanceCoach()
        XCTAssertFalse(f.coachPending)
        XCTAssertTrue(book.isSeen("volleycoach"), "remembered after the last Next")
        f.advanceCoach()          // (a stray extra Next changes nothing)
        XCTAssertFalse(f.coachPending)
        let g = flow(book)
        start(g)
        XCTAssertFalse(g.coachPending, "second match: no card")
    }

    func testNoCardInTheUnitTestHostByDefault() {
        let f = VolleyFlow()
        start(f)
        XCTAssertFalse(f.coachPending)
    }
}
