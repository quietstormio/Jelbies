//
//  ParkCardsFitUITests.swift
//  The Park's cards (w2-park): a visitor's card, its invite chooser and the gift card are opened the REAL way (a tap on a visitor chip, a tap on Invite over; the gift
//  through the simulator aid `-StartParkGift`). With each one open the park HUD (Park chip, sound, Drops pill, visitor chips, Play, Go home) is whole inside the window, the
//  cards sit inside the window and never intersect each other or the HUD, and the gift never shares the screen with the visitor card. iPad: the card is a centred card,
//  not a full-width strip. Run it on the smallest phone, the Pro Max and an iPad Pro 13 (iPad is turned through XCUIDevice).
//  Env: PARKFIT_OUT (folder for pictures + frames), PARKFIT_LANDSCAPE=1.
//

import XCTest

final class ParkCardsFitUITests: XCTestCase {
    private var out: String { ProcessInfo.processInfo.environment["PARKFIT_OUT"] ?? "" }
    private var landscape: Bool { ProcessInfo.processInfo.environment["PARKFIT_LANDSCAPE"] == "1" }
    private var isPad: Bool { UIDevice.current.userInterfaceIdiom == .pad }
    private var log = ""

    /// A park visit can have no visitor at all (the cast is drawn at random): relaunch up to 4 times until a visitor chip is there.
    private func launchWithVisitors(_ extra: [String]) -> XCUIApplication {
        var app = launch(extra)
        for _ in 0..<3 where !app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'park-friend-'")).firstMatch.waitForExistence(timeout: 25) {
            app.terminate(); app = launch(extra)
        }
        return app
    }
    private func launch(_ extra: [String]) -> XCUIApplication {
        XCUIDevice.shared.orientation = landscape ? .landscapeLeft : .portrait
        let app = XCUIApplication()
        app.launchArguments += ["-SetRoster", "bob,pip,moss", "-MainMenu", "0", "-Intro", "0", "-SkipIntro", "1", "-Jelbies.started.v1", "YES", "-Jelbies.tutorial.state.v1", "done",
                                "-Jelbies.tutorial.hungry.v1", "YES", "-Jelbies.tip.park.v1", "YES", "-BlobDrops.v1", "1024", "-BlobNoWander", "1", "-ClockHour", "12", "-Mute", "1",
                                "-TestAllSpeciesOff", "1", "-TestOpenCourseOff", "1", "-SeedFriends", "12", "-StartPark", "1"] + extra
        if !isPad { app.launchArguments += ["-ForceOrientation", landscape ? "left" : "portrait"] }
        app.launch()
        let skip = app.buttons["Skip"]
        if skip.waitForExistence(timeout: 8) { skip.tap() }
        XCTAssertTrue(app.buttons["park-home"].waitForExistence(timeout: 300), "the park never opened")
        XCUIDevice.shared.orientation = landscape ? .landscapeLeft : .portrait
        sleep(6)
        return app
    }
    private func el(_ app: XCUIApplication, _ id: String) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }
    private func shot(_ name: String) {
        guard !out.isEmpty else { return }
        try? FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)
        try? XCUIScreen.main.screenshot().image.pngData()?.write(to: URL(fileURLWithPath: "\(out)/\(name)_\(landscape ? "l" : "p").png"))
    }
    private func note(_ app: XCUIApplication, _ step: String, _ ids: [String]) {
        log += "[\(step)] window=\(app.windows.firstMatch.frame)\n"
        for id in ids { let e = el(app, id); log += "  \(id): \(e.exists ? "\(e.frame)" : "-")\n" }
        guard !out.isEmpty else { return }
        try? FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)
        try? log.write(toFile: "\(out)/frames_\(name.filter { $0.isLetter })_\(landscape ? "l" : "p").txt", atomically: true, encoding: .utf8)
    }

    private let hud = ["park-chip", "park-sound-button", "drops-pill", "park-friends", "park-play", "park-home"]

    /// The HUD pieces whole inside the window.
    private func assertHUDWhole(_ app: XCUIApplication, _ why: String, file: StaticString = #filePath, line: UInt = #line) {
        let w = app.windows.firstMatch.frame
        for id in hud {
            let e = el(app, id)
            XCTAssertTrue(e.exists, "\(why): \(id) missing", file: file, line: line)
            guard e.exists else { continue }
            let f = e.frame
            XCTAssertGreaterThanOrEqual(f.minX, w.minX - 0.5, "\(why): \(id) off the left \(f)", file: file, line: line)
            XCTAssertLessThanOrEqual(f.maxX, w.maxX + 0.5, "\(why): \(id) off the right \(f)", file: file, line: line)
            XCTAssertGreaterThanOrEqual(f.minY, w.minY - 0.5, "\(why): \(id) above the window \(f)", file: file, line: line)
            XCTAssertLessThanOrEqual(f.maxY, w.maxY + 0.5, "\(why): \(id) below the window \(f)", file: file, line: line)
        }
    }
    /// A card inside the window, off the HUD pieces that are not the visitor chips (the card may stand over the lawn, never over a button).
    private func assertCardClear(_ app: XCUIApplication, _ id: String, _ why: String, file: StaticString = #filePath, line: UInt = #line) {
        let c = el(app, id)
        XCTAssertTrue(c.exists, "\(why): \(id) missing", file: file, line: line)
        guard c.exists else { return }
        let w = app.windows.firstMatch.frame, f = c.frame
        XCTAssertTrue(w.insetBy(dx: -0.5, dy: -0.5).contains(f), "\(why): \(id) inside the window \(f) in \(w)", file: file, line: line)
        for other in ["park-chip", "park-sound-button", "drops-pill", "park-friends", "park-play", "park-home"] {
            let o = el(app, other)
            guard o.exists else { continue }
            XCTAssertFalse(f.intersects(o.frame), "\(why): \(id) \(f) covers \(other) \(o.frame)", file: file, line: line)
        }
    }

    /// A visitor chip whose label is not "Stranger" (a friend: the chooser shows for him).
    private func openFriendCard(_ app: XCUIApplication, gift: Bool = false) {
        let chips = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'park-friend-'"))
        XCTAssertTrue(chips.firstMatch.waitForExistence(timeout: 60), "no visitor chip")
        var tried = 0
        for i in 0..<chips.count {
            let chip = chips.element(boundBy: i)
            log += "chip \(chip.identifier) \(chip.label) \(chip.frame)\n"
            guard chip.exists, !chip.label.contains("Stranger") else { continue }
            chip.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap(); tried += 1
            if gift { if el(app, "park-card").waitForExistence(timeout: 3) || el(app, "park-gift").waitForExistence(timeout: 20) { return } }
            else if app.buttons["invite-over"].waitForExistence(timeout: 3) { return }
            if el(app, "park-card").exists { chip.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap() }          // (a plain visitor: close it, try the next)
        }
        XCTFail("no friend visitor chip opened an invite card (tried \(tried))")
    }

    @MainActor
    func testVisitorCardAndInviteChooserFit() throws {
        let app = launchWithVisitors([])
        assertHUDWhole(app, "no card"); note(app, "hud", hud); shot("99_hud")
        openFriendCard(app)
        sleep(1)
        note(app, "card", hud + ["park-card"]); shot("100_visitor-card")
        assertHUDWhole(app, "visitor card open")
        assertCardClear(app, "park-card", "visitor card")
        let invite = app.buttons["invite-over"]
        XCTAssertTrue(invite.exists, "the friend's card offers Invite over")
        invite.tap()
        XCTAssertTrue(app.buttons["invite-cancel"].waitForExistence(timeout: 5), "the chooser opened (Not now)")
        sleep(1)
        note(app, "chooser", hud + ["park-card"]); shot("100b_invite-chooser")
        assertHUDWhole(app, "invite chooser open")
        assertCardClear(app, "park-card", "invite chooser")
        let w = app.windows.firstMatch.frame
        for id in ["invite-playDate", "invite-sleepover", "invite-cancel", "park-card-close"] {
            let b = app.buttons[id]
            XCTAssertTrue(b.exists && w.contains(b.frame), "\(id) whole inside the window \(b.frame)")
        }
        if isPad {
            let c = el(app, "park-card").frame
            XCTAssertLessThan(c.width, w.width * 0.75, "iPad: a card, not a full-width strip \(c)")
            XCTAssertEqual(c.midX, w.midX, accuracy: 4, "iPad: the card is centred \(c)")
        }
    }

    @MainActor
    func testGiftAloneClearsTheHUD() throws {
        let app = launch(["-StartParkGift", "now", "-StartParkGiftHold", "1"])
        let gift = el(app, "park-gift")
        XCTAssertTrue(gift.waitForExistence(timeout: 120), "the gift card never showed")
        sleep(2)
        note(app, "gift", hud + ["park-gift"]); shot("101_gift")
        assertHUDWhole(app, "gift open")
        assertCardClear(app, "park-gift", "gift card")
    }

    @MainActor
    func testGiftWinsOverTheOpenVisitorCard() throws {
        let app = launchWithVisitors(["-StartParkGift", "card", "-StartParkGiftHold", "1"])
        openFriendCard(app, gift: true)
        let gift = el(app, "park-gift")
        XCTAssertTrue(gift.waitForExistence(timeout: 120), "the gift card never showed")
        sleep(2)
        note(app, "gift-over-card", hud + ["park-gift", "park-card"]); shot("100_gift-over-card")
        assertHUDWhole(app, "gift over a visitor's card")
        assertCardClear(app, "park-gift", "gift card")
        let card = el(app, "park-card")
        if card.exists { XCTAssertFalse(card.frame.intersects(gift.frame), "the gift card \(gift.frame) never overlaps the visitor card \(card.frame)") }
    }

    /// The guest's card AT HOME (a friend over, `-InviteGuest 1`, card opened by the simulator aid `-GuestCard 1`): inside the window, and on iPad a centred card.
    @MainActor
    func testGuestCardAtHomeFits() throws {
        XCUIDevice.shared.orientation = landscape ? .landscapeLeft : .portrait
        let app = XCUIApplication()
        app.launchArguments += ["-SetRoster", "bob,pip,moss", "-MainMenu", "0", "-Intro", "0", "-SkipIntro", "1", "-Jelbies.started.v1", "YES", "-Jelbies.tutorial.state.v1", "done",
                                "-Jelbies.tutorial.hungry.v1", "YES", "-BlobDrops.v1", "1024", "-BlobNoWander", "1", "-ClockHour", "12", "-Mute", "1", "-TestAllSpeciesOff", "1", "-TestOpenCourseOff", "1",
                                "-SeedFriends", "12", "-InviteGuest", "1", "-GuestCard", "1"]
        if !isPad { app.launchArguments += ["-ForceOrientation", landscape ? "left" : "portrait"] }
        app.launch()
        let skip = app.buttons["Skip"]
        if skip.waitForExistence(timeout: 8) { skip.tap() }
        XCTAssertTrue(app.buttons["guest-goodbye"].waitForExistence(timeout: 400), "the guest's card never opened")
        XCUIDevice.shared.orientation = landscape ? .landscapeLeft : .portrait
        sleep(3)
        shot("102_guest-card-home")
        let c = el(app, "park-card"), w = app.windows.firstMatch.frame
        XCTAssertTrue(c.exists && w.insetBy(dx: -0.5, dy: -0.5).contains(c.frame), "the guest's card inside the window \(c.frame) in \(w)")
        if isPad { XCTAssertLessThan(c.frame.width, w.width * 0.75, "iPad: a card, not a strip \(c.frame)"); XCTAssertEqual(c.frame.midX, w.midX, accuracy: 4, "iPad: centred") }
    }
}
