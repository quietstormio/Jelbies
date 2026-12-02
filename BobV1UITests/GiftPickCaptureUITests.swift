//
//  GiftPickCaptureUITests.swift
//  The Spring's Welcome Gift pick step (three personalities, the card, the button): a picture before and after a pick, to GIFT_SHOTS. GIFT_LANDSCAPE=1 runs it on its side.
//

import XCTest

final class GiftPickCaptureUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    func testGiftPickStep() {
        let env = ProcessInfo.processInfo.environment
        let dir = env["GIFT_SHOTS"] ?? NSTemporaryDirectory() + "gift"
        let land = env["GIFT_LANDSCAPE"] == "1"
        let app = XCUIApplication()
        app.launchArguments += ["-SkipIntro", "1", "-Mute", "1", "-ClockHour", "12", "-TipsReset", "1", "-BlobNoWander", "1"]          // a fresh container: menu, opening, the Spring
        XCUIDevice.shared.orientation = land ? .landscapeLeft : .portrait
        app.launch()
        func el(_ id: String) -> XCUIElement { app.descendants(matching: .any).matching(identifier: id).firstMatch }
        func tap(_ e: XCUIElement) { let f = e.frame; app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: f.midX, dy: f.midY)).tap() }
        let start = el("menu-start")
        XCTAssertTrue(start.waitForExistence(timeout: 90), "no main menu: the container is not fresh")
        sleep(2); tap(start)
        let skip = el("opening-skip")
        _ = skip.waitForExistence(timeout: 40); sleep(3)
        if skip.exists { tap(skip) }
        sleep(8)          // the species page: its button is the brown pill at the bottom
        let meet = app.buttons.matching(NSPredicate(format: "label ENDSWITH 'free'")).firstMatch
        XCTAssertTrue(meet.waitForExistence(timeout: 20)); tap(meet)
        sleep(6)
        shot(app, "pick_a_nothing_selected", dir)
        let cand = app.buttons["adopt-cand-1"]
        if cand.waitForExistence(timeout: 10) { tap(cand) }
        sleep(4)
        shot(app, "pick_b_selected", dir)
    }

    private func shot(_ app: XCUIApplication, _ name: String, _ dir: String) {
        try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        try? app.windows.firstMatch.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: "\(dir)/\(name).png"))
    }
}
