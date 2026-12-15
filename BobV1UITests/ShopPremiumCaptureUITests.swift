//
//  ShopPremiumCaptureUITests.swift
//  Capture aid, not a regression test: the premium banner in the coin Shop and the store opened over it. Pictures go to SHOPPREM_OUT (TEST_RUNNER_SHOPPREM_OUT).
//  The two "hold" tests open a pack page and then wait for the shell to kill / background the app (marker files in /tmp) so the roster-safety proof can be run from outside.
//

import XCTest

final class ShopPremiumCaptureUITests: XCTestCase {
    static let out = ProcessInfo.processInfo.environment["SHOPPREM_OUT"] ?? "/tmp/shopprem_out"
    private let tipsSeen = ["shop", "town", "feed", "clean", "tricks", "book", "dress", "play", "spring", "park", "trophies", "race", "show", "volley", "camp", "powerup", "styles"].flatMap { ["-Jelbies.tip.\($0).v1", "YES"] }
    private var base: [String] { ["-SetRoster", "pip,moss,lavender", "-MainMenu", "0", "-Intro", "0", "-Jelbies.started.v1", "YES", "-BlobDrops.v1", "5000", "-StoreSeed", "1", "-StoreOpen", "shop", "-Mute", "1", "-ClockHour", "12", "-BlobNoWander", "1", "-FullGame", "1"] }

    override func setUp() {
        continueAfterFailure = false
        try? FileManager.default.createDirectory(atPath: Self.out, withIntermediateDirectories: true)
    }
    override func tearDown() { XCUIDevice.shared.orientation = .portrait }

    private func shot(_ name: String) {
        try? XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: Self.out + "/\(name).png"))
    }
    private func launch(_ extra: [String] = [], tips: Bool = false) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments += base + (tips ? ["-TipsReset", "1"] : tipsSeen) + extra
        app.launch()
        return app
    }
    private func el(_ app: XCUIApplication, _ id: String) -> XCUIElement { app.descendants(matching: .any).matching(identifier: id).firstMatch }
    private func waitShop(_ app: XCUIApplication) { XCTAssertTrue(el(app, "shop-screen").waitForExistence(timeout: 180), "shop") ; sleep(2) }

    private func openStore(_ app: XCUIApplication) {
        let b = el(app, "premium-entry"); XCTAssertTrue(b.waitForExistence(timeout: 10)); b.tap()
        _ = el(app, "premium-featured-open").waitForExistence(timeout: 12)
        sleep(3)
    }

    /// Back to the front, then close (each tap only while the button is there).
    private func closeAll(_ app: XCUIApplication) {
        for _ in 0..<3 { let c = el(app, "premium-close"); if c.waitForExistence(timeout: 3) { c.tap(); sleep(2) } else { break } }
    }

    func testPortrait() {
        let app = launch(); waitShop(app)
        shot("01_shop_food_portrait")
        el(app, "shop-tab-wear").tap(); sleep(1); shot("02_shop_wear_portrait")
        el(app, "shop-tab-tricks").tap(); sleep(1); shot("03_shop_tricks_portrait")
        el(app, "shop-tab-food").tap(); sleep(1)
        openStore(app); shot("05_store_front_portrait")
        el(app, "premium-featured-open").tap(); sleep(4); shot("07_pack_page_portrait")
        closeAll(app)
        shot("09_shop_after_close_portrait")
        XCTAssertTrue(el(app, "shop-screen").exists)
    }

    func testLandscape() {
        let app = launch(); waitShop(app)
        XCUIDevice.shared.orientation = .landscapeLeft; sleep(3)
        shot("01b_shop_food_landscape")
        openStore(app); shot("06_store_front_landscape")
        let f = el(app, "premium-card-hearts")          // (landscape: the featured card's Look inside is below the fold)
        XCTAssertTrue(f.waitForExistence(timeout: 5)); f.tap()
        sleep(4); shot("08_pack_page_landscape")
    }

    func testTipCardUp() {
        let app = launch(tips: true)
        XCTAssertTrue(el(app, "tip-shop").waitForExistence(timeout: 240), "the Shop's first-time tip shows")
        sleep(2); shot("04_shop_tip_card_portrait")
    }

    func testIrisFrozen() {
        let app = launch(["-PackTransitionFreeze", "<real>0.68</real>"]); waitShop(app)
        el(app, "premium-entry").tap(); sleep(2)
        shot("10_iris_frozen_portrait")
    }

    /// Open a pack page and wait for the shell (kill / background proof).
    func testHoldOnPackPage() {
        let app = launch(); waitShop(app)
        try? FileManager.default.removeItem(atPath: "/tmp/shopprem_done"); try? FileManager.default.removeItem(atPath: "/tmp/shopprem_ready")
        openStore(app); el(app, "premium-featured-open").tap(); sleep(5)
        FileManager.default.createFile(atPath: "/tmp/shopprem_ready", contents: Data())
        for _ in 0..<240 { if FileManager.default.fileExists(atPath: "/tmp/shopprem_done") { break }; sleep(1) }
    }

    /// Same, then (after the shell sent the app away and back) close the store and the Shop and look at the room.
    func testHoldThenCloseToRoom() {
        let app = launch(); waitShop(app)
        try? FileManager.default.removeItem(atPath: "/tmp/shopprem_done"); try? FileManager.default.removeItem(atPath: "/tmp/shopprem_ready")
        openStore(app); el(app, "premium-featured-open").tap(); sleep(5)
        FileManager.default.createFile(atPath: "/tmp/shopprem_ready", contents: Data())
        for _ in 0..<240 { if FileManager.default.fileExists(atPath: "/tmp/shopprem_done") { break }; sleep(1) }
        app.activate(); sleep(3)
        shot("12_pack_page_after_background")
        let cl = el(app, "premium-close"); NSLog("[shopprem] close exists after background: %d", cl.exists ? 1 : 0)
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.905, dy: 0.1)).tap(); sleep(2); shot("12a_after_back_tap")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.905, dy: 0.1)).tap(); sleep(2)
        shot("12b_shop_after_background_close")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.09, dy: 0.118)).tap(); sleep(6)
        shot("13_room_after_store_closed")
    }

    /// After the shell killed and relaunched the app (no arguments): attach to it, press Continue and look at the room.
    func testContinueFromRelaunch() {
        let app = XCUIApplication(); app.activate()
        let c = app.buttons["Continue"]; XCTAssertTrue(c.waitForExistence(timeout: 30)); c.tap()
        sleep(14); shot("11_room_after_kill_relaunch")
    }

    /// The Jelly Spring: no Premium button (pages Lemon Drop = 1, Sugar Cloud = 13 with -SpringAllSpecials 1).
    func testSpring() {
        for (page, name) in [(1, "14_spring_lemon_drop_portrait"), (13, "15_spring_sugar_cloud_portrait")] {
            let app = XCUIApplication()
            app.launchArguments += base.map { $0 == "shop" ? "town" : $0 } + tipsSeen + ["-SpringAllSpecials", "1", "-PickerPage", "\(page)"]
            app.launch()
            XCTAssertTrue(el(app, "town-adopt").waitForExistence(timeout: 180)); sleep(2)
            el(app, "town-adopt").tap(); sleep(14)
            shot(name)
            XCTAssertFalse(el(app, "premium-entry").exists)
            app.terminate()
        }
    }
}
