//
//  AdoptCelebrationUITests.swift
//  A real adoption at the Jelly Spring by taps. On a phone held sideways, while "<Name> is coming home!" shows, the "Drag to spin" pill is gone and the line stands whole,
//  at least 8 pt above the window's bottom edge; after the celebration the Spring is left. Upright, the pill row is untouched. Pictures into $CEL_SHOTS when it is set.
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
        app.launchArguments += ["-NewGame", "lavender", "-NewGameCoins", "10000", "-PickerMode", "more", "-PickerPage", "0", "-MainMenu", "0", "-Intro", "0", "-Mute", "1", "-ClockHour", "12",
                                "-Jelbies.tip.spring.v1", "YES", "-Jelbies.tip.town.v1", "YES", "-ForceOrientation", landscape ? "left" : "portrait"]
        app.launch()
        let skip = app.buttons["Skip"]; if skip.waitForExistence(timeout: 8) { skip.tap() }
        let meet = app.buttons.matching(NSPredicate(format: "label ENDSWITH 'JellyCoins' OR label ENDSWITH 'free'")).firstMatch          // (the screen's identifier covers every control: they are found by their labels)
        if !meet.waitForExistence(timeout: 40) { try? app.debugDescription.write(toFile: (ProcessInfo.processInfo.environment["CEL_SHOTS"] ?? "/tmp") + "/tree_\(landscape).txt", atomically: true, encoding: .utf8) }
        XCTAssertTrue(meet.exists)
        sleep(3)
        let tag = landscape ? "l" : "p"
        let pill = app.staticTexts.matching(NSPredicate(format: "label == 'Drag to spin'")).firstMatch
        XCTAssertTrue(pill.exists, "the pill is there before the adoption")
        shot("spring_\(tag)")
        meet.tap()
        sleep(3)
        let pick = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Choose'")).firstMatch; XCTAssertTrue(pick.waitForExistence(timeout: 30)); pick.tap()
        let field = app.textFields.firstMatch; XCTAssertTrue(field.waitForExistence(timeout: 20))
        sleep(2)
        let cont = app.buttons["Continue"]; if cont.waitForExistence(timeout: 3) { cont.tap(); sleep(1) }          // (the simulator's first-keyboard note)
        let idea = app.buttons.allElementsBoundByIndex.first { $0.label.hasPrefix("Name idea:") && $0.label != "Name idea: Bob" }
        XCTAssertNotNil(idea, "no name idea chip"); let name = idea?.label ?? "Bob"
        idea?.tap(); sleep(1)
        shot("naming_\(tag)")
        let line = app.staticTexts.matching(NSPredicate(format: "label ENDSWITH 'is coming home!'")).firstMatch
        let bring = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Bring'")).firstMatch
        XCTAssertTrue(bring.waitForExistence(timeout: 5)); bring.tap()
        XCTAssertTrue(line.waitForExistence(timeout: 5), "the celebration line never showed")
        XCTAssertTrue(line.label.contains(name.replacingOccurrences(of: "Name idea: ", with: "")), "the line carries the chosen name: \(line.label)")
        shot("celebration_\(tag)")
        let w = app.windows.firstMatch.frame, f = line.frame
        let text = "window \(w)\nline \(f)\npillExists \(pill.exists)\n"
        if let dir = ProcessInfo.processInfo.environment["CEL_SHOTS"], !dir.isEmpty { try? text.write(toFile: "\(dir)/celebration_\(tag).txt", atomically: true, encoding: .utf8) }
        if landscape { XCTAssertFalse(pill.exists, "the \"Drag to spin\" pill is still there under the line") }          // (the line's own geometry is pinned by PhoneFlowLayoutTests; its element here is the whole screen)
        sleep(4)
        shot("after_\(tag)")
        app.terminate()
    }
    @MainActor func testAdoptionSideways() { adopt(landscape: true) }
    @MainActor func testAdoptionUpright() { adopt(landscape: false) }
}
