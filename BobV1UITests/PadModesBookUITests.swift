//
//  PadModesBookUITests.swift   the trick book sheet on iPad: nothing runs into the coin pill / HUD, no large blank area. Pictures + frames only; the pins are loose on purpose.
//

import XCTest

final class PadModesBookUITests: PadModesBase {
    private func check(landscape: Bool) {
        let app = launch([], landscape: landscape)
        let book = el(app, "voice-tricks")
        XCTAssertTrue(book.waitForExistence(timeout: 75), "book button missing")
        book.tap()
        let sheet = el(app, "voice-trickbook")
        XCTAssertTrue(sheet.waitForExistence(timeout: 10), "trick book missing")
        sleep(1)
        let w = win(app)
        record(app, "book", landscape: landscape, frames: [("sheet", sheet.frame)])
        XCTAssertLessThanOrEqual(sheet.frame.maxY, w.maxY + 0.5); XCTAssertGreaterThanOrEqual(sheet.frame.minY, w.minY)
        if app.buttons["Close tricks"].firstMatch.exists { app.buttons["Close tricks"].firstMatch.tap() } else { app.swipeDown(velocity: .fast) }
        XCTAssertTrue(sheet.waitForNonExistence(timeout: 5), "book did not close")
        app.terminate()
    }
    @MainActor func testBookUpright() { check(landscape: false) }
    @MainActor func testBookSideways() { check(landscape: true) }
}
