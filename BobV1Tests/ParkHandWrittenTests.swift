//
//  ParkHandWrittenTests.swift
//  park-handwritten-r1: no model writes Park text. Names (300+), personalities (80+), friend lines (100+ per level), the deny lists, the no-repeat bags and
//  the replacement of model text in an old save. Also writes the review lists to the scratchpad.
//

import XCTest
@testable import BobV1

@MainActor
final class ParkHandWrittenTests: XCTestCase {
    private func freshDefaults() -> UserDefaults {
        let name = "ParkHandWrittenTests-\(UUID().uuidString)"
        let d = UserDefaults(suiteName: name)!
        d.removePersistentDomain(forName: name)
        return d
    }
    private static let reviewDir = "/private/tmp/claude-501/-Users-dmarshall94-Desktop-BobV1/e0755ccf-aeea-4c40-b871-1f1d2b621362/scratchpad/parknames"
    private var sourceRoot: String { URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().path + "/BobV1" }
    private let userClash = ["Blue", "Lemon Drop", "Matcha", "Taro", "Teddy", "Pearl", "Panda", "Opal", "Moomoo", "Sugar Cloud", "Goldie", "Stargazer", "Cocoa", "Rosie", "Sunset", "Ocean", "Lagoon", "Marble", "Silver", "Ruby", "Fizzy Pop", "Clover", "Sapphire", "Daydream", "Penny", "Deep Sea", "Honey", "Jade", "Violet", "Bob"]
    private func swiftFiles(_ dir: String) -> [String] {
        (FileManager.default.enumerator(atPath: dir)?.compactMap { $0 as? String } ?? []).filter { $0.hasSuffix(".swift") }.map { dir + "/" + $0 }
    }

    // MARK: no model path

    func testNoParkTextCallPath() throws {
        let park = sourceRoot + "/Park"
        let files = swiftFiles(park)
        try XCTSkipIf(files.isEmpty, "sources not readable from the test host")
        XCTAssertFalse(files.contains { $0.hasSuffix("ParkText.swift") }, "ParkText.swift is deleted")
        for f in files {
            let text = try String(contentsOfFile: f, encoding: .utf8)
            // (comments may say the word "model"; code may not name the writer, the framework or the availability check)
            for banned in ["ParkText.", "ParkText ", "LanguageModelSession", "FoundationModels", "AIAvailability", "warmUp(only", "warmLines", "writeLevelLine"] {
                for (n, line) in text.split(separator: "\n", omittingEmptySubsequences: false).enumerated() where line.contains(banned) && !line.trimmingCharacters(in: .whitespaces).hasPrefix("//") {
                    XCTFail("\(f):\(n + 1) uses \(banned)")
                }
            }
        }
    }

    // MARK: names

    func testNamesAreManyUniqueShortSafeAndDoNotClash() throws {
        let names = ParkWords.allNames
        XCTAssertGreaterThanOrEqual(names.count, 300)
        XCTAssertGreaterThanOrEqual(ParkWords.moreNames.count, 300)
        func letters(_ n: String) -> String { String(n.lowercased().filter { $0.isLetter }) }
        XCTAssertEqual(Set(names.map(letters)).count, names.count, "no duplicates (spacing ignored)")
        XCTAssertEqual(Set(ParkWords.moreNames.map(letters)).count, ParkWords.moreNames.count)
        var clash = Set(userClash.map(ParkNames.key))
        for n in ParkWords.lookNames { clash.insert(ParkNames.key(n)) }
        for c in ParkColour.allCases { clash.insert(ParkNames.key(c.title)) }
        for n in JellyRoster.baseNames + JellyRoster.legacyBaseNames.values { clash.insert(ParkNames.key(n)) }
        for s in ParkStyle.allCases { clash.insert(ParkNames.key(s.word)) }
        let rivals = Set(RivalNames.all.map(ParkNames.key))
        for n in names {
            XCTAssertLessThanOrEqual(n.count, 12, n)
            XCTAssertLessThanOrEqual(n.split(separator: " ").count, 2, n)
            XCTAssertTrue(n.allSatisfy { $0.isLetter || $0 == " " }, n)
            XCTAssertFalse(clash.contains(ParkNames.key(n)), "clashes with a species / look name: \(n)")
            XCTAssertFalse(rivals.contains(ParkNames.key(n)), "clashes with a competition name: \(n)")
            XCTAssertTrue(ParkTextSafety.isSafe(n, isName: true), n)
            XCTAssertNil(StoryGuard.denied(n), n)
        }
        try FileManager.default.createDirectory(atPath: Self.reviewDir, withIntermediateDirectories: true)
        try (names.joined(separator: "\n") + "\n").write(toFile: Self.reviewDir + "/names.txt", atomically: true, encoding: .utf8)
    }

    // MARK: personalities and friend lines

    func testPersonalitiesAndFriendLines() throws {
        let all = ParkStyle.allCases.flatMap { ParkWords.blurbs($0) }
        XCTAssertGreaterThanOrEqual(all.count, 80)
        XCTAssertEqual(Set(all.map { $0.lowercased() }).count, all.count)
        for s in ParkStyle.allCases { XCTAssertGreaterThanOrEqual(ParkWords.blurbs(s).count, 20, s.word) }
        for b in all { XCTAssertLessThanOrEqual(b.count, 60, b); XCTAssertNotNil(ParkPool.clean(b, limit: 60), b); XCTAssertNil(StoryGuard.denied(b), b) }
        var out = ""
        for level in [ParkFriendLevel.pal, .friend, .best] {
            let l = ParkWords.levelLines(level)
            XCTAssertGreaterThanOrEqual(l.count, 80, level.title)          // 12-18: the owner cut the bouncy / odd ones ("only keep chill neutral ones"); the lists only get shorter
            XCTAssertEqual(Set(l.map { $0.lowercased() }).count, l.count, "no duplicate lines in \(level.title)")
            for line in l {
                XCTAssertLessThanOrEqual(line.count, 48, line)
                XCTAssertNotNil(ParkPool.clean(line, limit: 48), line)          // the ParkTextSafety deny list + plain-text rules
                XCTAssertNil(StoryGuard.denied(line), line)                      // the StoryGuard deny list
                XCTAssertFalse(line.contains("{"), "no placeholders are used, so none may be left over: \(line)")
            }
            // near duplicates: the same words but for one
            for i in l.indices { for j in l.indices where j > i {
                let a = l[i].lowercased().split(whereSeparator: { !$0.isLetter }), b = l[j].lowercased().split(whereSeparator: { !$0.isLetter })
                if a.count == b.count { XCTAssertGreaterThan(zip(a, b).filter { $0 != $1 }.count, 1, "near duplicate: \(l[i]) / \(l[j])") }
            } }
            out += "== \(level.title) (\(l.count)) ==\n" + l.joined(separator: "\n") + "\n\n"
        }
        out += "== Personalities (\(all.count)) ==\n"
        for s in ParkStyle.allCases { out += "-- \(s.word)\n" + ParkWords.blurbs(s).joined(separator: "\n") + "\n" }
        try FileManager.default.createDirectory(atPath: Self.reviewDir, withIntermediateDirectories: true)
        try out.write(toFile: Self.reviewDir + "/friend_lines.txt", atomically: true, encoding: .utf8)
    }

    // MARK: the pool and the sessions

    func testNoTwoVisitorsShareANameInAPoolOrACast() {
        let book = ParkBook(defaults: freshDefaults())
        let live = book.visitors.filter { $0.mergedInto == nil }
        XCTAssertEqual(Set(live.map { ParkNames.key($0.name) }).count, live.count)
        XCTAssertTrue(Set(live.map { ParkNames.key($0.name) }).isDisjoint(with: Set(ParkWords.lookNames.map(ParkNames.key))), "no stock visitor wears a species / look name")
        for _ in 0..<200 {
            let cast = book.chooseCast(count: 4, characters: [0, 1, 2], now: 1_000_000)
            XCTAssertEqual(Set(cast.map { ParkNames.key($0.name) }).count, cast.count)
        }
        // a fresh pool has no repeated personality line while a style has one left
        for s in ParkStyle.allCases {
            let l = live.filter { $0.style == s }.map(\.blurb)
            if l.count <= ParkWords.blurbs(s).count { XCTAssertEqual(Set(l).count, l.count, s.word) }
        }
    }

    // MARK: the no-repeat bags

    func testBagNeverReusesBeforeExhaustionAndNeverRepeatsAtTheBoundary() {
        for seed in 0..<200 {
            var rng = SeededRNG(UInt64(seed) + 1)
            var bag = ParkBag(count: 40)
            var picks: [Int] = []
            for _ in 0..<(40 * 6) { picks.append(bag.next(using: &rng)!) }
            for r in 0..<6 { XCTAssertEqual(Set(picks[(r * 40)..<(r * 40 + 40)]).count, 40, "round \(r) used every entry once") }
            for r in 1..<6 {
                let first = picks[r * 40], last20 = Set(picks[(r * 40 - 20)..<(r * 40)])
                XCTAssertFalse(last20.contains(first), "seed \(seed): the first pick of round \(r) was one of the last 20")
            }
            for i in 1..<picks.count { XCTAssertNotEqual(picks[i], picks[i - 1]) }
        }
    }

    func testBagPersistsAcrossARelaunch() {
        let d = freshDefaults()
        var rng = SystemRandomNumberGenerator()
        var seen: [Int] = []
        for _ in 0..<30 { seen.append(ParkBags.draw("t", count: 100, defaults: d, using: &rng)!) }
        // "relaunch": nothing in memory, only the defaults
        for _ in 0..<70 { seen.append(ParkBags.draw("t", count: 100, defaults: d, using: &rng)!) }
        XCTAssertEqual(Set(seen).count, 100, "the second launch carried on with what was left")
        // a changed list size starts a fresh bag instead of crashing
        XCTAssertNotNil(ParkBags.draw("t", count: 120, defaults: d, using: &rng))
        // the real pools survive too
        let a = (0..<10).map { _ in ParkPool.nextLevelLine(.pal, defaults: d, using: &rng) }
        let b = (0..<10).map { _ in ParkPool.nextLevelLine(.pal, defaults: d, using: &rng) }
        XCTAssertTrue(Set(a).isDisjoint(with: Set(b)))
    }

    func testBookLevelUpLinesDoNotRepeatBeforeTheListIsUsedUp() {
        let book = ParkBook(defaults: freshDefaults())
        for level in [ParkFriendLevel.pal, .friend, .best] {
            let n = ParkWords.levelLines(level).count
            let lines = (0..<n).map { _ in book.levelUpLine(0, level) }
            XCTAssertEqual(Set(lines).count, n, "\(level.title): \(n) level-ups, no line twice")
            XCTAssertTrue(lines.allSatisfy { ParkWords.levelLines(level).contains($0) })
            let more = (0..<n).map { _ in book.levelUpLine(1, level) }
            XCTAssertNotEqual(lines.last, more.first, "no same line twice in a row at the boundary")
        }
    }

    // MARK: old saves with model text

    func testSavedVisitorWithModelTextIsReplacedOnLoadAndKeepsItsFriendships() throws {
        var saved = ParkPool.all(reserved: ParkBook.reservedNames())
        let modelNames = ["Zorblax", "Glimbo", "Quibbleton"]
        for (k, n) in modelNames.enumerated() {
            saved[k].name = n; saved[k].blurb = "Dreams of floating on a moonbeam."; saved[k].written = true
            saved[k].levelLines = ["1": "Wow, we are pals!", "2": "Friends at last!", "3": "My best buddy!"]
            saved[k].friendship = ["0": 100, "1": 50, "2": 25]; saved[k].introduced = true; saved[k].lastSeen = 42
        }
        let handWrittenBefore = saved[5]
        let d = freshDefaults()
        d.set(try JSONEncoder().encode(saved), forKey: ParkBook.key)
        let book = ParkBook(defaults: d)
        let known = ParkWords.knownNameKeys, blurbs = ParkWords.allBlurbs
        for k in 0..<3 {
            let v = book.visitors[k]
            XCTAssertFalse(modelNames.contains(v.name)); XCTAssertTrue(known.contains(ParkNames.key(v.name)), v.name)
            XCTAssertTrue(blurbs.contains(v.blurb)); XCTAssertEqual(v.blurb.isEmpty, false)
            XCTAssertTrue(v.levelLines.isEmpty); XCTAssertFalse(v.written)
            XCTAssertEqual(v.friendship, ["0": 100, "1": 50, "2": 25], "friendships and levels stay")
            XCTAssertTrue(v.introduced); XCTAssertEqual(v.lastSeen, 42); XCTAssertEqual(v.colour, saved[k].colour); XCTAssertEqual(v.id, saved[k].id)
        }
        XCTAssertEqual(book.visitors[5].name, handWrittenBefore.name, "hand-written text is left alone")
        XCTAssertEqual(book.visitors[5].blurb, handWrittenBefore.blurb)
        let live = book.visitors.filter { $0.mergedInto == nil }
        XCTAssertEqual(Set(live.map { ParkNames.key($0.name) }).count, live.count, "names unique across all saved visitors")
        // saved at once: a second launch changes nothing
        let again = ParkBook(defaults: d)
        XCTAssertEqual(again.visitors, book.visitors)
        // a live book never writes model text back
        XCTAssertTrue(book.visitors.allSatisfy { $0.levelLines.isEmpty })
    }

    func testAnOldSaveWithTwelveSharedPersonalitiesGetsVariedOnes() throws {
        var saved = ParkPool.all(reserved: ParkBook.reservedNames())
        let old = ["energetic": "Never stops bouncing.", "calm": "Takes everything nice and slow.", "playful": "Giggles at everything.", "balanced": "Friendly with everyone."]
        for i in saved.indices { saved[i].blurb = old[saved[i].style.rawValue]! }
        let d = freshDefaults()
        d.set(try JSONEncoder().encode(saved), forKey: ParkBook.key)
        let book = ParkBook(defaults: d)
        for s in ParkStyle.allCases {
            let l = book.visitors.filter { $0.style == s && $0.mergedInto == nil }.map(\.blurb)
            XCTAssertTrue(l.allSatisfy { ParkWords.allBlurbs.contains($0) })
            XCTAssertEqual(Set(l).count, min(l.count, ParkWords.blurbs(s).count), s.word)
        }
        XCTAssertEqual(ParkBook(defaults: d).visitors, book.visitors, "saved: a second load changes nothing")
    }

    func testReplacementNamesNeverCollideWithEachOtherOrTheBook() throws {
        var saved = ParkPool.all(reserved: ParkBook.reservedNames())
        for k in 0..<40 { saved[k].name = "Model\(k)xx" }
        let d = freshDefaults()
        d.set(try JSONEncoder().encode(saved), forKey: ParkBook.key)
        let book = ParkBook(defaults: d)
        let keys = book.visitors.filter { $0.mergedInto == nil }.map { ParkNames.key($0.name) }
        XCTAssertEqual(Set(keys).count, keys.count)
        XCTAssertTrue(Set(keys).isDisjoint(with: Set(ParkWords.lookNames.map(ParkNames.key))))
    }
}

/// A small seeded generator for the bag tests.
private struct SeededRNG: RandomNumberGenerator {
    var s: UInt64
    init(_ seed: UInt64) { s = seed }
    mutating func next() -> UInt64 { s &+= 0x9E37_79B9_7F4A_7C15; var z = s; z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9; z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB; return z ^ (z >> 31) }
}
