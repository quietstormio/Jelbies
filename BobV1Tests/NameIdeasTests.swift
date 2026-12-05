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
                    for n in ideas { XCTAssertLessThanOrEqual(n.count, JellyRoster.nameLimit, "species \(s): \(n)") }          // (every chip, the numbered default included, fits the name field)
                    let used = Set(taken.map { $0.lowercased() })
                    for n in ideas { XCTAssertFalse(used.contains(n.lowercased()), "species \(s): \(n) is taken") }
                }
            }
        }
    }

    /// The default name of a second or third Jelmiko of the same species ("Sugar Cloud 2") must fit the name field: all 27 species, the numbers 2 and 3 (and beyond).
    func testEveryDefaultNameFitsTheNameField() {
        XCTAssertEqual(JellyRoster.baseNames.count, JellyRoster.knownCount)
        for s in 0..<JellyRoster.knownCount {
            let base = JellyRoster.baseNames[s]
            XCTAssertEqual(JellyRoster.suggestedName(species: s, taken: []), base)
            var taken = [base]
            for n in 2...3 {
                let name = JellyRoster.suggestedName(species: s, taken: taken)
                XCTAssertEqual(name, "\(base) \(n)", "species \(s)")
                XCTAssertLessThanOrEqual(name.count, JellyRoster.nameLimit, "species \(s): \(name) does not fit the name field")
                taken.append(name)
            }
            for n in 4...9 { XCTAssertLessThanOrEqual("\(base) \(n)".count, JellyRoster.nameLimit, "species \(s)") }
        }
        XCTAssertGreaterThanOrEqual(JellyRoster.nameLimit, "Sugar Cloud 2".count)
    }

    /// A name the player typed that is already taken gets its number without ever passing the limit.
    func testATakenTypedNameKeepsItsNumberInsideTheLimit() {
        let long = String(repeating: "m", count: JellyRoster.nameLimit)
        let two = JellyRoster.uniqueName(long, taken: [long])
        XCTAssertLessThanOrEqual(two.count, JellyRoster.nameLimit); XCTAssertTrue(two.hasSuffix(" 2"))
        let three = JellyRoster.uniqueName(long, taken: [long, two])
        XCTAssertLessThanOrEqual(three.count, JellyRoster.nameLimit); XCTAssertTrue(three.hasSuffix(" 3"))
        XCTAssertEqual(JellyRoster.uniqueName("Rex", taken: ["rex"]), "Rex 2")
    }
}
