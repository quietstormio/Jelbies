//
//  HeldControlUITests.swift
//  touch-j5-r1: does a press-and-hold control let go when its touch is taken away (the app stops being active, or a sheet comes over it)?
//  Step 1 of the job is these tests run on the base build (they only observe and write down what they saw: "J5 ..." lines in the log and in
//  J5_OUT/steps.txt). The `testNormal...` tests are the step 3 proof that ordinary presses are untouched.
//
//  Env (TEST_RUNNER_ prefix on the xcodebuild command line): J5_OUT = folder for pictures + steps.txt.
//  Case A needs a freshly ERASED simulator (microphone + speech never asked); B to E reuse the simulator after A accepted the alerts.
//

import XCTest

final class HeldControlUITests: XCTestCase {
    private var out: String { ProcessInfo.processInfo.environment["J5_OUT"] ?? "/tmp/j5_out" }
    private var app = XCUIApplication()

    override func setUpWithError() throws {
        guard let o = ProcessInfo.processInfo.environment["J5_OUT"], !o.isEmpty else { throw XCTSkip("J5_OUT not set: a measuring test, not a regression test") }
        continueAfterFailure = true
        try? FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)
    }

    // MARK: helpers

    private func step(_ s: String) {
        let line = String(format: "%.2f %@\n", Date().timeIntervalSince1970, s)
        NSLog("[j5] %@", s)
        let path = out + "/steps.txt"
        if let h = FileHandle(forWritingAtPath: path) { h.seekToEndOfFile(); h.write(line.data(using: .utf8)!); try? h.close() }
        else { try? line.write(toFile: path, atomically: true, encoding: .utf8) }
    }
    private func shot(_ name: String) {
        try? XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: "\(out)/\(name).png"))
    }
    private func el(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }
    private func launch(_ args: [String]) {
        XCUIDevice.shared.orientation = .portrait
        app = XCUIApplication()
        app.launchArguments += args
        app.launch()
    }
    private let homeArgs = ["-NewGame", "bob,moss,lavender", "-NewGameCoins", "5000", "-Mute", "1", "-MainMenu", "0", "-Intro", "0", "-ClockHour", "12", "-BlobNoWander", "1"]

    /// Cases A to E need the outside helper that makes the app inactive (J5_FIRE_AT, epoch seconds).
    private func requireFire() throws {
        guard ProcessInfo.processInfo.environment["J5_FIRE_AT"] != nil else { throw XCTSkip("J5_FIRE_AT not set") }
    }
    private func mic() -> XCUIElement { el("voice-mic") }
    private func micValue() -> String { (mic().value as? String) ?? "?" }
    /// "Got it" style tips that can cover the HUD.
    private func tips() {
        for _ in 0..<3 {
            var hit = false
            for l in ["Got it", "Okay", "OK"] where app.buttons[l].exists && app.buttons[l].isHittable { app.buttons[l].tap(); step("tip \(l)"); hit = true; sleep(1) }
            if el("tip-got-it").exists { el("tip-got-it").tap(); hit = true; sleep(1) }
            if !hit { break }
        }
    }
    /// Wait for the home room's mic (generous: a cold launch on a loaded Mac takes 40 s or more to the first frame).
    private func waitForMic() {
        XCTAssertTrue(mic().waitForExistence(timeout: 75), "the mic button never showed")
        sleep(3); tips()
    }
    /// The system permission alerts (springboard): log every button, tap the one that allows. Returns how many alerts were answered.
    @discardableResult
    private func answerSystemAlerts(seconds: TimeInterval) -> Int {
        let sb = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        var n = 0
        let end = Date().addingTimeInterval(seconds)
        var quietSince = Date()
        while Date() < end {
            let alert = sb.alerts.firstMatch
            if alert.exists {
                let labels = alert.buttons.allElementsBoundByIndex.map { $0.label }
                step("system alert '\(alert.label)' buttons \(labels)")
                let all = alert.buttons.allElementsBoundByIndex
                let pick = ["Allow", "OK", "Allow While Using App", "Allow Once"].compactMap { l in all.first(where: { $0.label == l }) }.first
                    ?? all.last(where: { !$0.label.lowercased().contains("don") && !$0.label.lowercased().contains("not") })
                if let p = pick { step("tapping '\(p.label)'"); p.tap(); n += 1 } else { step("no allow button found") ; break }
                quietSince = Date(); sleep(2)
            } else {
                if n > 0 && Date().timeIntervalSince(quietSince) > 6 { break }
                if n == 0 && Date().timeIntervalSince(quietSince) > 12 { break }
                usleep(500_000)
            }
        }
        return n
    }
    /// The app is made inactive from OUTSIDE by one bounded shell helper (`sleep N; simctl launch ... Preferences`) that fires at J5_FIRE_AT (epoch seconds).
    /// (XCUIDevice.press(.home) from a background queue fails: "only one gesture" while a press is held.) This waits until `lead` seconds before the
    /// fire time, so the hold that follows is on the control when the helper fires. Too late to cover = the case was NOT driven (written down, not guessed).
    private var firedMissed = false
    private func homeSoon(after lead: TimeInterval) {
        guard let fire = ProcessInfo.processInfo.environment["J5_FIRE_AT"].flatMap(Double.init) else { step("no J5_FIRE_AT: nothing will make the app inactive"); return }
        let wait = fire - Date().timeIntervalSince1970 - lead
        if wait < -1 { firedMissed = true; step("MISSED: the helper fires in \(Int(fire - Date().timeIntervalSince1970)) s, hold needs \(lead) s lead: NOT DRIVEN"); return }
        step(String(format: "waiting %.1f s so the helper fires %.1f s into the hold", max(0, wait), lead))
        if wait > 0 { Thread.sleep(forTimeInterval: wait) }
    }
    private func stateName(_ s: XCUIApplication.State) -> String {
        switch s { case .runningForeground: return "foreground"; case .runningBackground: return "background"; case .runningBackgroundSuspended: return "suspended"; case .notRunning: return "notRunning"; default: return "unknown" }
    }
    /// Average colour of a screenshot (r g b, 0...255): a pressed button is a different colour from a rest one.
    private func avg(_ s: XCUIScreenshot) -> String {
        guard let cg = s.image.cgImage else { return "?" }
        var px = [UInt8](repeating: 0, count: 4)
        let ctx = CGContext(data: &px, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        ctx?.interpolationQuality = .medium
        ctx?.draw(cg, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        return "\(px[0]) \(px[1]) \(px[2])"
    }
    private func back(to app: XCUIApplication) {
        step("app.state before activate: \(stateName(app.state))")
        app.activate()
        _ = app.wait(for: .runningForeground, timeout: 30)
        sleep(3)
        step("app.state after activate: \(stateName(app.state))")
    }

    // MARK: A. first press of a new player (a freshly erased simulator)

    func testA_FirstMicPress() throws {
        try requireFire()
        launch(homeArgs + ["-VoiceLog", "1"])
        waitForMic()
        step("A start mic value '\(micValue())' label '\(mic().label)'")
        // press 1: the explainer opens while the finger is down
        step("A press 1 down (1 s)"); mic().press(forDuration: 1); step("A press 1 up; explainer visible \(el("voice-notice-continue").waitForExistence(timeout: 5)); mic value '\(micValue())'")
        shot("A_1_explainer")
        // the probe with no permission confound: close the explainer WITHOUT continuing, press again: the explainer must come again on THIS press
        if el("voice-notice-close").exists { el("voice-notice-close").tap(); step("A closed explainer (voice-notice-close)") } else { app.swipeDown(); step("A swiped explainer down (no close button found)") }
        sleep(2)
        step("A explainer gone: \(!el("voice-notice-continue").exists); mic value '\(micValue())'")
        step("A press 2 down (1 s)"); mic().press(forDuration: 1); step("A press 2 up; explainer visible again: \(el("voice-notice-continue").waitForExistence(timeout: 5)); mic value '\(micValue())'")
        shot("A_2_explainer_again")
        if el("voice-notice-close").exists { el("voice-notice-close").tap() } else { app.swipeDown() }
        sleep(2)
        step("A press 3 down (1 s)"); mic().press(forDuration: 1); step("A press 3 up; explainer visible again: \(el("voice-notice-continue").waitForExistence(timeout: 5)); mic value '\(micValue())'")
        // continue -> the system alerts
        if el("voice-notice-continue").exists {
            el("voice-notice-continue").tap(); step("A tapped Continue")
            let n = answerSystemAlerts(seconds: 90)
            step("A system alerts answered: \(n)")
        } else { step("A no Continue button: cannot go on") }
        sleep(3); shot("A_3_after_alerts")
        step("A before press 4: explainer visible \(el("voice-notice-continue").exists), notice close \(el("voice-notice-close").exists), mic label '\(mic().label)' value '\(micValue())'")
        if el("voice-notice-close").exists { el("voice-notice-close").tap(); sleep(2); step("A closed a notice") }
        // press 4: the first hold after the permissions: does the listen start on THIS press?
        step("A press 4 down (2 s)"); mic().press(forDuration: 2); step("A press 4 up; mic value '\(micValue())' label '\(mic().label)'")
        sleep(3)
        step("A press 5 down (2 s)"); mic().press(forDuration: 2); step("A press 5 up; mic value '\(micValue())'")
        sleep(3); shot("A_4_end")
    }

    // MARK: B. mic held while the app stops being active (permissions already granted by case A)

    func testB_MicHeldWhileInactive() throws {
        try requireFire()
        launch(homeArgs + ["-VoiceLog", "1", "-VoiceFakeMic", "1", "-VoiceFakeText", "sit"])      // (a fake input: the simulator cannot run real speech)
        waitForMic()
        step("B start mic value '\(micValue())' label '\(mic().label)'")
        mic().press(forDuration: 1.2); sleep(3)       // a normal press first: the baseline
        step("B baseline press done, value '\(micValue())'")
        homeSoon(after: 3)
        step("B hold 7 s starts; state \(stateName(app.state))")
        mic().press(forDuration: 8)
        step("B hold returned; state \(stateName(app.state))")
        back(to: app)
        step("B after return: mic value '\(micValue())' (listening = still shown held) label '\(mic().label)'")
        shot("B_after_return")
        sleep(2)
        step("B 2 s later: mic value '\(micValue())'")
        mic().press(forDuration: 2); step("B next press done: value '\(micValue())'")
    }

    // MARK: C. volleyball stick held while the app stops being active

    private func startVolley(_ extra: [String] = []) {
        launch(["-SetRoster", "pip,moss,lavender", "-MainMenu", "0", "-Intro", "0", "-BlobDrops.v1", "1024", "-BlobNoWander", "1", "-ClockHour", "12", "-Mute", "1", "-volley.partner", "99", "-LobbyAuto", "volley"] + extra)
        XCTAssertTrue(el("volley-play").waitForExistence(timeout: 90), "no volley lobby")
        sleep(3); tips()
        el("volley-play").tap()
        step("volley play tapped")
        XCTAssertTrue(el("volley-jump").waitForExistence(timeout: 60), "no hit button")
        sleep(8)
        for l in ["Got it", "Okay", "OK", "Skip"] where app.buttons[l].exists && app.buttons[l].isHittable { app.buttons[l].tap(); sleep(1) }
    }

    func testC_VolleyStickHeldWhileInactive() throws {
        try requireFire()
        startVolley()
        shot("C_0_before")
        let from = app.coordinate(withNormalizedOffset: CGVector(dx: 0.25, dy: 0.62))
        let to = app.coordinate(withNormalizedOffset: CGVector(dx: 0.38, dy: 0.62))
        homeSoon(after: 3)
        step("C stick drag + hold 9 s starts; state \(stateName(app.state))")
        from.press(forDuration: 0.2, thenDragTo: to, withVelocity: .slow, thenHoldForDuration: 9)
        step("C stick hold returned; state \(stateName(app.state))")
        back(to: app)
        sleep(1); shot("C_1_after_return")
        sleep(3); shot("C_2_after_return_3s")
        step("C done (look at C_1 / C_2: is the white stick ring still drawn with no finger down?)")
    }

    func testE_VolleyHitHeldWhileInactive() throws {
        try requireFire()
        startVolley()
        let hit = el("volley-jump")
        step("E hit button frame \(hit.frame)")
        shot("E_0_before")
        step("E rest colour \(avg(hit.screenshot()))")
        homeSoon(after: 3)
        hit.press(forDuration: 7)
        step("E hit hold returned; state \(stateName(app.state))")
        back(to: app)
        step("E after return colour \(avg(el("volley-jump").screenshot()))")
        shot("E_1_after_return")
        sleep(2)
        step("E 2 s later colour \(avg(el("volley-jump").screenshot()))")
    }

    // MARK: D. Race and Show foot buttons

    private func waitForRaceGo() {
        let cont = app.buttons["Continue"]
        let start = Date()
        while !el("race-left").exists, Date().timeIntervalSince(start) < 120 { if cont.exists, cont.isHittable { cont.tap() }; Thread.sleep(forTimeInterval: 1) }
        XCTAssertTrue(el("race-left").exists, "race-left never appeared")
        XCTAssertTrue(el("race-count").waitForExistence(timeout: 30), "no countdown")
        var t = 0.0
        while el("race-count").exists, t < 25 { Thread.sleep(forTimeInterval: 0.25); t += 0.25 }
        Thread.sleep(forTimeInterval: 0.6)
    }
    private let raceArgs = ["-SetRoster", "pip,pearl", "-MainMenu", "0", "-Intro", "0", "-Jelbies.started.v1", "YES", "-BlobDrops.v1", "1024", "-NeedsHappy", "1", "-Mute", "1",
                            "-RaceStart", "1", "-RaceStartDelay", "3", "-RaceSeed", "7", "-RaceControl", "taps"]

    func testD_RaceFootHeldWhileInactive() throws {
        try requireFire()
        launch(raceArgs)
        waitForRaceGo()
        let b = el("race-left")
        step("D race-left frame \(b.frame) rest colour \(avg(b.screenshot()))")
        shot("D_0_before")
        homeSoon(after: 3)
        b.press(forDuration: 7)
        step("D race hold returned; state \(stateName(app.state))")
        back(to: app)
        step("D after return: race-left exists \(el("race-left").exists) colour \(avg(el("race-left").screenshot()))")
        shot("D_1_after_return")
        sleep(2)
        step("D 2 s later colour \(avg(el("race-left").screenshot()))")
    }

    func testD2_ShowFootHeldWhileInactive() throws {
        try requireFire()
        launch(["-SetRoster", "bob", "-MainMenu", "0", "-Intro", "0", "-Jelbies.started.v1", "YES", "-BlobNoWander", "1", "-ClockHour", "12", "-Mute", "1", "-WearList", "none", "-ShowStart", "1", "-RaceStartDelay", "3", "-ShowSeed", "7"])
        let left = el("show-left")
        let t0 = Date()
        while !left.exists, Date().timeIntervalSince(t0) < 240 { Thread.sleep(forTimeInterval: 1) }
        step("D2 show-left appeared: \(left.exists) after \(Int(Date().timeIntervalSince(t0))) s")
        guard left.exists else { shot("D2_no_show_left"); return }
        step("D2 show-left frame \(left.frame) rest colour \(avg(left.screenshot()))")
        shot("D2_0_before")
        homeSoon(after: 3)
        left.press(forDuration: 7)
        step("D2 show hold returned; state \(stateName(app.state))")
        back(to: app)
        step("D2 after return: show-left exists \(el("show-left").exists) colour \(el("show-left").exists ? avg(el("show-left").screenshot()) : "-")")
        shot("D2_1_after_return")
        sleep(2)
        step("D2 2 s later colour \(el("show-left").exists ? avg(el("show-left").screenshot()) : "-")")
    }

    // MARK: step 3: ordinary press-and-lift cycles never take the "let go after a cancelled touch" path.
    // 20 cycles per control, mixed lengths 0.05 / 0.3 / 1 / 2 s. The shell counts "[touch]" lines in the app log afterwards: must be 0.

    private let lengths: [TimeInterval] = [0.05, 0.3, 1, 2]

    func testNormal_MicHolds() {
        launch(homeArgs + ["-VoiceLog", "1", "-VoiceFakeMic", "1", "-VoiceFakeText", "sit"])
        waitForMic()
        step("NORMAL mic start 20 cycles")
        for i in 0..<20 {
            let d = lengths[i % 4]
            mic().press(forDuration: d); usleep(900_000)
            if micValue() != "ready" { step("NORMAL mic cycle \(i) (\(d) s): value '\(micValue())' after the lift (not ready)") }
        }
        step("NORMAL mic 20 cycles done, value '\(micValue())'")
    }

    /// Tap-to-talk (setting on): one tap starts a listen with no finger on the button; it must NOT be cut.
    func testNormal_MicTapMode() {
        launch(homeArgs + ["-VoiceLog", "1", "-VoiceFakeMic", "1", "-VoiceFakeText", "sit", "-A11yTapToTalk", "1"])
        waitForMic()
        step("TAPMODE label '\(mic().label)' value '\(micValue())'")
        mic().tap(); usleep(1_500_000)
        step("TAPMODE after one tap (finger up): value '\(micValue())' (listening = the listen goes on without a finger)")
        usleep(2_000_000)
        step("TAPMODE 2 s later: value '\(micValue())'")
        mic().tap(); usleep(1_000_000)
        step("TAPMODE after the second tap: value '\(micValue())'")
    }

    /// The slashed mic (the simulator has no usable speech): a press goes the retry path; nothing may call cancel.
    func testNormal_MicSlashed() {
        launch(homeArgs + ["-VoiceLog", "1"])
        waitForMic()
        step("SLASHED label '\(mic().label)' value '\(micValue())'")
        mic().press(forDuration: 1); usleep(1_500_000)
        step("SLASHED after one press: value '\(micValue())' notice up \(el("voice-notice-close").exists)")
    }

    func testNormal_RaceFoot() {
        launch(raceArgs)
        waitForRaceGo()
        var done = 0
        for i in 0..<20 where el("race-left").exists { el("race-left").press(forDuration: lengths[i % 4]); done += 1; usleep(100_000) }          // (the race ends by itself: as many as it allows)
        step("NORMAL race foot \(done) cycles done; colour \(el("race-left").exists ? avg(el("race-left").screenshot()) : "gone: the race ended") (rest was 236 230 213)")
    }

    func testNormal_ShowFoot() {
        launch(["-SetRoster", "bob", "-MainMenu", "0", "-Intro", "0", "-Jelbies.started.v1", "YES", "-BlobNoWander", "1", "-ClockHour", "12", "-Mute", "1", "-WearList", "none", "-ShowStart", "1", "-RaceStartDelay", "3", "-ShowSeed", "7"])
        XCTAssertTrue(el("show-left").waitForExistence(timeout: 240))
        var done = 0
        for i in 0..<20 where el("show-left").exists { el("show-left").press(forDuration: lengths[i % 4]); done += 1; usleep(200_000) }
        step("NORMAL show foot \(done) cycles done; colour \(el("show-left").exists ? avg(el("show-left").screenshot()) : "gone")")
    }

    func testNormal_VolleyStick() {
        startVolley()
        let from = app.coordinate(withNormalizedOffset: CGVector(dx: 0.25, dy: 0.62))
        let to = app.coordinate(withNormalizedOffset: CGVector(dx: 0.38, dy: 0.62))
        for i in 0..<20 { from.press(forDuration: lengths[i % 4], thenDragTo: to, withVelocity: .slow, thenHoldForDuration: lengths[(i + 1) % 4]); usleep(200_000) }
        step("NORMAL volley stick 20 cycles done")
    }

    func testNormal_VolleyHit() {
        startVolley()
        for i in 0..<20 { el("volley-jump").press(forDuration: lengths[i % 4]); usleep(300_000) }
        step("NORMAL volley hit 20 cycles done; hit colour \(avg(el("volley-jump").screenshot())) (rest was 242 228 202)")
    }
}
