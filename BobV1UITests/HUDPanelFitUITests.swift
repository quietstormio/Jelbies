//
//  HUDPanelFitUITests.swift
//  HUD panels (Sound, Siri & Lock Screen, roster) never drag the HUD with them or cover the pink heart: the top pills and the heart keep the very
//  same frames with a panel open as closed, each panel stays inside the screen, and the heart stays tappable. Run upright and sideways.
//

import XCTest

final class HUDPanelFitUITests: XCTestCase {
    private func launch(_ orient: UIDeviceOrientation) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments += ["-Mute", "1", "-SetRoster", "bob,pip,moss", "-MainMenu", "0", "-SkipIntro", "1", "-Jelbies.started.v1", "YES", "-BlobNoWander", "1", "-ClockHour", "12", "-Jelbies.tutorial.state.v1", "done", "-Jelbies.firstDayTour.done.v1", "YES"]
        app.launch()
        XCUIDevice.shared.orientation = orient
        sleep(6)
        return app
    }
    private func el(_ app: XCUIApplication, _ id: String) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }
    /// Frames equal within 3 pt (a pill may breathe by a point or two; a panel dragging the HUD moves it by tens).
    private func assertSame(_ a: [CGRect], _ b: [CGRect], _ msg: String, line: UInt = #line) {
        XCTAssertEqual(a.count, b.count, msg, line: line)
        for (x, y) in zip(a, b) { XCTAssertTrue(abs(x.minX - y.minX) <= 3 && abs(x.minY - y.minY) <= 3 && abs(x.width - y.width) <= 3 && abs(x.height - y.height) <= 3, "\(msg): \(x) vs \(y)", line: line) }
    }
    private let hudIds = ["settings-button", "sound-button", "roster-button", "care-menu"]

    private func check(_ orient: UIDeviceOrientation) {
        let app = launch(orient)
        let screen = app.windows.firstMatch.frame
        for id in hudIds { XCTAssertTrue(el(app, id).waitForExistence(timeout: 10), id) }
        let before = hudIds.map { el(app, $0).frame }

        el(app, "sound-button").tap(); sleep(1)
        let sound = el(app, "sound-panel")
        XCTAssertTrue(sound.waitForExistence(timeout: 5))
        XCTAssertTrue(screen.insetBy(dx: -1, dy: -1).contains(sound.frame), "sound panel \(sound.frame) inside \(screen)")
        assertSame(hudIds.map { el(app, $0).frame }, before, "HUD frames moved with the sound panel open")
        XCTAssertFalse(sound.frame.intersects(el(app, "care-menu").frame.insetBy(dx: 8, dy: 8)), "sound panel covers the heart")
        let extras = app.buttons["Siri and Lock Screen"].firstMatch
        if !extras.waitForExistence(timeout: 3) { XCTFail(app.debugDescription); return }
        var tries = 0
        while !extras.isHittable && tries < 4 {          // drag from the title text (a slider under the finger would take the drag)
            let t = app.staticTexts["Sound"].firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            t.press(forDuration: 0.1, thenDragTo: t.withOffset(CGVector(dx: 0, dy: -200))); tries += 1; sleep(1)
        }
        XCTAssertTrue(screen.insetBy(dx: -1, dy: -1).contains(extras.frame), "the Siri row scrolls into view inside the panel")
        extras.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap(); sleep(1)
        let panel = el(app, "extras-panel")
        XCTAssertTrue(panel.waitForExistence(timeout: 5))
        XCTAssertTrue(screen.insetBy(dx: -1, dy: -1).contains(panel.frame), "extras panel \(panel.frame) inside \(screen)")
        assertSame(hudIds.map { el(app, $0).frame }, before, "HUD frames moved with the Siri panel open")
        XCTAssertFalse(panel.frame.intersects(el(app, "care-menu").frame.insetBy(dx: 8, dy: 8)), "Siri panel covers the heart")
        app.terminate()
    }

    private func checkRoster(_ orient: UIDeviceOrientation) {
        let app = launch(orient)
        let screen = app.windows.firstMatch.frame
        let before = hudIds.map { el(app, $0).frame }
        el(app, "roster-button").tap(); sleep(1)
        let panel = el(app, "roster-panel")
        XCTAssertTrue(panel.waitForExistence(timeout: 5))
        XCTAssertTrue(screen.insetBy(dx: -1, dy: -1).contains(panel.frame), "roster panel \(panel.frame) inside \(screen)")
        let heart = el(app, "care-menu").frame
        XCTAssertTrue(panel.frame.maxY <= heart.minY + 0.5 || panel.frame.maxX <= heart.minX + 0.5, "roster panel clear of the heart \(heart)")
        if orient != .portrait { for id in 0..<3 { let c = el(app, "roster-card-\(id)").frame; XCTAssertTrue(c.minY >= 0 && c.maxY <= screen.maxY - 4 && c.maxY <= heart.maxY, "roster card \(id) shows whole without scrolling sideways: \(c) on \(screen)") } }
        assertSame([el(app, "settings-button").frame, el(app, "care-menu").frame], [before[0], before[3]], "HUD frames moved with the roster open")
        app.terminate()
    }

    /// The care menu's strips and the panels must not fight over the HUD: the same frames with or without a Sound panel open / close first.
    private func careFrames(viaSound: Bool, _ orient: UIDeviceOrientation) -> [CGRect] {
        let app = launch(orient)
        if viaSound {
            el(app, "sound-button").tap(); sleep(1)
            let close = app.buttons["Close sound settings"].firstMatch
            if close.waitForExistence(timeout: 3) { close.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap() }; sleep(1)
        }
        el(app, "care-menu").tap(); sleep(1)
        let tricks = el(app, "voice-tricks")
        if tricks.exists, tricks.isHittable { tricks.tap(); sleep(1) }
        let f = hudIds.map { el(app, $0).frame } + [el(app, "voice-tricks").frame]
        app.terminate()
        return f
    }
    @MainActor func testSoundThenCareMenuFramesUnchangedPortrait() { assertSame(careFrames(viaSound: true, .portrait), careFrames(viaSound: false, .portrait), "care menu frames after the Sound panel") }
    @MainActor func testSoundThenCareMenuFramesUnchangedLandscape() { assertSame(careFrames(viaSound: true, .landscapeLeft), careFrames(viaSound: false, .landscapeLeft), "care menu frames after the Sound panel") }

    @MainActor func testSoundAndSiriPortrait() { check(.portrait) }
    @MainActor func testSoundAndSiriLandscape() { check(.landscapeLeft) }
    @MainActor func testRosterPortrait() { checkRoster(.portrait) }
    @MainActor func testRosterLandscape() { checkRoster(.landscapeLeft) }
}
