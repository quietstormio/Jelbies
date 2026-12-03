//
//  SpringRareGlowCaptureUITests.swift
//  Capture aid, not a regression test (skips without SPRING_OUT): opens the Jelly Spring ("more", or the Welcome Gift with SPRING_MODE=first) on SPRING_PAGE,
//  optionally on a forced rare day (SPRING_RARE=1 -> `-RareDay 1`), rotated to SPRING_ORIENT (portrait | landscape), and writes SPRING_NAME.png into SPRING_OUT.
//  SPRING_HOLD = seconds to keep the page up afterwards (a recording runs outside).
//

import XCTest

final class SpringRareGlowCaptureUITests: XCTestCase {
    private var env: [String: String] { ProcessInfo.processInfo.environment }

    @MainActor func testCapture() throws {
        guard let out = env["SPRING_OUT"], !out.isEmpty else { throw XCTSkip("SPRING_OUT not set") }
        try? FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)
        let first = env["SPRING_MODE"] == "first"
        let app = XCUIApplication()
        app.launchArguments += ["-NewGame", "lavender", "-NewGameCoins", "10000", "-Mute", "1", "-MainMenu", "0", "-Intro", "0", "-ClockHour", "12",
                                "-PickerMode", first ? "first" : "more", "-PickerPage", env["SPRING_PAGE"] ?? "0"]
        if env["SPRING_RARE"] == "1" { app.launchArguments += ["-RareDay", "1"] }
        if let f = env["SPRING_FLAG"], !f.isEmpty { app.launchArguments += f.split(separator: " ").map(String.init) }
        if env["SPRING_ORIENT"] == "landscape" { XCUIDevice.shared.orientation = .landscapeLeft } else { XCUIDevice.shared.orientation = .portrait }
        app.launch()
        let skip = app.buttons["Skip"]
        if skip.waitForExistence(timeout: 2) { skip.tap() }
        XCTAssertTrue(app.buttons["Next Jelmiko"].waitForExistence(timeout: 60))
        let gotIt = app.buttons["Got it"]; if gotIt.waitForExistence(timeout: 2) { gotIt.tap() }
        sleep(4)
        let name = env["SPRING_NAME"] ?? "shot"
        try? XCUIScreen.main.screenshot().image.pngData()?.write(to: URL(fileURLWithPath: "\(out)/\(name).png"))
        sleep(UInt32(env["SPRING_HOLD"] ?? "0") ?? 0)
        app.terminate()
    }
}
