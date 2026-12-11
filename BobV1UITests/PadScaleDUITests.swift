//
//  PadScaleDUITests.swift
//  iPad plain scale-ups (ipadD): the Town tile grid, the "Go home?" card and Home pill, the Jelly Spa picker and Skip pill, the arrange-room banner and buttons, the volleyball hint pill.
//  Frames are recorded (PADD_OUT/frames.txt, pictures too) and pinned: on an iPad each is the phone size times `HUDLayout.padCardScale` (1.25 on the 744 pt mini, 1.5 on the 13-inch), centred
//  where it was centred; on an iPhone every frame is the phone's own size.
//

import XCTest

final class PadScaleDUITests: XCTestCase {
    private let base = ["-SetRoster", "bob,pip,moss", "-MainMenu", "0", "-Intro", "0", "-SkipIntro", "1", "-Jelbies.started.v1", "YES", "-Jelbies.tutorial.state.v1", "done", "-Jelbies.tutorial.hungry.v1", "YES",
                        "-BlobDrops.v1", "1024", "-BlobNoWander", "1", "-ClockHour", "12", "-Mute", "1", "-TestAllSpeciesOff", "1", "-TestOpenCourseOff", "1", "-DayClock.offset.v1", "0", "-NeedsHappy", "1"]
        + ["shop", "town", "feed", "clean", "tricks", "book", "dress", "play", "spring", "park", "trophies", "race", "show", "volley", "camp", "powerup", "styles"].flatMap { ["-Jelbies.tip.\($0).v1", "YES"] }
    private var out: String { ProcessInfo.processInfo.environment["PADD_OUT"] ?? "" }
    private var tag: String { ProcessInfo.processInfo.environment["PADD_TAG"] ?? "run" }
    private var isPad: Bool { UIDevice.current.userInterfaceIdiom == .pad }

    private func launch(_ extra: [String], landscape: Bool) -> XCUIApplication {
        XCUIDevice.shared.orientation = landscape ? .landscapeLeft : .portrait
        let app = XCUIApplication()
        app.launchArguments += base + extra + ["-ForceOrientation", landscape ? "left" : "portrait"]
        app.launch()
        return app
    }
    private func el(_ app: XCUIApplication, _ id: String) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }
    private func window(_ app: XCUIApplication) -> CGRect { app.windows.firstMatch.frame }
    /// The card scale the app uses for this window.
    private func scale(_ app: XCUIApplication) -> CGFloat {
        guard isPad else { return 1 }
        let short = min(window(app).width, window(app).height)
        return min(1.5, max(1, 1.25 + (short - 744) / (1032 - 744) * 0.25))
    }
    private func shot(_ name: String) {
        guard !out.isEmpty else { return }
        try? FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)
        try? XCUIScreen.main.screenshot().image.pngData()?.write(to: URL(fileURLWithPath: "\(out)/\(tag)_\(name).png"))
    }
    private func rec(_ app: XCUIApplication, _ name: String, _ f: CGRect) {
        guard !out.isEmpty else { return }
        let w = window(app)
        let line = "\(tag) \(name) x=\(f.minX) y=\(f.minY) w=\(f.width) h=\(f.height) window=\(w.width)x\(w.height) scale=\(scale(app))\n"
        if let h = FileHandle(forWritingAtPath: "\(out)/frames.txt") { h.seekToEndOfFile(); h.write(line.data(using: .utf8)!); try? h.close() }
        else { try? line.write(toFile: "\(out)/frames.txt", atomically: true, encoding: .utf8) }
    }
    private func near(_ a: CGFloat, _ b: CGFloat, _ tol: CGFloat, _ msg: String) { XCTAssertEqual(a, b, accuracy: tol, msg) }

    // MARK: 1. Town

    private func checkTown(landscape: Bool) {
        let app = launch(["-StoreOpen", "town"], landscape: landscape)
        let shop = el(app, "town-shop")
        XCTAssertTrue(shop.waitForExistence(timeout: 60), "town missing"); sleep(4)
        shot("town_\(landscape ? "l" : "p")")
        let s = scale(app)
        rec(app, "town-shop", shop.frame); rec(app, "town-screen", el(app, "town-screen").frame)
        if isPad { XCTAssertGreaterThanOrEqual(shop.frame.width, 170 * s - 1, "tile narrower than the scaled minimum \(shop.frame)") }
        else { XCTAssertLessThanOrEqual(shop.frame.width, 230, "phone tile changed \(shop.frame)") }
        app.terminate()
    }
    @MainActor func testTownUpright() { checkTown(landscape: false) }
    @MainActor func testTownSideways() { checkTown(landscape: true) }

    // MARK: 2 + 3. Race: Home pill, "Go home?" card

    private func checkForfeit(landscape: Bool) {
        let app = launch(["-StoreOpen", "track"], landscape: landscape)
        let race = el(app, "track-race")
        XCTAssertTrue(race.waitForExistence(timeout: 60), "race lobby missing"); sleep(3); race.tap()
        let home = el(app, "forfeit-home")
        XCTAssertTrue(home.waitForExistence(timeout: 150), "Home pill missing")
        for _ in 0..<60 where home.frame.width < 10 { sleep(1) }
        sleep(3)
        let s = scale(app), w = window(app)
        shot("racepill_\(landscape ? "l" : "p")")
        rec(app, "forfeit-home", home.frame)
        near(home.frame.height, 44 * s, 1.5, "Home pill height \(home.frame)")
        home.tap()
        let card = el(app, "forfeit-card")
        XCTAssertTrue(card.waitForExistence(timeout: 10), "card missing"); sleep(1)
        shot("forfeitcard_\(landscape ? "l" : "p")")
        rec(app, "forfeit-card", card.frame); rec(app, "forfeit-keep", el(app, "forfeit-keep").frame); rec(app, "forfeit-go", el(app, "forfeit-go").frame)
        if isPad {
            XCTAssertGreaterThanOrEqual(card.frame.width, 340 * s - 2, "card not scaled \(card.frame)")
            if !landscape { near(card.frame.midX, w.midX, 2, "card not centred across \(card.frame) in \(w)"); near(card.frame.midY, w.midY, 12, "card not centred down \(card.frame) in \(w)") }
        } else { XCTAssertLessThanOrEqual(card.frame.width, 340, "phone card changed \(card.frame)") }
        app.terminate()
    }
    @MainActor func testForfeitUpright() { checkForfeit(landscape: false) }
    @MainActor func testForfeitSideways() { checkForfeit(landscape: true) }

    // MARK: 4. Jelly Spa picker, 5. Skip pill

    private func checkSpaPicker(landscape: Bool) {
        let app = launch(["-GroomAuto", "picker"], landscape: landscape)
        let card = el(app, "groom-picker")
        XCTAssertTrue(card.waitForExistence(timeout: 60), "picker missing"); sleep(4)
        shot("spapicker_\(landscape ? "l" : "p")")
        let s = scale(app), w = window(app)
        rec(app, "groom-picker", card.frame); rec(app, "groom-cancel", el(app, "groom-cancel").frame)
        if isPad {
            near(card.frame.midX, w.midX, 2, "picker not centred \(card.frame)")
            XCTAssertLessThanOrEqual(card.frame.maxX, w.maxX + 0.5, "picker wider than the window \(card.frame)"); XCTAssertLessThanOrEqual(card.frame.maxY, w.maxY + 0.5)
            XCTAssertGreaterThanOrEqual(el(app, "groom-cancel").frame.height, 44 * s - 2.5, "Not now not scaled")
        }
        app.terminate()
    }
    @MainActor func testSpaPickerUpright() { checkSpaPicker(landscape: false) }
    @MainActor func testSpaPickerSideways() { checkSpaPicker(landscape: true) }

    private func checkSpaSkip(landscape: Bool) {
        let app = launch(["-GroomAuto", "visit"], landscape: landscape)
        sleep(6)
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()          // (the street's tap-to-skip: on to the door)
        let skip = el(app, "groom-leave-skip")
        XCTAssertTrue(skip.waitForExistence(timeout: 60), "Skip pill missing"); sleep(3)
        shot("spaskip_\(landscape ? "l" : "p")")
        let s = scale(app), w = window(app)
        rec(app, "groom-leave-skip", skip.frame)
        near(skip.frame.height, 44 * s, 1.5, "Skip pill height \(skip.frame)")
        if !landscape { near(skip.frame.midX, w.midX, 2, "Skip pill not centred \(skip.frame) in \(w)") }
        app.terminate()
    }
    @MainActor func testSpaSkipUpright() { checkSpaSkip(landscape: false) }
    @MainActor func testSpaSkipSideways() { checkSpaSkip(landscape: true) }

    // MARK: 6. Arrange room

    private func checkArrange(landscape: Bool) {
        let app = launch(["-StoreSeed", "1", "-StoreDecor", "1", "-ArrangeDemo", "1"], landscape: landscape)
        let done = app.buttons["Done"].firstMatch
        XCTAssertTrue(done.waitForExistence(timeout: 90), "arrange mode missing"); sleep(6)
        shot("arrange_\(landscape ? "l" : "p")")
        let s = scale(app), w = window(app)
        let next = app.buttons["Next piece"].firstMatch, banner = app.staticTexts["Arrange the room"].firstMatch
        rec(app, "arrange-done", done.frame); rec(app, "arrange-next", next.frame); rec(app, "arrange-selected", banner.frame)
        near(done.frame.height, 52 * s, 1.5, "Done height \(done.frame)")
        near(next.frame.height, 48 * s, 1.5, "Pick a piece height \(next.frame)")
        XCTAssertLessThanOrEqual(done.frame.maxY, w.maxY + 0.5); XCTAssertGreaterThanOrEqual(banner.frame.minY, 0)
        let pick = next.frame.union(done.frame); near(pick.midX, w.midX, 40, "bottom controls not centred \(pick) in \(w)")
        app.terminate()
    }
    @MainActor func testArrangeUpright() { checkArrange(landscape: false) }
    @MainActor func testArrangeSideways() { checkArrange(landscape: true) }

    // MARK: 7. Volleyball hint pill

    private func checkVolley(landscape: Bool) {
        let app = launch(["-StartVolley", "1"], landscape: landscape)
        let hint = app.staticTexts["Hold the left side to move"].firstMatch
        XCTAssertTrue(hint.waitForExistence(timeout: 180), "hint pill missing"); sleep(2)
        shot("volleyhint_\(landscape ? "l" : "p")")
        let s = scale(app)
        rec(app, "volley-hint", hint.frame)
        near(hint.frame.height, 14.4 * s, 1.5, "hint text size \(hint.frame)")
        app.terminate()
    }
    @MainActor func testVolleyHintUpright() { checkVolley(landscape: false) }
    @MainActor func testVolleyHintSideways() { checkVolley(landscape: true) }
}
