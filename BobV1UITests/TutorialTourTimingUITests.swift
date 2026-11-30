//
//  TutorialTourTimingUITests.swift
//  The whole first-launch walkthrough on the real app with real taps, from the intro to the last card, no step jumps. Every action logs "[tuttest] tap <what>" (and the app logs "[tut] -> <step>"),
//  so the gap from an action to the next card is read from the simulator log (`log stream`), not from XCUI's slow queries. Pictures into TUT_OUT (TEST_RUNNER_TUT_OUT); TUT_CONFIG=landscape runs on its side.
//  Simulator only (the launch arguments are capture aids).
//

import XCTest

final class TutorialTourTimingUITests: XCTestCase {
    private var out = ""
    private var app: XCUIApplication!
    override func setUp() {
        continueAfterFailure = false
        out = ProcessInfo.processInfo.environment["TUT_OUT"] ?? NSTemporaryDirectory() + "tut"
        try? FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)
    }
    override func tearDown() { XCUIDevice.shared.orientation = .portrait }

    private func el(_ id: String) -> XCUIElement { app.descendants(matching: .any).matching(identifier: id).firstMatch }
    private func centre(_ e: XCUIElement) -> XCUICoordinate { let f = e.frame; return app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: f.midX, dy: f.midY)) }
    private var cardTitle: String { let h = app.staticTexts["coach-title"]; return h.exists ? h.label : "" }
    private func shot(_ n: String) { try? XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: out + "/\(n).png")) }
    private func waitTitle(_ pred: (String) -> Bool, _ what: String, timeout: TimeInterval = 30) -> String {
        let end = Date().addingTimeInterval(timeout)
        while Date() < end { let t = cardTitle; if pred(t) { return t }; usleep(40_000) }
        shot("FAIL_\(what)"); XCTFail("no card for \(what) (it says '\(cardTitle)')"); return ""
    }
    private func tap(_ id: String, _ what: String) {
        let e = el(id)
        XCTAssertTrue(e.waitForExistence(timeout: 15), "missing \(id)")
        centre(e).tap(); NSLog("[tuttest] tap %@", what)
    }

    func testWholeTourLive() {
        let landscape = ProcessInfo.processInfo.environment["TUT_CONFIG"] == "landscape"
        app = XCUIApplication()
        XCUIDevice.shared.orientation = landscape ? .landscapeLeft : .portrait
        let tag = landscape ? "land" : "port"
        app.launchArguments += ["-SkipIntro", "1", "-Mute", "1", "-NewGame", "bob", "-MainMenu", "0", "-ClockHour", "12", "-TipsReset", "1", "-BlobNoWander", "1", "-TutorialAuto", "1"]
        app.launch()
        let intro = waitTitle({ $0.hasPrefix("This is your Jelmiko, ") }, "intro", timeout: 90)
        let name = String(intro.dropFirst("This is your Jelmiko, ".count).dropLast())
        NSLog("[tuttest] card intro"); sleep(1); shot("\(tag)_01_intro")
        tap("tutorial-button", "intro-button")
        _ = waitTitle({ $0 == "Double tap \(name) to pick them." }, "cuddle.tap"); shot("\(tag)_02_cuddle_tap")
        centre(el("jelbie-0")).doubleTap(); NSLog("[tuttest] tap double-tap-jelmiko")
        _ = waitTitle({ $0 == "Tap Come here for a cuddle." }, "cuddle.come"); shot("\(tag)_03_come")
        tap(el("hud-come").exists ? "hud-come" : "hud-call-all", "come-here")
        _ = waitTitle({ $0 == "Rub \(name)'s head." }, "cuddle.rub", timeout: 40); shot("\(tag)_04_rub")
        let a = app.coordinate(withNormalizedOffset: CGVector(dx: 0.42, dy: 0.45)), b = app.coordinate(withNormalizedOffset: CGVector(dx: 0.58, dy: 0.45))
        for _ in 0..<5 { a.press(forDuration: 0.5, thenDragTo: b, withVelocity: .slow, thenHoldForDuration: 0.2); if cardTitle == "Tap Let \(name) go." { break } }
        _ = waitTitle({ $0 == "Tap Let \(name) go." }, "cuddle.release"); sleep(1); shot("\(tag)_05_release")
        XCTAssertTrue(el("focus-release").exists, "the Let go button is on screen under its spotlight")
        tap("focus-release", "let-go")
        let next = waitTitle({ $0 == "Tap the heart." || $0 == "Care, dress-up and more are in here." }, "after let-go")
        NSLog("[tuttest] card %@", next); sleep(1); shot("\(tag)_06_after_letgo")
        if next == "Tap the heart." { tap("care-menu", "heart-open"); _ = waitTitle({ $0 == "Care, dress-up and more are in here." }, "care.menu") }
        shot("\(tag)_07_menu")
        tap("care-menu", "heart-close")
        _ = waitTitle({ $0 == "Tap Go out." }, "out.go"); shot("\(tag)_08_goout")
        tap("go-out", "go-out")
        _ = waitTitle({ $0 == "Games earn you JellyCoins." }, "out.town"); sleep(1); shot("\(tag)_09_town_card")
        tap("tutorial-button", "town-got-it")
        _ = waitTitle({ $0 == "This is your Bag." }, "bag.show"); sleep(1); shot("\(tag)_10_bag")
        tap("tutorial-button", "bag-next")
        _ = waitTitle({ $0 == "Your journey starts now!" || $0 == "You're all set!" }, "finale"); sleep(3); shot("\(tag)_11_finale")
        XCTAssertFalse(el("town-screen").exists, "the walkthrough ends in the room")
        tap("tutorial-button", "lets-go")
        sleep(2)
        XCTAssertFalse(el("tutorial-card").exists, "the card is gone at the end")
        NSLog("[tuttest] DONE")
    }
}
