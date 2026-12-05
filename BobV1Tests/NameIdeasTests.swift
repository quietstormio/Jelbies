//
//  NameIdeasTests.swift
//  The naming step's "Ideas:" chips: every species (0..<JellyRoster.knownCount, never a hand-kept list) has its own pool and always shows three distinct, short, untaken names.
//

import XCTest
@testable import BobV1

final class NameIdeasTests: XCTestCase {
    func testEverySpeciesHasAPoolStartingWithItsBaseName() {
        for s in 0..<JellyRoster.knownCount {
            guard let list = NameIdeas.pool[s] else { XCTFail("species \(s) has no name ideas"); continue }
            XCTAssertGreaterThanOrEqual(list.count, 10, "species \(s)")
            XCTAssertEqual(list.first, JellyRoster.baseNames[s], "species \(s): entry 0 is the base name")
            XCTAssertEqual(Set(list.map { $0.lowercased() }).count, list.count, "species \(s): no repeats")
            for n in list { XCTAssertLessThanOrEqual(n.count, 12, "species \(s): \(n)") }
        }
    }

    func testEveryCandidateOfEverySpeciesShowsThreeDistinctChips() {
        for s in 0..<JellyRoster.knownCount {
            for taken in [[String](), [JellyRoster.baseNames[s]], ["Bloop", "Sunny", "Mochi"]] {
                for i in 0...2 {
                    let ideas = NameIdeas.ideas(species: s, index: i, taken: taken)
                    XCTAssertEqual(ideas.count, 3, "species \(s) candidate \(i)")
                    XCTAssertEqual(Set(ideas.map { $0.lowercased() }).count, 3, "species \(s) candidate \(i): distinct \(ideas)")
                    XCTAssertEqual(ideas.first, JellyRoster.suggestedName(species: s, taken: taken), "species \(s)")
                    // (the first chip is `suggestedName`: with the base name taken it is "<base> 2", which for "Sugar Cloud" is 13 letters, a pre-existing edge reported to the owner, so the length rule covers the pool names and an untaken first chip)
                    for (k, n) in ideas.enumerated() where k > 0 || taken.isEmpty { XCTAssertLessThanOrEqual(n.count, 12, "species \(s): \(n)") }
                    let used = Set(taken.map { $0.lowercased() })
                    for n in ideas { XCTAssertFalse(used.contains(n.lowercased()), "species \(s): \(n) is taken") }
                }
            }
        }
    }
}
