//
//  PadScaleDUITests.swift
//  iPad plain scale-ups (ipadD): the Town tile grid, the "Go home?" card and Home pill, the Jelly Spa picker and Skip pill, the arrange-room banner and buttons, the volleyball hint pill.
//  Frames are recorded (PADD_OUT/frames.txt, pictures too) and pinned: on an iPad each is the phone size times `HUDLayout.padCardScale` (1.25 on the 744 pt mini, 1.5 on the 13-inch), centred
//  where it was centred; on an iPhone every frame is the phone's own size.
//

import XCTest

final class PadScaleDUITests: XCTestCase {
    private let base = ["-SetRoster", "bob,pip,moss", "-MainMenu", "0", "-Intro", "0", "-SkipIntro", "1", "-Jelbies.started.v1", "YES", "-Jelbies.tutorial.state.v1", "done", "-Jelbies.tutorial.hungry.v1", "YES",
                        "-BlobDrops.v1", "1024", "-BlobNoWander", "1", "-ClockHour", "12", "-Mute", "1", "-TestAllSpeciesOff", "1", "-TestOpenCourseOff", "1", "-DayClock.offset.v1", "0", "-NeedsHappy", "1"]
        + ["shop", "town", "feed", "clean", "tricks", "book", "dress", "play", "spring", "park", "trophies", "race", "show", "volley", "camp", "powerup", "styles"].flatMap { ["-Jelbies.tip.\($0).v1", "YES"] }
    private var out: String { ProcessInfo.processInfo.environment["PADD_OUT"] ?? "" }
    private var tag: String { ProcessInfo.processInfo.environment["PADD_TAG"] ?? "run" }
    private var isPad: Bool { UIDevice.current.userInterfaceIdiom == .pad }

    private func launch(_ extra: [String], landscape: Bool) -> XCUIApplication {
        XCUIDevice.shared.orientation = landscape ? .landscapeLeft : .portrait
        let app = XCUIApplication()
        app.launchArguments += base + extra + ["-ForceOrientation", landscape ? "left" : "portrait"]
        app.launch()
        return app
    }
    private func el(_ app: XCUIApplication, _ id: String) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }
    private func window(_ app: XCUIApplication) -> CGRect { app.windows.firstMatch.frame }
    /// The card scale the app uses for this window.
    private func scale(_ app: XCUIApplication) -> CGFloat {
        guard isPad else { return 1 }
        let short = min(window(app).width, window(app).height)
        return min(1.5, max(1, 1.25 + (short - 744) / (1032 - 744) * 0.25))
    }
    private func shot(_ name: String) {
        guard !out.isEmpty else { return }
        try? FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)
        try? XCUIScreen.main.screenshot().image.pngData()?.write(to: URL(fileURLWithPath: "\(out)/\(tag)_\(name).png"))
    }
    private func rec(_ app: XCUIApplication, _ name: String, _ f: CGRect) {
        guard !out.isEmpty else { return }
        let w = window(app)
        let line = "\(tag) \(name) x=\(f.minX) y=\(f.minY) w=\(f.width) h=\(f.height) window=\(w.width)x\(w.height) scale=\(scale(app))\n"
        if let h = FileHandle(forWritingAtPath: "\(out)/frames.txt") { h.seekToEndOfFile(); h.write(line.data(using: .utf8)!); try? h.close() }
        else { try? line.write(toFile: "\(out)/frames.txt", atomically: true, encoding: .utf8) }
    }
    private func near(_ a: CGFloat, _ b: CGFloat, _ tol: CGFloat, _ msg: String) { XCTAssertEqual(a, b, accuracy: tol, msg) }

    // MARK: 1. Town

    private static let townTiles = ["town-shop", "town-track", "town-studio", "town-cafe", "town-park", "town-groom", "town-friends", "town-beach", "town-camp", "town-adopt"]

    private func checkTown(landscape: Bool) {
        let app = launch(["-StoreOpen", "town"], landscape: landscape)
        let shop = el(app, "town-shop")
        let chipAll = app.buttons["All"].firstMatch
        XCTAssertTrue(chipAll.waitForExistence(timeout: 120), "town missing"); chipAll.tap()          // (the chosen tab is saved: always start on All)
        XCTAssertTrue(shop.waitForExistence(timeout: 20)); sleep(4)
        shot("town_\(landscape ? "l" : "p")")
        let w = window(app)
        rec(app, "town-screen", el(app, "town-screen").frame)
        var frames: [CGRect] = []
        for id in Self.townTiles where isPad {          // (the phone's grid is lazy and scrolls: only the first tile is pinned there)
            let t = el(app, id); XCTAssertTrue(t.exists, "\(id) missing"); frames.append(t.frame); rec(app, id, t.frame)
            if isPad {          // every place shows WHOLE on the All page, no scrolling
                XCTAssertGreaterThanOrEqual(t.frame.minX, w.minX, "\(id) off the left \(t.frame)"); XCTAssertLessThanOrEqual(t.frame.maxX, w.maxX + 0.5, "\(id) off the right \(t.frame)")
                XCTAssertGreaterThanOrEqual(t.frame.minY, w.minY); XCTAssertLessThanOrEqual(t.frame.maxY, w.maxY - 8, "\(id) cut by the bottom \(t.frame) in \(w)")
            }
        }
        if isPad {
            let s = scale(app), g = 16 * s
            let minX = frames.map(\.minX).min()!, maxX = frames.map(\.maxX).max()!
            near(w.width - maxX, g, 2, "right margin is not the scaled gutter \(w.width - maxX)")
            if !landscape { near(minX, g, 2, "left margin is not the scaled gutter \(minX)") }
            XCTAssertTrue(frames.allSatisfy { $0.height >= 100 }, "a tile is tiny")
            if landscape {          // the sky card and the tile block share their top and bottom (within 2 pt), the card is about 60 % wide, and nothing floats
                let sky = el(app, "town-sky").frame, first = el(app, "town-shop").frame, last = el(app, "town-adopt").frame
                rec(app, "town-sky", sky)
                near(sky.minY, first.minY, 2, "sky card top \(sky) vs tiles \(first)"); near(sky.maxY, last.maxY, 2, "sky card bottom \(sky) vs tiles \(last)")
                near(sky.minX, g, 2, "sky card left margin \(sky.minX)")
                let share = sky.width / (w.width - 2 * g); XCTAssertTrue(share > 0.57 && share < 0.63, "sky card share \(share)")
                near(first.minX - sky.maxX, g, 2, "gutter between the panes \(first.minX - sky.maxX)")
                XCTAssertLessThan(sky.minY - el(app, "town-chip-all").frame.maxY, 0.1 * w.height, "an empty band above the page")
                XCTAssertLessThan(w.maxY - sky.maxY, 0.1 * w.height + 8, "an empty band under the page")
            }
        } else { XCTAssertLessThanOrEqual(shop.frame.width, 230, "phone tile changed \(shop.frame)") }
        app.terminate()
    }
    @MainActor func testTownUpright() { checkTown(landscape: false) }
    @MainActor func testTownSideways() { checkTown(landscape: true) }

    /// One picture per tab: the saved tab (`townCategory`) is set by a launch argument, so no tap is needed (the chips' own taps are not reliable under the test host).
    private func checkTownTabs(landscape: Bool) {
        var all = CGRect.zero
        for tab in ["All", "Play", "Shops", "Friends"] {
            let app = launch(["-StoreOpen", "town", "-townCategory", tab], landscape: landscape)
            XCTAssertTrue(app.descendants(matching: .any)["town-screen"].firstMatch.waitForExistence(timeout: 120), "town missing")
            sleep(6)          // (the tiles settle)
            let tiles = Self.townTiles.map { el(app, $0) }.filter { $0.exists && $0.frame.height > 10 }
            XCTAssertFalse(tiles.isEmpty, "no tiles on the \(tab) tab")
            if tab == "All" { all = el(app, "town-shop").frame; XCTAssertEqual(tiles.count, 10); app.terminate(); continue }
            XCTAssertLessThan(tiles.count, 10, "the \(tab) tab shows every place")
            shot("towntab_\(tab.lowercased())_\(landscape ? "l" : "p")")
            for t in tiles { rec(app, "tab-\(tab)", t.frame); if isPad { XCTAssertLessThanOrEqual(t.frame.height, 1.5 * all.height + 1, "tile ballooned on \(tab) \(t.frame) vs \(all)"); XCTAssertLessThanOrEqual(t.frame.width, all.width + 1) } }
            if isPad { let top = tiles.map(\.frame.minY).min()!; near(top, all.minY, 2, "\(tab) block is not top-aligned \(top) vs \(all.minY)") }
            app.terminate()
        }
    }
    @MainActor func testTownTabsUpright() { checkTownTabs(landscape: false) }
    @MainActor func testTownTabsSideways() { checkTownTabs(landscape: true) }

    // MARK: 2 + 3. Race: Home pill, "Go home?" card

    private func checkForfeit(landscape: Bool) {
        let app = launch(["-StoreOpen", "track"], landscape: landscape)
        let race = el(app, "track-race")
        XCTAssertTrue(race.waitForExistence(timeout: 60), "race lobby missing"); sleep(3); race.tap()
        let home = el(app, "forfeit-home")
        XCTAssertTrue(home.waitForExistence(timeout: 150), "Home pill missing")
        for _ in 0..<60 where home.frame.width < 10 { sleep(1) }
        sleep(3)
        let s = scale(app), w = window(app)
        shot("racepill_\(landscape ? "l" : "p")")
        rec(app, "forfeit-home", home.frame)
        near(home.frame.height, 44 * s, 1.5, "Home pill height \(home.frame)")
        home.tap()
        let card = el(app, "forfeit-card")
        XCTAssertTrue(card.waitForExistence(timeout: 10), "card missing"); sleep(1)
        shot("forfeitcard_\(landscape ? "l" : "p")")
        rec(app, "forfeit-card", card.frame); rec(app, "forfeit-keep", el(app, "forfeit-keep").frame); rec(app, "forfeit-go", el(app, "forfeit-go").frame)
        if isPad {
            XCTAssertGreaterThanOrEqual(card.frame.width, 340 * s - 2, "card not scaled \(card.frame)")
            if !landscape { near(card.frame.midX, w.midX, 2, "card not centred across \(card.frame) in \(w)"); near(card.frame.midY, w.midY, 12, "card not centred down \(card.frame) in \(w)") }
        } else { XCTAssertLessThanOrEqual(card.frame.width, 340, "phone card changed \(card.frame)") }
        app.terminate()
    }
    @MainActor func testForfeitUpright() { checkForfeit(landscape: false) }
    @MainActor func testForfeitSideways() { checkForfeit(landscape: true) }

    // MARK: 4. Jelly Spa picker, 5. Skip pill

    private func checkSpaPicker(landscape: Bool) {
        let app = launch(["-GroomAuto", "picker"], landscape: landscape)
        let card = el(app, "groom-picker")
        XCTAssertTrue(card.waitForExistence(timeout: 60), "picker missing"); sleep(4)
        shot("spapicker_\(landscape ? "l" : "p")")
        let s = scale(app), w = window(app)
        rec(app, "groom-picker", card.frame); rec(app, "groom-cancel", el(app, "groom-cancel").frame)
        if isPad {
            near(card.frame.midX, w.midX, 2, "picker not centred \(card.frame)")
            XCTAssertLessThanOrEqual(card.frame.maxX, w.maxX + 0.5, "picker wider than the window \(card.frame)"); XCTAssertLessThanOrEqual(card.frame.maxY, w.maxY + 0.5)
            XCTAssertGreaterThanOrEqual(el(app, "groom-cancel").frame.height, 44 * s - 2.5, "Not now not scaled")
        }
        app.terminate()
    }
    @MainActor func testSpaPickerUpright() { checkSpaPicker(landscape: false) }
    @MainActor func testSpaPickerSideways() { checkSpaPicker(landscape: true) }

    private func checkSpaSkip(landscape: Bool) {
        let app = launch(["-GroomAuto", "visit"], landscape: landscape)
        sleep(6)
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()          // (the street's tap-to-skip: on to the door)
        let skip = el(app, "groom-leave-skip")
        XCTAssertTrue(skip.waitForExistence(timeout: 60), "Skip pill missing"); sleep(3)
        shot("spaskip_\(landscape ? "l" : "p")")
        let s = scale(app), w = window(app)
        rec(app, "groom-leave-skip", skip.frame)
        near(skip.frame.height, 44 * s, 1.5, "Skip pill height \(skip.frame)")
        if !landscape { near(skip.frame.midX, w.midX, 2, "Skip pill not centred \(skip.frame) in \(w)") }
        app.terminate()
    }
    @MainActor func testSpaSkipUpright() { checkSpaSkip(landscape: false) }
    @MainActor func testSpaSkipSideways() { checkSpaSkip(landscape: true) }

    // MARK: 6. Arrange room

    private func checkArrange(landscape: Bool) {
        let app = launch(["-StoreSeed", "1", "-StoreDecor", "1", "-ArrangeDemo", "1"], landscape: landscape)
        let done = app.buttons["Done"].firstMatch
        XCTAssertTrue(done.waitForExistence(timeout: 90), "arrange mode missing"); sleep(6)
        shot("arrange_\(landscape ? "l" : "p")")
        let s = scale(app), w = window(app)
        let next = app.buttons["Next piece"].firstMatch, banner = app.staticTexts["Arrange the room"].firstMatch
        rec(app, "arrange-done", done.frame); rec(app, "arrange-next", next.frame); rec(app, "arrange-selected", banner.frame)
        near(done.frame.height, 52 * s, 1.5, "Done height \(done.frame)")
        near(next.frame.height, 48 * s, 1.5, "Pick a piece height \(next.frame)")
        XCTAssertLessThanOrEqual(done.frame.maxY, w.maxY + 0.5); XCTAssertGreaterThanOrEqual(banner.frame.minY, 0)
        let pick = next.frame.union(done.frame); near(pick.midX, w.midX, 40, "bottom controls not centred \(pick) in \(w)")
        app.terminate()
    }
    @MainActor func testArrangeUpright() { checkArrange(landscape: false) }
    @MainActor func testArrangeSideways() { checkArrange(landscape: true) }

    // MARK: 7. Volleyball hint pill

    private func checkVolley(landscape: Bool) {
        let app = launch(["-StartVolley", "1"], landscape: landscape)
        let hint = app.staticTexts["Hold the left side to move"].firstMatch
        XCTAssertTrue(hint.waitForExistence(timeout: 180), "hint pill missing"); sleep(2)
        shot("volleyhint_\(landscape ? "l" : "p")")
        let s = scale(app)
        rec(app, "volley-hint", hint.frame)
        near(hint.frame.height, 14.4 * s, 1.5, "hint text size \(hint.frame)")
        app.terminate()
    }
    @MainActor func testVolleyHintUpright() { checkVolley(landscape: false) }
    @MainActor func testVolleyHintSideways() { checkVolley(landscape: true) }
}
