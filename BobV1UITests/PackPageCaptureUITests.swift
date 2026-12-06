//
//  PackPageCaptureUITests.swift
//  Capture aid, not a regression test: the premium pack page and store front in their states. Pictures go to PACKPAGE_OUT (TEST_RUNNER_PACKPAGE_OUT). The bar state, the camera
//  and the names come from simulator-only launch arguments (-PackCaptureBar, -PackCaptureYaw, -JellyNames.v1).
//

import XCTest

final class PackPageCaptureUITests: XCTestCase {
    static let out = ProcessInfo.processInfo.environment["PACKPAGE_OUT"] ?? "/tmp/packpage_out"
    private let tipsSeen = ["shop", "town", "feed", "clean", "tricks", "book", "dress", "play", "spring", "park", "trophies", "race", "show", "volley", "camp", "powerup", "styles"].flatMap { ["-Jelbies.tip.\($0).v1", "YES"] }
    private func base(_ roster: String) -> [String] { ["-SetRoster", roster, "-MainMenu", "0", "-Intro", "0", "-Jelbies.started.v1", "YES", "-BlobDrops.v1", "5000", "-StoreSeed", "1", "-StoreOpen", "shop", "-Mute", "1", "-ClockHour", "12", "-BlobNoWander", "1", "-PackCaptureNoRetry", "YES", "-WearList", "flowerCrown,glassesRound,sneakerMint,bowtieSky", "-WearWho", "0"] }

    override func setUp() {
        continueAfterFailure = true
        try? FileManager.default.createDirectory(atPath: Self.out, withIntermediateDirectories: true)
    }
    override func tearDown() { XCUIDevice.shared.orientation = .portrait }

    private func shot(_ name: String) {
        try? XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: Self.out + "/\(name).png"))
    }
    private func el(_ app: XCUIApplication, _ id: String) -> XCUIElement { app.descendants(matching: .any).matching(identifier: id).firstMatch }

    /// Launches into the Shop, opens the store (and a pack page unless `front`), runs `steps`, and takes the picture.
    private func run(_ name: String, bar: String = "unavailable", roster: String = "pip,moss,lavender", extra: [String] = [], landscape: Bool = false, front: Bool = false, pack: String = "premium-featured-open",
                     settle: UInt32 = 8, steps: (XCUIApplication) -> Void = { _ in }) {
        let app = XCUIApplication()
        app.launchArguments += base(roster) + tipsSeen + ["-PackCaptureBar", bar, "-PackCapturePrice", "$2.99"] + extra
        app.launch()
        XCTAssertTrue(el(app, "shop-screen").waitForExistence(timeout: 180), "shop"); sleep(2)
        if landscape { XCUIDevice.shared.orientation = .landscapeLeft; sleep(3) }
        let b = el(app, "premium-entry"); XCTAssertTrue(b.waitForExistence(timeout: 10)); b.tap()
        XCTAssertTrue(el(app, "premium-featured-open").waitForExistence(timeout: 30), "store front"); sleep(3)
        if !front {
            let f = el(app, pack); XCTAssertTrue(f.waitForExistence(timeout: 5))
            var n = 0
            while !f.isHittable && n < 8 { app.swipeUp(); n += 1 }
            f.tap()
            sleep(settle)
        }
        steps(app)
        shot(name)
        app.terminate()
    }

    func testStates() {
        run("01_notavailable_bare_portrait")
        run("02_purchasable_bare_portrait", bar: "buy")
        run("03a_tryon_cap_glasses_watch_portrait", bar: "buy") { app in
            for id in ["snapbackDc", "nerdGlasses", "watchSport"] { self.el(app, "premium-try-\(id)").tap() }; sleep(3)
        }
        run("03b_cap_off_bare_head_portrait", bar: "buy") { app in
            for id in ["snapbackDc", "nerdGlasses", "watchSport", "snapbackDc"] { self.el(app, "premium-try-\(id)").tap() }; sleep(3)
        }
        run("04a_tricks_portrait", bar: "buy") { app in self.el(app, "premium-tab-1").tap(); sleep(1) }
        run("04b_trick_playing_portrait", bar: "buy") { app in self.el(app, "premium-tab-1").tap(); sleep(1); self.el(app, "premium-play-moonwalk").tap(); sleep(2) }
        run("08a_owned_portrait", bar: "owned")
        run("08b_waiting_portrait", bar: "pending")
        run("08c_loading_portrait", bar: "loading")
    }
    /// After trying things on, close everything: the room shows the Jelmiko in its own things.
    func testRoomAfterTryOn() {
        run("03c_room_after_tryon_shows_own_outfit", bar: "buy", settle: 6) { app in
            for id in ["snapbackDc", "nerdGlasses", "watchSport"] { self.el(app, "premium-try-\(id)").tap() }; sleep(2)
            let c = self.el(app, "premium-close"); NSLog("[packpage] close exists %d hittable %d frame %@", c.exists ? 1 : 0, c.isHittable ? 1 : 0, NSCoder.string(for: c.frame))
            // back to the front (the button at the top left of the page), then the X at the top right of the front, then the Shop's back button
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.09, dy: 0.1)).tap(); sleep(2); self.shot("03c_debug_front")
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.905, dy: 0.1)).tap(); sleep(3)
            self.shot("03c_debug_after_close"); sleep(1)
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.09, dy: 0.118)).tap(); sleep(6)
        }
    }
    func testAngles() {
        run("05a_angle_threequarter_portrait", bar: "buy", extra: ["-PackCaptureYaw", "0.6"])
        run("05b_angle_side_portrait", bar: "buy", extra: ["-PackCaptureYaw", "1.3"])
        run("05c_angle_back_portrait", bar: "buy", extra: ["-PackCaptureYaw", "2.9"])
    }
    func testHearts() {
        run("06_heart_pack_portrait", bar: "buy", pack: "premium-card-hearts")
        run("06b_heart_pack_all_on_portrait", bar: "buy", pack: "premium-card-hearts") { app in
            for id in ["heartGloss", "heartBoppers", "heartBracelet", "catPastel"] { let t = self.el(app, "premium-try-\(id)"); var n = 0; while !t.isHittable && n < 4 { app.swipeLeft(); n += 1 }; t.tap() }
            sleep(3)
        }
    }
    func testRosters() {
        run("07a_one_jelmiko_portrait", bar: "buy", roster: "pip")
        run("07b_three_long_names_portrait", bar: "buy", extra: ["-JellyNames.v1", "(Blue,Marshmallow,Buttercup,Snickerdoodle)"])
    }
    func testLandscape() {
        run("09a_landscape_notavailable", landscape: true)
        run("09b_landscape_purchasable", bar: "buy", landscape: true)
        run("12c_front_landscape_purchasable", bar: "buy", landscape: true, front: true)
        run("12d_front_landscape_notavailable", landscape: true, front: true)
    }
    func testNoTricksAndFeet() {
        run("13a_shades_purchasable_portrait", bar: "buy", pack: "premium-card-shades")
        run("13b_shades_notavailable_portrait", pack: "premium-card-shades")
        run("14_chill_clogs_portrait", bar: "buy", pack: "premium-card-chill")
        run("14a_chill_tryon_clogs_beanie_portrait", bar: "buy", pack: "premium-card-chill") { app in
            self.el(app, "premium-try-clogsComfy").tap(); self.el(app, "premium-try-beanieChunky").tap(); sleep(3)
        }
        run("14b_chill_clogs_owned_portrait", bar: "owned", pack: "premium-card-chill") { app in self.el(app, "premium-wear-clogsComfy").tap(); sleep(3) }
    }
    func testFrontScrolled() {
        run("15a_front_scrolled_bottom_portrait", bar: "buy", front: true) { app in for _ in 0..<4 { app.swipeUp() }; sleep(1) }
        run("15b_front_scrolled_bottom_landscape", bar: "buy", landscape: true, front: true) { app in for _ in 0..<4 { app.swipeUp() }; sleep(1) }
    }
    func testFront() {
        run("12a_front_portrait_purchasable", bar: "buy", front: true)
        run("12b_front_portrait_notavailable", front: true)
    }
    func testBigText() {
        run("11b_largest_text_portrait", bar: "buy", extra: ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"], settle: 10)
    }
    /// iPad / smallest iPhone: the runner picks the destination, the name tells which.
    func testDeviceShot() {
        let name = ProcessInfo.processInfo.environment["PACKPAGE_DEVICE"] ?? "device"
        run("\(name)_portrait", bar: "buy")
    }

    /// Nothing a Jelmiko wears or grows may be cut off or hidden under the top row: Matcha with the heart boppers, Teddy with the porkpie hat, Taro with the DC snapback.
    func testHeadroom() {
        for (view, yaw) in [("start", "0"), ("side", "1.3")] {
            run("16_matcha_boppers_\(view)", bar: "buy", roster: "moss", extra: ["-PackCaptureYaw", yaw], pack: "premium-card-hearts") { app in
                let t = self.el(app, "premium-try-heartBoppers"); var n = 0; while !t.isHittable && n < 4 { app.swipeLeft(); n += 1 }; t.tap(); sleep(3)
            }
            run("16_teddy_porkpie_\(view)", bar: "buy", roster: "teddy", extra: ["-PackCaptureYaw", yaw], pack: "premium-card-dapper") { app in
                self.el(app, "premium-try-porkpieCamel").tap(); sleep(3)
            }
            run("16_taro_snapback_\(view)", bar: "buy", roster: "lavender", extra: ["-PackCaptureYaw", yaw]) { app in
                self.el(app, "premium-try-snapbackDc").tap(); sleep(3)
            }
        }
    }

    /// The Chill pack with its seven tiles: the row at the start and scrolled to its end, the goggles / boots / both tried on (the Jelmiko spun to show the strap), and the largest text size.
    private func scrollTiles(_ app: XCUIApplication, to id: String) {
        let t = el(app, id); var n = 0
        while t.exists && t.frame.maxX > app.frame.width - 6 && n < 6 { el(app, "premium-try-beanieChunky").swipeLeft(); n += 1; sleep(1) }
    }
    func testChillSeven() {
        run("pack_chill_end_state", bar: "buy", extra: ["-Jelbies.firstPlayed.v1", "1"], pack: "premium-card-chill") { app in
            self.shot("pack_chill_default_first")
            self.scrollTiles(app, to: "premium-try-bootsFuzzy"); sleep(1); self.shot("pack_chill_default")
            self.el(app, "premium-try-bootsFuzzy").tap(); sleep(2); self.shot("pack_chill_boots_front")          // (front view, before any spin)
            self.el(app, "premium-try-bootsFuzzy").tap(); sleep(1)
            self.el(app, "premium-try-skiGoggles").tap(); sleep(2); self.shot("pack_chill_goggles_front")
            let a = app.coordinate(withNormalizedOffset: CGVector(dx: 0.25, dy: 0.28)), b = app.coordinate(withNormalizedOffset: CGVector(dx: 0.75, dy: 0.28))
            a.press(forDuration: 0.1, thenDragTo: b); sleep(2); self.shot("pack_chill_goggles")
            self.el(app, "premium-try-skiGoggles").tap(); sleep(1)
            self.el(app, "premium-try-bootsFuzzy").tap(); sleep(2); self.shot("pack_chill_boots")
            self.el(app, "premium-try-skiGoggles").tap(); sleep(2); self.shot("pack_chill_both")
            a.press(forDuration: 0.1, thenDragTo: b); sleep(2); self.shot("pack_chill_both_spun")
        }
        run("pack_chill_xxxl_first", bar: "buy", extra: ["-Jelbies.firstPlayed.v1", "1", "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"], pack: "premium-card-chill", settle: 10) { app in
            self.scrollTiles(app, to: "premium-try-bootsFuzzy"); sleep(1); self.shot("pack_chill_xxxl")
        }
    }
}
