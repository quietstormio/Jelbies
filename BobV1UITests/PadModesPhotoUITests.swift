//
//  PadModesPhotoUITests.swift   item 2: the photo mode bottom bar and top bar are drawn at iPad size, still at the bottom / top; the shutter still takes a photo.
//

import XCTest

final class PadModesPhotoUITests: PadModesBase {
    private func check(landscape: Bool, takePhoto: Bool = false) {
        let app = launch(["-NewGame", "bob,berry", "-WallFlow", "album"], landscape: landscape)
        let open = app.buttons["photo-open-camera"]
        XCTAssertTrue(open.waitForExistence(timeout: 90), "album did not open")
        open.tap()
        let shutter = el(app, "photo-shutter"), close = el(app, "photo-close"), album = el(app, "photo-album-button")
        XCTAssertTrue(shutter.waitForExistence(timeout: 10), "photo mode missing")
        sleep(1)
        let w = win(app)
        record(app, "photo", landscape: landscape, frames: [("close", close.frame), ("shutter", shutter.frame), ("album", album.frame)])
        XCTAssertLessThanOrEqual(close.frame.maxY, w.maxY + 0.5); XCTAssertGreaterThan(album.frame.minY, w.minY - 0.5)
        XCTAssertGreaterThan(close.frame.maxY, w.height * 0.85, "the bar left the bottom: \(close.frame)"); XCTAssertLessThan(album.frame.midY, w.midY, "the top bar left the top")
        if isPad {
            XCTAssertGreaterThanOrEqual(close.frame.height, 56 * 1.2, "iPad: bar is phone size \(close.frame)")
            XCTAssertGreaterThanOrEqual(album.frame.width, 44 * 1.2, "iPad: thumbnail is phone size \(album.frame)")
        } else {
            XCTAssertLessThanOrEqual(close.frame.height, 62, "phone: bar changed \(close.frame)"); XCTAssertLessThanOrEqual(album.frame.width, 46, "phone: thumbnail changed")
        }
        for (btn, chip) in [("photo-pose", "Sit"), ("photo-frame", "Polaroid"), ("photo-filter", "Dreamy")] {          // each option row open: scaled like the bar, an even gap to the bar
            el(app, btn).tap(); sleep(1)
            let c = app.buttons[chip].firstMatch
            XCTAssertTrue(c.exists, "chip \(chip) missing")
            let gap = close.frame.minY - c.frame.maxY
            record(app, "photo_\(btn.dropFirst(6))", landscape: landscape, frames: [("chip", c.frame), ("close", close.frame)])
            if isPad { XCTAssertGreaterThanOrEqual(c.frame.height, 44 * 1.2, "iPad: chip row is phone size \(c.frame)") } else { XCTAssertLessThanOrEqual(c.frame.height, 50, "phone: chip changed \(c.frame)") }
            XCTAssertGreaterThan(gap, 0, "chip row touches / overlaps the bar \(c.frame) \(close.frame)")
            el(app, btn).tap()
        }
        if takePhoto {
            shutter.tap()
            XCTAssertTrue(close.waitForNonExistence(timeout: 10), "the shutter did not take a photo (the bar is still up)")
            sleep(1)
            record(app, "photo_taken", landscape: landscape, frames: [])
        }
        app.terminate()
    }
    @MainActor func testPhotoBarsUpright() { check(landscape: false) }
    @MainActor func testPhotoBarsSideways() { check(landscape: true) }
    @MainActor func testZShutterStillTakesAPhoto() { check(landscape: false, takePhoto: true) }          // last on purpose: the album is no longer empty afterwards
}
