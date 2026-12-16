//
//  ShowLookCaptureUITests.swift
//  show-look-r1 capture aid (skips without SHOWLOOK_OUT): the Look round from entry through the reveal and its "?" card, then a whole automatic Show shot every 2 s (the Trick turn chips, the Results).
//

import XCTest

final class ShowLookCaptureUITests: XCTestCase {
    private var out: String { ProcessInfo.processInfo.environment["SHOWLOOK_OUT"] ?? "" }
    private func shot(_ name: String) { try? XCUIScreen.main.screenshot().image.pngData()?.write(to: URL(fileURLWithPath: "\(out)/\(name).png")) }
    private func el(_ app: XCUIApplication, _ id: String) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }
    private func launch(auto: Bool) -> XCUIApplication {
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication()
        app.launchArguments += ["-SetRoster", "bob,pip,moss", "-MainMenu", "0", "-Intro", "0", "-Jelbies.started.v1", "YES", "-Jelbies.tutorial.state.v1", "done", "-Jelbies.tutorial.hungry.v1", "YES", "-BlobDrops.v1", "1024", "-BlobNoWander", "1", "-ClockHour", "12", "-TestAllSpeciesOff", "1", "-TestOpenCourseOff", "1", "-Jelbies.tip.show.v1", "YES", "-Mute", "1", "-SkipIntro", "1", "-AutoContinue", "1", "-ShowStart", "1", "-ShowDress", "partyHat,glitterShoes", "-ShowRank", "puddle"]
        if auto { app.launchArguments += ["-ShowAuto", "1"] }
        app.launch()
        return app
    }

    @MainActor func testLook() throws {
        try XCTSkipIf(out.isEmpty, "SHOWLOOK_OUT not set")
        try? FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)
        let app = launch(auto: false)
        XCTAssertTrue(el(app, "look-next").waitForExistence(timeout: 90))
        for i in 0..<12 { shot("look-\(String(format: "%02d", i))"); usleep(400_000) }
        el(app, "look-help").tap(); sleep(1)
        shot("help-card")
        app.buttons["Got It"].firstMatch.tap(); sleep(1)
        shot("help-closed")
        el(app, "look-next").tap(); sleep(2)
        shot("after-start")
        app.terminate()
    }

    /// The "?" card and the header's "?" sideways.
    @MainActor func testLookLandscape() throws {
        try XCTSkipIf(out.isEmpty, "SHOWLOOK_OUT not set")
        try? FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)
        let app = launch(auto: false)
        XCTAssertTrue(el(app, "look-next").waitForExistence(timeout: 90))
        XCUIDevice.shared.orientation = .landscapeLeft; sleep(3)
        shot("land-look")
        el(app, "look-help").tap(); sleep(1)
        shot("land-help-card")
        app.terminate()
    }

    @MainActor func testWholeShow() throws {
        try XCTSkipIf(out.isEmpty, "SHOWLOOK_OUT not set")
        try? FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)
        let app = launch(auto: true)
        let again = el(app, "results-again")
        let t0 = Date(); var i = 0
        while Date().timeIntervalSince(t0) < 540, !again.exists { shot("auto-\(String(format: "%03d", i))"); i += 1; sleep(2) }
        XCTAssertTrue(again.exists)
        sleep(4); shot("results")
        app.terminate()
    }
}
