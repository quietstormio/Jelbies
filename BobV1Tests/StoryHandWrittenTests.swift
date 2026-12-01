//
//  StoryHandWrittenTests.swift
//  story-no-ai (volley-story-r1): the Story writes only hand-written lines. No file under Story/ or Park/ imports FoundationModels or names LanguageModelSession, an old save that
//  holds a model-written line still decodes but the line is never shown, and "Write another" / "Don't show this one" keep working with the pre-written bank.
//

import XCTest
@testable import BobV1

@MainActor
final class StoryHandWrittenTests: XCTestCase {
    private var sourceRoot: String { URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().path + "/BobV1" }
    private func suite() -> UserDefaults {
        let n = "story.hand.\(UUID().uuidString)"; let d = UserDefaults(suiteName: n)!; d.removePersistentDomain(forName: n); return d
    }
    private func facts() -> StoryFacts {
        var f = StoryFacts(id: 1, name: "Berry", kindName: "Blush", kindAbout: "", shownParagraph: "Pale pink with rose patches. Shy at first, then the friendliest one in the room.", mood: "happy")
        f.personality = "sleepy"; f.favouriteFood = "cookie"; f.favouriteActivity = "bounce"; f.favouriteSpot = "window"; f.minutesSeen = 120; f.daysTracked = 9
        f.housemates = [.init(id: 2, name: "Latte", kindName: "Moo", playShare: 0.9, togetherSeconds: 700, topEmote: "chase", mostPlayedWith: true)]
        f.mostPlayedWithID = 2; f.togetherShare = 0.3
        return f
    }
    private func book(_ d: UserDefaults? = nil, day: Int = 100) -> StoryBook {
        let b = StoryBook(defaults: d ?? suite())
        b.today = { day }; b.busy = { false }; b.lowPower = { false }; b.force = false
        b.chain = StoryChain([TemplateWriter(memory: b.memory)])
        return b
    }
    private func swiftFiles(_ dir: String) -> [String] {
        (FileManager.default.enumerator(atPath: dir)?.compactMap { $0 as? String } ?? []).filter { $0.hasSuffix(".swift") }.map { dir + "/" + $0 }
    }

    // MARK: no framework

    func testNoFileUnderStoryOrParkImportsFoundationModelsOrNamesTheSession() throws {
        var checked = 0
        for sub in ["Story", "Park"] {
            let files = swiftFiles(sourceRoot + "/" + sub)
            try XCTSkipIf(files.isEmpty, "sources not readable from the test host")
            for f in files {
                checked += 1
                let text = try String(contentsOfFile: f, encoding: .utf8)
                for (n, line) in text.split(separator: "\n", omittingEmptySubsequences: false).enumerated() {
                    let code = line.trimmingCharacters(in: .whitespaces)
                    if code.hasPrefix("//") { continue }
                    XCTAssertFalse(code.contains("FoundationModels"), "\(f):\(n + 1) mentions FoundationModels")
                    XCTAssertFalse(code.contains("LanguageModelSession"), "\(f):\(n + 1) mentions LanguageModelSession")
                }
            }
        }
        XCTAssertGreaterThan(checked, 10)
        for gone in ["StoryModelWriter.swift", "StoryModelGate.swift"] {
            XCTAssertFalse(FileManager.default.fileExists(atPath: sourceRoot + "/Story/" + gone), "\(gone) is deleted")
        }
    }

    func testTheDefaultChainHasOnlyTheHandWrittenWriter() {
        let b = StoryBook(defaults: suite())
        XCTAssertEqual(b.chain.writers.map(\.name), ["template"])
    }

    // MARK: old saves

    func testAnOldSaveWithAModelLineStillDecodesAndTheLineIsNeverShown() throws {
        let d = suite()
        let model = StoryEntry(template: "{A} and {B} are the best of friends in the whole wide world.", fingerprint: "x", day: 1, writer: "model", keys: ["together"])
        var saved = StorySaved(); saved.salt = 7; saved.notes["1>2"] = model
        saved.newsTried = ["e1"]; saved.modelTried = ["1>2": "1|abc"]
        d.set(try JSONEncoder().encode(saved), forKey: StoryBook.defaultsKey)
        // the old keys survive a decode
        let back = StoryBook.load(d)
        XCTAssertEqual(back.notes["1>2"]?.writer, "model"); XCTAssertEqual(back.newsTried, ["e1"]); XCTAssertEqual(back.modelTried?["1>2"], "1|abc")
        let b = book(d)
        let line = b.noteLine(facts(), with: facts().housemates[0])
        XCTAssertNotNil(line)
        XCTAssertFalse(line!.text.contains("best of friends in the whole wide world"), "a model-written line is replaced by a hand-written one")
        XCTAssertEqual(b.saved.notes["1>2"]?.writer, "template")
    }

    // MARK: write another / don't show this one (hand-written bank)

    func testWriteAnotherIsLimitedToThreeADayAndNeverHandsBackTheSameText() async {
        var day = 200
        let b = StoryBook(defaults: suite()); b.today = { day }; b.busy = { false }; b.lowPower = { false }
        b.chain = StoryChain([TemplateWriter(memory: b.memory)])
        let h = facts().housemates[0]
        var last = b.noteLine(facts(), with: h)!.text
        for i in 1...3 {
            XCTAssertEqual(b.rewritesLeft(facts(), h), 4 - i)
            guard case .written(let l) = await b.writeAnother(facts(), with: h) else { return XCTFail("rewrite \(i)") }
            XCTAssertNotEqual(l.text, last); last = l.text
        }
        let r4 = await b.writeAnother(facts(), with: h); XCTAssertEqual(r4, .limit)
        day = 201
        XCTAssertEqual(b.rewritesLeft(facts(), h), 3)
    }

    func testDontShowThisOneNeverReturnsAndSurvivesARelaunch() async {
        let b = book()
        let h = facts().housemates[0]
        _ = b.noteLine(facts(), with: h)
        let old = b.saved.notes["1>2"]!.template
        let l = b.dontShow(facts(), with: h)!
        XCTAssertNotEqual(b.saved.notes["1>2"]!.template, old)
        XCTAssertFalse(l.text.isEmpty)
        XCTAssertTrue(b.hidden.contains(StoryFingerprint.text(old)))
        let b2 = StoryBook(defaults: b.defaults)
        XCTAssertTrue(b2.hidden.contains(StoryFingerprint.text(old)))
    }
}
