//
//  PadLobbyFillUITests.swift
//  iPad lobbies (Jelly Race, Jelly Show, Volleyball) fill the window: the page is laid out in a smaller design window and drawn bigger by the largest scale at which it fits without
//  scrolling (LobbyKit.swift LobbyScreen / ShowUI.swift padLandscape, PadFit.swift PadPageFill). Pinned from element frames, on the iPad the test runs on, upright and sideways:
//  the bottom buttons are whole on screen without scrolling and sit near the bottom, the header is at the top, the content spans the window, no course / court card is cut through a word,
//  and sideways (all three lobbies: two columns) the two column bottoms are level (4 pt), the band above the columns equals the band below them (3 pt, each at most 7 % of the window height),
//  the page scale reaches the planned one, the cards are whole and at least 130 pt (grid) or at least 150 pt with 56 pt of the next card showing (carousel), and the Jelmiko picker's tiles have grown.
//  On an iPhone the test is skipped (the phone lobbies are unchanged).
//

import XCTest

final class PadLobbyFillUITests: XCTestCase {
    private func launch(_ lobby: String, landscape: Bool, roster: String) -> XCUIApplication {
        XCUIDevice.shared.orientation = landscape ? .landscapeLeft : .portrait
        let app = XCUIApplication()
        app.launchArguments += ["-SetRoster", roster, "-MainMenu", "0", "-Intro", "0", "-SkipIntro", "1", "-BlobDrops.v1", "1024", "-LobbyAuto", lobby, "-BlobNoWander", "1",
                                "-volley.partner", "99", "-ForceOrientation", landscape ? "left" : "portrait", "-Mute", "1", "-LobbySeed", "reset dress"]
        app.launchArguments += ["race", "volley", "town"].flatMap { ["-Jelbies.tip.\($0).v1", "YES"] } + ["-Jelbies.tip.show.v2", "YES"]
        app.launch()
        return app
    }
    private func el(_ app: XCUIApplication, _ id: String) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }
    private func minBarTop(_ app: XCUIApplication, _ ids: [String]) -> CGFloat { ids.map { el(app, $0).frame.minY }.min() ?? 0 }

    /// back = the header's back button, bottom = the buttons of the bottom bar (left to right), `ready` = the id that says the page is up, `stats` = the stats card of the right column,
    /// `tile` = the second Jelmiko tile, `cards` = the place picker's cards, `row` = their row (nil for the Jelly Show).
    /// The page scale the plan reached (design points); a run must be within 0.01 of it or better. Keyed by lobby, window width (1376 = the 13-inch, else the mini) and whether the roster is one Jelmiko.
    private static func plannedScale(_ lobby: String, windowWidth: CGFloat, one: Bool) -> CGFloat {
        let big = windowWidth > 1300
        switch lobby {
        case "track": return big ? 1.570 : 1.523
        case "volley": return big ? 1.363 : (one ? 1.141 : 1.195)
        default: return big ? 1.740 : 1.20
        }
    }

    private func check(_ lobby: String, ready: String, back: String, picker: String, bottom: [String], stats: String, tile: String, cards: [String], row: String?, heads: (String, String), leftCol: String, cardGroup: String? = nil, landscape: Bool, one: Bool = false) throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad, "iPad only")
        let app = launch(lobby, landscape: landscape, roster: one ? "bob" : "bob,pip,moss")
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
            let planned = Self.plannedScale(lobby, windowWidth: w.width, one: one)
            XCTAssertGreaterThanOrEqual(scale, planned - 0.01, "page scale \(scale) is under the planned \(planned) - 0.01")
            let lh = app.staticTexts[heads.0].firstMatch.frame, rh = app.staticTexts[heads.1].firstMatch.frame
            XCTAssertEqual(lh.minY, rh.minY, accuracy: 2, "headings \(heads) are not level: \(lh.minY) vs \(rh.minY)")
            let statsF = el(app, stats).frame, leftF = el(app, leftCol).frame          // (the left column's own container, never its blurb or pills)
            XCTAssertGreaterThan(pickerF.minX, w.width * 0.4, "the picker is in the right column")
            XCTAssertLessThanOrEqual(statsF.maxY, minBarTop(app, bottom) + 0.5, "the columns reach into the button row")
            XCTAssertGreaterThanOrEqual(el(app, bottom[0]).frame.width + el(app, bottom.last!).frame.width, w.width * (bottom.count == 1 ? 0.6 : 0.8), "the button row does not span the page")
            XCTAssertGreaterThanOrEqual(leftF.width / scale, 340 - 1, "left column under 340 pt: \(leftF)")
            XCTAssertGreaterThanOrEqual(statsF.width / scale, 340 - 15, "right column under 340 - 15 pt (the carousel column may take up to 14.2 pt): \(statsF)")
            let t = app.descendants(matching: .any).matching(NSPredicate(format: "identifier CONTAINS %@", tile)).firstMatch.frame
            let designW = t.width / scale
            let tileGrowth = (t.height / scale) / (min(0.74 * designW, 140) + 34)
            XCTAssertLessThanOrEqual(tileGrowth, 2.0 + 0.05, "Jelmiko tile is taller than 2x its design height: \(t)")
            // the two column bottoms are level, strict (no exception)
            XCTAssertEqual(leftF.maxY, statsF.maxY, accuracy: 4, "column bottoms differ: left \(leftF.maxY) vs right \(statsF.maxY), tile growth \(tileGrowth)")
            // the buttons sit on the column grid: Upgrade spans the left column, the main button the right one, the gap between them is the gap between the columns
            if bottom.count == 2 {
                let up = el(app, bottom[0]).frame, main = el(app, bottom[1]).frame
                print(String(format: "EDGES left %.1f..%.1f upgrade %.1f..%.1f right %.1f..%.1f main %.1f..%.1f", leftF.minX, leftF.maxX, up.minX, up.maxX, statsF.minX, statsF.maxX, main.minX, main.maxX))
                XCTAssertEqual(up.minX, leftF.minX, accuracy: 1, "Upgrade starts \(up.minX) vs column \(leftF.minX)"); XCTAssertEqual(up.maxX, leftF.maxX, accuracy: 1, "Upgrade ends \(up.maxX) vs column \(leftF.maxX)")
                XCTAssertEqual(main.minX, statsF.minX, accuracy: 1, "main button starts \(main.minX) vs column \(statsF.minX)"); XCTAssertEqual(main.maxX, statsF.maxX, accuracy: 1, "main button ends \(main.maxX) vs column \(statsF.maxX)")
                XCTAssertEqual(main.minX - up.maxX, statsF.minX - leftF.maxX, accuracy: 1, "button gap \(main.minX - up.maxX) vs column gap \(statsF.minX - leftF.maxX)")
            }
            // the band above the columns (back button -> column top) equals the band below (column bottom -> button row), each at most 7 % of the window height
            let above = leftF.minY - backF.maxY, below = minBarTop(app, bottom) - max(leftF.maxY, statsF.maxY)
            XCTAssertEqual(above, below, accuracy: 3, "band above \(above) vs below \(below)")
            XCTAssertLessThanOrEqual(above, 0.07 * w.height, "band above \(above) is over 7 % of the window"); XCTAssertLessThanOrEqual(below, 0.07 * w.height, "band below \(below) is over 7 % of the window")
            // (the court cards all carry their row's id `volley-courts`: SwiftUI puts the carousel's identifier over the cards' own; the course cards keep theirs)
            let frames = cardGroup.map { g in app.descendants(matching: .any).matching(identifier: g).allElementsBoundByIndex.filter { !$0.label.isEmpty }.map { $0.frame }.filter { $0.width > 100 && $0.height > 100 } } ?? cards.map { el(app, $0).frame }
            let names = cardGroup == nil ? cards : frames.indices.map { "\(cardGroup!)[\($0)]" }
            let rows = Set(frames.map { $0.minY.rounded() }.filter { $0 > 0 })
            if !frames.isEmpty {
                if rows.count > 1 {          // the grid: every card at least 130 pt, the grid's right edge within 24.5 design pt of the column's, the cards on the column's leading edge
                    for (i, c) in frames.enumerated() where c.width > 0 { XCTAssertGreaterThanOrEqual(c.width / scale, 129.5, "card \(names[i]) is under 130 design pt wide: \(c.width)") }
                    let right = frames.map { $0.maxX }.max() ?? 0
                    XCTAssertLessThanOrEqual(right, leftF.maxX + 1, "grid runs past its column")
                    print(String(format: "GRIDEDGE right %.1f column right %.1f", right, leftF.maxX)); XCTAssertGreaterThanOrEqual(right, leftF.maxX - 1, "grid ends \(leftF.maxX - right) pt short of its column's right edge: \(right) vs \(leftF.maxX)")
                    XCTAssertEqual(frames.map { $0.minX }.min() ?? 0, leftF.minX, accuracy: 1, "cards do not start at the column's leading edge")
                } else {          // the carousel: cards at least 150 pt, the art in its phone shape, and 56 pt of the next card showing when they do not all fit
                    for (i, c) in frames.enumerated() where c.width > 0 {
                        XCTAssertGreaterThanOrEqual(c.width / scale, 149.5, "card \(names[i]) is under 150 design pt wide: \(c.width)")
                        let art = c.height / scale - 60.5, want = (c.width / scale - 16) * 94 / 134
                        XCTAssertEqual(art, want, accuracy: 0.01 * want + 0.5, "card \(names[i]) art is not 134:94: art \(art) vs \(want)")
                    }
                    let cut = frames.filter { $0.width > 0 && $0.minX < leftF.maxX - 0.5 && $0.maxX > leftF.maxX + 0.5 }
                    if let c = cut.first { print("PEEKPT \(leftF.maxX - c.minX)"); XCTAssertGreaterThanOrEqual(leftF.maxX - c.minX, 56, "only \(leftF.maxX - c.minX) pt of the next card shows") }
                }
            }
        }
        if let row, !landscape {          // (upright) no card is cut through a word: each is whole in the row, or only its empty right padding (under 20 pt) or a deliberate peek (at least 48 pt) is under the soft fade
            let r = el(app, row).frame
            let frames = cards.map { el(app, $0).frame }
            for (i, c) in frames.enumerated() where c.width > 0 {
                let visible = min(c.maxX, r.maxX) - max(c.minX, r.minX)
                XCTAssertTrue(visible <= 0.5 || visible >= c.width - 20 || visible >= 48, "card \(cards[i]) is cut: \(visible) of \(c.width) pt show in row \(r)")
            }
            XCTAssertGreaterThanOrEqual(frames[0].minX, 0)
        }
        app.terminate()
    }

    private static let courses = ["puddle", "ripple", "splash", "wave", "tsunami", "whirlpool"].map { "course-\($0)" }
    private static let courts = ["sandcastle", "shore", "reef", "tidal"].map { "volley-tier-\($0)" }
    private func race(_ landscape: Bool, one: Bool = false) throws { try check("track", ready: "track-screen", back: "track-back", picker: "track-picker", bottom: ["track-upgrade", "track-race"], stats: "track-runner", tile: "who-", cards: Self.courses, row: "course-picker", heads: ("Course", "Runner"), leftCol: "course-picker", landscape: landscape, one: one) }
    private func volley(_ landscape: Bool, one: Bool = false) throws { try check("volley", ready: "volley-lobby", back: "volley-back", picker: "volley-picker", bottom: ["volley-upgrade", "volley-play"], stats: "volley-team", tile: "who-", cards: Self.courts, row: "volley-courts", heads: ("Court", "Team"), leftCol: "volley-court-column", cardGroup: "volley-courts", landscape: landscape, one: one) }
    private func show(_ landscape: Bool, one: Bool = false) throws { try check("show", ready: "studio-screen", back: "studio-back", picker: "studio-picker", bottom: ["studio-show"], stats: "studio-ready", tile: "who-", cards: [], row: nil, heads: ("Stage", "Contestant"), leftCol: "studio-stage-column", landscape: landscape, one: one) }

    @MainActor func testRaceUpright() throws { try race(false) }
    @MainActor func testRaceSideways() throws { try race(true) }
    @MainActor func testRaceSidewaysOneJelmiko() throws { try race(true, one: true) }
    @MainActor func testShowUpright() throws { try show(false) }
    @MainActor func testShowSideways() throws { try show(true) }
    @MainActor func testShowSidewaysOneJelmiko() throws { try show(true, one: true) }
    @MainActor func testVolleyUpright() throws { try volley(false) }
    @MainActor func testVolleySideways() throws { try volley(true) }
    @MainActor func testVolleySidewaysOneJelmiko() throws { try volley(true, one: true) }
}
