//
//  CafeBiggerUITests.swift
//  The café menu card on an iPhone on its side grows with the window's height:
//  the smallest phone on its side (375 pt tall) keeps its sizes, a bigger phone (Pro Max, 440 pt) is larger and still whole inside the window.
//  Writes `<name>.txt` (window height and the frames) and a picture into $BIG_SHOTS when it is set. Run on the iPhone SE and on the iPhone Pro Max.
//

import XCTest

final class CafeBiggerUITests: XCTestCase {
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

    @MainActor func testCafeMenuCardSideways() {
        for landscape in [true, false] {
            let app = launch(["-CafeAuto", "menu"], landscape: landscape)
            XCTAssertTrue(el(app, "cafe-order").waitForExistence(timeout: 90), "menu never came")
            sleep(3); shot(landscape ? "cafe_l" : "cafe_p")
            let ids = ["cafe-menu", "cafe-who-0", "cafe-who-2", "cafe-treat-swirl", "cafe-treat-juice", "cafe-total", "cafe-order", "cafe-table", "cafe-stamps"]
            let f = log(landscape ? "cafe_l" : "cafe_p", app, ids)
            if landscape {
                let w = app.windows.firstMatch.frame, c = sizeClass(app)
                for (id, r) in f { XCTAssertGreaterThanOrEqual(r.minX, w.minX, id); XCTAssertLessThanOrEqual(r.maxX, w.maxX + 0.5, id); XCTAssertLessThanOrEqual(r.maxY, w.maxY - 4, id) }
                XCTAssertLessThan(f["cafe-menu"]!.maxY, w.maxY - 12, "the card needs a margin under it")
                if c.small { XCTAssertEqual(f["cafe-order"]!.height, 44, accuracy: 0.6, "the smallest phone's Order button changed"); XCTAssertEqual(f["cafe-menu"]!.width, min(w.width - 24, 760), accuracy: 1) }
                if c.big { XCTAssertGreaterThan(f["cafe-order"]!.height, 48); XCTAssertGreaterThan(f["cafe-treat-juice"]!.height, 56); XCTAssertGreaterThan(f["cafe-menu"]!.width, 770) }
            }
            app.terminate()
        }
    }

    /// One real order sideways: a food and a drink and a third, then Order; the coins come off and they are served.
    @MainActor func testCafeOrderSideways() {
        let app = launch(["-CafeAuto", "menu", "-CafeHunger", "hungry,hungry,hungry"], landscape: true)
        XCTAssertTrue(el(app, "cafe-order").waitForExistence(timeout: 90))
        sleep(2); shot("cafe_order_before")
        el(app, "cafe-who-0").tap(); el(app, "cafe-treat-swirl").tap()          // Bob: food (then the active row moves on)
        el(app, "cafe-treat-juice").tap()          // Pip: drink
        el(app, "cafe-treat-pancakes").tap()          // Moss: food
        sleep(1); shot("cafe_order_picked")
        _ = log("cafe_order_picked", app, ["cafe-menu", "cafe-total", "cafe-order"])
        XCTAssertTrue(el(app, "cafe-order").isEnabled)
        el(app, "cafe-order").tap()
        sleep(6); shot("cafe_order_after")
        let coins = app.staticTexts.allElementsBoundByIndex.map { $0.label }.joined(separator: "|")
        try? coins.write(toFile: (ProcessInfo.processInfo.environment["BIG_SHOTS"] ?? "/tmp") + "/cafe_order_labels.txt", atomically: true, encoding: .utf8)
        sleep(20); shot("cafe_order_eating")
        app.terminate()
    }

}
