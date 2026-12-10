//
//  BagTownLayoutUITests.swift
//  w1d-bagtown: small-phone layout of the places the sweep flagged. The Park picker is opened the REAL way (Go out, then the Park tile), and its three
//  Jelmiko chips must keep their names inside the screen; the Camp's empty card must not cover the top bar sideways.
//  Env: BAGTOWN_OUT (folder for pictures), BAGTOWN_LANDSCAPE=1.
//

import XCTest

final class BagTownLayoutUITests: XCTestCase {
    private var out: String { ProcessInfo.processInfo.environment["BAGTOWN_OUT"] ?? "/tmp" }
    private var landscape: Bool { ProcessInfo.processInfo.environment["BAGTOWN_LANDSCAPE"] == "1" }

    private func launch(_ extra: [String]) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments += ["-SetRoster", "bob,pip,moss", "-Jelbies.started.v1", "YES", "-MainMenu", "0", "-Intro", "0", "-Mute", "1", "-ClockHour", "12", "-BlobDrops.v1", "1024", "-BlobNoWander", "1"] + extra
        if landscape { app.launchArguments += ["-ForceOrientation", "left"] }
        app.launch()
        return app
    }
    private func shot(_ n: String) { try? XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: "\(out)/\(n)_\(landscape ? "l" : "p").png")) }

    @MainActor
    func testParkPickerNamesFitThroughTown() {
        let app = launch([])
        XCTAssertTrue(app.buttons["go-out"].waitForExistence(timeout: 120))
        sleep(3)
        app.buttons["go-out"].tap()
        let park = app.buttons["town-park"]
        XCTAssertTrue(park.waitForExistence(timeout: 20))
        var tries = 0
        while !park.isHittable, tries < 6 { app.swipeUp(); tries += 1 }          // (the tile can sit below the fold on a small phone)
        sleep(2)
        park.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        let screen = app.windows.firstMatch.frame
        for i in 0..<3 {
            let chip = app.buttons["park-pick-\(i)"]
            XCTAssertTrue(chip.waitForExistence(timeout: 20), "chip \(i)")
            XCTAssertTrue(screen.contains(chip.frame), "chip \(i) inside the screen: \(chip.frame)")
            XCTAssertGreaterThanOrEqual(chip.frame.width, 80, "chip \(i) wide enough to hold its name")
        }
        sleep(1); shot("98_park-picker")
        XCTAssertTrue(screen.contains(app.buttons["park-go"].frame), "Go to the park inside the screen")
    }

    @MainActor
    func testCampEmptyCardClearsTopBar() throws {
        let app = launch(["-StartCamp", "1"])
        XCTAssertTrue(app.otherElements["camp-header"].waitForExistence(timeout: 120))
        let got = app.buttons["Got it"]
        if got.waitForExistence(timeout: 4) { got.tap() }
        let card = app.descendants(matching: .any)["camp-empty"]
        XCTAssertTrue(card.waitForExistence(timeout: 20))
        sleep(1); shot("103_camp-yard")
        let header = app.descendants(matching: .any)["camp-header"].frame
        XCTAssertGreaterThanOrEqual(card.frame.minY, header.maxY - 0.5, "the empty card sits below the top bar")
        XCTAssertTrue(app.window_screenContains(app.buttons["camp-home"].frame), "Home inside the screen")
    }

    /// iPad pictures (own simulator): env BAGTOWN_SHOT = cafe | bag | shop | privacy | support; BAGTOWN_LANDSCAPE=1 turns the iPad sideways through XCUIDevice.
    @MainActor
    func testPadShot() throws {
        let kind = ProcessInfo.processInfo.environment["BAGTOWN_SHOT"] ?? ""
        try XCTSkipIf(kind.isEmpty, "BAGTOWN_SHOT not set")
        var args: [String] = ["-StoreSeed", "1", "-WearSeed", "2", "-LooksSeed", "1", "-WearAging", "1"]
        switch kind {
        case "cafe": args += ["-CafeAuto", "menu", "-CafeHunger", "hungry,hungry,hungry"]
        case "bag": args += ["-StoreOpen", "bag", "-StoreTab", "wear"]
        case "shop": args += ["-StoreOpen", "shop", "-StoreTab", "wear"]
        case "privacy", "support": args += ["-SettingsOpen", "1"]
        default: break
        }
        let app = XCUIApplication()
        app.launchArguments += ["-SetRoster", "bob,pip,moss", "-Jelbies.started.v1", "YES", "-MainMenu", "0", "-Intro", "0", "-Mute", "1", "-ClockHour", "12", "-BlobDrops.v1", "1024", "-BlobNoWander", "1"] + args
        XCUIDevice.shared.orientation = landscape ? .landscapeLeft : .portrait
        app.launch()
        XCUIDevice.shared.orientation = landscape ? .landscapeLeft : .portrait
        sleep(3)
        if kind == "privacy" || kind == "support" {
            let btn = app.buttons[kind == "privacy" ? "settings-privacy" : "settings-support"]
            _ = btn.waitForExistence(timeout: 40)
            var n = 0
            while !btn.isHittable, n < 6 { app.swipeUp(); n += 1 }
            sleep(2)
            btn.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        }
        sleep(UInt32(ProcessInfo.processInfo.environment["BAGTOWN_WAIT"] ?? "14") ?? 14)
        shot("pad_\(kind)")
    }
}

private extension XCUIApplication {
    func window_screenContains(_ r: CGRect) -> Bool { windows.firstMatch.frame.contains(r) }
}
