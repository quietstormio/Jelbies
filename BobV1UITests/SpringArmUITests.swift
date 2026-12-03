//
//  SpringArmUITests.swift
//  Capture aid, not a regression test (skips without SPRING_OUT): switches through the Jelly Spring's seven species with the arrows while a recording runs outside.
//  SPRING_MODE = calm (2 s per page) | fast (0.4 s per page) | settled (2.5 s, a screenshot per page) ; SPRING_ROUNDS = laps (forward then back), SPRING_PAGE = start page.
//  SPRING_FLAG = extra launch argument pair "-Name value" (e.g. "-SpringArmOld 1"). Writes marker lines to SPRING_OUT/marks.txt (wall clock per step).
//

import XCTest

final class SpringArmUITests: XCTestCase {
    private var env: [String: String] { ProcessInfo.processInfo.environment }

    @MainActor func testSwitching() throws {
        guard let out = env["SPRING_OUT"], !out.isEmpty else { throw XCTSkip("SPRING_OUT not set") }
        try? FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)
        let mode = env["SPRING_MODE"] ?? "calm"
        if mode == "home" || mode == "park" {          // a still of Tiger at home (SPRING_MODE=home) or a park visit with a chosen visitor doing its move (SPRING_MODE=park, SPRING_CAST = visitor id): no Spring
            let app = XCUIApplication()
            app.launchArguments += ["-NewGame", env["SPRING_NEWGAME"] ?? "tiger", "-NewGameCoins", "10000", "-Mute", "1", "-MainMenu", "0", "-Intro", "0", "-ClockHour", "12"]
            if mode == "park" { app.launchArguments += ["-GameAction", "park", "-GameActionDelay", "4", "-ParkCast", env["SPRING_CAST"] ?? "54", "-SigUrge", "6"] }
            if mode == "home" { app.launchArguments += ["-NeedsHappy", "1"] }
            if let f = env["SPRING_FLAG"], !f.isEmpty { app.launchArguments += f.split(separator: " ").map(String.init) }
            app.launch()
            var marks = String(format: "%.3f start\n", Date().timeIntervalSince1970)
            if mode == "park" { sleep(9); let gotIt = app.buttons["Got it"]; if gotIt.waitForExistence(timeout: 5) { gotIt.tap() } }          // (the park's first-visit card)
            sleep(UInt32(env["SPRING_WAIT"] ?? (mode == "home" ? "9" : "22")) ?? 9)
            try? XCUIScreen.main.screenshot().image.pngData()?.write(to: URL(fileURLWithPath: "\(out)/\(mode).png"))
            marks += String(format: "%.3f shot\n", Date().timeIntervalSince1970); try? marks.write(toFile: "\(out)/marks.txt", atomically: true, encoding: .utf8)
            if mode == "park" { sleep(UInt32(env["SPRING_AFTER"] ?? "20") ?? 20) }
            app.terminate(); return
        }
        let app = XCUIApplication()
        app.launchArguments += ["-NewGame", "lavender", "-NewGameCoins", "10000", "-Mute", "1", "-MainMenu", "0", "-Intro", "0", "-ClockHour", "12",
                                "-PickerMode", "more", "-PickerPage", env["SPRING_PAGE"] ?? "0"]
        if let f = env["SPRING_FLAG"], !f.isEmpty { app.launchArguments += f.split(separator: " ").map(String.init) }
        app.launch()
        let skip = app.buttons["Skip"]
        if skip.waitForExistence(timeout: 2) { skip.tap() }
        let next = app.buttons["Next Jelmiko"], prev = app.buttons["Previous Jelmiko"]
        XCTAssertTrue(next.waitForExistence(timeout: 60))
        if mode == "stills" {          // the Spring page: the About tab (default), then the Special Moves tab: two screenshots SPRING_OUT/about.png, moves.png
            let gotIt = app.buttons["Got it"]; if gotIt.waitForExistence(timeout: 3) { gotIt.tap() }
            sleep(3); try? XCUIScreen.main.screenshot().image.pngData()?.write(to: URL(fileURLWithPath: "\(out)/about.png"))
            let tab = app.buttons["Special Moves"]; XCTAssertTrue(tab.waitForExistence(timeout: 20)); tab.tap(); sleep(3)
            try? XCUIScreen.main.screenshot().image.pngData()?.write(to: URL(fileURLWithPath: "\(out)/moves.png"))
            app.terminate(); return
        }
        if mode == "row" {          // Tricks tab, tap the row named SPRING_ROW (e.g. "Pearly wings") on the page SPRING_PAGE, SPRING_TAPS times (default 2, SPRING_GAP s apart, default 5); a wall-clock mark per tap in SPRING_OUT/marks.txt
            let gotIt = app.buttons["Got it"]; if gotIt.waitForExistence(timeout: 3) { gotIt.tap() }
            let tab = app.buttons["Special Moves"]; XCTAssertTrue(tab.waitForExistence(timeout: 20)); tab.tap(); sleep(1)
            let title = env["SPRING_ROW"] ?? "Roar"
            let row = app.buttons["Play \(title)"]; XCTAssertTrue(row.waitForExistence(timeout: 10))
            sleep(2)
            var marks = String(format: "%.3f start\n", Date().timeIntervalSince1970)
            for i in 0..<(Int(env["SPRING_TAPS"] ?? "2") ?? 2) {
                row.tap(); marks += String(format: "%.3f tap %d\n", Date().timeIntervalSince1970, i)
                try? marks.write(toFile: "\(out)/marks.txt", atomically: true, encoding: .utf8)
                sleep(UInt32(env["SPRING_GAP"] ?? "5") ?? 5)
            }
            app.terminate(); return
        }
        if mode == "tailwag" || mode == "tailwagspin" {          // Tricks tab, tap the first row ("Tail wag") on the page the run started on (SPRING_PAGE=1: Lemon Drop), three times
            let gotIt = app.buttons["Got it"]; if gotIt.waitForExistence(timeout: 3) { gotIt.tap() }
            let tab = app.buttons["Special Moves"]; XCTAssertTrue(tab.waitForExistence(timeout: 20)); tab.tap(); sleep(1)
            let row = app.buttons["Play Tail wag"]; XCTAssertTrue(row.waitForExistence(timeout: 10))
            sleep(2)
            if mode == "tailwagspin" {          // "Drag to spin": turn the Jelmiko toward 3/4 back before the wag (SPRING_DRAG = fraction of the width, default 0.35)
                let f = Double(env["SPRING_DRAG"] ?? "0.35") ?? 0.35
                let a = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5 - f / 2, dy: 0.36)), b = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5 + f / 2, dy: 0.36))
                a.press(forDuration: 0.1, thenDragTo: b); sleep(2)
            }
            for _ in 0..<3 { row.tap(); sleep(5) }
            app.terminate(); return
        }
        if mode == "roar" {          // Tricks tab, tap the Roar row (the first row of Teddy / Panda: SPRING_PAGE = their page), then a burst of screenshots (SPRING_OUT/roar_N.png) so the bubble frame can be picked; twice
            let gotIt = app.buttons["Got it"]; if gotIt.waitForExistence(timeout: 3) { gotIt.tap() }
            let tab = app.buttons["Special Moves"]; XCTAssertTrue(tab.waitForExistence(timeout: 20)); tab.tap(); sleep(1)
            let row = app.buttons["Play Roar"]; XCTAssertTrue(row.waitForExistence(timeout: 10))
            sleep(2)
            for round in 0..<2 {
                row.tap()
                for i in 0..<12 { usleep(250_000); try? XCUIScreen.main.screenshot().image.pngData()?.write(to: URL(fileURLWithPath: "\(out)/roar_\(round)_\(i).png")) }
                sleep(2)
            }
            app.terminate(); return
        }
        var marks = ""
        func mark(_ s: String) { marks += String(format: "%.3f %@\n", Date().timeIntervalSince1970, s); try? marks.write(toFile: "\(out)/marks.txt", atomically: true, encoding: .utf8) }
        func shot(_ n: String) { try? XCUIScreen.main.screenshot().image.pngData()?.write(to: URL(fileURLWithPath: "\(out)/\(n).png")) }
        sleep(4)
        mark("start")
        let rounds = mode == "midwave" ? 0 : (Int(env["SPRING_ROUNDS"] ?? "1") ?? 1)
        let dwell: UInt32 = mode == "fast" ? 400_000 : (mode == "settled" ? 2_500_000 : (mode == "long" ? 6_000_000 : 2_000_000))
        let start = Int(env["SPRING_PAGE"] ?? "0") ?? 0
        for _ in 0..<rounds {
            for i in 1...6 { next.tap(); mark("fwd \((start + i) % 7)"); usleep(dwell); if mode == "settled" { shot("settled_p\((start + i) % 7)") } }
            if mode != "long" { for i in 1...6 { prev.tap(); mark("back \((start + 6 - i) % 7)"); usleep(dwell) } }
        }
        if mode == "midwave" {
            // switch away while the creature is mid-move: tap at 1.0 s after landing, then again at 0.9 s
            for i in 1...6 { next.tap(); usleep(1_000_000 + UInt32(i % 3) * 300_000); mark("mid \(i)") }
        }
        mark("end")
        sleep(1)
        app.terminate()
    }
}
