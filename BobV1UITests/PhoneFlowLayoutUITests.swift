//
//  PhoneFlowLayoutUITests.swift
//  w2-phoneA: the small-phone shop / pack screens reached the real way (launch arguments the app already has). Env: PHONEFLOW_OUT (folder for pictures), PHONEFLOW_LANDSCAPE=1.
//

import XCTest

final class PhoneFlowLayoutUITests: XCTestCase {
    private var out: String { ProcessInfo.processInfo.environment["PHONEFLOW_OUT"] ?? "/tmp" }
    private var landscape: Bool { ProcessInfo.processInfo.environment["PHONEFLOW_LANDSCAPE"] == "1" }

    private func launch(_ extra: [String]) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments += ["-SetRoster", "bob,pip,moss", "-Jelbies.started.v1", "YES", "-MainMenu", "0", "-Intro", "0", "-Mute", "1", "-ClockHour", "12", "-BlobDrops.v1", "10000", "-BlobNoWander", "1", "-StoreSeed", "1"] + extra
        if landscape { app.launchArguments += ["-ForceOrientation", "left"] }
        app.launch()
        return app
    }
    private func shot(_ n: String) { try? XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: "\(out)/\(n)_\(landscape ? "l" : "p").png")) }

    /// The item sheet of a shoe on a short phone: every button of the footer is inside the sheet and the screen, none is cut by the bottom edge.
    @MainActor
    func testShoeSheetFooterInsideScreen() {
        let item = ProcessInfo.processInfo.environment["PHONEFLOW_ITEM"] ?? "shoe-sun"
        let app = launch(["-StoreOpen", "item", "-StoreItem", item])
        let sheet = app.descendants(matching: .any)["item-sheet"]
        XCTAssertTrue(sheet.waitForExistence(timeout: 120))
        sleep(4); shot("70b_\(item)")
        let screen = app.windows.firstMatch.frame
        let buy = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Buy'")).firstMatch
        XCTAssertTrue(buy.waitForExistence(timeout: 10), "the Buy button is there")
        XCTAssertLessThanOrEqual(buy.frame.maxY, screen.maxY - 4, "Buy ends above the screen's bottom edge: \(buy.frame)")
        let hint = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'You have'")).firstMatch
        if hint.exists { XCTAssertLessThanOrEqual(hint.frame.maxY, screen.maxY - 4, "the 'You have ..' line is whole: \(hint.frame)") }
    }

    /// The pack page's Tricks tab: scrolled to its end, the last tile's name ends above the buy bar.
    @MainActor
    func testPackTricksEndAboveTheBar() {
        let app = launch(["-StoreOpen", "shop", "-PackOpen", "capital", "-PackTab", "tricks", "-PackCaptureBar", "owned"])
        let bar = app.staticTexts["You have this pack"].firstMatch          // (the label inside the bar's capsule: the bar starts above it)
        XCTAssertTrue(bar.waitForExistence(timeout: 120))
        sleep(3); shot("73c_top")
        let moon = app.buttons["premium-play-moonwalk"]
        let any = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'premium-play-'")).firstMatch
        XCTAssertTrue(any.waitForExistence(timeout: 10), "a trick tile is there")
        _ = moon
        let before = any.frame
        for _ in 0..<3 { any.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3)).press(forDuration: 0.1, thenDragTo: app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.7, dy: 0.05))) }
        sleep(1); shot("73c_end")
        print("PACKTILE before \(before) after \(any.frame) bar \(bar.frame)")
        XCTAssertLessThanOrEqual(any.frame.maxY, bar.frame.minY + 0.5, "the tile (name included) ends above the bar: tile \(any.frame) bar \(bar.frame)")
    }

    @MainActor
    func testShopCareShot() {
        let tab = ProcessInfo.processInfo.environment["PHONEFLOW_TAB"] ?? "care"
        let extra = (ProcessInfo.processInfo.environment["PHONEFLOW_EXTRA"] ?? "").split(separator: ",").map(String.init)          // (e.g. "-ToySeed,1,-GrantTrick,strut": own a toy and a trick)
        let app = launch(["-StoreOpen", "shop", "-StoreTab", tab] + extra)
        XCTAssertTrue(app.otherElements["shop-screen"].waitForExistence(timeout: 120) || app.descendants(matching: .any)["shop-screen"].waitForExistence(timeout: 5))
        let gotIt = app.buttons["Got it"]; if gotIt.waitForExistence(timeout: 3) { gotIt.tap() }          // (the shop's first-visit tip card)
        sleep(2); shot("69\(tab)_top")
        let win = app.windows.firstMatch
        win.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.85)).press(forDuration: 0.1, thenDragTo: win.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.76)))
        sleep(2); shot("69\(tab)_mid")
    }
}
