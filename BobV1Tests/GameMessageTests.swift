//
//  GameMessageTests.swift
//  The one message bar's queue (UI/GameMessageCenter.swift): no overlap, merged repeats, priority, durations by length, VoiceOver once, the merged cuddle line,
//  and a source check that no file outside the bar draws its own message overlay.
//

import XCTest
@testable import BobV1

@MainActor
final class GameMessageTests: XCTestCase {
    private func make(tip: Bool = false) -> GameMessageCenter {
        let c = GameMessageCenter()
        c.autoSchedule = false
        c.clock = { Date(timeIntervalSince1970: 1_000_001) }
        c.tipShowing = { tip }
        return c
    }
    private let t0 = Date(timeIntervalSince1970: 1_000_000)

    func testTwoMessagesNeverOverlapTheSecondWaits() {
        let c = make()
        c.post("First line", now: t0); c.post("Second line", now: t0 + 0.1)
        XCTAssertEqual(c.current?.text, "First line"); XCTAssertEqual(c.queue.map(\.text), ["Second line"])
        c.tick(now: t0 + 2.0); XCTAssertEqual(c.current?.text, "First line")
        c.tick(now: t0 + 2.6); XCTAssertEqual(c.current?.text, "Second line"); XCTAssertTrue(c.queue.isEmpty)
        c.tick(now: t0 + 6); XCTAssertNil(c.current)
    }

    func testIdenticalRepeatsAreMerged() {
        let c = make()
        c.post("Not right now", now: t0); c.post("Not right now", now: t0 + 0.5)
        XCTAssertTrue(c.queue.isEmpty)
        c.tick(now: t0 + 3); XCTAssertNil(c.current)
        c.post("Not right now", now: t0 + 3.2)          // within the merge window of its last showing
        XCTAssertNil(c.current)
        c.post("Not right now", now: t0 + 5)
        XCTAssertEqual(c.current?.text, "Not right now")
    }

    func testRefusalReplacesChattyAndNormalDoesNot() {
        let c = make()
        c.post("heard something", priority: .chatty, now: t0)
        c.post("Alien is too hungry for tricks", priority: .important, now: t0 + 0.2)
        XCTAssertEqual(c.current?.text, "Alien is too hungry for tricks")
        c.post("A normal line", now: t0 + 0.4)
        XCTAssertEqual(c.current?.text, "Alien is too hungry for tricks", "a normal line does not push out a refusal")
        XCTAssertEqual(c.queue.map(\.text), ["A normal line"])
        let d = make()
        d.post("heard", priority: .chatty, now: t0); d.post("understood", now: t0 + 0.1)
        XCTAssertEqual(d.current?.text, "understood", "an understood line replaces the heard echo")
    }

    func testQueueIsOrderedByPriorityAndCapped() {
        let c = make()
        c.post("a", now: t0)
        c.post("b", priority: .chatty, now: t0); c.post("c", priority: .important, now: t0 + 0.1)
        XCTAssertEqual(c.current?.text, "a"); XCTAssertEqual(c.queue.map(\.text).first, "c", "an important line waits at the front of the queue behind a normal current one")
        for i in 0..<8 { c.post("line \(i)", now: t0 + 0.2) }
        XCTAssertLessThanOrEqual(c.queue.count, GameMessageCenter.queueCap)
    }

    func testDurationsByLength() {
        XCTAssertEqual(GameMessageCenter.duration(for: "Short"), 2.5, accuracy: 0.001)
        XCTAssertEqual(GameMessageCenter.duration(for: String(repeating: "x", count: 80)), 4.0, accuracy: 0.001)
        let mid = GameMessageCenter.duration(for: String(repeating: "x", count: 40))
        XCTAssertGreaterThan(mid, 2.5); XCTAssertLessThan(mid, 4.0)
        let c = make()
        c.post(String(repeating: "word ", count: 14), now: t0)
        c.tick(now: t0 + 3.0); XCTAssertNotNil(c.current, "a long line stays past 3 s")
        c.tick(now: t0 + 4.1); XCTAssertNil(c.current)
    }

    func testCaptionIsASecondPillNeverDroppedNorBlockingAMessage() {
        let c = make()
        c.post("Squish", priority: .caption, announce: false, now: t0); c.post("Chirp", priority: .caption, announce: false, now: t0 + 0.3)
        XCTAssertNil(c.current, "a caption alone takes the bar's place (the view draws it first), it is not a message"); XCTAssertEqual(c.caption?.text, "Chirp"); XCTAssertTrue(c.queue.isEmpty)
        c.post("A real line", now: t0 + 0.5)
        XCTAssertEqual(c.current?.text, "A real line"); XCTAssertEqual(c.caption?.text, "Chirp", "both show, the caption under the message")
        c.post("Pop", priority: .caption, announce: false, now: t0 + 0.6)
        XCTAssertEqual(c.current?.text, "A real line"); XCTAssertEqual(c.caption?.text, "Pop", "a newer caption replaces the older caption only")
        c.tick(now: t0 + 3.2); XCTAssertNil(c.caption)
        let tipUp = GameMessageCenter(); tipUp.autoSchedule = false; tipUp.tipShowing = { true }
        tipUp.post("Splash", priority: .caption, announce: false, now: t0); XCTAssertEqual(tipUp.caption?.text, "Splash", "not dropped while a tip is up")
    }

    func testStickyHintStaysUntilDismissedAndAnImportantLineReplacesIt() {
        let c = make()
        c.post("Rub to pet", priority: .chatty, identifier: "focus-hint", sticky: true, now: t0)
        c.tick(now: t0 + 30); XCTAssertEqual(c.current?.text, "Rub to pet", "stays past the normal duration")
        c.dismiss(identifier: "focus-hint"); XCTAssertNil(c.current)
        c.post("Hold the mic to talk", priority: .chatty, identifier: "voice-tip", sticky: true, now: t0 + 40)
        c.post("Alien is too hungry for tricks", priority: .important, now: t0 + 41)
        XCTAssertEqual(c.current?.text, "Alien is too hungry for tricks")
        c.post("Another", priority: .chatty, identifier: "x", sticky: true, now: t0 + 50)
        c.tick(now: t0 + 111); XCTAssertNil(c.current, "never longer than a minute")
    }

    func testTheMessageWaitsForATipCard() {
        var tip = true
        let c = GameMessageCenter(); c.autoSchedule = false; c.tipShowing = { tip }
        c.post("Hello", now: t0); XCTAssertNil(c.current); XCTAssertEqual(c.queue.count, 1)
        tip = false; c.tick(now: t0 + 1); XCTAssertEqual(c.current?.text, "Hello")
        let d = GameMessageCenter(); d.autoSchedule = false; d.tipShowing = { true }
        d.post("Old", now: t0); d.tick(now: t0 + 9); XCTAssertTrue(d.queue.isEmpty, "stale after a long wait")
    }

    func testVoiceOverHearsEachLineOnceWhenItAppears() {
        A11yAnnounce.resetForTests(); defer { A11yAnnounce.resetForTests() }
        var said: [String] = []
        A11yAnnounce.sink = { t, _ in said.append(t) }
        let c = make()
        c.post("Heads up", now: t0); c.post("Heads up", now: t0 + 0.2); c.post("Queued line", now: t0 + 0.3)
        XCTAssertEqual(said, ["Heads up"], "merged repeat and the waiting line are silent until shown")
        c.tick(now: t0 + 2.6); XCTAssertEqual(said, ["Heads up", "Queued line"])
        c.post("Quiet", announce: false, now: t0 + 9); XCTAssertEqual(said.count, 2, "captions and voice lines opt out")
    }

    func testParkLineGoesWithTheOutingButAHomeLineStays() {
        let c = make()
        c.post("A line said at the park", scope: .outing, now: t0)
        c.post("Next", scope: .none, now: t0 + 0.1)
        c.dismiss(scope: .outing, now: t0 + 0.2)
        XCTAssertEqual(c.current?.text, "Next", "the park line is not shown back at home")
    }

    func testCuddleLineIsOneMergedMessage() {
        typealias E = (name: String, hungry: Bool, thirsty: Bool)
        let all: [E] = [("Violet", true, true), ("Alien", true, true), ("Pogo", true, true)]
        XCTAssertEqual(GameCare.cuddleGroupLine(all), "Violet, Alien and Pogo are too hungry and thirsty to cuddle")
        XCTAssertEqual(GameCare.cuddleGroupLine(Array(all.prefix(2))), "Violet and Alien are too hungry and thirsty to cuddle")
        XCTAssertEqual(GameCare.cuddleGroupLine([("Pogo", true, false)]), "Pogo is too hungry to cuddle")
        XCTAssertEqual(GameCare.cuddleGroupLine([("A", true, false), ("B", false, true)]), "A and B are too hungry or thirsty to cuddle")
        XCTAssertNil(GameCare.cuddleGroupLine([]))
    }

    /// At the three portrait widths the bar's frame clears the park's chips row (the real measured frame), the top-left controls and the moon pill.
    func testBarClearsTheChipsRowTheTopLeftControlsAndTheMoonPillAtThreeWidths() {
        defer { GameMessageLayout.parkRowMaxY = nil; GameMessageLayout.hudBottom = GameMessageLayout.defaultHudBottom }
        for width in [375.0, 402.0, 440.0] {
            let size = CGSize(width: width, height: width * 2.16), safeTop: CGFloat = width == 375 ? 20 : 62
            let w = GameMessageLayout.width(size)
            XCTAssertLessThanOrEqual(w, width - 32, "never wider than the screen less the margins")
            XCTAssertEqual(GameMessageLayout.left(safeLeft: 0), 16)
            // the park: the chips row ends at 52 + 8 + 44 below the top (row 1 is 44 tall at safe+8; the chips follow 8 pt under it)
            let rowMax = safeTop + 8 + 44 + 8 + 44 + 2
            GameMessageLayout.parkRowMaxY = rowMax
            let barPark = CGRect(x: 16, y: GameMessageLayout.top(safeTop: safeTop), width: w, height: 36)
            XCTAssertGreaterThanOrEqual(barPark.minY, rowMax, "\(width): the bar is under the chips row")
            XCTAssertGreaterThan(barPark.minY, safeTop + 8 + 44, "\(width): and under the top-left controls")
            // home at night: the moon pill (row 1 + 8 + 44 tall) is up
            GameMessageLayout.parkRowMaxY = nil
            GameMessageLayout.hudBottom = 8 + 44 + 8 + 44 + 8
            let barHome = CGRect(x: 16, y: GameMessageLayout.top(safeTop: safeTop), width: w, height: 36)
            XCTAssertGreaterThanOrEqual(barHome.minY, safeTop + 8 + 44 + 8 + 44, "\(width): the bar is under the moon pill")
        }
    }

    func testBarIsTopLeftUnderTheHudRow() {
        let size = CGSize(width: 402, height: 874)
        XCTAssertEqual(GameMessageLayout.left(safeLeft: 0), 16)
        XCTAssertEqual(GameMessageLayout.width(size), 370)
        XCTAssertLessThanOrEqual(GameMessageLayout.width(CGSize(width: 874, height: 402), safeLeft: 62), 520)
        GameMessageLayout.hudBottom = 60
        XCTAssertEqual(GameMessageLayout.top(safeTop: 62), 122)
    }

    /// No file outside the bar draws a message pill with its own background: the transient-message overlays are gone from the home / park / town sources.
    func testNoOverlayOutsideTheBarDrawsItsOwnMessageBackground() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("BobV1")
        let fm = FileManager.default
        guard let en = fm.enumerator(at: root, includingPropertiesForKeys: nil) else { return XCTFail("no sources") }
        let banned = ["park-toast", "groom-toast", "cafe-toast", "shop-bought-toast", "cuddle-notice", "voice-understood", "voice-heard", "camp-note", "photo-notice", "focus-hint", "welcome-home"]
        var offenders: [String] = []
        for case let u as URL in en where u.pathExtension == "swift" {
            let name = u.lastPathComponent
            if name == "GameMessageCenter.swift" { continue }
            let text = try String(contentsOf: u, encoding: .utf8)
            for id in banned {
                for (i, line) in text.split(separator: "\n", omittingEmptySubsequences: false).enumerated() where line.contains(".accessibilityIdentifier(\"\(id)\")") {
                    offenders.append("\(name):\(i + 1) \(id)")
                }
            }
        }
        // the pattern of an ad-hoc overlay: `if let x = <something>.toast / .refusal / .notice` (or the old boughtToast) in a view. The allowlist is the second pass (competition screens, the bath, the world label above a head).
        // (Start/SpringMoneyViews.swift: the store sheet's inline status line lives inside its own sheet, not in a room.)
        let secondPass = ["Show/", "Bath/", "Volley/", "Race/", "Needs/RefusalLabel.swift", "Groomer/GroomChrome.swift", "Start/SpringMoneyViews.swift"]
        let rx = try NSRegularExpression(pattern: #"if let \w+ = \w+(\.\w+)*\.(toast|refusal|notice)\b(?!\()|boughtToast"#)
        guard let en2 = fm.enumerator(at: root, includingPropertiesForKeys: nil) else { return }
        for case let u as URL in en2 where u.pathExtension == "swift" {
            let rel = u.path.replacingOccurrences(of: root.path + "/", with: "")
            if rel == "UI/GameMessageCenter.swift" || secondPass.contains(where: { rel.hasPrefix($0) }) { continue }
            let text = try String(contentsOf: u, encoding: .utf8)
            if rx.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil { offenders.append("\(rel): own message overlay") }
        }
        XCTAssertTrue(offenders.isEmpty, "own overlays left: \(offenders)")
    }

    // MARK: lines belong to the screen they were said on (M1)

    func testRoomLineIsDroppedWhenAPageComesInFront() {
        let c = make()
        c.post("Cuddled up", identifier: "cuddle-notice", now: t0)
        c.post("A park line", identifier: "park-toast", now: t0)
        c.post("Grooming done", identifier: "groom-toast", now: t0)
        c.post("Splash", icon: "speaker.wave.2.fill", priority: .caption, identifier: "caption", announce: false, now: t0)
        XCTAssertEqual(c.current?.text, "Cuddled up"); XCTAssertNotNil(c.caption)
        c.gamePage = "shop"
        XCTAssertNil(c.current, "a room line does not stay up over a page"); XCTAssertNil(c.caption)
        XCTAssertTrue(c.queue.isEmpty, "queued room lines (not held for the room) go with it")
        XCTAssertEqual(c.page, "shop")
    }

    func testRoomOnlyLineSaidUnderAPageNeverShowsThereAndShowsWhenTheRoomIsBack() {
        let c = make()
        c.gamePage = "shop"
        var seen = false
        c.post("Hold the mic to talk", priority: .chatty, identifier: "voice-tip", onShown: { seen = true }, now: t0)
        XCTAssertNil(c.current, "the mic hint never shows on the Shop"); XCTAssertEqual(c.queue.count, 1); XCTAssertFalse(seen)
        c.tick(now: t0 + 3); XCTAssertNil(c.current)
        c.gamePage = nil
        XCTAssertEqual(c.current?.text, "Hold the mic to talk", "held until the room is back"); XCTAssertTrue(seen)
    }

    func testHeldRoomLineDoesNotGoStaleUnderAPageAndShowsWhenTheRoomIsBack() {
        let c = make()
        c.gamePage = "town"
        var seen = false
        c.post("Hold the mic to talk", priority: .chatty, identifier: "voice-tip", onShown: { seen = true }, now: t0)
        c.tick(now: t0 + 30)          // far longer than the 8 s a queued line normally waits
        XCTAssertEqual(c.queue.count, 1, "held for the room, not stale"); XCTAssertNil(c.current); XCTAssertFalse(seen)
        c.gamePage = nil
        XCTAssertEqual(c.current?.text, "Hold the mic to talk", "shows at once when the room is back"); XCTAssertTrue(seen)
    }

    func testMicHintCutShortByAPageComesBackWithTheRoom() {
        let c = make()
        c.post("Hold the mic to talk", priority: .chatty, identifier: "voice-tip", now: t0)
        XCTAssertNotNil(c.current)
        c.gamePage = "town"; XCTAssertNil(c.current); XCTAssertEqual(c.queue.count, 1)
        c.gamePage = nil; XCTAssertEqual(c.current?.text, "Hold the mic to talk")
        let d = make(); d.post("Hold the mic to talk", priority: .chatty, identifier: "voice-tip", now: t0 - 10)
        d.tick(now: t0)          // it ran its whole time
        d.gamePage = "town"; d.gamePage = nil; XCTAssertNil(d.current, "a hint that was fully shown is not shown again")
    }

    func testAPageLineThatWaitsStillGoesStale() {
        let c = make()
        c.gamePage = "shop"; c.sheetUp = true
        c.post("Bought Apple", identifier: "shop-bought-toast", now: t0)
        c.tick(now: t0 + GameMessageCenter.staleAfter + 1)
        XCTAssertTrue(c.queue.isEmpty)
    }

    func testRefusalIsNotDrawnTwiceWhenThePageShowsTheSameWords() {
        let c = make()
        c.gamePage = "volley"; c.pageShows["volley-partner"] = "Needs a partner."
        c.refuse("Needs a partner."); XCTAssertNil(c.current, "the lobby already says it")
        c.refuse("Alien is asleep."); XCTAssertEqual(c.current?.text, "Alien is asleep.", "a different text is drawn")
    }

    func testShownMicHintLeavesWhenAPageOpensAndItsHookAlreadyRan() {
        let c = make()
        var seen = false
        c.post("Hold the mic to talk", priority: .chatty, identifier: "voice-tip", onShown: { seen = true }, now: t0)
        XCTAssertTrue(seen)
        c.gamePage = "shop"; XCTAssertNil(c.current)
    }

    func testPageLineShowsOnItsPageAndAnotherPageDropsIt() {
        let c = make()
        c.gamePage = "shop"
        c.post("Premium packs are at the bottom", identifier: "premium-banner-closed-toast", now: t0)
        XCTAssertEqual(c.current?.text, "Premium packs are at the bottom"); XCTAssertEqual(c.current?.page, "shop")
        c.gamePage = "town"
        XCTAssertNil(c.current, "a Shop line is not left over the Town map")
    }

    func testRefusalsStillShowOnThePageAndSurviveTheirPageClosing() {
        let c = make()
        c.gamePage = "race"
        c.refuse("Violet is too tired to race")
        XCTAssertEqual(c.current?.text, "Violet is too tired to race"); XCTAssertEqual(c.page, "race")
        c.gamePage = nil
        XCTAssertEqual(c.current?.text, "Violet is too tired to race", "a refusal is always seen (NoSilentRefusal)")
        let d = make(); d.gamePage = "town"
        d.refuse("The Spring is closed"); XCTAssertEqual(d.current?.text, "The Spring is closed")
    }

    func testMenuIsAPageToo() {
        let c = make()
        c.post("Cuddled up", identifier: "cuddle-notice", now: t0)
        c.menuUp = true; XCTAssertNil(c.current); XCTAssertEqual(c.page, "menu")
        c.post("Welcome home, Pip!", identifier: "welcome-home", now: t0 + 0.1)
        XCTAssertNil(c.current)
        c.menuUp = false; XCTAssertEqual(c.current?.text, "Welcome home, Pip!"); XCTAssertNil(c.page)
    }

    func testBoughtToastWaitsForTheItemSheetAndGoesStaleIfItStaysUp() {
        let c = make()
        c.gamePage = "shop"; c.sheetUp = true
        c.post("Bought Apple", identifier: "shop-bought-toast", now: t0)
        XCTAssertNil(c.current); XCTAssertEqual(c.queue.count, 1)
        c.sheetUp = false
        XCTAssertEqual(c.current?.text, "Bought Apple", "shown on the Shop once the sheet closes")
        let d = make(); d.gamePage = "shop"; d.sheetUp = true
        d.post("Bought Apple", identifier: "shop-bought-toast", now: t0)
        d.tick(now: t0 + GameMessageCenter.staleAfter + 1)
        d.sheetUp = false; XCTAssertNil(d.current, "a line that went stale while the sheet was up is dropped")
    }

    func testRoomIsExactlyAsBefore() {
        let c = make()
        for id in ["voice-tip", "cuddle-notice", "park-toast", "refusal", "caption"] { XCTAssertNil(c.page, id) }
        c.post("Hold the mic to talk", priority: .chatty, identifier: "voice-tip", now: t0)
        XCTAssertEqual(c.current?.text, "Hold the mic to talk")
        XCTAssertEqual(GameMessageLayout.top(safeTop: 62), 62 + GameMessageLayout.hudBottom)
    }

    /// A page line's frame never meets the page's header row (back button + title, 44 pt at safeTop + 8) nor the home indicator, nor the page's pinned bottom bar, on every size and both ways.
    func testPageLineClearsTheHeaderAndTheBottomBarOnEverySize() {
        struct Dev { let w: CGFloat, h: CGFloat, top: CGFloat, bottom: CGFloat }
        let upright = [Dev(w: 375, h: 667, top: 20, bottom: 0), Dev(w: 402, h: 874, top: 62, bottom: 34), Dev(w: 440, h: 956, top: 62, bottom: 34), Dev(w: 744, h: 1133, top: 24, bottom: 20), Dev(w: 1032, h: 1376, top: 24, bottom: 20)]
        var devs = upright
        for d in upright { devs.append(Dev(w: d.h, h: d.w, top: d.w < 700 ? 0 : d.top, bottom: d.w < 700 ? 21 : d.bottom)) }
        for d in devs {
            let size = CGSize(width: d.w, height: d.h)
            let left: CGFloat = d.w > d.h && d.w < 1000 ? 62 : 0
            let safe = UIEdgeInsets(top: d.top, left: left, bottom: d.bottom, right: left)
            for page in ["town", "shop", "race", "show", "volley", "profile", "friends", "settings", "album", "menu"] {
                let o = GameMessageLayout.pageAnchor(page: page, size: size, safe: safe)
                for h in [44, 60, 110, 170] as [CGFloat] {          // one line ... a caption and a long line
                    let frame = CGRect(x: o.x, y: o.y - h, width: GameMessageLayout.pageWidth(size, safeLeft: left), height: h)
                    let header = CGRect(x: 0, y: d.top + 8, width: d.w, height: 44)
                    XCTAssertFalse(frame.intersects(header), "\(page) \(d.w)x\(d.h) h\(h): line \(frame) meets the header \(header)")
                    XCTAssertLessThanOrEqual(frame.maxY, d.h - d.bottom, "\(page) \(d.w)x\(d.h): line sits over the home indicator")
                    XCTAssertGreaterThanOrEqual(frame.minX, 16 + left - 0.5); XCTAssertLessThanOrEqual(frame.maxX, d.w)
                    // the page's pinned bar stands below the tip card's own place (TipPlace.of lift): the line is no lower than that card's bottom
                    let lift = TipPlace.of(page).offset
                    if lift > 0 { XCTAssertLessThanOrEqual(frame.maxY, d.h - lift + 0.5, "\(page): line is over the bottom bar") }
                }
            }
        }
    }
}
