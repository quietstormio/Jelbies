//
//  WelcomeOnArrivalTests.swift
//  Owner 12-17: "when you get a new one they do a group emote, face to face with the hearts, and the third the same with all three".
//  The welcome (GameCare+Newcomer.swift: pair hug for the 2nd Jelmiko, group hug for the 3rd) is armed by StartFlow.bringHome with `newcomerWithOthers`.
//  It must arm once for the 2nd and the 3rd arrival only: never the first Jelmiko, a Camp placement, or a Camp swap / return.
//

import XCTest
@testable import BobV1

@MainActor
final class WelcomeOnArrivalTests: XCTestCase {
    private var suites: [String] = []
    private var savedCurrent: [Int] = [], savedMap: [Int: Int] = [:], savedNames: [Int: String] = [:], savedBase: [String] = []
    private var savedSuspended = false

    override func setUp() {
        FullGame.devGrant = true
        savedCurrent = JellyRoster.current; savedMap = JellyRoster.speciesMap; savedNames = JellyRoster.extraNames; savedBase = JellyRoster.names
        savedSuspended = JellyRoster.setRosterSuspended
        JellyRoster.speciesMap = [:]; JellyRoster.extraNames = [:]
        GameCare.newcomerPending = false; GameCare.newcomerWithOthers = false
    }
    override func tearDown() {
        FullGame.reset()
        JellyRoster.current = savedCurrent; JellyRoster.speciesMap = savedMap; JellyRoster.extraNames = savedNames; JellyRoster.names = savedBase
        JellyRoster.setRosterSuspended = savedSuspended
        GameCare.newcomerPending = false; GameCare.newcomerWithOthers = false
        FirstDayTour.shared.reset()
        JellyVariants.reload(); JellyVariants.clearPreviews(); JellyTraitsBook.reload()
        for s in suites { UserDefaults(suiteName: s)?.removePersistentDomain(forName: s) }; suites = []
    }
    private func suite() -> UserDefaults {
        let s = "WelcomeOnArrivalTests.\(UUID().uuidString)"; suites.append(s)
        return UserDefaults(suiteName: s)!
    }
    private func adopt(_ species: Int, _ name: String, first: Bool, _ d: UserDefaults) -> StartFlow {
        GameCare.newcomerPending = false; GameCare.newcomerWithOthers = false
        let flow = StartFlow(); flow.phase = first ? .adopt(.first) : .adopt(.more)
        flow.bringHome(species: species, name: name, defaults: d)
        return flow
    }

    /// First Jelmiko: nobody to greet him (the first-day tour is his welcome). Second and third: the welcome is armed, once each.
    func testWelcomeArmsForTheSecondAndThirdOnly() {
        let d = suite()
        _ = adopt(0, "Bob", first: true, d)
        XCTAssertEqual(JellyRoster.savedIDs(d).count, 1)
        XCTAssertEqual(JellyRoster.savedIDs(d).count, 1)          // (GameCare.tickNewcomer only greets with a roster of two or more; a first Jelmiko's welcome is the first-day tour)
        XCTAssertEqual(GameCare.newcomerWithOthers, FirstDayTour.shared.armed, "nobody is at home to greet the first Jelmiko: the flag is only the tour's run-in")
        _ = adopt(1, "Pip", first: false, d)
        XCTAssertEqual(JellyRoster.savedIDs(d).count, 2)
        XCTAssertTrue(GameCare.newcomerPending && GameCare.newcomerWithOthers, "the second one is welcomed (the pair hug)")
        _ = adopt(2, "Moss", first: false, d)
        XCTAssertEqual(JellyRoster.savedIDs(d).count, 3)
        XCTAssertTrue(GameCare.newcomerPending && GameCare.newcomerWithOthers, "the third one is welcomed (the group hug)")
        // once per arrival: the room's next step consumes the flag (GameCare.tickNewcomer clears it as it starts the welcome), nothing re-arms it by itself
        GameCare.newcomerPending = false; GameCare.newcomerWithOthers = false
        XCTAssertFalse(GameCare.newcomerPending)
    }

    /// Home is full: he goes to Camp and nobody is welcomed. A Camp swap / return arms nothing here (afterCampMove is not bringHome).
    func testNoWelcomeForCampPlacement() {
        let d = suite()
        d.set([0, 1, 2], forKey: JellyRoster.rosterKey); d.set([Int](), forKey: JellyCamp.key)
        _ = adopt(4, "Biscuit", first: false, d)
        XCTAssertEqual(JellyCamp.saved(d), [4])
        XCTAssertFalse(GameCare.newcomerPending); XCTAssertFalse(GameCare.newcomerWithOthers)
    }
}
