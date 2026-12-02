//
//  ShowFlowCaptureUITests.swift
//  show-flow-r1 capture aid (skips without SHOWFLOW_OUT): the new-player path Show lobby -> empty Dress up -> "Go to the Shop" -> Wear tab (banner, badges) -> buy sheet -> Wear it -> back to Dress up -> lobby.
//

import XCTest

final class ShowFlowCaptureUITests: XCTestCase {
    private var out: String { ProcessInfo.processInfo.environment["SHOWFLOW_OUT"] ?? "" }
    private func shot(_ name: String) { try? XCUIScreen.main.screenshot().image.pngData()?.write(to: URL(fileURLWithPath: "\(out)/\(name).png")) }
    private func el(_ app: XCUIApplication, _ id: String) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }

    @MainActor func testPath() throws {
        try XCTSkipIf(out.isEmpty, "SHOWFLOW_OUT not set")
        try? FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication()
        app.launchArguments += ["-SetRoster", "bob", "-MainMenu", "0", "-Intro", "0", "-Jelbies.started.v1", "YES", "-BlobDrops.v1", "350", "-BlobNoWander", "1", "-ClockHour", "12", "-StoreOpen", "studio"]
        app.launch()
        let skip = app.buttons["Skip"]
        if skip.waitForExistence(timeout: 20) { skip.tap() }
        XCTAssertTrue(el(app, "studio-screen").waitForExistence(timeout: 60))
        sleep(4)
        let gotIt = app.buttons["Got it"]; if gotIt.exists { shot("0-tip"); gotIt.tap(); sleep(1) }
        shot("1-lobby")
        el(app, "studio-dress").tap(); sleep(2)
        shot("2-dressup-empty")
        let go = el(app, "wardrobe-open-shop")
        XCTAssertTrue(go.waitForExistence(timeout: 5)); go.tap(); sleep(3)
        let tip = app.buttons["Got it"]; if tip.waitForExistence(timeout: 4) { tip.tap(); sleep(1) }
        if el(app, "item-sheet").exists { app.swipeDown(velocity: .fast); sleep(1) }
        shot("3-shop-wear")
        let card = app.buttons["Mint sneakers, 30 JellyCoins"]
        XCTAssertTrue(card.waitForExistence(timeout: 5), app.debugDescription)
        card.tap(); sleep(2)
        shot("4-buy-sheet")
        let buy = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Buy '")).firstMatch
        XCTAssertTrue(buy.waitForExistence(timeout: 5), app.debugDescription)
        buy.tap(); sleep(2)
        shot("5-bought-wear-it")
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Wear ' AND label CONTAINS ' on '")).firstMatch.tap(); sleep(2)
        app.buttons["Back"].firstMatch.tap(); sleep(3)
        shot("6-back-in-dressup")
        let back = app.buttons["Back"].firstMatch; if back.exists { back.tap(); sleep(2) }
        shot("7-lobby-dressed")
        app.terminate()
    }

    /// A full automatic Show, then "Show again": the lobby after it has the last Show outfit on again (the home outfit stays empty).
    @MainActor func testFullShowAndBackToLobby() throws {
        try XCTSkipIf(out.isEmpty, "SHOWFLOW_OUT not set")
        try? FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication()
        app.launchArguments += ["-SetRoster", "bob", "-MainMenu", "0", "-Intro", "0", "-Jelbies.started.v1", "YES", "-BlobNoWander", "1", "-ClockHour", "12", "-Mute", "1",
                                "-StoreOpen", "studio", "-WearList", "none", "-ShowAuto", "1", "-ShowSeedGoods", "1"]
        app.launch()
        let skip = app.buttons["Skip"]; if skip.waitForExistence(timeout: 20) { skip.tap() }
        XCTAssertTrue(el(app, "studio-screen").waitForExistence(timeout: 60)); sleep(3)
        let gotIt = app.buttons["Got it"]; if gotIt.exists { gotIt.tap(); sleep(1) }
        sleep(6)
        el(app, "studio-dress").tap(); sleep(3)
        shot("9-dressup-opened")
        // the seeded home outfit has Mint sneakers on; the Show outfit "A" swaps in Sunny sandals
        let sandals = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'Sunny sandals'")).firstMatch
        XCTAssertTrue(sandals.waitForExistence(timeout: 10), app.debugDescription); sandals.tap(); sleep(2)
        shot("10-show-outfit-A")
        el(app, "dressup-back").tap(); sleep(2)
        el(app, "studio-show").tap()
        let again = el(app, "results-again")
        let t0 = Date()
        while Date().timeIntervalSince(t0) < 540, !again.exists { sleep(3) }
        XCTAssertTrue(again.exists, "the Show never reached its results")
        sleep(2); shot("11-results")
        again.tap()
        XCTAssertTrue(el(app, "studio-show").waitForExistence(timeout: 60)); sleep(5)
        shot("12-lobby-after-show")
        app.terminate()
    }
}
