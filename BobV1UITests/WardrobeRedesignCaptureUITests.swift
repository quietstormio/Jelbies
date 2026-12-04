//
//  WardrobeRedesignCaptureUITests.swift
//  wardrobe-redesign-r1 capture aid, not a regression test (skips without WARDROBE_OUT / TEST_RUNNER_WARDROBE_OUT; WARDROBE_TAG names the device): the Bag's Wear tab, Dress up with
//  "For today's theme", the saved looks row and the filter chips, portrait and landscape.
//

import XCTest

final class WardrobeRedesignCaptureUITests: XCTestCase {
    private var out: String { ProcessInfo.processInfo.environment["WARDROBE_OUT"] ?? "" }
    private var tag: String { ProcessInfo.processInfo.environment["WARDROBE_TAG"] ?? "dev" }
    private func shot(_ name: String) {
        try? FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)
        try? XCUIScreen.main.screenshot().image.pngData()?.write(to: URL(fileURLWithPath: "\(out)/\(name)_\(tag).png"))
    }
    private func el(_ app: XCUIApplication, _ id: String) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }
    private let seed = ["-StoreSeed", "1", "-WearSeed", "2", "-LooksSeed", "1", "-WearAging", "1", "-MainMenu", "0", "-Intro", "0", "-ClockHour", "12", "-Mute", "1", "-BlobDrops.v1", "1024", "-BlobNoWander", "1"]

    @MainActor private func bag(landscape: Bool) throws {
        try XCTSkipIf(out.isEmpty, "WARDROBE_OUT not set")
        XCUIDevice.shared.orientation = landscape ? .landscapeLeft : .portrait
        let app = XCUIApplication()
        app.launchArguments += ["-SetRoster", "pip,moss,lavender", "-Jelbies.started.v1", "YES", "-StoreOpen", "bag", "-StoreTab", "wear"] + seed
        if landscape { app.launchArguments += ["-ForceOrientation", "left"] }
        app.launch()
        XCTAssertTrue(el(app, "bag-close").waitForExistence(timeout: 300))
        sleep(6)
        shot(landscape ? "bag_wear_land_a" : "bag_wear_port_a")
        if !landscape { app.swipeUp(); sleep(1); shot("bag_wear_port_b_scrolled") }
        let more = el(app, "bag-wear-more-toggle")
        if more.exists { more.tap(); sleep(1); shot(landscape ? "bag_wear_land_c_more" : "bag_wear_port_c_more") }
        let hats = el(app, "bag-slot-hats")
        if hats.exists { hats.tap(); sleep(1); shot(landscape ? "bag_wear_land_d_hats" : "bag_wear_port_d_hats") }
        app.terminate()
        XCUIDevice.shared.orientation = .portrait
    }
    @MainActor func testBagPortrait() throws { try bag(landscape: false) }
    @MainActor func testBagLandscape() throws { try bag(landscape: true) }

    @MainActor private func dressUp(landscape: Bool) throws {
        try XCTSkipIf(out.isEmpty, "WARDROBE_OUT not set")
        XCUIDevice.shared.orientation = landscape ? .landscapeLeft : .portrait
        let app = XCUIApplication()
        app.launchArguments += ["-SetRoster", "pip,moss,lavender", "-LobbySeed", "reset dress", "-LobbyAuto", "show"] + seed
        if landscape { app.launchArguments += ["-ForceOrientation", "left"] }
        app.launch()
        XCTAssertTrue(el(app, "rank-pond").waitForExistence(timeout: 120))
        sleep(6)
        let gotIt = app.buttons["Got it"]; if gotIt.exists { gotIt.tap(); sleep(1) }
        el(app, "studio-dress").tap(); sleep(4)
        shot(landscape ? "dressup_land_a" : "dressup_port_a")
        let more = el(app, "wardrobe-more-toggle")
        if more.exists { more.tap(); sleep(1); shot(landscape ? "dressup_land_b_more" : "dressup_port_b_more") }
        app.terminate()
        XCUIDevice.shared.orientation = .portrait
    }
    @MainActor func testDressUpPortrait() throws { try dressUp(landscape: false) }
    @MainActor func testDressUpLandscape() throws { try dressUp(landscape: true) }
}
