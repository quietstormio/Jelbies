//
//  ToyPickerUITests.swift
//  toy-fix-r1 (G1): the Play row's toy strip must be fully on screen (not clipped by the care menu's column), start at the first toy, and scroll when it
//  overflows, so every owned toy can be picked: 1..6 toys, upright and landscape. Each toy is tapped in turn and Play must start (the Done button shows).
//
import XCTest

final class ToyPickerUITests: XCTestCase {
    private let ids = ["ball-ball", "ball-soccerball", "ball-soccernet", "ball-beachball", "ball-footbag", "bubbleWand"]
    private var out: String { ProcessInfo.processInfo.environment["TOYFIX_OUT"] ?? "" }

    private func launch(owned n: Int) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments += ["-NewGame", "bob", "-MainMenu", "0", "-AutoContinue", "1", "-Intro", "0", "-Mute", "1", "-ClockHour", "12",
                                "-PlayDemo", "2", "-PlayDemoToys", "\(n)", "-ToyMenuIdle", "600"]
        app.launch()
        return app
    }
    private func shot(_ name: String) {
        guard !out.isEmpty else { return }
        try? XCUIScreen.main.screenshot().image.pngData()?.write(to: URL(fileURLWithPath: "\(out)/\(name).png"))
    }
    private func tipsAway(_ app: XCUIApplication) { let b = app.buttons["tip-got-it"]; for _ in 0..<3 where b.waitForExistence(timeout: 2) { b.tap() } }

    /// The toy strip itself: of the scroll views holding the first toy (the care menu's column holds it too) the smallest.
    private func stripView(_ app: XCUIApplication) -> XCUIElement {
        let all = app.scrollViews.containing(.button, identifier: "play-toy-ball-ball").allElementsBoundByIndex
        return all.min { $0.frame.height < $1.frame.height } ?? app.scrollViews.firstMatch
    }

    /// Swipe the strip toward its end until the card can be hit (a strip that overflows scrolls).
    private func reveal(_ card: XCUIElement, in app: XCUIApplication) {
        var tries = 0
        while !onScreen(card, app) && tries < 12 {
            let strip = stripView(app)
            let leftOf = card.exists && card.frame.minX < strip.frame.minX          // (scrolled past it: back the other way)
            let a = strip.coordinate(withNormalizedOffset: CGVector(dx: leftOf ? 0.3 : 0.7, dy: 0.5)), b = strip.coordinate(withNormalizedOffset: CGVector(dx: leftOf ? 0.7 : 0.3, dy: 0.5))
            a.press(forDuration: 0.05, thenDragTo: b, withVelocity: .slow, thenHoldForDuration: 0.3); tries += 1
        }
    }

    /// The card sits fully inside the window and inside the strip's own frame (the strip is a scroll view: what is inside its frame is what the finger can hit).
    private func onScreen(_ card: XCUIElement, _ app: XCUIApplication) -> Bool {
        let screen = app.windows.firstMatch.frame
        let strip = stripView(app)
        guard card.exists, strip.exists else { return false }
        return screen.contains(card.frame) && strip.frame.insetBy(dx: -1, dy: -1).contains(card.frame)
    }

    /// Open the strip owning `n` toys; every card exists, sits fully inside the screen once scrolled to, and the FIRST card is hittable with no scrolling.
    @MainActor private func checkStrip(owned n: Int, tag: String) {
        let app = launch(owned: n)
        let first = app.buttons["play-toy-\(ids[0])"]
        XCTAssertTrue(first.waitForExistence(timeout: 240), "no first toy for \(n) owned")
        tipsAway(app)
        sleep(2)
        tipsAway(app)
        shot("\(tag)_n\(n)_open")
        let screen = app.windows.firstMatch.frame
        XCTAssertTrue(onScreen(first, app), "n=\(n): the first toy is not on screen at the start of the strip \(first.frame)")
        XCTAssertGreaterThanOrEqual(first.frame.minX, screen.minX, "n=\(n): the first card starts off screen")
        if n == 6, !out.isEmpty { try? app.debugDescription.write(toFile: "\(out)/\(tag)_n6_hierarchy.txt", atomically: true, encoding: .utf8) }
        for id in ids.prefix(n) {
            let card = app.buttons["play-toy-\(id)"]
            XCTAssertTrue(card.exists, "n=\(n): \(id) is missing")
            reveal(card, in: app)
            XCTAssertTrue(onScreen(card, app), "n=\(n): \(id) is not fully on screen inside the strip \(card.frame) strip \(stripView(app).frame) strips \(app.scrollViews.containing(.button, identifier: "play-toy-ball-ball").allElementsBoundByIndex.map { $0.frame })")
        }
        app.terminate()
    }

    @MainActor func testStripOneToSixUpright() {
        continueAfterFailure = true
        XCUIDevice.shared.orientation = .portrait
        for n in 1...6 { checkStrip(owned: n, tag: "up") }
    }

    @MainActor func testStripOneToSixLandscape() {
        continueAfterFailure = true
        XCUIDevice.shared.orientation = .landscapeLeft
        for n in 1...6 { checkStrip(owned: n, tag: "land") }
        XCUIDevice.shared.orientation = .portrait
    }

    /// All six toys, one launch each: tap the card, Play starts (the Done button appears).
    @MainActor func testTapEachOfSixToysStartsPlay() {
        continueAfterFailure = true
        XCUIDevice.shared.orientation = .portrait
        for id in ids {
            let app = launch(owned: 6)
            let card = app.buttons["play-toy-\(id)"]
            XCTAssertTrue(card.waitForExistence(timeout: 240), "\(id) not in the strip")
            tipsAway(app)
            sleep(2)
            reveal(card, in: app)
            XCTAssertTrue(onScreen(card, app), "\(id) is not on screen \(card.frame)")
            shot("tap_\(id)_before")
            if card.isHittable { card.tap() } else { card.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.4)).tap() }          // (a card in a scroll view under a touch-watching gesture can report isHittable false while a finger hits it)
            let started = app.buttons["play-done"].waitForExistence(timeout: 30) || app.buttons["Bubble wand"].waitForExistence(timeout: 5)
            XCTAssertTrue(started, "\(id): Play did not start")
            sleep(3)
            shot("tap_\(id)_playing")
            app.terminate()
        }
    }
}
