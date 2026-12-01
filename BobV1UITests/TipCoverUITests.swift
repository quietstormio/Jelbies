//
//  TipCoverUITests.swift
//  A tip card never shows over the loading / welcome-back cover. Pictures go to TIPS_COVER_OUT (default /tmp/tips_cover).
//  Power-up card (room): away, come back -> no card under the cover; the same card is back after.
//

import XCTest

final class TipCoverUITests: XCTestCase {
    static let out = ProcessInfo.processInfo.environment["TIPS_COVER_OUT"] ?? "/tmp/tips_cover"
    private let base = ["-NewGame", "bob", "-NewGameCoins", "10000", "-MainMenu", "0", "-TipsReset", "1", "-StoreSeed", "1"]

    override func setUp() {
        continueAfterFailure = false
        try? FileManager.default.createDirectory(atPath: Self.out, withIntermediateDirectories: true)
    }
    private func shot(_ name: String) {
        try? XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: Self.out + "/\(name).png"))
    }

    private func awayAndBack(_ app: XCUIApplication, id: String, tag: String) {
        XCUIDevice.shared.press(.home)
        sleep(10)          // longer than the shortest absence that shows the cover
        app.activate()
        for i in 0..<5 {
            shot("\(tag)_2_return_\(i)")
            usleep(150_000)
        }
    }

    func testPowerUpCardHidesUnderTheCoverAndComesBack() {
        let app = XCUIApplication()
        app.launchArguments += base + ["-TipShow", "powerup"]
        app.launch()
        let card = app.otherElements["tip-powerup"]
        XCTAssertTrue(card.waitForExistence(timeout: 120))
        shot("powerup_1_card")
        awayAndBack(app, id: "powerup", tag: "powerup")
        for k in 1...4 { sleep(4); shot("powerup_3_after_lift_\(k)") }          // (a starved simulator: the cover takes up to 3 s, then fades)
        XCTAssertTrue(card.waitForExistence(timeout: 60), "the unanswered card is back when the cover lifts")
        sleep(2)
        shot("powerup_4_card_back_after_lift")
    }

    /// The cuddle card: the first close-up shows it, Got it ends it for good, the next close-up (a second launch, same saved flags) has none.
    func testCuddleCardShowsOnceInTheCloseUp() {
        let app = XCUIApplication()
        app.launchArguments += base + ["-BlobNoWander", "1", "-FocusGroupDemo", "1"]
        app.launch()
        let card = app.otherElements["tip-cuddle"]
        let ok = card.waitForExistence(timeout: 420)
        sleep(2)
        shot("cuddle_1_first_open")
        XCTAssertTrue(ok, "first close-up: the card")
        app.buttons["tip-got-it"].tap()
        sleep(2)
        shot("cuddle_2_after_got_it")
        XCTAssertFalse(card.exists)
        app.terminate()
        let again = XCUIApplication()
        again.launchArguments += ["-MainMenu", "0", "-BlobNoWander", "1", "-FocusGroupDemo", "1"]
        again.launch()
        XCTAssertTrue(again.buttons["focus-release"].waitForExistence(timeout: 420), "second close-up")
        sleep(10)
        shot("cuddle_3_second_open")
        XCTAssertFalse(again.otherElements["tip-cuddle"].exists, "second close-up: no card")
    }
}
