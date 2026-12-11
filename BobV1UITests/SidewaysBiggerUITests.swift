//
//  SidewaysBiggerUITests.swift
//  Three screens that have a compact layout for an iPhone on its side (Jelly Show results, the café menu card, the "All 8 specials" sheet) grow with the window's height:
//  the smallest phone on its side (375 pt tall) keeps its sizes, a bigger phone (Pro Max, 440 pt) is larger and still whole inside the window.
//  Writes `<name>.txt` (window height and the frames) and a picture into $BIG_SHOTS when it is set. Run on the iPhone SE and on the iPhone Pro Max.
//

import XCTest

final class SidewaysBiggerUITests: XCTestCase {
    private let base = ["-SetRoster", "bob,pip,moss", "-MainMenu", "0", "-Intro", "0", "-SkipIntro", "1", "-Jelbies.started.v1", "YES", "-Jelbies.tutorial.state.v1", "done",
                        "-Jelbies.tutorial.hungry.v1", "YES", "-BlobDrops.v1", "1024", "-BlobNoWander", "1", "-ClockHour", "12", "-Mute", "1", "-TestAllSpeciesOff", "1", "-TestOpenCourseOff", "1",
                        "-NeedsHappy", "1", "-Jelbies.tip.race.v1", "YES", "-Jelbies.tip.show.v1", "YES", "-Jelbies.tip.town.v1", "YES", "-Jelbies.tip.spring.v1", "YES", "-Jelbies.tip.cafe.v1", "YES"]
    private var landscape = true

    private func launch(_ extra: [String], landscape: Bool, roster: Bool = true) -> XCUIApplication {
        self.landscape = landscape
        XCUIDevice.shared.orientation = landscape ? .landscapeLeft : .portrait
        let app = XCUIApplication()
        app.launchArguments += (roster ? base : []) + extra + ["-ForceOrientation", landscape ? "left" : "portrait"]
        app.launch()
        let skip = app.buttons["Skip"]
        if skip.waitForExistence(timeout: 8) { skip.tap() }
        return app
    }
    private func el(_ app: XCUIApplication, _ id: String) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }
    private func shot(_ name: String) {
        if let dir = ProcessInfo.processInfo.environment["BIG_SHOTS"], !dir.isEmpty { try? XCUIScreen.main.screenshot().image.pngData()?.write(to: URL(fileURLWithPath: "\(dir)/\(name).png")) }
    }
    private func log(_ name: String, _ app: XCUIApplication, _ ids: [String]) -> [String: CGRect] {
        var out: [String: CGRect] = [:]
        var text = "window \(app.windows.firstMatch.frame)\n"
        for id in ids { let f = el(app, id).frame; out[id] = f; text += "\(id) \(f)\n" }
        if let dir = ProcessInfo.processInfo.environment["BIG_SHOTS"], !dir.isEmpty { try? text.write(toFile: "\(dir)/\(name).txt", atomically: true, encoding: .utf8) }
        return out
    }
    /// 1 = the smallest phone on its side (375 pt), the Pro Max is 440 pt.
    private func sizeClass(_ app: XCUIApplication) -> (small: Bool, big: Bool) {
        let h = app.windows.firstMatch.frame.height
        return (h <= 376, h >= 420)
    }

    @MainActor func testShowResultsSideways() {
        for place in [false, true] {
            let name = place ? "results_win" : "results"
            let app = launch(["-ShowStart", "1", "-ShowAuto", "1", "-ShowDoneHold", "60"] + (place ? ["-ShowForcePlace", "1"] : []), landscape: true)
            XCTAssertTrue(el(app, "results-screen").waitForExistence(timeout: 240), "results never came")
            XCTAssertTrue(el(app, "results-done").waitForExistence(timeout: 30))
            sleep(3); shot(name)
            let f = log(name, app, ["results-place", "results-podium", "results-scores", "results-drops", "results-cup", "results-tip", "results-again", "results-done"])
            let w = app.windows.firstMatch.frame, c = sizeClass(app)
            for (id, r) in f { XCTAssertGreaterThanOrEqual(r.minX, w.minX, id); XCTAssertLessThanOrEqual(r.maxX, w.maxX + 0.5, id); XCTAssertLessThanOrEqual(r.maxY, w.maxY + 0.5, id); XCTAssertGreaterThanOrEqual(r.minY, w.minY, id) }
            XCTAssertLessThan(f["results-tip"]!.maxY, f["results-again"]!.minY, "tip runs into the buttons")
            XCTAssertLessThan(f["results-drops"]!.maxY, f["results-tip"]!.minY, "cards run into the tip")
            if c.small { XCTAssertEqual(f["results-done"]!.height, 56, accuracy: 0.6, "the smallest phone's Done button changed") }
            if c.big { XCTAssertGreaterThan(f["results-done"]!.height, 62, "the Pro Max button did not grow"); XCTAssertGreaterThan(f["results-drops"]!.height, 56) }
            app.terminate()
        }
    }

    @MainActor func testShowResultsUpright() {
        let app = launch(["-ShowStart", "1", "-ShowAuto", "1", "-ShowDoneHold", "60"], landscape: false)
        XCTAssertTrue(el(app, "results-done").waitForExistence(timeout: 240))
        sleep(3); shot("results_p")
        _ = log("results_p", app, ["results-place", "results-podium", "results-scores", "results-drops", "results-cup", "results-tip", "results-again", "results-done"])
        app.terminate()
    }

    @MainActor func testBundleSheetSideways() {
        for landscape in [true, false] {
            let app = launch(["-NewGame", "lavender", "-NewGameCoins", "10000", "-PickerMode", "more", "-PickerPage", "20", "-Jelbies.tip.spring.v1", "YES", "-Jelbies.tip.town.v1", "YES"], landscape: landscape, roster: false)
            let tag = el(app, "spring-tag-bundle")
            XCTAssertTrue(tag.waitForExistence(timeout: 60), "bundle tag missing")
            tag.tap()
            XCTAssertTrue(el(app, "spring-bundle-sheet").waitForExistence(timeout: 30))          // (the sheet carries one identifier for everything inside it)
            sleep(2); shot(landscape ? "bundle_l" : "bundle_p")
            let f = log(landscape ? "bundle_l" : "bundle_p", app, ["spring-bundle-sheet"])
            if landscape {
                let w = app.windows.firstMatch.frame
                for (id, r) in f { XCTAssertLessThanOrEqual(r.maxY, w.maxY + 0.5, id); XCTAssertLessThanOrEqual(r.maxX, w.maxX + 0.5, id) }
                let name = app.staticTexts["Sugar Cloud"].firstMatch.frame, title = app.staticTexts["All 8 specials"].firstMatch.frame, c = sizeClass(app)
                try? "Sugar Cloud \(name)\nTitle \(title)\n".write(toFile: (ProcessInfo.processInfo.environment["BIG_SHOTS"] ?? "/tmp") + "/bundle_name.txt", atomically: true, encoding: .utf8)
                XCTAssertLessThanOrEqual(name.maxX, w.maxX - 8, "the last name is cut by the edge")
                if c.small { XCTAssertEqual(title.height, 31, accuracy: 3, "the smallest phone's title changed") }
                if c.big { XCTAssertGreaterThan(title.height, 33) }
            }
            app.terminate()
        }
    }
}
