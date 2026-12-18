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
        f.coachNeeded = { true }          // (the app: every match shows the card, seen or not, helpers on or off)
        f.coachSeen = { book.markSeen("volleycoach") }
        return f
    }
    private func start(_ f: VolleyFlow) {
        f.begin(mode: .match(.sandcastle), playerID: 0, character: 0, name: "Bob", sim: VolleySim(mode: .match(.sandcastle), mine: [VolleyStats(), VolleyStats()], seed: 1, firstServe: 0))
    }

    func testCardShowsEveryMatchAndHoldsItUntilTheLastNext() {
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
        XCTAssertTrue(g.coachPending, "second match: the card comes again (a game card shows every time)")
    }

    func testNoCardInTheUnitTestHostByDefault() {
        let f = VolleyFlow()
        start(f)
        XCTAssertFalse(f.coachPending)
    }

    private func toCourt(_ f: VolleyFlow) { for _ in 0..<400 where f.phase != .playing { f.step(dt: 0.05) } }

    /// The invariant: on the court, the match runs exactly when no card is up (live == !coachPending), through every step, and the flag is written only by the last "Play".
    func testMatchRunsExactlyWhenNoCardIsUp() {
        let name = "VolleyCoachTests.\(UUID().uuidString)"
        let d = UserDefaults(suiteName: name)!; defer { d.removePersistentDomain(forName: name) }
        let book = TipBook(defaults: d)
        let f = flow(book)
        start(f); toCourt(f)
        XCTAssertEqual(f.phase, .playing)
        for k in 0..<VolleyFlow.coachSteps {
            XCTAssertTrue(f.coachPending); XCTAssertFalse(f.live, "step \(k): card up, nothing runs")
            f.advanceCoach()
        }
        XCTAssertFalse(f.coachPending); XCTAssertTrue(f.live, "no card: the match runs")
    }

    /// Home pressed while the card is up (forfeit), then the next match: not seen, the card comes again and holds again; time passing (the app away) changes nothing about the card.
    func testHomeWhileTheCardIsUpLeavesItUnseenAndItComesBack() {
        let name = "VolleyCoachTests.\(UUID().uuidString)"
        let d = UserDefaults(suiteName: name)!; defer { d.removePersistentDomain(forName: name) }
        let book = TipBook(defaults: d)
        let f = flow(book)
        start(f); toCourt(f)
        f.advanceCoach()
        let step = f.coachStep
        f.step(dt: 5)
        XCTAssertTrue(f.coachPending); XCTAssertEqual(f.coachStep, step); XCTAssertFalse(f.live)
        f.forfeit()
        for _ in 0..<400 where f.phase != .off { f.step(dt: 0.05) }
        XCTAssertEqual(f.phase, .off)
        XCTAssertFalse(book.isSeen("volleycoach"), "left half way: not remembered")
        let g = flow(book)
        start(g); toCourt(g)
        XCTAssertTrue(g.coachPending); XCTAssertEqual(g.coachStep, 0); XCTAssertFalse(g.live)
    }

    /// Seen before, or helpers off: the card still comes; Skip closes it and the match runs at once.
    func testSeenFlagNeverHidesTheCardAndSkipStartsTheMatch() {
        let name = "VolleyCoachTests.\(UUID().uuidString)"
        let d = UserDefaults(suiteName: name)!; defer { d.removePersistentDomain(forName: name) }
        let book = TipBook(defaults: d)
        book.markSeen("volleycoach"); d.set(true, forKey: TipBook.disabledKey)
        let f = flow(book); start(f); toCourt(f)
        XCTAssertTrue(f.coachPending); XCTAssertFalse(f.live, "held behind the card")
        f.skipCoach()
        XCTAssertFalse(f.coachPending); XCTAssertTrue(f.live, "Skip: the match runs")
    }

    /// The words: nothing about grown-ups or giggles, no "Tap ?" in the lobby tip; the five titles are fixed (2026-12-18: the controls rows say what the button really does).
    func testTutorialWords() {
        let banned = ["giggle", "laugh", "grown", "parent", "Tap ?"]
        let tip = TipBook.card("volley")!.body
        for w in banned { XCTAssertFalse(tip.localizedCaseInsensitiveContains(w), w) }
        for r in VolleyHelp.rows { for w in banned { XCTAssertFalse((r.1 + r.2).localizedCaseInsensitiveContains(w), "\(r.1): \(w)") } }
        XCTAssertEqual(VolleyHelp.rows.map { $0.1 }, ["Tap to Hit", "Time It", "Spike", "Aim (Extra)", "Serve and Win"])
        XCTAssertEqual(tip, "Your first match starts with a quick lesson on how to play.")
        XCTAssertFalse(tip.contains("?"))
    }
}
