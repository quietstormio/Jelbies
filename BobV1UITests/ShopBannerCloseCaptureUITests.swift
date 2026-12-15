//
//  ShopBannerCloseCaptureUITests.swift
//  Capture aid, not a regression test: the Shop's premium banner with its close badge, the always-there small pill, the message bar, the iris from the pill.
//

import XCTest

final class ShopBannerCloseCaptureUITests: XCTestCase {
    static let out = ProcessInfo.processInfo.environment["SHOPCLOSE_OUT"] ?? "/Users/dmarshall94/Desktop/BobV1/.claude/worktrees/packs-out/close"
    private let tipsSeen = ["shop", "town", "feed", "clean", "tricks", "book", "dress", "play", "spring", "park", "trophies", "race", "show", "volley", "camp", "powerup", "styles"].flatMap { ["-Jelbies.tip.\($0).v1", "YES"] }
    private var base: [String] { ["-SetRoster", "pip,moss,lavender", "-MainMenu", "0", "-Intro", "0", "-Jelbies.started.v1", "YES", "-BlobDrops.v1", "5000", "-StoreSeed", "1", "-StoreOpen", "shop", "-Mute", "1", "-ClockHour", "12", "-BlobNoWander", "1"] }

    override func setUp() { continueAfterFailure = false; try? FileManager.default.createDirectory(atPath: Self.out, withIntermediateDirectories: true) }
    override func tearDown() { XCUIDevice.shared.orientation = .portrait }

    private func shot(_ name: String) { try? XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: Self.out + "/\(name).png")) }
    private func launch(played: Int, reset: Bool, extra: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments += base + tipsSeen + ["-PremiumBannerPlayed", "\(played)"] + (reset ? ["-PremiumBannerReset", "1"] : []) + extra
        app.launch()
        XCTAssertTrue(el(app, "shop-screen").waitForExistence(timeout: 180), "shop"); sleep(2)
        return app
    }
    private func el(_ app: XCUIApplication, _ id: String) -> XCUIElement { app.descendants(matching: .any).matching(identifier: id).firstMatch }
    private func bottom(_ app: XCUIApplication) { for _ in 0..<8 { app.swipeUp(velocity: .fast) }; sleep(1) }
    private func top(_ app: XCUIApplication) { for _ in 0..<8 { app.swipeDown(velocity: .fast) }; sleep(1) }
    private func chips(_ app: XCUIApplication, left: Bool) {
        let from = CGVector(dx: left ? 0.8 : 0.1, dy: 0.21), to = CGVector(dx: left ? 0.05 : 0.9, dy: 0.21)
        app.coordinate(withNormalizedOffset: from).press(forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: to)); sleep(1)
    }
    private func tab(_ app: XCUIApplication, _ t: String, scroll: Bool? = nil) {
        if let scroll { chips(app, left: scroll) }
        el(app, "shop-tab-\(t)").tap(); sleep(1)
    }

    /// "Old save, new build": a save exists (started flag), the new keys are absent, NO banner flags.
    func testOldSaveBanner() {
        let app = XCUIApplication()
        app.launchArguments += base + tipsSeen
        app.launch()
        XCTAssertTrue(el(app, "shop-screen").waitForExistence(timeout: 180)); sleep(2)
        XCTAssertTrue(el(app, "premium-entry").exists)
        shot("fix_oldsave_banner")
    }

    func testNewPlayer() {
        let app = launch(played: 0, reset: true)
        XCTAssertFalse(el(app, "premium-entry").exists)
        shot("n1_newplayer_food_top_portrait")
        bottom(app); XCTAssertTrue(el(app, "premium-entry-small").exists); shot("n2_newplayer_food_bottom_portrait")
    }

    func testPortrait() {
        let app = launch(played: 1, reset: true)
        XCTAssertTrue(el(app, "premium-entry").exists)
        shot("01_food_top_portrait")
        tab(app, "wear"); shot("02_wear_top_portrait"); tab(app, "food", scroll: false)
        bottom(app); shot("n3_played_food_bottom_with_pill_and_no_banner_in_view"); top(app)
        shot("n3_played_food_top_banner")
        el(app, "premium-banner-close").tap(); usleep(900_000)
        shot("03_after_close_top_portrait")
        XCTAssertFalse(el(app, "premium-entry").exists)
        sleep(4); bottom(app); XCTAssertTrue(el(app, "premium-entry-small").exists); shot("04_food_bottom_portrait")
    }

    func testOtherTabsAndRelaunch() {
        let app = launch(played: 1, reset: true)
        el(app, "premium-banner-close").tap(); sleep(4)
        tab(app, "rooms", scroll: true); bottom(app); shot("05_rooms_bottom_portrait")
        tab(app, "care", scroll: false); bottom(app); shot("05b_care_bottom_portrait")
        tab(app, "drinks"); bottom(app); shot("05c_drinks_bottom_portrait")
        app.terminate()
        let again = launch(played: 1, reset: false)
        XCTAssertFalse(el(again, "premium-entry").exists)
        shot("07_after_relaunch_top_portrait")
    }

    func testLandscape() {
        let app = launch(played: 1, reset: true)
        XCUIDevice.shared.orientation = .landscapeLeft; sleep(3)
        shot("01b_food_top_landscape")
        el(app, "premium-banner-close").tap(); sleep(2)
        for _ in 0..<12 { app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.9)).press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))) }; sleep(1)
        shot("04b_food_bottom_landscape")
    }

    func testIris() {
        let app = launch(played: 0, reset: true, extra: ["-FullGame", "1", "-PackTransitionFreeze", "<real>0.68</real>"])
        bottom(app); el(app, "premium-entry-small").tap(); sleep(2); shot("06_iris_frozen_portrait")
    }

    func testLargeText() {
        let app = launch(played: 1, reset: true, extra: ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"])
        shot("08_largetext_banner_portrait")
        el(app, "premium-banner-close").tap(); sleep(4)
        bottom(app); shot("08b_largetext_pill_portrait")
    }
}
