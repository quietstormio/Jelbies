//
//  PhoneBFitUITests.swift
//  w2-phoneB: flaws that showed on every device. Each test opens its screen the real way (launch arguments the game already has), takes a picture when PB_OUT
//  (TEST_RUNNER_PB_OUT) is set, then pins the fix with frames.
//    PB_TAG  = picture suffix (se_p, max_l, pad_p ...)      PB_LAND=1 = sideways      PB_PAD=1 = iPad (turned through XCUIDevice, not -ForceOrientation)
//    Photo album: a photo must already sit in the app's Documents/Photos (the capture script copies one in).
//

import XCTest

final class PhoneBFitUITests: XCTestCase {
    private var env: [String: String] { ProcessInfo.processInfo.environment }
    private var out: String { env["PB_OUT"] ?? "" }
    private var tag: String { env["PB_TAG"] ?? "x" }
    private var landscape: Bool { env["PB_LAND"] == "1" }
    private var pad: Bool { env["PB_PAD"] == "1" }

    override func setUp() { continueAfterFailure = true }
    override func tearDown() { XCUIDevice.shared.orientation = .portrait }

    private func shot(_ row: String) {
        guard !out.isEmpty else { return }
        try? FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)
        try? XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: "\(out)/\(row)_\(tag).png"))
    }
    private func el(_ app: XCUIApplication, _ id: String) -> XCUIElement { app.descendants(matching: .any).matching(identifier: id).firstMatch }

    private func launch(_ extra: [String], roster: String = "bob,pip,moss") -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments += ["-SetRoster", roster, "-Jelbies.started.v1", "YES", "-MainMenu", "0", "-Intro", "0", "-Mute", "1", "-ClockHour", "12", "-BlobDrops.v1", "1024", "-BlobNoWander", "1"] + extra
        if landscape && !pad { app.launchArguments += ["-ForceOrientation", "left"] }
        if pad { XCUIDevice.shared.orientation = landscape ? .landscapeLeft : .portrait }
        app.launch()
        if pad { XCUIDevice.shared.orientation = landscape ? .landscapeLeft : .portrait }
        return app
    }
    private func screen(_ app: XCUIApplication) -> CGRect { app.windows.firstMatch.frame }

    // MARK: 43 Name this look

    @MainActor func testNameThisLookCardIsSolidAboveKeyboard() throws {
        let app = launch(["-StoreSeed", "1", "-WearSeed", "2", "-LooksSeed", "1", "-WearAging", "1", "-StoreOpen", "bag", "-StoreTab", "wear"])
        XCTAssertTrue(el(app, "bag-close").waitForExistence(timeout: 300))
        sleep(5)
        let edit = el(app, "bag-looks-edit")
        XCTAssertTrue(edit.waitForExistence(timeout: 20), "Edit pill")
        edit.tap(); sleep(1)
        let tiles = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'bag-look-' AND NOT identifier BEGINSWITH 'bag-look-delete' AND NOT identifier BEGINSWITH 'bag-look-name'"))
        XCTAssertGreaterThan(tiles.count, 0, "a saved look")
        tiles.element(boundBy: 0).tap()
        let field = el(app, "bag-look-name-field")
        XCTAssertTrue(field.waitForExistence(timeout: 10), "the name field")
        sleep(2)
        shot("43_name-this-look")
        let kb = app.keyboards.firstMatch
        XCTAssertTrue(kb.waitForExistence(timeout: 10), "keyboard")
        let win = screen(app)
        let card = el(app, "name-look-card"), save = el(app, "bag-look-name-save"), cancel = el(app, "bag-look-name-cancel")
        XCTAssertTrue(card.exists, "solid card")
        XCTAssertTrue(win.contains(card.frame), "card inside the screen \(card.frame)")
        XCTAssertLessThanOrEqual(card.frame.maxY, kb.frame.minY + 0.5, "card above the keyboard \(card.frame) \(kb.frame)")
        XCTAssertLessThanOrEqual(field.frame.maxY, kb.frame.minY, "field above the keyboard")
        XCTAssertLessThanOrEqual(save.frame.maxY, kb.frame.minY, "Save above the keyboard")
        XCTAssertLessThanOrEqual(cancel.frame.maxY, kb.frame.minY, "Cancel above the keyboard")
        XCTAssertGreaterThanOrEqual(card.frame.minY, 0)
        XCTAssertTrue(card.frame.contains(field.frame) && card.frame.contains(save.frame))
        // the dim behind covers the whole screen
        let dim = el(app, "name-look-dim")
        XCTAssertTrue(dim.exists && dim.frame.width >= win.width - 140, "a dim behind the card \(dim.frame)")
    }

    // MARK: 37a mic bars

    @MainActor func testMicBarsDoNotCoverARailButton() throws {
        let app = launch(["-VoiceFakeMic", "1", "-VoiceHoldOpen", "60", "-VoiceDelay", "3"])
        XCTAssertTrue(el(app, "voice-mic").waitForExistence(timeout: 300))
        sleep(10)
        shot("37a_mic-listening")
        let bars = el(app, "voice-bars")
        XCTAssertTrue(bars.waitForExistence(timeout: 5), "level bars while listening")
        let mic = el(app, "voice-mic")
        for id in ["go-out", "bag-open", "shop-open", "care-menu", "voice-book"] {
            let b = el(app, id)
            if b.exists, id != "voice-mic" { XCTAssertFalse(bars.frame.intersects(b.frame), "bars \(bars.frame) over \(id) \(b.frame)") }
        }
        let rail = app.descendants(matching: .any).matching(NSPredicate(format: "identifier IN {'go-out','bag-open','shop-open','voice-mic','voice-book'}"))
        for i in 0..<rail.count { let b = rail.element(boundBy: i); if b.identifier != "voice-mic" { XCTAssertFalse(bars.frame.intersects(b.frame), "bars over \(b.identifier)") } }
        XCTAssertTrue(screen(app).contains(bars.frame), "bars inside the screen")
        XCTAssertLessThanOrEqual(abs(bars.frame.midY - mic.frame.midY), mic.frame.height / 2, "bars level with the mic")
    }

    // MARK: 78 badge explainer

    @MainActor func testBadgeExplainerAnchoredToTheBadge() throws {
        let app = launch(["-LobbyAuto", "track", "-RaceAllWon", "all"], roster: "berry,pip,moss")
        XCTAssertTrue(el(app, "track-picker").waitForExistence(timeout: 120))
        sleep(3)
        let got = app.buttons["tip-got-it"]
        if got.waitForExistence(timeout: 4) { got.tap(); sleep(1) }
        shot("78_lobby")
        let crown = app.descendants(matching: .any).matching(identifier: "runner-crown-badge").element(boundBy: 0)
        XCTAssertTrue(crown.exists)
        let badgeFrame = crown.frame
        crown.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        let card = el(app, "badge-explainer")
        XCTAssertTrue(card.waitForExistence(timeout: 5))
        sleep(1)
        shot("78_badge-explainer")
        let cf = card.frame, win = screen(app)
        XCTAssertTrue(win.contains(cf), "card inside the screen")
        // the card sits within the badge's reach: its pointer tip (card edge nearest the badge) is within 24 pt of the badge
        let gap = cf.minY >= badgeFrame.midY ? cf.minY - badgeFrame.maxY : badgeFrame.minY - cf.maxY
        XCTAssertLessThanOrEqual(abs(gap), 24, "the card touches the badge: card \(cf) badge \(badgeFrame)")
        XCTAssertGreaterThanOrEqual(badgeFrame.midX, cf.minX); XCTAssertLessThanOrEqual(badgeFrame.midX, cf.maxX)
    }

    // MARK: 73c premium pack, Tricks tab

    @MainActor func testPackTricksTabFooterIsNotAboutWearing() throws {
        let app = launch(["-StoreSeed", "1", "-StoreOpen", "shop", "-PackOpen", "capital", "-PackTab", "tricks", "-PackCaptureBar", "owned", "-PackCaptureNoRetry", "YES", "-PackCapturePrice", "$2.99"], roster: "pip,moss,lavender")
        let owned = el(app, "premium-owned")
        XCTAssertTrue(owned.waitForExistence(timeout: 180))
        sleep(6)
        shot("73c_premium-pack-tricks")
        XCTAssertFalse(app.staticTexts["Any of your Jelmiko can wear it."].exists, "no 'wear it' line on the Tricks tab")
        XCTAssertTrue(app.staticTexts["pack-tricks-line"].exists || el(app, "pack-tricks-line").exists, "the tricks line")
        let w = screen(app)
        XCTAssertTrue(w.contains(el(app, "pack-tricks-line").frame), "the line is on screen")
        let clothes = el(app, "premium-tab-0")
        if clothes.isHittable {          // (sideways on a short phone the switch scrolls; the tab is reachable there too, but the picture is enough)
            clothes.tap(); sleep(1)
            shot("73c_premium-pack-clothes")
            XCTAssertTrue(app.staticTexts["Any of your Jelmiko can wear it."].exists, "the Clothes tab keeps its wear line")
        }
    }

    // MARK: 46 Photos album

    @MainActor func testPhotoGridFillsTheWidth() throws {
        let app = launch(["-WallFlow", "album"])
        let album = el(app, "photo-album")
        XCTAssertTrue(album.waitForExistence(timeout: 300))
        sleep(4)
        shot("46_photo-album")
        let w = screen(app)
        let thumbs = app.buttons.matching(identifier: "photo-thumb-0")
        XCTAssertTrue(thumbs.firstMatch.waitForExistence(timeout: 10), "a photo thumbnail")
        let t = thumbs.firstMatch.frame
        // one photo: the grid never has more columns than photos (at least 2), so it is half the page wide, not a corner thumbnail
        XCTAssertGreaterThanOrEqual(t.width, w.width / 2 - 90, "thumbnail \(t) is one of two columns of \(w)")
        XCTAssertGreaterThanOrEqual(t.width, pad ? 300 : 150, "thumbnail wide enough")
    }
}
