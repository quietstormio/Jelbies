//
//  PadBathUITests.swift
//  Bath tools and the "Pick a soap" card on iPad (ipadA-bath): the tool row / hint / Help and the soap card are drawn at the helper's iPad size (`padCardScale`), nothing moves or re-arranges,
//  and on a phone the frames are the phone's own numbers. Run on an iPad and on a phone.
//

import XCTest

final class PadBathUITests: XCTestCase {
    private let base = ["-SetRoster", "bob", "-MainMenu", "0", "-Intro", "0", "-SkipIntro", "1", "-Jelbies.started.v1", "YES", "-Jelbies.tutorial.state.v1", "done", "-Jelbies.tutorial.hungry.v1", "YES",
                        "-BlobDrops.v1", "1024", "-BlobNoWander", "1", "-ClockHour", "12", "-Mute", "1", "-TestAllSpeciesOff", "1", "-TestOpenCourseOff", "1", "-DayClock.offset.v1", "0", "-NeedsHappy", "1"]
        + ["shop", "town", "feed", "clean", "tricks", "book", "dress", "play", "spring", "park", "trophies", "race", "show", "volley", "camp", "powerup", "styles"].flatMap { ["-Jelbies.tip.\($0).v1", "YES"] }
    private var isPad: Bool { UIDevice.current.userInterfaceIdiom == .pad }

    private func launch(_ extra: [String], landscape: Bool) -> XCUIApplication {
        XCUIDevice.shared.orientation = landscape ? .landscapeLeft : .portrait
        let app = XCUIApplication()
        app.launchArguments += base + extra + ["-ForceOrientation", landscape ? "left" : "portrait"]
        app.launch()
        return app
    }
    private func el(_ app: XCUIApplication, _ id: String) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }
    /// The helper's scale for a window (PadFit.swift `padCardScale`): 1 on a phone.
    private func scale(_ w: CGRect) -> CGFloat {
        guard isPad else { return 1 }
        let short = min(w.width, w.height)
        return min(1.5, max(1, 1.25 + (short - 744) / (1032 - 744) * 0.25))
    }

    private func checkBath(landscape: Bool) {
        let app = launch(["-BlobGameDemo", "gclean", "-BathHold", "1"], landscape: landscape)
        let bar = el(app, "bath-toolbar")
        XCTAssertTrue(bar.waitForExistence(timeout: 90), "bath tool row missing")
        let w = app.windows.firstMatch.frame, s = scale(w)
        let f = bar.frame
        XCTAssertLessThanOrEqual(f.maxX, w.maxX + 0.5); XCTAssertGreaterThanOrEqual(f.minX, w.minX - 0.5); XCTAssertLessThanOrEqual(f.maxY, w.maxY + 0.5)
        if landscape {
            XCTAssertEqual(f.width / s, 185, accuracy: 16, "landscape tool row is not the phone row (185 pt, measured on the Pro Max) x \(s): \(f)")          // phone row ~185 pt wide; iPad the same x scale
            XCTAssertGreaterThan(f.minX, w.midX, "tool row left the right column: \(f)")
            if isPad { XCTAssertEqual(f.maxX, w.maxX - 16 * s, accuracy: 40, "column is not at the right edge: \(f)") }
        } else {
            XCTAssertEqual(f.width / s, 290, accuracy: 16, "bottom tool row is not the phone row (290 pt, measured on the Pro Max) x \(s): \(f)")
            XCTAssertEqual(f.midX, w.midX, accuracy: 16, "tool row is not centred: \(f)")
            XCTAssertGreaterThan(f.minY, w.midY, "tool row left the bottom: \(f)")
            let p = el(app, "bath-progress").frame          // the progress bar stays full width
            XCTAssertEqual(p.width, w.width - 32 - 48, accuracy: 2, "progress bar changed: \(p)")
        }
        if isPad { XCTAssertGreaterThan(f.height, 60 * s, "tool row is not iPad size: \(f)") }
        app.terminate()
    }
    @MainActor func testBathToolsUpright() { checkBath(landscape: false) }
    @MainActor func testBathToolsSideways() { checkBath(landscape: true) }

    private func checkCard(landscape: Bool) {
        let app = launch(["-BlobGameDemo", "soapcard", "-SoapOwned", "mintsoap,honeysoap"], landscape: landscape)
        let card = el(app, "soap-card")
        XCTAssertTrue(card.waitForExistence(timeout: 90), "soap card missing")
        let w = app.windows.firstMatch.frame, s = scale(w)
        let f = card.frame
        let tile = max(88, min(landscape ? 108 : 112, (w.width - 32 - 28 - 16) / 3))
        XCTAssertEqual(f.width, (3 * tile + 12 + 24) * s, accuracy: 0.08 * (3 * tile + 36) * s,          // (the scale comes from the measured HUD view, a little under the window on a sideways iPad)
                        "soap card width is not the phone width x \(s): \(f)")
        XCTAssertEqual(f.midX, w.midX, accuracy: 16, "soap card is not centred: \(f)"); XCTAssertEqual(f.midY, w.midY, accuracy: 16, "soap card is not centred: \(f)")
        XCTAssertGreaterThanOrEqual(f.minX, 0); XCTAssertLessThanOrEqual(f.maxX, w.maxX + 0.5); XCTAssertGreaterThanOrEqual(f.minY, 0); XCTAssertLessThanOrEqual(f.maxY, w.maxY + 0.5)
        app.terminate()
    }
    @MainActor func testSoapCardUpright() { checkCard(landscape: false) }
    @MainActor func testSoapCardSideways() { checkCard(landscape: true) }

    /// A whole bath: soap, rinse, shine, Done (scripted scrubs, the player taps Next).
    @MainActor func testWholeBathUpright() {
        let app = launch(["-BlobGameDemo", "gclean", "-BathHold", "1", "-BathSpeed", "4"], landscape: false)
        XCTAssertTrue(el(app, "bath-toolbar").waitForExistence(timeout: 90), "bath missing")
        var nexts = 0
        for _ in 0..<6 {
            let next = el(app, "bath-next"), done = el(app, "bath-done")
            if done.waitForExistence(timeout: 1) { break }
            if next.waitForExistence(timeout: 120) { next.tap(); nexts += 1 }
        }
        let done = el(app, "bath-done")
        XCTAssertTrue(done.waitForExistence(timeout: 60), "never reached Done after \(nexts) Next taps")
        XCTAssertEqual(nexts, 3, "expected soap, rinse, shine")
        done.tap()
        XCTAssertTrue(waitGone(el(app, "bath-toolbar")), "bath did not end")
        app.terminate()
    }
    private func waitGone(_ e: XCUIElement) -> Bool { e.waitForNonExistence(timeout: 30) }
}
