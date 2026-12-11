//
//  AdoptCelebrationUITests.swift
//  A real adoption at the Jelly Spring by taps (picture driver): the line "<Name> is coming home!" / "... is off to Jelmiko Camp!" shows under the pedestal. Pictures into $CEL_SHOTS when it is set;
//  CEL_NAME starts the name field with that name (the longest the field takes: 13 letters), CEL_CAMP=1 starts with a full home so the Camp line shows.
//

import XCTest

final class AdoptCelebrationUITests: XCTestCase {
    private func shot(_ name: String) {
        if let dir = ProcessInfo.processInfo.environment["CEL_SHOTS"], !dir.isEmpty { try? XCUIScreen.main.screenshot().image.pngData()?.write(to: URL(fileURLWithPath: "\(dir)/\(name).png")) }
    }
    private func el(_ app: XCUIApplication, _ id: String) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }

    @MainActor private func adopt(landscape: Bool) {
        XCUIDevice.shared.orientation = landscape ? .landscapeLeft : .portrait
        let app = XCUIApplication()
        let env = ProcessInfo.processInfo.environment
        let custom = env["CEL_NAME"] ?? "", camp = env["CEL_CAMP"] == "1"
        app.launchArguments += (camp ? ["-SetRoster", "bob,pip,moss", "-Jelbies.started.v1", "YES", "-BlobDrops.v1", "5000"] : ["-NewGame", "lavender", "-NewGameCoins", "10000"]) + (custom.isEmpty ? [] : ["-AdoptName", custom])
        app.launchArguments += ["-PickerMode", "more", "-PickerPage", "0", "-MainMenu", "0", "-Intro", "0", "-Mute", "1", "-ClockHour", "12",
                                "-Jelbies.tip.spring.v1", "YES", "-Jelbies.tip.town.v1", "YES", "-ForceOrientation", landscape ? "left" : "portrait"]
        app.launch()
        let skip = app.buttons["Skip"]; if skip.waitForExistence(timeout: 8) { skip.tap() }
        let meet = app.buttons.matching(NSPredicate(format: "label CONTAINS 'JellyCoins' OR label ENDSWITH 'free'")).firstMatch          // (the screen's identifier covers every control: they are found by their labels)
        if !meet.waitForExistence(timeout: 40) { try? app.debugDescription.write(toFile: (ProcessInfo.processInfo.environment["CEL_SHOTS"] ?? "/tmp") + "/tree_\(landscape).txt", atomically: true, encoding: .utf8) }
        XCTAssertTrue(meet.exists)
        sleep(3)
        let tag = landscape ? "l" : "p"
        shot("spring_\(tag)")
        meet.tap()
        sleep(3)
        let pick = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Choose'")).firstMatch; XCTAssertTrue(pick.waitForExistence(timeout: 30)); pick.tap()
        let field = app.textFields.firstMatch; XCTAssertTrue(field.waitForExistence(timeout: 20))
        sleep(2)
        let cont = app.buttons["Continue"]; if cont.waitForExistence(timeout: 3) { cont.tap(); sleep(1) }          // (the simulator's first-keyboard note)
        var name = custom
        if custom.isEmpty {
            let idea = app.buttons.allElementsBoundByIndex.first { $0.label.hasPrefix("Name idea:") && $0.label != "Name idea: Bob" }
            XCTAssertNotNil(idea, "no name idea chip"); name = idea?.label ?? "Bob"
            idea?.tap(); sleep(1)
        }
        shot("naming_\(tag)")
        let line = app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'coming home' OR label CONTAINS 'Jelmiko Camp'")).firstMatch
        let bring = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Bring' OR label BEGINSWITH 'Send'")).firstMatch
        XCTAssertTrue(bring.waitForExistence(timeout: 5))
        if bring.isHittable { bring.tap() } else { field.typeText("\n") }          // (the keyboard covers the button: Done on the keyboard brings him home)
        XCTAssertTrue(line.waitForExistence(timeout: 5), "the celebration line never showed")
        XCTAssertTrue(line.label.replacingOccurrences(of: "\n", with: " ").contains(String(name.replacingOccurrences(of: "Name idea: ", with: "").prefix(8))), "the line carries the chosen name: \(line.label)")
        Thread.sleep(forTimeInterval: 0.6)          // (the lift and the pop-in settle; the line stays up for 1.8 s)
        shot("celebration_\(tag)")          // (the line's own geometry is pinned by PhoneFlowLayoutTests; its element here is the whole screen)
        sleep(4)
        shot("after_\(tag)")
        app.terminate()
    }
    @MainActor func testAdoptionSideways() { adopt(landscape: true) }
    @MainActor func testAdoptionUpright() { adopt(landscape: false) }
}
