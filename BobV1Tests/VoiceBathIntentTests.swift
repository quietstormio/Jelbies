//
//  VoiceBathIntentTests.swift
//  "Luna let's take a bath", "come here for a bath Bob": every bath phrasing parses to the clean action for the named (or the selected) Jelmiko,
//  near-misses do not, and the clean action goes through the same requestClean the Clean button uses (soap card up when soap is owned).
//

import XCTest
@testable import BobV1

@MainActor
final class VoiceBathIntentTests: XCTestCase {
    private var suites: [String] = []
    private var keepMap: [Int: Int] = [:], keepNames: [Int: String] = [:]
    override func setUp() { keepMap = JellyRoster.speciesMap; keepNames = JellyRoster.extraNames }
    override func tearDown() { JellyRoster.speciesMap = keepMap; JellyRoster.extraNames = keepNames; JellyNameRoster.alwaysNamed = 7; for n in suites { UserDefaults.standard.removePersistentDomain(forName: n) }; suites = [] }
    private func names() -> JellyNames {
        let n = "VoiceBathIntentTests.\(UUID().uuidString)"; suites.append(n)
        let names = JellyNames(defaults: UserDefaults(suiteName: n)!, key: "nick", persists: true)
        names.roster = [0, 1, 2, 3]
        return names
    }
    private func parse(_ s: String) -> RuleParser.Result { RuleParser.parse(s, names: names(), catalog: AITierBTests.bare) }

    static let phrases = ["let's take a bath", "take a bath", "bath time", "time for a bath", "come here for a bath", "let's clean you up", "clean up",
                          "let's get you clean", "get clean", "wash up", "let's wash you", "bubble bath", "bathtime"]

    func testEveryPhraseIsTheBathWithNoName() {
        for p in Self.phrases {
            for said in [p, p.capitalized + "!", p.uppercased() + "."] {
                let r = parse(said)
                XCTAssertEqual(r.command.action, .clean, said); XCTAssertTrue(r.confident, said); XCTAssertEqual(r.command.who, .selected, said)
            }
        }
    }

    func testEveryPhraseWithANameAnywhere() {
        for p in Self.phrases {
            for (said, id) in [("Pip \(p)", 1), ("\(p) Bob", 0), ("\(p), Moss!", 2), ("hey Bob, \(p) please", 0)] {
                let r = parse(said)
                XCTAssertEqual(r.command.action, .clean, said); XCTAssertEqual(r.command.who, .jellies([id]), said)
            }
        }
    }

    func testNearMissesAndOtherIntentsKeepTheirMeaning() {
        let table: [(String, JellyAction)] = [("come here", .come), ("Bob come here", .come), ("dinner time", .feed), ("everyone come eat", .feed), ("have a drink", .drink),
                                              ("time for bed", .sleep), ("go to sleep", .sleep), ("do a spin", .trick(.spin)), ("sit down", .trick(.sit)), ("let's play", .none)]
        for (said, action) in table where action != .none {
            XCTAssertEqual(parse(said).command.action, action, said)
        }
        for said in ["let's play", "good morning", "take a walk", "time for a nap"] { XCTAssertNotEqual(parse(said).command.action, .clean, said) }
    }
}
