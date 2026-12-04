//
//  PickersIntCaptureUITests.swift
//  pickers-int-r1 capture aid, not a regression test (skips without INT_OUT / TEST_RUNNER_INT_OUT): the Trick book with starred favorites, the Spring tabs and the Spring Special Moves tab.
//  (The Bag Wear tab and Dress up come from WardrobeRedesignCaptureUITests.)
//

import XCTest

final class PickersIntCaptureUITests: XCTestCase {
    private var out: String { ProcessInfo.processInfo.environment["INT_OUT"] ?? "" }
    private func shot(_ name: String) {
        try? FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)
        try? XCUIScreen.main.screenshot().image.pngData()?.write(to: URL(fileURLWithPath: "\(out)/\(name).png"))
    }
    private func el(_ app: XCUIApplication, _ id: String) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }

    @MainActor func testTrickBookFavorites() throws {
        try XCTSkipIf(out.isEmpty, "INT_OUT not set")
        let app = XCUIApplication()
        app.launchArguments += ["-SetRoster", "pip,moss,lavender", "-Jelbies.started.v1", "YES", "-MainMenu", "0", "-Intro", "0", "-ClockHour", "12", "-Mute", "1", "-BlobDrops.v1", "1024", "-BlobNoWander", "1", "-VoiceFakeMic", "1", "-VoiceReset", "1", "-VoiceLearned", "1", "-StoreSeed", "1", "-WearSeed", "2"]
        app.launch()
        let book = app.buttons["voice-tricks"]
        XCTAssertTrue(book.waitForExistence(timeout: 300))
        sleep(3); book.tap()
        let gotIt = app.buttons["tip-got-it"]; if gotIt.waitForExistence(timeout: 4) { gotIt.tap(); sleep(1) }
        XCTAssertTrue(el(app, "voice-trickbook").waitForExistence(timeout: 20))
        let stars = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'voice-fav-'"))
        for _ in 0..<3 { if stars.count > 0 { stars.element(boundBy: 0).tap(); sleep(1) } }
        for i in 0..<2 where stars.count > 3 { stars.element(boundBy: 3 + i).tap(); sleep(1) }
        sleep(4)
        shot("trickbook_favorites")
        app.terminate()
    }

    @MainActor func testSpring() throws {
        try XCTSkipIf(out.isEmpty, "INT_OUT not set")
        let app = XCUIApplication()
        app.launchArguments += ["-NewGame", "lavender", "-NewGameCoins", "10000", "-Mute", "1", "-MainMenu", "0", "-Intro", "0", "-ClockHour", "12", "-PickerMode", "more", "-PickerPage", "0"]
        app.launch()
        let skip = app.buttons["Skip"]; if skip.waitForExistence(timeout: 2) { skip.tap() }
        XCTAssertTrue(app.buttons["Next Jelmiko"].waitForExistence(timeout: 120))
        sleep(4)
        let tip = app.buttons["Got it"]; if tip.waitForExistence(timeout: 5) { tip.tap(); sleep(1) }
        shot("spring_tabs_a")
        for t in ["originals", "specials", "seasons", "new"] {
            let b = el(app, "spring-tab-\(t)")
            if b.exists { b.tap(); sleep(3); shot("spring_tabs_\(t)") }
        }
        let moves = app.buttons["Special Moves"].exists ? app.buttons["Special Moves"] : el(app, "picker-tab-special moves")
        XCTAssertTrue(moves.waitForExistence(timeout: 5))
        moves.tap(); sleep(3)
        shot("spring_special_moves")
        app.terminate()
    }
}
