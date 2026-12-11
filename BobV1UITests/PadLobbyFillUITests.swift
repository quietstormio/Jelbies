//
//  PadLobbyFillUITests.swift
//  iPad lobbies (Jelly Race, Jelly Show, Volleyball) fill the window: the page is laid out in a smaller design window and drawn bigger by the largest scale at which it fits without
//  scrolling (LobbyKit.swift LobbyScreen / ShowUI.swift padLandscape, PadFit.swift PadPageFill). Pinned from element frames, on the iPad the test runs on, upright and sideways:
//  the bottom buttons are whole on screen without scrolling and sit near the bottom, the header is at the top, the content spans the window, no course / court card is cut through a word,
//  and sideways (race, volleyball: two columns) the right column's bottom edge lines up with the button row's bottom edge and the Jelmiko picker's tiles have grown. On an iPhone the test is
//  skipped (the phone lobbies are unchanged).
//

import XCTest

final class PadLobbyFillUITests: XCTestCase {
    private func launch(_ lobby: String, landscape: Bool) -> XCUIApplication {
        XCUIDevice.shared.orientation = landscape ? .landscapeLeft : .portrait
        let app = XCUIApplication()
        app.launchArguments += ["-SetRoster", "bob,pip,moss", "-MainMenu", "0", "-Intro", "0", "-SkipIntro", "1", "-BlobDrops.v1", "1024", "-LobbyAuto", lobby, "-BlobNoWander", "1",
                                "-volley.partner", "99", "-ForceOrientation", landscape ? "left" : "portrait", "-Mute", "1", "-LobbySeed", "reset dress"]
        app.launchArguments += ["race", "volley", "town"].flatMap { ["-Jelbies.tip.\($0).v1", "YES"] } + ["-Jelbies.tip.show.v2", "YES"]
        app.launch()
        return app
    }
    private func el(_ app: XCUIApplication, _ id: String) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }
    private func minBarTop(_ app: XCUIApplication, _ ids: [String]) -> CGFloat { ids.map { el(app, $0).frame.minY }.min() ?? 0 }

    /// back = the header's back button, bottom = the buttons of the bottom bar (left to right), `ready` = the id that says the page is up, `stats` = the stats card of the right column,
    /// `tile` = the second Jelmiko tile, `cards` = the place picker's cards, `row` = their row (nil for the Jelly Show).
    private func check(_ lobby: String, ready: String, back: String, picker: String, bottom: [String], stats: String, tile: String, cards: [String], row: String?, heads: (String, String), leftEnd: String, landscape: Bool) throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad, "iPad only")
        let app = launch(lobby, landscape: landscape)
        XCTAssertTrue(el(app, ready).waitForExistence(timeout: 90), "\(lobby) lobby missing")
        sleep(6)          // (the page shows once it has settled; the Jelmiko pictures load)
        let w = app.windows.firstMatch.frame
        let short = min(w.width, w.height)
        let backF = el(app, back).frame
        XCTAssertLessThan(backF.minY, 0.09 * w.height, "header is not at the top: \(backF) in \(w)")
        var minX = CGFloat.infinity, maxX: CGFloat = 0, maxY: CGFloat = 0
        for id in bottom {
            let b = el(app, id)
            // (XCUI's isHittable is false for everything drawn through a scaled SwiftUI page, real taps work: whole and on screen is what is pinned here)
            XCTAssertTrue(b.exists && w.insetBy(dx: -0.5, dy: -0.5).contains(b.frame), "\(id) is not whole on screen without scrolling: \(b.frame) in \(w)")
            XCTAssertGreaterThanOrEqual(b.frame.height, 44, "\(id) tap target under 44 pt")
            minX = min(minX, b.frame.minX); maxX = max(maxX, b.frame.maxX); maxY = max(maxY, b.frame.maxY)
        }
        XCTAssertLessThanOrEqual(w.maxY - maxY, 0.15 * short, "the bottom buttons end \(w.maxY - maxY) pt above the bottom (window \(w))")
        // content width: from the header's back button to the right edge of the Jelmiko picker (sideways the bar sits under the left column only)
        let pickerF = el(app, picker).frame
        let share = (max(maxX, pickerF.maxX) - min(minX, backF.minX)) / w.width
        XCTAssertGreaterThanOrEqual(share, landscape ? 0.80 : 0.85, "content spans only \(share) of the window width")
        XCTAssertGreaterThanOrEqual(minX, 16 - 0.5, "left edge \(minX) is within 16 pt of the screen edge")
        XCTAssertLessThanOrEqual(pickerF.maxX, w.maxX - 16 + 0.5, "right edge \(pickerF.maxX) is within 16 pt of the screen edge")
        if bottom.count == 2 { XCTAssertEqual(el(app, bottom[0]).frame.height, el(app, bottom[1]).frame.height, accuracy: 1.5, "bottom buttons differ in height") }
        if landscape {          // two columns (all three lobbies)
            let scale = backF.width / 44          // (the back button is 44 pt in the design)
            XCTAssertLessThanOrEqual(scale, 1.8 + 0.03, "page scale \(scale) is over 1.8")
            let lh = app.staticTexts[heads.0].firstMatch.frame, rh = app.staticTexts[heads.1].firstMatch.frame
            XCTAssertEqual(lh.minY, rh.minY, accuracy: 2, "headings \(heads) are not level: \(lh.minY) vs \(rh.minY)")
            let statsF = el(app, stats).frame
            let leftBottom = app.descendants(matching: .any).matching(identifier: leftEnd).allElementsBoundByIndex.map { $0.frame.maxY }.max() ?? 0          // (the lowest of the left column's prize pills)
            XCTAssertGreaterThan(pickerF.minX, w.width * 0.4, "the picker is in the right column")
            XCTAssertLessThanOrEqual(statsF.maxY, minBarTop(app, bottom) + 0.5, "the columns reach into the button row")
            XCTAssertGreaterThanOrEqual(el(app, bottom[0]).frame.width + el(app, bottom.last!).frame.width, w.width * (bottom.count == 1 ? 0.6 : 0.8), "the button row does not span the page")
            let t = app.descendants(matching: .any).matching(NSPredicate(format: "identifier CONTAINS %@", tile)).firstMatch.frame
            let designW = t.width / scale
            let tileGrowth = (t.height / scale) / (min(0.74 * designW, 140) + 34)
            XCTAssertLessThanOrEqual(tileGrowth, 2.0 + 0.05, "Jelmiko tile is taller than 2x its design height: \(t)")
            // bottoms level within 4 pt; unless the tiles are at their 2x cap (right column short) or the left is a one-row carousel with fixed art (left column short): then report, never worse than that
            let rows = Set(cards.map { el(app, $0).frame.minY.rounded() }.filter { $0 > 0 })
            let leftCanAbsorb = cards.isEmpty || rows.count > 1
            if abs(statsF.maxY - leftBottom) > 4 {
                let capped = tileGrowth >= 1.95 && leftBottom > statsF.maxY
                XCTAssertTrue(capped || !leftCanAbsorb && leftBottom < statsF.maxY, "column bottoms differ: right \(statsF.maxY) vs left \(leftBottom), tile growth \(tileGrowth)")
            }
        }
        if let row {          // no card is cut through a word: each is whole in the row, or only its empty right padding (under 20 pt) or a sliver (under 14 pt) is under the soft fade
            let r = el(app, row).frame
            let frames = cards.map { el(app, $0).frame }
            for (i, c) in frames.enumerated() where c.width > 0 {
                let visible = min(c.maxX, r.maxX) - max(c.minX, r.minX)
                XCTAssertTrue(visible <= 0.5 || visible >= c.width - 20 || visible <= 14, "card \(cards[i]) is cut: \(visible) of \(c.width) pt show in row \(r)")
            }
            XCTAssertGreaterThanOrEqual(frames[0].minX, 0)
            if landscape { for (i, c) in frames.enumerated() where c.width > 0 { XCTAssertGreaterThanOrEqual(c.width / (backF.width / 44), 129.5, "card \(cards[i]) is under 130 design pt wide: \(c.width)") } }
        }
        app.terminate()
    }

    private static let courses = ["puddle", "ripple", "splash", "wave", "tsunami", "whirlpool"].map { "course-\($0)" }
    private static let courts = ["sandcastle", "shore", "reef", "tidal"].map { "volley-tier-\($0)" }
    private func race(_ landscape: Bool) throws { try check("track", ready: "track-screen", back: "track-back", picker: "track-picker", bottom: ["track-upgrade", "track-race"], stats: "track-runner", tile: "who-", cards: Self.courses, row: "course-picker", heads: ("Course", "Runner"), leftEnd: "track-prizes", landscape: landscape) }
    private func volley(_ landscape: Bool) throws { try check("volley", ready: "volley-lobby", back: "volley-back", picker: "volley-picker", bottom: ["volley-upgrade", "volley-play"], stats: "volley-team", tile: "who-", cards: Self.courts, row: "volley-courts", heads: ("Court", "Team"), leftEnd: "volley-prizes", landscape: landscape) }

    @MainActor func testRaceUpright() throws { try race(false) }
    @MainActor func testRaceSideways() throws { try race(true) }
    @MainActor func testShowUpright() throws { try check("show", ready: "studio-screen", back: "studio-back", picker: "studio-picker", bottom: ["studio-show"], stats: "studio-ready", tile: "who-", cards: [], row: nil, heads: ("Stage", "Contestant"), leftEnd: "studio-prizes", landscape: false) }
    @MainActor func testShowSideways() throws { try check("show", ready: "studio-screen", back: "studio-back", picker: "studio-picker", bottom: ["studio-show"], stats: "studio-ready", tile: "who-", cards: [], row: nil, heads: ("Stage", "Contestant"), leftEnd: "studio-prizes", landscape: true) }
    @MainActor func testVolleyUpright() throws { try volley(false) }
    @MainActor func testVolleySideways() throws { try volley(true) }
}
