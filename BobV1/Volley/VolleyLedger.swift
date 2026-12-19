//
//  VolleyLedger.swift
//  Measuring aid (2026-12-18, volley-ledger-r1): how every point of Jelly Volleyball ends. VolleySim feeds it at five places (the toss, a touch, a net hit, each rally step, the
//  point). It only READS the sim and appends to its own arrays: no random draw, no change to any value or decision, and it is off (`VolleyLedger.on == false`) in normal play.
//  The tests (BobV1Tests/VolleyLedgerTests.swift) switch it on and write one `LEDGER ...` line per point; tools/volley_ledger.sh makes the table.
//

import Foundation
import simd

nonisolated enum VolleyLedger {
    /// Off in the game. The ledger test turns it on.
    nonisolated(unsafe) static var on = false
}

nonisolated enum VolleyEndCause: Sendable { case landed, fault, softLock, forced }

nonisolated struct VolleyTouchRec: Sendable {
    var player: Int, kind: VolleyHit, quality: VolleyQuality, t: Float
    /// A deliberate miss rolled by the computer's `mishit` chance on this shot.
    var designedMiss: Bool
}

nonisolated struct VolleyPointRec: Sendable {
    var serverTeam: Int, serverIndex: Int
    var touches: [VolleyTouchRec]
    var end: String, defenders: String, detail: String
    var secs: Float
    /// The team that got the point.
    var winner: Int
    var score: [Int]
    var land: SIMD2<Float>
}

nonisolated struct VolleyLedgerState: Sendable {
    var records: [VolleyPointRec] = []
    var touches: [VolleyTouchRec] = []
    var tossClock: Float = 0, tossed = false
    var serverTeam = 0, serverIndex = 0
    /// Net hits since the last touch (and in the whole rally).
    var netSince = 0, netTotal = 0
    /// Net hits between the second-to-last and the last touch (what the ball did before the touch that was just made).
    var netBeforeLastTouch = 0
    /// Per player since the last touch (or the toss): left the ground / the stand, and the ground walked.
    var acted = [Bool](repeating: false, count: 4)
    var path = [Float](repeating: 0, count: 4)
    var lastPos = [SIMD2<Float>](repeating: .zero, count: 4)
    var turnedAtTouch = 0
    /// Roll-offs (`VolleySim.rollSerial`) and net hits of the point, each "p<player>@<seconds since the toss>:<why>" / "<seconds>": printed in the point's detail (`rolls=[..] nets=[..]`).
    var rolls: [String] = [], netTimes: [String] = [], rollSeen = 0
    /// Where everybody stood, and the clock, when the last touch was made (the own-side drop question: could a teammate have got there in time).
    var posAtTouch = [SIMD2<Float>](repeating: .zero, count: 4)
    var clockAtTouch: Float = 0
    /// The serve: when the server's jump began (clock), and the least gap between the ball and any sample of the server's body since the toss.
    var serveJumpAt: Float?
    var serveMinGap: Float = .infinity
    var serveLastGap: Float = .infinity
    /// At the moment of the least gap: how far apart ball and server were in depth (a touch needs it under `zReach`), the server's cooldown, and his act.
    var serveZAtMin: Float = 0, serveCoolAtMin: Float = 0, serveActAtMin = ""
    /// Depth (z) of the ball and of the server body at the toss and at the least gap.
    var tossBallZ: Float = 0, tossServerZ: Float = 0, minBallZ: Float = 0, minServerZ: Float = 0

    mutating func begin(_ s: VolleySim, server i: Int) {
        rolls = []; netTimes = []; rollSeen = s.rollSerial
        touches = []; tossClock = s.clock; tossed = true; serverTeam = s.players[i].team; serverIndex = i
        tossBallZ = s.ball.z; tossServerZ = s.players[i].z
        netSince = 0; netTotal = 0; serveJumpAt = nil; serveMinGap = .infinity; serveLastGap = .infinity
        resetWatch(s)
    }

    mutating func resetWatch(_ s: VolleySim) {
        for i in 0..<min(4, s.players.count) { acted[i] = false; path[i] = 0; lastPos[i] = SIMD2(s.players[i].x, s.players[i].z) }
        turnedAtTouch = s.turnedAway
        netSince = 0
        for i in 0..<min(4, s.players.count) { posAtTouch[i] = SIMD2(s.players[i].x, s.players[i].z) }
        clockAtTouch = s.clock
    }

    mutating func touch(_ s: VolleySim, player i: Int, kind: VolleyHit, quality: VolleyQuality, designedMiss: Bool) {
        netBeforeLastTouch = netSince
        touches.append(VolleyTouchRec(player: i, kind: kind, quality: quality, t: s.clock - tossClock, designedMiss: designedMiss))
        resetWatch(s)
    }

    mutating func track(_ s: VolleySim) {
        if s.rollSerial != rollSeen { rollSeen = s.rollSerial; rolls.append(String(format: "p%d@%.2f:%@", s.lastRollPlayer, s.clock - tossClock, s.lastRollWhy)) }
        for i in 0..<min(4, s.players.count) {
            let p = s.players[i]
            let q = SIMD2(p.x, p.z)
            path[i] += simd_distance(q, lastPos[i]); lastPos[i] = q
            if p.act != .stand || !p.grounded { acted[i] = true }
        }
        if touches.isEmpty, tossed, s.players.indices.contains(serverIndex) {
            let p = s.players[serverIndex]
            if p.act == .jump, serveJumpAt == nil { serveJumpAt = s.clock - tossClock }
            var g = Float.infinity
            for sp in p.samples { g = min(g, simd_distance(sp, s.ball.pos) - VolleyTuning.ballR) }
            serveLastGap = g
            if g < serveMinGap { serveMinGap = g; serveZAtMin = abs(s.ball.z - p.z); serveCoolAtMin = p.cooldown; serveActAtMin = "\(p.act)"; minBallZ = s.ball.z; minServerZ = p.z }
        }
    }

    /// How the team on whose side the ball came down behaved since the last touch.
    func behavior(_ s: VolleySim, team: Int, land: SIMD2<Float>) -> (String, Float) {
        let idx = [team * 2, team * 2 + 1].filter { s.players.indices.contains($0) }
        let d = idx.map { simd_distance(SIMD2(s.players[$0].x, s.players[$0].z), land) }
        let nearest = d.min() ?? 9
        if s.turnedAway > turnedAtTouch { return ("rolled_off", nearest) }
        if idx.count == 2, d[0] < 1.4, d[1] < 1.4 { return ("mixup", nearest) }
        if idx.contains(where: { acted[$0] }) { return ("attempt", nearest) }
        if idx.contains(where: { path[$0] > 0.35 }) { return ("moved", nearest) }
        return ("still", nearest)
    }

    mutating func finish(_ s: VolleySim, team: Int, out: Bool, cause: VolleyEndCause, lastKind: VolleyHit) {
        let land = SIMD2(s.ball.pos.x, s.ball.z)
        let loser = 1 - team
        let landSide = s.ball.pos.x < 0 ? 0 : 1          // the team whose side it came down on
        let last = touches.last
        var end = "other", def = "-", detail = ""
        let n = touches.count
        let srv = last?.kind == .serve && n == 1
        func fmt(_ f: Float) -> String { String(format: "%.2f", f) }
        let b = behavior(s, team: landSide, land: land)
        switch cause {
        case .fault:
            end = "fourth_touch"
            // the ledger's question: the same body twice running (his own ball back off the net / the sand), or a real third-then-fourth by the team
            let same = n >= 2 && touches[n - 1].player == touches[n - 2].player
            detail = "same_player_twice=\(same ? "Y" : "N") gap=\(n >= 2 ? fmt(touches[n - 1].t - touches[n - 2].t) : "-") net_before_last_touch=\(netBeforeLastTouch) prev=\(n >= 2 ? "\(touches[n - 2].kind)" : "-")"
        case .softLock: end = "soft_lock_60s"
        case .forced: end = "forced"
        case .landed:
            if n == 0 {
                end = "serve_never_struck"
                detail = "jumped=\(serveJumpAt.map { fmt($0) } ?? "never") min_gap=\(fmt(serveMinGap)) last_gap=\(fmt(serveLastGap)) z_apart_at_min=\(fmt(serveZAtMin)) cooldown_at_min=\(fmt(serveCoolAtMin)) act_at_min=\(serveActAtMin) z_ball_toss=\(fmt(tossBallZ)) z_server_toss=\(fmt(tossServerZ)) z_ball_min=\(fmt(minBallZ)) z_server_min=\(fmt(minServerZ))"
            } else if out {
                end = srv ? "serve_out" : "rally_out"
                detail = "last=\(lastKind)"
            } else if landSide == last.map({ s.players[$0.player].team }) {
                // came down on the hitter's own side
                if srv { end = netSince > 0 ? "serve_net" : "serve_short_own_side" }
                else if netSince > 0 { end = "rally_ball_into_net"; detail = "last=\(lastKind)" }
                else if lastKind == .spike || lastKind == .free || lastKind == .block { end = "rally_short_own_side"; detail = "last=\(lastKind)" }
                else {
                    end = b.0 == "mixup" ? "rally_teammate_mixup" : "rally_pass_dropped_own_side"; def = b.0
                    // why nobody played it: a designed wild pass, the teammate went and missed, did not go though he could have, or could not have got there
                    let hitter = last!.player, mate = hitter ^ 1
                    let flight = s.clock - clockAtTouch
                    let d0 = simd_distance(posAtTouch[mate], land)
                    let sp = VolleyTuning.walkSpeed(speed: s.players[mate].stats.speed)
                    let reachable = d0 - 0.6 <= sp * max(0, flight - 0.45)
                    let why = last!.designedMiss ? "designed_wild_pass" : acted[mate] ? "teammate_went_missed" : reachable ? "teammate_did_not_go_reachable" : "unreachable_in_time"
                    detail = "last=\(lastKind) nearest=\(fmt(b.1)) own_drop=\(why) mate_dist0=\(fmt(d0)) flight=\(fmt(flight)) mate_moved=\(fmt(path[mate]))"
                }
            } else {
                def = b.0; detail = "last=\(lastKind) nearest=\(fmt(b.1))"
                if srv { end = "serve_landed_untouched_receiver_\(b.0)" }
                else if b.0 == "mixup" { end = "rally_teammate_mixup" }
                else if lastKind == .spike { end = "rally_spike_nobody_reached" }
                else if b.0 == "still" { end = "rally_landed_beside_still_player" }
                else { end = "rally_ball_over_unreached_\(b.0)" }
            }
        }
        if netTotal > 0 { detail += " net_hits=\(netTotal)" }
        detail += " rolls=[\(rolls.joined(separator: ","))] nets=[\(netTimes.joined(separator: ","))]"
        if let last, last.designedMiss { detail += " designed_miss=Y" }
        let any = touches.contains { $0.designedMiss }
        if any, !(last?.designedMiss ?? false) { detail += " earlier_designed_miss=Y" }
        var sc = s.score; sc[team] += 1
        records.append(VolleyPointRec(serverTeam: serverTeam, serverIndex: serverIndex, touches: touches, end: end, defenders: def, detail: detail.trimmingCharacters(in: .whitespaces), secs: tossed ? s.clock - tossClock : 0, winner: team, score: sc, land: land))
        _ = loser
        touches = []; tossed = false
    }
}
