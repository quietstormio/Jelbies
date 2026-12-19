//
//  VolleyLedgerTests.swift
//  The point ledger of Jelly Volleyball (volley-ledger-r1): how every point ends, per scripted player, per level. Measurement only: skipped unless TEST_RUNNER_VOLLEY_LEDGER_DIR is set.
//  Run it with tools/volley_ledger.sh. Two routes, one line per point (`LEDGER ...`) and one per match (`MATCH ...`):
//    real  the real GameCare court with the real soft bodies (the glue feeds every 4th particle to the sim), the script on the sim's stick and Hit button;
//    kin   the kinematic stand-in bodies of VolleyHarness (fast; used as the cross-check of the real route).
//  Settings (all TEST_RUNNER_ prefixed): VOLLEY_LEDGER_DIR, _ROUTE=real|kin|both, _SCRIPTS=ideal,sloppy,idle, _TIERS=sandcastle,shore,reef,tidal, _MATCHES (per tier per script, default 4),
//  _OFF=1 (ledger off: the no-change proof), _SEED0, _MINUTES (wall-clock cap of the real route, default 60).
//

import XCTest
import simd
@testable import BobV1

@MainActor
final class VolleyLedgerTests: XCTestCase {
    nonisolated(unsafe) static var keep: [AnyObject] = []

    private static func profile(_ n: String) -> VolleyScriptProfile? {
        switch n { case "ideal": return .ideal; case "sloppy": return .sloppy; case "idle": return .idleScript; case "ordinary": return .ordinary; case "skilled": return .skilled; default: return nil }
    }

    private func env(_ k: String) -> String? { ProcessInfo.processInfo.environment["VOLLEY_LEDGER_" + k] }

    static func line(route: String, seed: UInt64, tier: VolleyTier, script: String, match: Int, point: Int, r: VolleyPointRec) -> String {
        let tl = r.touches.map { String(format: "p%d:%@:%@@%.2f%@", $0.player, "\($0.kind)", "\($0.quality)", $0.t, $0.designedMiss ? "!" : "") }.joined(separator: ",")
        return String(format: "LEDGER route=%@ seed=%llu tier=%@ script=%@ match=%d point=%d server=%@ srv=p%d touches=[%@] n=%d end=%@ def=%@ secs=%.2f winner=%@ score=%d-%d land=%.2f,%.2f detail=\"%@\"",
                      route, seed, tier.rawValue, script, match, point, r.serverTeam == 0 ? "player" : "computer", r.serverIndex, tl, r.touches.count, r.end, r.defenders, r.secs, r.winner == 0 ? "player" : "computer", r.score[0], r.score[1], r.land.x, r.land.y, r.detail)
    }

    private func append(_ text: String, to url: URL) {
        if !FileManager.default.fileExists(atPath: url.path) { FileManager.default.createFile(atPath: url.path, contents: nil) }
        if let h = try? FileHandle(forWritingTo: url) { h.seekToEndOfFile(); h.write(Data((text + "\n").utf8)); try? h.close() }
    }

    // the real court (as VolleyFixesTests builds it)
    @MainActor private struct Court {
        let room: RaceThreeTests.Room
        var care: GameCare { room.care }
        func step() { room.step(); care.tickVolley(room.actors, dt: room.actors[0].sim.stepDt) }
        var sim: VolleySim { care.volley.sim! }
    }

    private func court(seed: UInt64, tier: VolleyTier) -> Court? {
        let room = RaceThreeTests.Room(count: 2)
        Self.keep.append(room)
        let c = Court(room: room)
        c.care.startVolley(jelly: 0, mode: .match(tier), seed: seed)
        var guardTicks = 0
        while !(c.care.volley.live && c.care.volley.sim?.phase == .serveWait) && guardTicks < 60 * 40 { c.step(); guardTicks += 1 }
        return c.care.volley.live ? c : nil
    }

    /// Serve-only proof on the real bodies (volley-serve-r1): matches played as usual, but the moment a serve has been received (a second touch) the point is handed to the RECEIVING side with
    /// `forcePoint`, so the serve alternates between the two sides and every match gives about five serves in a fraction of the time. A serve that is never touched by the receiver ends by itself
    /// (never struck, out, into the net, landed). One `LEDGER` line per serve in ledger_serves.txt (end `forced` with n >= 2 = the serve was received). SERVES = matches per level per script (default 4).
    func testVolleyServeLoop() throws {
        guard let dir = env("DIR"), env("SERVES") != nil else { throw XCTSkip("set TEST_RUNNER_VOLLEY_LEDGER_DIR and _SERVES to run the serve loop") }
        let folder = URL(fileURLWithPath: dir, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let scripts = (env("SCRIPTS") ?? "ideal,sloppy,idle").split(separator: ",").map(String.init)
        let tiers = (env("TIERS") ?? "sandcastle,shore,reef,tidal").split(separator: ",").compactMap { VolleyTier(rawValue: String($0)) }
        let per = Int(env("SERVES") ?? "") ?? 4
        let seed0 = UInt64(env("SEED0") ?? "") ?? 9000
        let minutes = Double(env("MINUTES") ?? "") ?? 60
        let saved = (VolleyTuning.hard, VolleyTuning.old, VolleyTuning.facing, VolleyTuning.keepApart)
        VolleyTuning.hard = false; VolleyTuning.old = env("OLD") == "1"; VolleyTuning.facing = true; VolleyTuning.keepApart = true
        VolleyLedger.on = true
        defer { VolleyLedger.on = false; (VolleyTuning.hard, VolleyTuning.old, VolleyTuning.facing, VolleyTuning.keepApart) = saved }
        let out = folder.appendingPathComponent("ledger_serves.txt")
        try? FileManager.default.removeItem(at: out)
        append("HEADER serve-loop old=\(VolleyTuning.old) matches_per_tier_per_script=\(per) seed0=\(seed0) scripts=\(scripts) tiers=\(tiers.map(\.rawValue))", to: out)
        let start = Date()
        outer: for m in 0..<per {
            for script in scripts {
                guard let prof = Self.profile(script) else { continue }
                for tier in tiers {
                    if Date().timeIntervalSince(start) > minutes * 60 { append("CUTOFF at match \(m)", to: out); break outer }
                    let seed = seed0 + UInt64(m) * 7919 + UInt64(tier.index) * 104729
                    guard let c = court(seed: seed, tier: tier) else { append("SKIPPED seed=\(seed)", to: out); continue }
                    var scr = VolleyScript(prof, seed: seed)
                    let dt = c.room.actors[0].sim.stepDt
                    var ticks = 0, done = 0
                    while c.care.volley.live, c.sim.phase != .over, ticks < 60 * 300 {
                        var s = c.sim
                        scr.drive(&s, dt: dt)
                        if s.phase == .rally, s.led.touches.count >= 2, s.lastHit >= 0 {          // the serve was received: hand the point to the receiving side (side out: the serve alternates)
                            let receiving = 1 - s.led.serverTeam
                            s.forcePoint(team: receiving)
                        }
                        c.care.volley.sim = s
                        c.step(); ticks += 1
                        let n = c.sim.led.records.count
                        if n > done {
                            for k in done..<n { append(Self.line(route: "serve", seed: seed, tier: tier, script: script, match: m + 1, point: k + 1, r: c.sim.led.records[k]), to: out) }
                            done = n
                        }
                    }
                }
            }
        }
        append("DONE serve-loop wall_seconds=\(Int(Date().timeIntervalSince(start)))", to: out)
    }

    func testVolleyLedger() throws {
        guard let dir = env("DIR"), !dir.isEmpty else { throw XCTSkip("set TEST_RUNNER_VOLLEY_LEDGER_DIR to run the point ledger") }
        let folder = URL(fileURLWithPath: dir, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let routes = (env("ROUTE") ?? "real").split(separator: ",").flatMap { $0 == "both" ? ["real", "kin"] : [String($0)] }
        let scripts = (env("SCRIPTS") ?? "ideal,sloppy,idle").split(separator: ",").map(String.init)
        let tiers = (env("TIERS") ?? "sandcastle,shore,reef,tidal").split(separator: ",").compactMap { VolleyTier(rawValue: String($0)) }
        let per = Int(env("MATCHES") ?? "") ?? 4
        let seed0 = UInt64(env("SEED0") ?? "") ?? 5000
        let minutes = Double(env("MINUTES") ?? "") ?? 60
        // the tuning that ships (UserDefaults defaults), set explicitly and put back
        let saved = (VolleyTuning.hard, VolleyTuning.old, VolleyTuning.facing, VolleyTuning.keepApart)
        VolleyTuning.hard = false; VolleyTuning.old = false; VolleyTuning.facing = true; VolleyTuning.keepApart = true
        VolleyLedger.on = env("OFF") != "1"          // (OFF=1: the same matches with the ledger off, to prove the recording changes nothing: the MATCH lines must be identical)
        defer { VolleyLedger.on = false; (VolleyTuning.hard, VolleyTuning.old, VolleyTuning.facing, VolleyTuning.keepApart) = saved }
        for route in routes {
            let out = folder.appendingPathComponent("ledger_\(route).txt")
            try? FileManager.default.removeItem(at: out)
            append("HEADER route=\(route) zoneMode=\(VolleySim.zoneMode) hard=\(VolleyTuning.hard) old=\(VolleyTuning.old) facing=\(VolleyTuning.facing) keepApart=\(VolleyTuning.keepApart) matches_per_tier_per_script=\(per) seed0=\(seed0) scripts=\(scripts) tiers=\(tiers.map(\.rawValue)) firstServe=player ballSpeedScale=1 assists=off", to: out)
            let start = Date()
            outer: for script in scripts {
                guard let prof = Self.profile(script) else { XCTFail("unknown script \(script)"); continue }
                for tier in tiers {
                    for m in 0..<per {
                        if route == "real", Date().timeIntervalSince(start) > minutes * 60 { append("CUTOFF wall-clock cap reached at script=\(script) tier=\(tier.rawValue) match=\(m)", to: out); break outer }
                        let seed = seed0 + UInt64(m) * 7919 + UInt64(tier.index) * 104729
                        var records: [VolleyPointRec] = [], win = false, score = [0, 0], secs: Float = 0, earned = 0, inputs = 0, finished = true
                        if route == "real" {
                            guard let c = court(seed: seed, tier: tier) else { append("SKIPPED seed=\(seed) tier=\(tier.rawValue) script=\(script): the court did not start", to: out); continue }
                            var scr = VolleyScript(prof, seed: seed)
                            let dt = c.room.actors[0].sim.stepDt
                            var ticks = 0
                            while c.care.volley.live, c.sim.phase != .over, ticks < 60 * 400 {
                                var s = c.sim
                                scr.drive(&s, dt: dt)
                                c.care.volley.sim = s
                                c.step(); ticks += 1
                            }
                            c.step(); c.step()          // (the settlement)
                            let s = c.sim
                            finished = s.phase == .over
                            records = s.led.records; win = s.winner == 0; score = s.score; secs = Float(ticks) * dt; inputs = s.humanInputs
                            earned = c.care.volley.earned
                        } else {
                            let r = VolleyHarness.play(tier: tier, seed: seed, profile: prof)
                            finished = r.score.contains { $0 >= VolleyTuning.pointsToWin }
                            records = r.ledger; win = r.win; score = r.score; secs = r.seconds; inputs = r.humanInputs
                            let played = win || inputs >= VolleySim.minInputsToCount
                            earned = played ? VolleyTuning.drops(win: win, tier: tier) : 0
                        }
                        for (k, r) in records.enumerated() { append(Self.line(route: route, seed: seed, tier: tier, script: script, match: m + 1, point: k + 1, r: r), to: out) }
                        append(String(format: "MATCH route=%@ seed=%llu tier=%@ script=%@ match=%d finished=%d win=%d score=%d-%d secs=%.1f points=%d earned=%d humanInputs=%d", route, seed, tier.rawValue, script, m + 1, finished ? 1 : 0, win ? 1 : 0, score[0], score[1], secs, records.count, earned, inputs), to: out)
                    }
                }
            }
            append("DONE route=\(route) wall_seconds=\(Int(Date().timeIntervalSince(start)))", to: out)
        }
    }
}
