//
//  PadModesPlayUITests.swift   items 3 + 4: the bubble wand button / hint and the Done pill are drawn at iPad size; the wand still takes presses and Done still ends play.
//

import XCTest

final class PadModesPlayUITests: PadModesBase {
    private func check(landscape: Bool) {
        let app = launch(["-BubbleDemo", "1"], landscape: landscape)
        let wand = el(app, "Bubble wand"), done = app.buttons["play-done"].firstMatch
        XCTAssertTrue(wand.waitForExistence(timeout: 90), "wand controls missing")
        XCTAssertTrue(done.waitForExistence(timeout: 5), "Done pill missing")
        sleep(3)
        let w = win(app)
        record(app, "wand", landscape: landscape, frames: [("wand", wand.frame), ("done", done.frame)])
        XCTAssertGreaterThan(wand.frame.midY, w.midY, "wand left the bottom"); XCTAssertLessThanOrEqual(wand.frame.maxY, w.maxY + 0.5)
        XCTAssertLessThan(done.frame.midX, w.midX, "Done left the top-left"); XCTAssertLessThan(done.frame.minY, w.height * 0.2); XCTAssertGreaterThanOrEqual(done.frame.minX, w.minX)
        if isPad {
            XCTAssertGreaterThanOrEqual(wand.frame.width, 100, "iPad: wand is phone size \(wand.frame)")
            XCTAssertGreaterThanOrEqual(done.frame.height, 44 * 1.2, "iPad: Done is phone size \(done.frame)")
        } else {
            XCTAssertLessThanOrEqual(wand.frame.width, 91, "phone: wand changed \(wand.frame)"); XCTAssertLessThanOrEqual(done.frame.height, 48, "phone: Done changed \(done.frame)")
        }
        wand.press(forDuration: 1)                                   // the wand still takes a press
        done.tap()
        XCTAssertTrue(wand.waitForNonExistence(timeout: 10), "Done did not end play")
        app.terminate()
    }
    @MainActor func testWandAndDoneUpright() { check(landscape: false) }
    @MainActor func testWandAndDoneSideways() { check(landscape: true) }
}
