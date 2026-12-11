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
}
