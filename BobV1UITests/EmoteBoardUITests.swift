//
//  EmoteBoardUITests.swift
//  emote-mix-r1 (2026-12-09): MEASURE-ONLY capture aid, not a regression test. For each pair kind in EB_KINDS (comma list) it launches the real app with the game's own camera
//  (-NewGame bob,pearl -MainMenu 0 -AutoContinue 1 -Intro 0 -Mute 1 -NeedsHappy 1 -ClockHour 14 -ContactDemo <kind> -ContactDemoDelay 4; no -ContactCam, no -RoomWide), takes screenshots while the
//  forced emote runs, and keeps three frames from the in-place part of it (30 %, 50 %, 70 % between the first session tick with phase >= 1 and the end) as <EB_OUT>/<kind>_a|mid|c.png,
//  plus <kind>.demolog. Env (TEST_RUNNER_ prefix): EB_OUT, EB_KINDS.
//

import XCTest

final class EmoteBoardUITests: XCTestCase {
    func testBoard() throws {
        let env = ProcessInfo.processInfo.environment
        guard let out = env["EB_OUT"], !out.isEmpty, let kindsEnv = env["EB_KINDS"], !kindsEnv.isEmpty else { throw XCTSkip("EB_OUT / EB_KINDS not set") }
        try FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)
        for kind in kindsEnv.split(separator: ",").map(String.init) {
            let log = out + "/" + kind + ".demolog"
            try? FileManager.default.removeItem(atPath: log)
            let app = XCUIApplication()
            app.launchArguments += ["-NewGame", "bob,pearl", "-MainMenu", "0", "-AutoContinue", "1", "-Intro", "0", "-Mute", "1", "-NeedsHappy", "1", "-ClockHour", "14", "-ContactDemo", kind, "-ContactDemoDelay", "4"]
            app.launchEnvironment["CONTACTDEMO_LOG"] = log
            app.launch()
            _ = app.buttons["care-menu"].waitForExistence(timeout: 90)
            func epoch(_ key: String) -> Double? {
                guard let txt = try? String(contentsOfFile: log, encoding: .utf8), let r = txt.range(of: key + "=", options: .backwards) else { return nil }
                return Double(txt[r.upperBound...].prefix(while: { $0 != "\n" && $0 != " " }))
            }
            var frames: [(t: Double, png: Data)] = []
            let t0 = Date()
            var startSeen: Double?
            while Date().timeIntervalSince(t0) < 150 {
                let now = Date().timeIntervalSince1970
                if startSeen == nil { startSeen = epoch("startEpoch") }
                if let e = epoch("endEpoch"), now > e + 0.5 { break }
                if let txt = try? String(contentsOfFile: log, encoding: .utf8), txt.contains("started=0") { break }          // (the forced start was refused: nothing to picture)
                if startSeen != nil {
                    frames.append((now, XCUIScreen.main.screenshot().pngRepresentation))
                    if frames.count > 140 { frames = frames.enumerated().filter { $0.offset % 2 == 0 }.map { $0.element } }
                }
            }
            app.terminate()
            guard let txt = try? String(contentsOfFile: log, encoding: .utf8), !frames.isEmpty else { try? "no frames".write(toFile: out + "/" + kind + ".none", atomically: true, encoding: .utf8); continue }
            var inPlace: Double? = nil
            for line in txt.split(separator: "\n") where line.contains(" tick t=") {
                let parts = line.split(separator: " ")
                guard let tt = parts.first(where: { $0.hasPrefix("t=") }).flatMap({ Double($0.dropFirst(2)) }), let ph = parts.first(where: { $0.hasPrefix("ph=") }).flatMap({ Int($0.dropFirst(3)) }) else { continue }
                if ph >= 1 { inPlace = tt; break }
            }
            let s0 = inPlace ?? startSeen ?? frames[0].t
            let e0 = epoch("endEpoch") ?? frames.last!.t
            try? "inPlaceStart=\(s0) end=\(e0) usedPhase=\(inPlace != nil) frames=\(frames.count) first=\(frames[0].t) last=\(frames.last!.t)".write(toFile: out + "/" + kind + ".span", atomically: true, encoding: .utf8)
            for (name, frac) in [("a", 0.3), ("mid", 0.5), ("c", 0.7)] {
                let want = s0 + (e0 - s0) * frac
                if let f = frames.min(by: { abs($0.t - want) < abs($1.t - want) }) { try? f.png.write(to: URL(fileURLWithPath: out + "/" + kind + "_" + name + ".png")) }
            }
        }
    }

    /// emote-mix-r2: 8 frames spread over the WHOLE forced emote (start to end) for each kind in EB_KINDS and the pair EB_PAIR (default bob,pearl): <EB_OUT>/<EB_TAG>_<kind>_f0...f7.png + <kind>.sheetspan (wall seconds).
    func testSheet() throws {
        let env = ProcessInfo.processInfo.environment
        guard let out = env["EB_OUT"], !out.isEmpty, let kindsEnv = env["EB_KINDS"], !kindsEnv.isEmpty else { throw XCTSkip("EB_OUT / EB_KINDS not set") }
        let pair = env["EB_PAIR"] ?? "bob,pearl", tag = env["EB_TAG"] ?? "p"
        try FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)
        for kind in kindsEnv.split(separator: ",").map(String.init) {
            let log = out + "/" + tag + "_" + kind + ".demolog"
            try? FileManager.default.removeItem(atPath: log)
            let app = XCUIApplication()
            app.launchArguments += ["-NewGame", pair, "-MainMenu", "0", "-AutoContinue", "1", "-Intro", "0", "-Mute", "1", "-NeedsHappy", "1", "-ClockHour", "14", "-ContactDemo", kind, "-ContactDemoDelay", "4"]
            app.launchEnvironment["CONTACTDEMO_LOG"] = log
            app.launch()
            _ = app.buttons["care-menu"].waitForExistence(timeout: 90)
            func epoch(_ key: String) -> Double? {
                guard let txt = try? String(contentsOfFile: log, encoding: .utf8), let r = txt.range(of: key + "=", options: .backwards) else { return nil }
                return Double(txt[r.upperBound...].prefix(while: { $0 != "\n" && $0 != " " }))
            }
            var frames: [(t: Double, png: Data)] = []
            let t0 = Date()
            var startSeen: Double?
            while Date().timeIntervalSince(t0) < 150 {
                let now = Date().timeIntervalSince1970
                if startSeen == nil { startSeen = epoch("startEpoch") }
                if let e = epoch("endEpoch"), now > e + 0.5 { break }
                if let txt = try? String(contentsOfFile: log, encoding: .utf8), txt.contains("started=0") { break }
                if startSeen != nil {
                    frames.append((now, XCUIScreen.main.screenshot().pngRepresentation))
                    if frames.count > 140 { frames = frames.enumerated().filter { $0.offset % 2 == 0 }.map { $0.element } }
                }
            }
            app.terminate()
            guard !frames.isEmpty, let s0 = startSeen else { try? "no frames".write(toFile: out + "/" + tag + "_" + kind + ".none", atomically: true, encoding: .utf8); continue }
            let e0 = epoch("endEpoch") ?? frames.last!.t
            try? "start=\(s0) end=\(e0) wall=\(e0 - s0) frames=\(frames.count)".write(toFile: out + "/" + tag + "_" + kind + ".sheetspan", atomically: true, encoding: .utf8)
            for i in 0..<8 {
                let want = s0 + (e0 - s0) * (Double(i) + 0.5) / 8
                if let f = frames.min(by: { abs($0.t - want) < abs($1.t - want) }) { try? f.png.write(to: URL(fileURLWithPath: out + "/" + tag + "_" + kind + "_f\(i).png")) }
            }
        }
    }
}
