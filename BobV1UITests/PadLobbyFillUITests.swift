//
//  PadLobbyFillUITests.swift
//  iPad lobbies (Jelly Race, Jelly Show, Volleyball) fill the window: the page is laid out in a smaller design window and drawn bigger by the largest scale at which it fits without
//  scrolling (LobbyKit.swift LobbyScreen / ShowUI.swift padLandscape, PadFit.swift PadPageFill). Pinned from element frames, on the iPad the test runs on, upright and sideways:
//  the bottom buttons are whole on screen without scrolling and sit near the bottom, the header is at the top, the content spans the window, and the six race courses are whole
//  (or the row scrolls to the column edge). On an iPhone the test is skipped (the phone lobbies are unchanged).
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

    /// back = the header's back button, bottom = the buttons of the bottom bar (left to right), `ready` = the id that says the page is up.
    private func check(_ lobby: String, ready: String, back: String, picker: String, bottom: [String], landscape: Bool) throws {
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
            XCTAssertLessThanOrEqual(b.frame.maxY, w.maxY, "\(id) off the bottom")
            minX = min(minX, b.frame.minX); maxX = max(maxX, b.frame.maxX); maxY = max(maxY, b.frame.maxY)
        }
        XCTAssertLessThanOrEqual(w.maxY - maxY, 0.15 * short, "the bottom buttons end \(w.maxY - maxY) pt above the bottom (window \(w))")
        // content width: from the header's back button to the right edge of the Jelmiko picker (sideways on a smaller iPad the bar sits under the left column only)
        let pickerF = el(app, picker).frame
        let share = (max(maxX, pickerF.maxX) - min(minX, backF.minX)) / w.width
        XCTAssertGreaterThanOrEqual(share, landscape ? 0.80 : 0.85, "content spans only \(share) of the window width")
        XCTAssertGreaterThanOrEqual(minX, 16 - 0.5, "left edge \(minX) is within 16 pt of the screen edge")
        XCTAssertLessThanOrEqual(maxX, w.maxX - 16 + 0.5, "right edge \(maxX) is within 16 pt of the screen edge")
        if bottom.count == 2 {          // equal-height buttons in the row
            XCTAssertEqual(el(app, bottom[0]).frame.height, el(app, bottom[1]).frame.height, accuracy: 1.5, "bottom buttons differ in height")
        }
        if lobby == "track" {
            let ids = ["puddle", "ripple", "splash", "wave", "tsunami", "whirlpool"].map { "course-\($0)" }
            let cards = ids.map { el(app, $0).frame }
            let picker = el(app, "course-picker").frame
            let allWhole = cards.allSatisfy { $0.minX >= w.minX && $0.maxX <= w.maxX && $0.width > 0 }
            // all six whole, or the row scrolls to the column edge (under the soft fade) instead of stopping at an inner margin
            let atWindowEdge = picker.maxX >= w.maxX - backF.minX - 2
            let atColumnEdge = landscape && picker.maxX <= pickerF.minX - 8 && picker.width >= 0.4 * w.width          // (two columns: the row runs to the edge of its own column)
            XCTAssertTrue(allWhole || atWindowEdge || atColumnEdge, "course row ends at an inner margin: picker \(picker), cards \(cards)")
            XCTAssertGreaterThanOrEqual(cards[0].minX, 0)
        }
        app.terminate()
    }

    @MainActor func testRaceUpright() throws { try check("track", ready: "track-screen", back: "track-back", picker: "track-picker", bottom: ["track-upgrade", "track-race"], landscape: false) }
    @MainActor func testRaceSideways() throws { try check("track", ready: "track-screen", back: "track-back", picker: "track-picker", bottom: ["track-upgrade", "track-race"], landscape: true) }
    @MainActor func testShowUpright() throws { try check("show", ready: "studio-screen", back: "studio-back", picker: "studio-picker", bottom: ["studio-show"], landscape: false) }
    @MainActor func testShowSideways() throws { try check("show", ready: "studio-screen", back: "studio-back", picker: "studio-picker", bottom: ["studio-show"], landscape: true) }
    @MainActor func testVolleyUpright() throws { try check("volley", ready: "volley-lobby", back: "volley-back", picker: "volley-picker", bottom: ["volley-upgrade", "volley-play"], landscape: false) }
    @MainActor func testVolleySideways() throws { try check("volley", ready: "volley-lobby", back: "volley-back", picker: "volley-picker", bottom: ["volley-upgrade", "volley-play"], landscape: true) }
}
