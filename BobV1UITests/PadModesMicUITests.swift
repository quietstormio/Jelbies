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
        } else {
            XCTAssertLessThanOrEqual(cont.frame.width, 440.5, "phone: button width changed \(cont.frame)")
        }
        close.tap()
        XCTAssertTrue(NSPredicate(format: "exists == false").evaluate(with: cont) || cont.waitForNonExistence(timeout: 5), "Not now did not close the notice")
        app.terminate()
    }
    @MainActor func testMicNoticeUpright() { check(landscape: false) }
    @MainActor func testMicNoticeSideways() { check(landscape: true) }
}
