//
//  ShowSpacingCaptureUITests.swift
//  spacing-show-r1 capture aid (skips without SPACING_OUT / TEST_RUNNER_SPACING_OUT): the Jelly Show lobby (Studio) in the owner's state (Dress up opened once, so the
//  "Gold edge" caption shows), portrait and landscape. SPACING_PHASE = before / after names the files; SPACING_TAG names the device.
//

import XCTest

final class ShowSpacingCaptureUITests: XCTestCase {
    private var out: String { ProcessInfo.processInfo.environment["SPACING_OUT"] ?? "" }
    private var phase: String { ProcessInfo.processInfo.environment["SPACING_PHASE"] ?? "run" }
    private var tag: String { ProcessInfo.processInfo.environment["SPACING_TAG"] ?? "dev" }
    private func shot(_ name: String) {
        try? FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)
        try? XCUIScreen.main.screenshot().image.pngData()?.write(to: URL(fileURLWithPath: "\(out)/lobby_\(phase)_\(tag)_\(name).png"))
    }
    private func el(_ app: XCUIApplication, _ id: String) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }

    private func lobby(landscape: Bool) throws {
        try XCTSkipIf(out.isEmpty, "SPACING_OUT not set")
        XCUIDevice.shared.orientation = landscape ? .landscapeLeft : .portrait
        let app = XCUIApplication()
        app.launchArguments += ["-SetRoster", "pip,moss,lavender", "-MainMenu", "0", "-Intro", "0", "-BlobDrops.v1", "1024", "-BlobNoWander", "1", "-ClockHour", "12", "-Mute", "1", "-LobbySeed", "reset dress", "-LobbyAuto", "show"]
        if landscape { app.launchArguments += ["-ForceOrientation", "left"] }
        app.launch()
        XCTAssertTrue(el(app, "rank-pond").waitForExistence(timeout: 60))
        sleep(6)
        let gotIt = app.buttons["Got it"]; if gotIt.exists { gotIt.tap(); sleep(1) }
        shot(landscape ? "land_a_fresh" : "port_a_fresh")
        el(app, "studio-dress").tap(); sleep(2)
        if el(app, "dressup-back").waitForExistence(timeout: 5) { el(app, "dressup-back").tap(); sleep(2) }
        shot(landscape ? "land_b_dressed" : "port_b_dressed")
        if !landscape {          // the bottom of the scroll (the Show-ready tip line)
            app.swipeUp(); sleep(1); shot("port_c_scrolled")
        }
        el(app, "rank-pond").tap(); sleep(1)
        shot(landscape ? "land_d_hint" : "port_d_hint")
        app.terminate()
        XCUIDevice.shared.orientation = .portrait
    }
    @MainActor func testLobbyPortrait() throws { try lobby(landscape: false) }
    @MainActor func testLobbyLandscape() throws { try lobby(landscape: true) }
}
