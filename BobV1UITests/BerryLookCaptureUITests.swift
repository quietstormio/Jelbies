//
//  BerryLookCaptureUITests.swift
//  Capture aid (off unless BERRY_OUT is set): buys Berries, shoots the Shop tile + item sheet, then feeds them and shoots the tray beside a Jelmiko (portrait + landscape).
//

import XCTest

final class BerryLookCaptureUITests: XCTestCase {
    @MainActor
    func testBerryLook() throws {
        guard let out = ProcessInfo.processInfo.environment["BERRY_OUT"] else { throw XCTSkip("set TEST_RUNNER_BERRY_OUT") }
        let tag = ProcessInfo.processInfo.environment["BERRY_TAG"] ?? "after"
        try? FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)
        func save(_ n: String) { try? XCUIScreen.main.screenshot().image.pngData()?.write(to: URL(fileURLWithPath: "\(out)/\(tag)_\(n).png")) }
        let app = XCUIApplication()
        app.launchArguments += ["-SetRoster", "pip", "-MainMenu", "0", "-Intro", "0", "-Jelbies.started.v1", "YES", "-BlobDrops.v1", "300", "-StoreSeed", "2", "-Mute", "1", "-ClockHour", "12", "-NeedsReset", "1", "-NeedsLow", "1", "-Jelbies.tutorial.state.v1", "skipped"]
        XCUIDevice.shared.orientation = .portrait
        app.launch()
        sleep(6)
        func skipTips() {
            for _ in 0..<4 {
                let skip = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Skip'")).firstMatch
                if skip.exists { skip.tap(); sleep(1) } else if app.buttons["Yes"].exists { app.buttons["Yes"].tap(); sleep(1) } else { break }
            }
        }
        skipTips()
        XCTAssertTrue(app.buttons["go-out"].waitForExistence(timeout: 30))
        app.buttons["go-out"].tap(); sleep(2)
        skipTips(); save("town")
        for _ in 0..<3 where app.buttons["No"].exists { app.buttons["No"].tap(); sleep(1) }
        XCTAssertTrue(app.buttons["town-shop"].waitForExistence(timeout: 10))
        app.buttons["town-shop"].tap(); sleep(2)
        if app.buttons["shop-tab-food"].waitForExistence(timeout: 5) { app.buttons["shop-tab-food"].tap() }
        sleep(2)
        save("shop_food")
        app.buttons["shop-item-berries"].tap(); sleep(2)
        save("shop_item_sheet")
        if app.buttons["item-qty-plus"].waitForExistence(timeout: 5) { app.buttons["item-qty-plus"].tap() }
        let buy = app.buttons["item-buy"].exists ? app.buttons["item-buy"] : app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Buy '")).firstMatch
        if buy.waitForExistence(timeout: 5) { buy.tap(); sleep(1) }
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.15)).press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.95)))
        sleep(1)
        (app.buttons["shop-back"].exists ? app.buttons["shop-back"] : app.buttons["Back"]).tap(); sleep(2)
        if app.buttons["town-home"].exists { app.buttons["town-home"].tap(); sleep(3) }
        for (orient, name) in [(UIDeviceOrientation.portrait, "portrait"), (.landscapeLeft, "landscape")] {
            XCUIDevice.shared.orientation = orient
            sleep(4)
            skipTips()
            let menu = app.buttons["care-menu"]
            XCTAssertTrue(menu.waitForExistence(timeout: 20))
            if !app.buttons["care-feed"].exists { menu.tap(); sleep(1) }
            skipTips()
            app.buttons["care-feed"].tap(); sleep(2)
            skipTips()
            save("\(name)_feed_row")
            let it = app.buttons["care-food-berries"]
            XCTAssertTrue(it.waitForExistence(timeout: 5))
            it.tap()
            for t in 1...12 { sleep(2); save("\(name)_tray_\(t)") }
            sleep(20)
        }
    }
}
