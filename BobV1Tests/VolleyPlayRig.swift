//
//  VolleyPlayRig.swift
//  The measuring table of Jelly Volleyball play (volley-play-r1): scripted players against every court, what ends the points, serve faults, rallies. No XCTest in here: the XCTest
//  suite (VolleyPlayTests) and the stand-alone runner (swiftc -DSTANDALONE, see the work notes) both call it.
//

import Foundation
import simd
#if !STANDALONE
@testable import BobV1
#endif

enum VolleyPlayRig {
    struct Row { var win: Float = 0, secs: Float = 0, matches = 0, cServes = 0, cFaults = 0, cNever = 0, hServes = 0, hWhiffs = 0, points = 0, medianRally: Float = 0, faults4 = 0, doubles = 0; var hFaults = 0, hKinds: [String: Int] = [:], stillH = 0, stillC = 0, landH = 0, landC = 0, wins = 0; var bothGo = 0; var gPerfect = 0, gGood = 0, gEarly = 0, gLate = 0, jumpsH = 0, jumpMiss = 0; var tossAhead = 0, strikeAhead = 0, tosses = 0, hTossAhead = 0, hStrikeAhead = 0; var callouts: [String: Int] = [:]; var cIntent: [String: Int] = [:], hIntent: [String: Int] = [:]; var kinds: [String: Int] = [:]; var reasons: [String: Int] = [:]; var rallies: [Int] = [] }

    static func measure(_ p: VolleyScriptProfile, tier: VolleyTier, n: Int, seed0: UInt64 = 5000) -> Row {
        var r = Row(), w = 0
        for k in 0..<n {
            let m = VolleyHarness.play(tier: tier, seed: seed0 + UInt64(k) * 7919, profile: p)
            if m.win { w += 1 }
            r.secs += m.seconds; r.cServes += m.cServes; r.cFaults += m.cServeFaults; r.cNever += m.cServeNever; r.hServes += m.hServes; r.hWhiffs += m.hServeWhiffs
            r.faults4 += m.faults; r.doubles += m.doubleHits
            r.rallies += m.pointRallies; r.points += m.pointRallies.count
            r.hFaults += m.hServeFaults; r.stillH += m.stillHuman; r.stillC += m.stillComputer; r.landH += m.landedHuman; r.landC += m.landedComputer
            for (k, v) in m.hServeFaultKinds { r.hKinds[k, default: 0] += v }
            r.bothGo += m.bothGo; r.gPerfect += m.gradePerfect; r.gGood += m.gradeGood; r.gEarly += m.gradeEarly; r.gLate += m.gradeLate; r.jumpsH += m.jumpsHuman; r.jumpMiss += m.jumpMisses
            r.tossAhead += m.tossAhead; r.strikeAhead += m.strikeAhead; r.tosses += m.tosses; r.hTossAhead += m.hTossAhead; r.hStrikeAhead += m.hStrikeAhead
            for (k, v) in m.cServeIntent { r.cIntent[k, default: 0] += v }; for (k, v) in m.hServeIntent { r.hIntent[k, default: 0] += v }
            for (k, v) in m.callouts { r.callouts[k, default: 0] += v }
            for (k, v) in m.cServeFaultKinds { r.kinds[k, default: 0] += v }
            for (k, v) in m.reasons { r.reasons[k, default: 0] += v }
        }
        r.matches = n; r.win = Float(w) / Float(n) * 100; r.secs /= Float(n)
        let s = r.rallies.sorted(); r.medianRally = s.isEmpty ? 0 : Float(s[s.count / 2])
        return r
    }

    static func line(_ name: String, _ t: VolleyTier, _ r: Row) -> String {
        let fr = r.cServes > 0 ? Float(r.cFaults) / Float(r.cServes) * 100 : 0
        let drops = r.win / 100 * Float(VolleyTuning.drops(win: true, tier: t)) + (1 - r.win / 100) * Float(VolleyTuning.drops(win: false, tier: t))
        return String(format: "%-9@ %-9@ win %5.1f%%  secs %5.1f  points %4d  rally median %.0f  cServes %4d faults %3d (%.1f%%) never %d  hServes %4d whiffs %d hFaults %d  stillC %d/%d stillH %d/%d  4touch %d dbl %d  drops %.0f  bothGo %d tosses %d aheadToss %d aheadStrike %d (human %d / %d)  %@", name as NSString, t.title as NSString, r.win, r.secs, r.points, r.medianRally, r.cServes, r.cFaults, fr, r.cNever, r.hServes, r.hWhiffs, r.hFaults, r.stillC, r.landC, r.stillH, r.landH, r.faults4, r.doubles, drops, r.bothGo, r.tosses, r.tossAhead, r.strikeAhead, r.hTossAhead, r.hStrikeAhead, "\(r.kinds)" as NSString)
    }

    
    static let profiles: [VolleyScriptProfile] = [.ordinary, .skilled,
        VolleyScriptProfile.ordinary.with("randServe") { $0.serveTapRandom = true },
        VolleyScriptProfile.ordinary.with("walkServe") { $0.serveWalk = true; $0.serveNoSecond = true },
        VolleyScriptProfile.ordinary.with("chaosServe") { $0.serveChaos = true },
        VolleyScriptProfile.ordinary.with("eagerServe") { $0.serveEager = true },
        VolleyScriptProfile.ordinary.with("spike") { $0.alwaysSpike = true },
        VolleyScriptProfile.ordinary.with("still") { $0.noMove = true },
        VolleyScriptProfile.ordinary.with("spam") { $0.spam = true },
        VolleyScriptProfile.ordinary.with("placed") { $0.aimCycle = true; $0.aimSpikeOnly = true }]

    /// Win rate, rally length and the human's tap grades for the measuring loop (item 8): one line per court.
    static func gradeTable(profile: VolleyScriptProfile, n: Int) -> String {
        var lines: [String] = []
        for t in VolleyTier.allCases {
            let r = measure(profile, tier: t, n: n)
            let tot = Float(max(r.jumpsH, 1))
            lines.append(String(format: "%-9@ %-9@ win %5.1f%%  rally median %.0f  secs %.1f  human jumps %d: Perfect %.0f%% Good %.0f%% Early %.0f%% Late %.0f%% no contact %.0f%%", profile.name as NSString, t.title as NSString, r.win, r.medianRally, r.secs, r.jumpsH, Float(r.gPerfect) / tot * 100, Float(r.gGood) / tot * 100, Float(r.gEarly) / tot * 100, Float(r.gLate) / tot * 100, Float(r.jumpMiss) / tot * 100))
        }
        return lines.joined(separator: "\n")
    }

    static func table(n: Int, only: Set<String>? = nil, tiers: [VolleyTier] = VolleyTier.allCases) -> String {
        var lines: [String] = []
        for p in profiles where only == nil || only!.contains(p.name) { for t in tiers {
            let r = measure(p, tier: t, n: p.name == "ordinary" ? max(n, 400) : n)
            lines.append(line(p.name, t, r))
            if p.name == "ordinary" || p.name == "skilled" {
                lines.append("    ends: " + r.reasons.sorted { $0.key < $1.key }.map { "\($0.key) \($0.value)" }.joined(separator: ", "))
                lines.append("    serves if untouched: computer \(r.cIntent.sorted { $0.key < $1.key }), player \(r.hIntent.sorted { $0.key < $1.key })")
                lines.append("    callouts per match: " + r.callouts.sorted { $0.key < $1.key }.map { String(format: "%@ %.2f", $0.key, Float($0.value) / Float(r.matches)) }.joined(separator: ", "))
            }
        } }
        return lines.joined(separator: "\n")
    }

    /// The computer's serves over `want` or more seeded serves on one court (matches of the ordinary script, seeds from 20000): serves, those that ended the point at once, never struck, where they would land if untouched.
    static func serveStats(tier t: VolleyTier, want: Int, profile: VolleyScriptProfile = .ordinary) -> (serves: Int, faults: Int, never: Int, intent: [String: Int], matches: Int) {
        var serves = 0, faults = 0, never = 0, k: UInt64 = 0
        var intent: [String: Int] = [:]
        while serves < want, k < 6000 {
            let m = VolleyHarness.play(tier: t, seed: 20000 + k * 7919, profile: profile); k += 1
            serves += m.cServes; faults += m.cServeFaults; never += m.cServeNever
            for (a, b) in m.cServeIntent { intent[a, default: 0] += b }
        }
        return (serves, faults, never, intent, Int(k))
    }

    static func serveFaults(want: Int) -> String {
        var lines: [String] = []
        for t in VolleyTier.allCases {
            let r = serveStats(tier: t, want: want)
            let bad = r.intent["out", default: 0]
            lines.append(String(format: "%@: %d serves, %d ended the point at once (%.1f%%), untouched out %d (%.1f%%), %d never struck, %d matches; untouched landing %@", t.title, r.serves, r.faults, Float(r.faults) / Float(max(r.serves, 1)) * 100, bad, Float(bad) / Float(max(r.serves, 1)) * 100, r.never, r.matches, "\(r.intent.sorted { $0.key < $1.key })"))
        }
        return lines.joined(separator: "\n")
    }

    /// Longest wait from the ready call to the toss over `want` seeded serves a court (matches of the ordinary script, seeds from 30000).
    static func serveWaits(want: Int) -> String {
        var lines: [String] = []
        for t in VolleyTier.allCases {
            var tosses = 0, k: UInt64 = 0, worst: Float = 0
            while tosses < want, k < 6000 {
                let m = VolleyHarness.play(tier: t, seed: 30000 + k * 7919, profile: .ordinary); k += 1
                tosses += m.tosses; worst = max(worst, m.maxServeWait)
            }
            lines.append("\(t.title): \(tosses) serves, longest wait \(worst) s")
        }
        return lines.joined(separator: "\n")
    }
}
