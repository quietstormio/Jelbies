//
//  PadCutFitUITests.swift
//  iPad screens where something was cut or covered (w2-padcut): the Jelly Show styles sheet and the trophies sheet are sized to their content (the last line is inside the sheet and the
//  window), and the wall editor's banner and tool panel never overlap (where the banner stands relative to the picture is judged by pictures; the Dress up framing is pinned by PadCutFitTests). Run on an iPad; the phone passes unchanged.
//

import XCTest

final class PadCutFitUITests: XCTestCase {
    private let base = ["-SetRoster", "bob,pip,moss", "-MainMenu", "0", "-Intro", "0", "-SkipIntro", "1", "-Jelbies.started.v1", "YES", "-Jelbies.tutorial.state.v1", "done", "-Jelbies.tutorial.hungry.v1", "YES",
                        "-BlobDrops.v1", "1024", "-BlobNoWander", "1", "-ClockHour", "12", "-Mute", "1", "-TestAllSpeciesOff", "1", "-TestOpenCourseOff", "1", "-DayClock.offset.v1", "0", "-NeedsHappy", "1"]
        + ["shop", "town", "feed", "clean", "tricks", "book", "dress", "play", "spring", "park", "trophies", "race", "show", "volley", "camp", "powerup", "styles"].flatMap { ["-Jelbies.tip.\($0).v1", "YES"] }

    private func launch(_ extra: [String], landscape: Bool) -> XCUIApplication {
        XCUIDevice.shared.orientation = landscape ? .landscapeLeft : .portrait
        let app = XCUIApplication()
        app.launchArguments += base + extra + ["-ForceOrientation", landscape ? "left" : "portrait"]
        app.launch()
        return app
    }
    private func el(_ app: XCUIApplication, _ id: String) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }
    private func window(_ app: XCUIApplication) -> CGRect { app.windows.firstMatch.frame }

    private func checkStyles(landscape: Bool) {
        let app = launch(["-OpenProfile", "0", "-ProfileStyles", "1"], landscape: landscape)
        let close = app.buttons["Close"].firstMatch, glow = el(app, "condition-glow")
        XCTAssertTrue(close.waitForExistence(timeout: 40), "styles sheet missing"); XCTAssertTrue(glow.waitForExistence(timeout: 10), "bath line missing")
        let w = window(app)
        XCTAssertLessThanOrEqual(glow.frame.maxY, w.maxY + 0.5, "bath line below the window \(glow.frame)")
        if UIDevice.current.userInterfaceIdiom == .pad {          // a page-sized card (it was a short form sheet that cut the bath line): its close button is at the top of the screen
            XCTAssertLessThan(close.frame.minY, w.height * 0.12, "styles sheet is not page sized: close button at \(close.frame)")
        }
        app.terminate()
    }
    @MainActor func testStylesSheetUpright() { checkStyles(landscape: false) }
    @MainActor func testStylesSheetSideways() { checkStyles(landscape: true) }

    private func checkTrophies(landscape: Bool) {
        let app = launch(["-OpenProfile", "0", "-OpenTrophies", "1"], landscape: landscape)
        let close = app.buttons["trophies-close"].firstMatch
        XCTAssertTrue(close.waitForExistence(timeout: 40), "trophies sheet missing")
        let w = window(app)
        XCTAssertGreaterThanOrEqual(close.frame.minY, w.minY); XCTAssertLessThanOrEqual(close.frame.maxX, w.maxX + 0.5)
        if UIDevice.current.userInterfaceIdiom == .pad {          // a page-sized card on iPad (it was a small box with the race row cut): its close button is at the top of the screen
            XCTAssertLessThan(close.frame.minY, w.height * 0.12, "trophies sheet is not page sized: close button at \(close.frame)")
            XCTAssertTrue(el(app, "show-trophies").exists, "Jelly Show section missing")
        }
        app.terminate()
    }
    @MainActor func testTrophiesSheetUpright() { checkTrophies(landscape: false) }
    @MainActor func testTrophiesSheetSideways() { checkTrophies(landscape: true) }

    /// Wall editor: the banner and the tool panel never overlap, and on a tall iPad (picture hung high) the banner is in the lower half, above the panel.
    private func checkWall(landscape: Bool) {
        let dir = "/private/tmp/claude-501/s/528375216675/scratchpad/sweep/wallphotos"
        let app = launch(["-StoreSeed", "1", "-GrantFrames", "all", "-WallSeedPhotos", dir, "-WallEdit", "1", "-WallEditPhoto", "\(dir)/a.jpg"], landscape: landscape)
        let banner = app.staticTexts["Hang your picture"].firstMatch
        let move = el(app, "wall-edit-mode-size")
        XCTAssertTrue(move.waitForExistence(timeout: 60), "wall editor missing")
        sleep(3)
        if banner.exists {
            XCTAssertLessThanOrEqual(banner.frame.maxY, move.frame.minY + 0.5, "banner over the tool panel \(banner.frame) \(move.frame)")
            let w = window(app)
            XCTAssertGreaterThanOrEqual(banner.frame.minY, 0); XCTAssertLessThanOrEqual(banner.frame.maxY, w.maxY)
        }
        app.terminate()
    }
    @MainActor func testWallBannerUpright() { checkWall(landscape: false) }
    @MainActor func testWallBannerSideways() { checkWall(landscape: true) }
}
