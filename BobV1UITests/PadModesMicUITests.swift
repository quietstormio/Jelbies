//
//  PadModesMicUITests.swift   item 1: the microphone notice sheet's content is centred and iPad-sized.
//

import XCTest

final class PadModesMicUITests: PadModesBase {
    private func check(landscape: Bool) {
        let app = launch([], landscape: landscape)
        let mic = el(app, "voice-mic")
        XCTAssertTrue(mic.waitForExistence(timeout: 75), "mic button missing")
        mic.press(forDuration: 1)
        let cont = el(app, "voice-notice-continue"), close = el(app, "voice-notice-close"), sheet = el(app, "voice-notice")
        let found = cont.waitForExistence(timeout: 10)
        if !found { record(app, "mic_missing", landscape: landscape, frames: [("tree", .zero)]); NSLog("[padb] %@", app.debugDescription) }
        XCTAssertTrue(found, "mic notice missing")
        sleep(1)
        let title = app.staticTexts["Talk to your Jelmiko"].firstMatch
        record(app, "mic", landscape: landscape, frames: [("sheet", sheet.frame), ("title", title.frame), ("continue", cont.frame), ("close", close.frame)])
        if isPad {
            XCTAssertGreaterThanOrEqual(cont.frame.width, 440 * 1.1, "iPad: buttons are phone size \(cont.frame)")
            let mid = (title.frame.minY + close.frame.maxY) / 2
            XCTAssertLessThan(abs(mid - sheet.frame.midY), sheet.frame.height * 0.15, "iPad: content not centred in the sheet: content mid \(mid), sheet \(sheet.frame)")
            XCTAssertLessThan(sheet.frame.height, win(app).height * 0.6, "iPad: the sheet is not card sized: \(sheet.frame)")
            XCTAssertLessThan(abs(sheet.frame.midY - win(app).midY), win(app).height * 0.1, "iPad: the card is not centred in the window: \(sheet.frame)")
        } else {
            if !landscape { XCTAssertLessThan(sheet.frame.maxY - close.frame.maxY, 70, "phone: blank band under the last button: \(sheet.frame) \(close.frame)") }
            XCTAssertLessThanOrEqual(cont.frame.width, 440.5, "phone: button width changed \(cont.frame)")
        }
        close.tap()
        XCTAssertTrue(NSPredicate(format: "exists == false").evaluate(with: cont) || cont.waitForNonExistence(timeout: 5), "Not now did not close the notice")
        app.terminate()
    }
    @MainActor func testMicNoticeUpright() { check(landscape: false) }
    /// "Turn on the mic" once: the notice goes away (the system permission alert, or the mic, follows); picture of what is on screen after.
    @MainActor func testZTurnOnTheMicTap() {
        let app = launch([], landscape: false)
        let mic = el(app, "voice-mic")
        XCTAssertTrue(mic.waitForExistence(timeout: 75)); mic.press(forDuration: 1)
        let cont = el(app, "voice-notice-continue")
        guard cont.waitForExistence(timeout: 10) else { return record(app, "mic_tap_missing", landscape: false, frames: []) }
        cont.tap(); sleep(2)
        record(app, "mic_turnon", landscape: false, frames: [("noticeStillThere", cont.exists ? cont.frame : .zero)])
        app.terminate()
    }
    @MainActor func testMicNoticeSideways() { check(landscape: true) }
}
