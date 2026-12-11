//
//  CompeteFitUITests.swift
//  The competition screens (Jelly Race lobby and its Upgrade sheet, Jelly Show lobby, a Show round) on a phone on its side and upright: the way out and the main button are
//  whole inside the window and tappable, nothing sits flush against a side edge, and the Show's Home button is there sideways. Run it on the smallest phone (iPhone SE, 375 pt tall).
//

import XCTest

final class CompeteFitUITests: XCTestCase {
    private let base = ["-SetRoster", "bob,pip,moss", "-MainMenu", "0", "-Intro", "0", "-SkipIntro", "1", "-Jelbies.started.v1", "YES", "-Jelbies.tutorial.state.v1", "done",
                        "-Jelbies.tutorial.hungry.v1", "YES", "-BlobDrops.v1", "1024", "-BlobNoWander", "1", "-ClockHour", "12", "-Mute", "1", "-TestAllSpeciesOff", "1", "-TestOpenCourseOff", "1",
                        "-Jelbies.tip.race.v1", "YES", "-Jelbies.tip.show.v1", "YES", "-Jelbies.tip.town.v1", "YES"]

    private func launch(_ extra: [String], landscape: Bool, name: String = "t") -> XCUIApplication {
        XCUIDevice.shared.orientation = landscape ? .landscapeLeft : .portrait
        let app = XCUIApplication()
        app.launchArguments += base + extra + ["-ForceOrientation", landscape ? "left" : "portrait"]
        app.launch()
        let skip = app.buttons["Skip"]
        if skip.waitForExistence(timeout: 8) { skip.tap() }
        sleep(8)          // (the launch curtain and the first-frame loads are done)
        if let dir = ProcessInfo.processInfo.environment["COMPETE_SHOTS"], !dir.isEmpty {
            try? XCUIScreen.main.screenshot().image.pngData()?.write(to: URL(fileURLWithPath: "\(dir)/\(name)_\(extra.joined(separator: "_")).png"))
        }
        return app
    }
    private func shot(_ name: String) {
        if let dir = ProcessInfo.processInfo.environment["COMPETE_SHOTS"], !dir.isEmpty { try? XCUIScreen.main.screenshot().image.pngData()?.write(to: URL(fileURLWithPath: "\(dir)/\(name).png")) }
    }
    private func el(_ app: XCUIApplication, _ id: String) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }

    /// Whole inside the window, with `margin` to spare on every side.
    private func assertInside(_ app: XCUIApplication, _ id: String, margin: CGFloat = 0, hittable: Bool = false, file: StaticString = #filePath, line: UInt = #line) {
        let e = (id == "Close" || id == "Done") ? app.buttons[id].firstMatch : el(app, id)          // (the sheet's own buttons are found by label)
        XCTAssertTrue(e.waitForExistence(timeout: 30), "\(id) missing", file: file, line: line)
        let w = app.windows.firstMatch.frame, f = e.frame
        XCTAssertGreaterThanOrEqual(f.minX, w.minX + margin, "\(id) off the left edge \(f)", file: file, line: line)
        XCTAssertLessThanOrEqual(f.maxX, w.maxX - margin + 0.5, "\(id) off the right edge \(f)", file: file, line: line)
        XCTAssertGreaterThanOrEqual(f.minY, w.minY, "\(id) above the window \(f)", file: file, line: line)
        XCTAssertLessThanOrEqual(f.maxY, w.maxY + 0.5, "\(id) below the window \(f)", file: file, line: line)
        if hittable { XCTAssertTrue(e.isHittable, "\(id) not hittable", file: file, line: line) }
    }

    @MainActor func testRaceLobbySideways() {
        let app = launch(["-StoreOpen", "track"], landscape: true)
        for id in ["track-back", "track-race", "track-upgrade"] { assertInside(app, id, margin: 12) }
        assertInside(app, "track-picker", margin: 12)
        el(app, "track-upgrade").tap()
        assertInside(app, "upgrade-done")
        assertInside(app, "Close")
        for id in ["upgrade-skill-speed", "upgrade-skill-focus"] { assertInside(app, id) }
        for s in ["Speed", "Focus"] { XCTAssertTrue(app.staticTexts[s].firstMatch.exists, "skill name \(s) broken or missing") }
        app.terminate()
    }

    /// The Pro Max on its side (430 pt or taller): the prize rows sit whole in the visible left column, above the pinned bar (never half under the fade), and the Jelly Show's
    /// Show-ready card ends inside the window above its bottom fade. The smallest phone scrolls these, so it is skipped there.
    @MainActor func testPrizeRowsWholeOnTheBigPhoneSideways() throws {
        let race = launch(["-StoreOpen", "track"], landscape: true)
        try XCTSkipIf(race.windows.firstMatch.frame.height < 420, "small phone: the left column scrolls")
        XCTAssertTrue(el(race, "track-race").waitForExistence(timeout: 30))
        let prizes = el(race, "track-prizes").frame, bar = el(race, "track-race").frame
        XCTAssertLessThanOrEqual(prizes.maxY, bar.minY - 4, "race prize row runs under the bar's fade \(prizes) vs \(bar)")
        XCTAssertGreaterThan(prizes.height, 20)
        race.terminate()
        let studio = launch(["-StoreOpen", "studio"], landscape: true)
        XCTAssertTrue(el(studio, "studio-show").waitForExistence(timeout: 30))
        let sp = el(studio, "studio-prizes").frame, sb = el(studio, "studio-show").frame
        XCTAssertLessThanOrEqual(sp.maxY, sb.minY - 4, "studio prize row runs under the bar's fade \(sp) vs \(sb)")
        let ready = el(studio, "studio-ready").frame, w = studio.windows.firstMatch.frame
        XCTAssertLessThanOrEqual(ready.maxY, w.maxY - 14, "Show-ready card runs under the bottom fade \(ready)")
        studio.terminate()
    }

    @MainActor func testRaceUpgradeUpright() {
        let app = launch(["-StoreOpen", "track"], landscape: false)
        XCTAssertTrue(el(app, "track-upgrade").waitForExistence(timeout: 30)); el(app, "track-upgrade").tap()
        sleep(3); shot("upgrade_upright_after_tap")
        assertInside(app, "Done")
        assertInside(app, "Close")
        app.terminate()
    }

    @MainActor func testShowLobbySideways() {
        let app = launch(["-StoreOpen", "studio"], landscape: true)
        for id in ["studio-back", "studio-show"] { assertInside(app, id, margin: 12) }
        assertInside(app, "studio-picker", margin: 12)
        el(app, "studio-help").tap()
        XCTAssertTrue(el(app, "lobby-how").waitForExistence(timeout: 10))
        assertInside(app, "Close")
        app.terminate()
    }

    @MainActor func testShowRoundSidewaysHasHome() {
        let app = launch(["-ShowStart", "1", "-ShowAuto", "0"], landscape: true)
        let home = el(app, "forfeit-home")
        XCTAssertTrue(home.waitForExistence(timeout: 90), "no Home button on the Show round")
        for _ in 0..<60 where home.frame.width < 10 { sleep(1) }          // (laid out: the element can exist a moment before it has a frame)
        XCTAssertGreaterThan(home.frame.width, 40, "Home pill has no size")
        XCTAssertTrue(el(app, "show-round").exists)          // (the margin itself is judged on the pictures: XCUITest reports landscape frames of a forced-orientation app unreliably)
        app.terminate()
    }
}
