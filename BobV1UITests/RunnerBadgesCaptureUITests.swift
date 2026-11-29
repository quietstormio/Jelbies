//
//  RunnerBadgesCaptureUITests.swift
//  The Jelly Race lobby's runner badges: a tap on the crown or the trophy opens the explainer (the shared CoachCard) and never picks the tile.
//  Also a capture aid: with RB_OUT (TEST_RUNNER_RB_OUT) set it saves screenshots there.
//

import XCTest

final class RunnerBadgesCaptureUITests: XCTestCase {
    private var out: String { ProcessInfo.processInfo.environment["RB_OUT"] ?? "" }

    private func shot(_ name: String) {
        guard !out.isEmpty else { return }
        try? FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)
        try? XCUIScreen.main.screenshot().image.pngData()?.write(to: URL(fileURLWithPath: "\(out)/\(name).png"))
    }

    private func run(_ orientation: UIDeviceOrientation, _ tag: String) {
        XCUIDevice.shared.orientation = orientation
        let app = XCUIApplication()
        app.launchArguments += ["-SetRoster", "berry,pip,moss", "-MainMenu", "0", "-Intro", "0", "-BlobDrops.v1", "1024", "-LobbyAuto", "track", "-BlobNoWander", "1", "-RaceAllWon", "all", "-Mute", "1"]
        app.launch()
        XCTAssertTrue(app.descendants(matching: .any)["track-picker"].firstMatch.waitForExistence(timeout: 120))
        sleep(3)
        let got = app.buttons["tip-got-it"]
        if got.waitForExistence(timeout: 4) { got.tap(); sleep(1) }
        shot("\(tag)_0_lobby")
        let crowns = app.descendants(matching: .any).matching(identifier: "runner-crown-badge"), trophies = app.descendants(matching: .any).matching(identifier: "runner-trophy-badge")
        XCTAssertEqual(crowns.count, 3); XCTAssertEqual(trophies.count, 3)
        // the 44 pt hit area
        XCTAssertGreaterThanOrEqual(crowns.element(boundBy: 1).frame.width, 43.9); XCTAssertGreaterThanOrEqual(crowns.element(boundBy: 1).frame.height, 43.9)
        // a badge on the second (unselected) tile: the card opens and the selection stays on the first tile
        let tiles = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'who-'"))
        XCTAssertEqual(tiles.count, 3)
        XCTAssertTrue(tiles.element(boundBy: 0).isSelected); XCTAssertFalse(tiles.element(boundBy: 1).isSelected)
        crowns.element(boundBy: 1).tap()
        let card = app.descendants(matching: .any)["badge-explainer"].firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Grand Champion"].exists)
        sleep(1); shot("\(tag)_1_crown_other")
        app.descendants(matching: .any)["badge-explainer-dismiss"].firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.97)).tap()
        XCTAssertFalse(card.waitForExistence(timeout: 1))
        XCTAssertTrue(tiles.element(boundBy: 0).isSelected); XCTAssertFalse(tiles.element(boundBy: 1).isSelected, "the badge did not pick its tile")
        crowns.element(boundBy: 0).tap()
        XCTAssertTrue(card.waitForExistence(timeout: 5)); sleep(1); shot("\(tag)_2_crown")
        app.descendants(matching: .any)["badge-explainer-dismiss"].firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.97)).tap()
        trophies.element(boundBy: 0).tap()
        XCTAssertTrue(card.waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Course winner"].exists)
        sleep(1); shot("\(tag)_3_trophy")
        card.tap()
        XCTAssertFalse(card.waitForExistence(timeout: 1), "a tap on the card dismisses too")
        app.terminate()
    }

    @MainActor func testPortrait() { run(.portrait, "port") }
    @MainActor func testLandscape() { run(.landscapeLeft, "land") }
}
