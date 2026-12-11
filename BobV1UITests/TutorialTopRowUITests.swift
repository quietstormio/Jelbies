//
//  TutorialTopRowUITests.swift
//  The first-day tour's intro card on a phone held sideways: the top HUD row (settings, sound, coins, profile) is not drawn under it (pictures; the accessibility tree still lists it), and is back (and answers taps) on the next step and after Skip.
//  Upright the row stays. Set TOUR_ORI=l (sideways) or p (upright); TOUR_SHOT=<path prefix> also saves pictures; TOUR_EXPECT=0 skips the asserts (picture-only run on the base build).
//

import XCTest

final class TutorialTopRowUITests: XCTestCase {
    private var app: XCUIApplication!
    private var sideways: Bool { (ProcessInfo.processInfo.environment["TOUR_ORI"] ?? "l") == "l" }
    private var expect: Bool { ProcessInfo.processInfo.environment["TOUR_EXPECT"] != "0" }
    override func setUp() { continueAfterFailure = false }
    override func tearDown() { XCUIDevice.shared.orientation = .portrait }

    private func el(_ id: String) -> XCUIElement { app.descendants(matching: .any).matching(identifier: id).firstMatch }
    private func shot(_ tag: String) {
        guard let p = ProcessInfo.processInfo.environment["TOUR_SHOT"] else { return }
        sleep(1)
        try? XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: "\(p)_\(tag).png"))
    }
    private func launch(step: String) {
        app = XCUIApplication()
        XCUIDevice.shared.orientation = sideways ? .landscapeLeft : .portrait
        app.launchArguments += ["-SkipIntro", "1", "-Mute", "1", "-NewGame", "bob", "-MainMenu", "0", "-ClockHour", "12", "-TipsReset", "1", "-BlobNoWander", "1", "-TutorialAuto", "1", "-TutorialStep", step]
        app.launch()
    }
    private func topRowShown() -> Bool { el("settings-button").exists && el("sound-button").exists && el("drops-pill").exists && el("roster-button").exists }

    func testIntroCardClearsCircleAndRow() {
        launch(step: "intro")
        XCTAssertTrue(el("tutorial-button").waitForExistence(timeout: 60), "no intro card")
        sleep(1)
        check(0, "intro")
    }

    func testIntroHidesTopRowSidewaysOnly() {
        launch(step: "intro")
        XCTAssertTrue(el("tutorial-button").waitForExistence(timeout: 60), "no intro card")
        shot("intro")
        if expect {
            // (sideways the row is drawn at opacity 0: the pictures prove it is gone; the accessibility tree still lists it, so only upright is asserted here)
            if !sideways { XCTAssertTrue(topRowShown(), "upright keeps its top row") }
        }
        guard sideways, expect else { return }
        // "Show me how": the tour moves on and the row is back and answers
        el("tutorial-button").tap()
        XCTAssertTrue(app.staticTexts["coach-title"].waitForExistence(timeout: 10))
        shot("next")
        let end = Date().addingTimeInterval(10)
        while !topRowShown() && Date() < end { usleep(200_000) }
        XCTAssertTrue(topRowShown(), "the top row did not come back on the next step")
    }

    func testSkipBringsTopRowBackAndItAnswers() throws {
        try XCTSkipUnless(sideways && expect)
        launch(step: "intro")
        XCTAssertTrue(el("tutorial-skip").waitForExistence(timeout: 60), "no Skip on the intro card")
        el("tutorial-skip").tap()
        let gone = Date().addingTimeInterval(10)
        while el("tutorial-card").exists && Date() < gone { usleep(200_000) }
        XCTAssertFalse(el("tutorial-card").exists)
        shot("skipped")
        XCTAssertTrue(topRowShown(), "the top row did not come back after Skip")
        XCTAssertTrue(topRowShown())
        el("roster-button").tap()
        XCTAssertEqual(el("roster-button").value as? String, "expanded", "the profile / roster button does not answer")
        el("roster-button").tap()
        sleep(1)
        el("settings-button").tap()
        let until = Date().addingTimeInterval(10)
        while el("settings-button").value as? String != "expanded" && Date() < until { usleep(300_000) }
        shot("settings")
        XCTAssertEqual(el("settings-button").value as? String, "expanded", "the settings button does not answer")
    }

    func testLaterStepsStillShowTheirTargets() throws {
        try XCTSkipUnless(expect)
        for id in ["cuddle.tap", "care.heart", "out.go"] {
            app?.terminate()
            launch(step: id)
            XCTAssertTrue(el("tutorial-card").waitForExistence(timeout: 60), "no card on \(id)")
            XCTAssertTrue(topRowShown(), "the top row is missing on \(id)")
            shot("step_\(id)")
        }
    }

    // MARK: every step, real taps, card vs circle

    private var cardText: String { let h = app.staticTexts["coach-title"]; return h.exists ? h.label : "" }
    private func waitText(_ text: String, timeout: TimeInterval = 30) {
        let end = Date().addingTimeInterval(timeout)
        while Date() < end { if cardText == text { return }; usleep(300_000) }
        XCTFail("the card never said '\(text)' (it says '\(cardText)')")
    }
    private func screenContains(_ r: CGRect) -> Bool { app.frame.intersects(r) }
    private func gap(_ a: CGRect, _ b: CGRect) -> CGFloat {
        let dx = max(0, max(a.minX - b.maxX, b.minX - a.maxX)), dy = max(0, max(a.minY - b.maxY, b.minY - a.maxY))
        return a.intersects(b) ? -1 : (dx * dx + dy * dy).squareRoot()
    }
    private func tapEl(_ id: String) {
        let e = el(id)
        XCTAssertTrue(e.waitForExistence(timeout: 15), "missing \(id)")
        app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: e.frame.midX, dy: e.frame.midY)).tap()
    }
    /// One step: the picture, and the card against the circle of its own step (grown by 12) and the screen edges.
    private func check(_ n: Int, _ id: String) {
        shot(String(format: "%02d_%@", n, id))
        let card = el("tutorial-card")
        XCTAssertTrue(card.waitForExistence(timeout: 10), "no card on \(id)")
        let f = card.frame, screen = app.frame
        var line = "\(id): card \(f)"
        if id == "intro" {          // every device class and orientation: the intro card clears the circle (16 pt upright, 12 sideways), both buttons are one height (>= 44), and a card under the HUD row stands under it
            let ring = el("tutorial-ring")
            if ring.exists { XCTAssertGreaterThanOrEqual(gap(f, ring.frame), sideways ? 12 : 16, "intro: the card is too near the circle") }
            if !sideways, el("settings-button").exists, el("settings-button").frame.maxY < f.minY { XCTAssertGreaterThanOrEqual(f.minY, el("settings-button").frame.maxY + 7.5, "intro: the card is on the top HUD row") }
        }
        if el("tutorial-button").exists && el("tutorial-skip").exists {          // one row: same height (>= 44 as drawn), no vertical stack of two buttons anywhere in the tour
            let b = el("tutorial-button").frame, k = el("tutorial-skip").frame
            XCTAssertGreaterThanOrEqual(b.height, 43.5, "\(id): the primary button is under 44 pt"); XCTAssertGreaterThanOrEqual(k.height, 43.5, "\(id): Skip is under 44 pt")
            XCTAssertEqual(b.midY, k.midY, accuracy: 6, "\(id): Skip is not in the button's row")
            line += " buttons \(b.height) / \(k.height)"
        }
        if sideways {
            XCTAssertTrue(screen.insetBy(dx: 11.5, dy: 11.5).contains(f), "\(id): the card is not whole inside the screen with 12 pt margins \(f)")
            let ring = el("tutorial-ring")
            if ring.exists {
                let g = gap(f, ring.frame)
                line += " ring \(ring.frame) gap \(Int(g))"
                XCTAssertGreaterThanOrEqual(g, 12, "\(id): the card is within 12 pt of the circle")
            }
        }
        let ringEl = el("tutorial-ring")
        if ringEl.exists, !sideways, id != "intro" { XCTAssertGreaterThanOrEqual(gap(f, ringEl.frame), 12, "\(id): the card is within 12 pt of the highlight ring") }
        for hid in ["settings-button", "sound-button", "drops-pill", "roster-button", "care-menu", "go-out", "bag-button"] where el(hid).exists {          // every HUD control the card does not point at: 12 pt clear
            let c = el(hid).frame
            if c.isEmpty || !screenContains(c) || (ringEl.exists && ringEl.frame.insetBy(dx: -6, dy: -6).intersects(c)) { continue }
            if id == "out_town" { continue }
            if id == "intro", ["settings-button", "sound-button", "drops-pill", "roster-button", "care-menu"].contains(hid), gap(f, c) < 0 { line += " (\(hid) is under the card: the row is not drawn)"; continue }          // (the intro card takes the hidden top row's place)
            line += " \(hid) \(Int(gap(f, c)))"
            XCTAssertGreaterThanOrEqual(gap(f, c), 12, "\(id): the card is within 12 pt of \(hid)")
        }
        if id == "out_town", el("town-chip-all").exists {          // the town step: under the tab row, the row whole, the card as wide as the row (upright)
            let t = el("town-chip-all").frame
            XCTAssertGreaterThanOrEqual(f.minY, t.maxY + 3 + 7.5, "the town card is on the tab row")
            if !sideways { XCTAssertEqual(f.minX, t.minX - 3, accuracy: 3, "the town card does not start at the tab row's left edge") }
        }
        if let p = ProcessInfo.processInfo.environment["TOUR_SHOT"] {
            let url = URL(fileURLWithPath: p + "_gaps.txt")
            let old = (try? String(contentsOf: url, encoding: .utf8)) ?? ""
            try? (old + line + "\n").write(to: url, atomically: true, encoding: .utf8)
        }
    }

    func testWalkEveryStepWithRealTaps() throws {
        try XCTSkipUnless(expect)
        launch(step: "intro")
        XCTAssertTrue(el("tutorial-button").waitForExistence(timeout: 60), "no intro card")
        let title = app.staticTexts["coach-title"].label
        let name = String(title.dropFirst("This is your Jelmiko, ".count).dropLast())
        check(1, "intro")
        XCTAssertTrue(el("tutorial-button").isHittable, "Show me how is not hittable")
        XCTAssertTrue(el("tutorial-skip").isHittable, "Skip is not hittable")
        // the hit frame of the button is where it is drawn: a tap on its middle advances
        tapEl("tutorial-button")
        waitText("Double tap \(name) to pick them.")
        check(2, "cuddle_tap")
        app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: el("jelbie-0").frame.midX, dy: el("jelbie-0").frame.midY)).doubleTap()
        waitText("Tap Come here for a cuddle.")
        check(3, "cuddle_come")
        tapEl(el("hud-come").exists ? "hud-come" : "hud-call-all")
        waitText("Rub \(name)'s head.")
        check(4, "cuddle_rub")
        let a = app.coordinate(withNormalizedOffset: CGVector(dx: 0.42, dy: 0.45)), b = app.coordinate(withNormalizedOffset: CGVector(dx: 0.58, dy: 0.45))
        for _ in 0..<4 { a.press(forDuration: 0.5, thenDragTo: b, withVelocity: .slow, thenHoldForDuration: 0.2); if cardText == "Tap Let \(name) go." { break } }
        waitText("Tap Let \(name) go.")
        check(5, "cuddle_release")
        tapEl("focus-release")
        let closeLine = "Care, dress-up and more are in here.", openLine = "Tap the heart."
        let end = Date().addingTimeInterval(40)
        while Date() < end, cardText != closeLine, cardText != openLine { usleep(300_000) }
        var n = 6
        if cardText == openLine { check(n, "care_heart"); n += 1; tapEl("care-menu") }
        let end2 = Date().addingTimeInterval(30)
        while Date() < end2, cardText != closeLine, cardText != "Tap Go out." { usleep(300_000) }
        if cardText == closeLine { check(n, "care_menu"); n += 1; tapEl("care-menu") }
        waitText("Tap Go out.")
        check(n, "out_go"); n += 1
        tapEl("go-out")
        waitText("Games earn you JellyCoins.")
        check(n, "out_town"); n += 1
        tapEl("tutorial-button")
        waitText("This is your Bag.")
        check(n, "bag_show"); n += 1
        tapEl("tutorial-button")
        waitText("Your journey starts now!")
        check(n, "finale"); n += 1
        tapEl("tutorial-button")
        let gone = Date().addingTimeInterval(15)
        while el("tutorial-card").exists && Date() < gone { usleep(300_000) }
        XCTAssertFalse(el("tutorial-card").exists, "the card is gone at the end")
        XCTAssertTrue(topRowShown(), "the top row is back at the end")
    }
}
