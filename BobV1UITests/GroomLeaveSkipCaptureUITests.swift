//
//  GroomLeaveSkipCaptureUITests.swift
//  bath-skip-r1 capture aid: the REAL app at the Jelly Spa; the "Skip" pill shows while they cheer at the door, a tap goes straight to the fade home.
//  Saves screenshots to GROOM_SKIP_OUT (TEST_RUNNER_GROOM_SKIP_OUT). Skips without it.
//

import XCTest

final class GroomLeaveSkipCaptureUITests: XCTestCase {
    private var out: String { ProcessInfo.processInfo.environment["GROOM_SKIP_OUT"] ?? "" }

    @MainActor private func run(_ o: UIDeviceOrientation, _ tag: String) throws {
        try XCTSkipIf(out.isEmpty, "GROOM_SKIP_OUT not set")
        try? FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)
        XCUIDevice.shared.orientation = o
        let app = XCUIApplication()
        app.launchArguments += ["-SetRoster", "bob", "-MainMenu", "0", "-Intro", "0", "-Jelbies.started.v1", "YES",
                                "-BlobDrops.v1", "1024", "-BlobNoWander", "1", "-ClockHour", "12", "-GroomAuto", "visit"]
        app.launch()
        sleep(5)
        let skip = app.buttons["groom-leave-skip"]
        func shot(_ n: String) { try? XCUIScreen.main.screenshot().image.pngData()?.write(to: URL(fileURLWithPath: "\(out)/\(tag)_\(n).png")) }
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()          // (the street's tap-to-skip: on to the door)
        XCTAssertTrue(skip.waitForExistence(timeout: 40), "the Skip pill shows while they cheer at the door")
        sleep(3)
        shot("1_button")
        skip.tap()
        for k in 2...7 { shot("\(k)_after"); usleep(250_000) }
        sleep(2)
        shot("8_home")
        XCTAssertFalse(skip.exists, "Skip is gone once the fade home runs")
        app.terminate()
    }

    @MainActor func testPortrait() throws { try run(.portrait, "portrait") }
    @MainActor func testLandscape() throws { try run(.landscapeLeft, "landscape") }
}
