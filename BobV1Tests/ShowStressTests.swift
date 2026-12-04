//
//  ShowStressTests.swift
//  MEASUREMENT ONLY. Does clothing matter in the Jelly Show, and can a brand-new player afford a winning outfit?
//  Drives the REAL ShowSim / ShowRivalSource / ShowScoring / ShowDanceSim (no re-implemented scoring); no gameplay code is touched.
//
//  Run (Release, own simulator):  -only-testing:BobV1Tests/ShowStressTests   (env SCRATCH=<dir> also writes show_stress.csv / catalogue_audit.txt there)
//  Log lines start with "SSTRESS" (tables) and "SSCSV" (every cell, CSV).
//

import XCTest
@testable import BobV1

final class ShowStressTests: XCTestCase {

    // MARK: inputs

    enum Outfit: String, CaseIterable { case none, oneItem = "1item", fullMain = "fullMain", fullFriend = "fullFriend", offTheme = "offTheme" }

    struct Cell: Hashable {
        var rank: ShowRank, outfit: Outfit, bath: Bool, jar: Float, dance: Float, first: Bool
    }
    struct Result {
        var wins = 0, n = 0
        var margins: [Float] = []
        var player: Float = 0, bestRival: Float = 0
        var look: Float = 0, danceS: Float = 0, trick: Float = 0
    }

    static let dayCount = 400
    static let firstDay = ShowSchedule.dayOrdinal(20261021)
    static func dayKey(_ i: Int) -> Int { ShowSchedule.dayKey(ordinal: firstDay + i) }

    static func outfitTags(_ o: Outfit, rank: ShowRank, theme: ShowTheme) -> [WearSlot: [WearTag]] {
        let off = WearTag.allCases.first { $0 != theme.main && $0 != theme.friend }!
        switch o {
        case .none: return [:]
        case .oneItem: return [.head: [theme.main]]
        case .fullMain: return Dictionary(uniqueKeysWithValues: rank.slotOrder.map { ($0, [theme.main]) })
        case .fullFriend: return Dictionary(uniqueKeysWithValues: rank.slotOrder.map { ($0, [theme.friend]) })
        case .offTheme: return Dictionary(uniqueKeysWithValues: rank.slotOrder.map { ($0, [off]) })
        }
    }

    /// One whole show through the real sim. Dance: each prompt is tapped Perfect with chance `accuracy` (else no tap = slip), so mean accuracy = `accuracy`.
    /// Trick: the sensible player, three DIFFERENT tricks from his menu (defaults only: sit, spin, hop, jacks), each the best expected points
    /// (stars + theme bonus, less the slip chance) among tricks not yet shown.
    static func playShow(_ c: Cell, day i: Int) -> (ShowSim, ShowScores) {
        let dk = dayKey(i)
        let theme = ShowSchedule.theme(dayKey: dk)
        var p = ShowPlayerInput(name: "Test")
        for t in WearTag.allCases { p.condition[t] = c.jar }
        p.glow = c.bath ? 1 : 0.2
        p.dirt = c.bath ? 0 : 0.8
        let needs: Float = c.jar >= 0.5 ? 0.9 : 0.6
        p.care = (3 * needs + (1 - p.dirt)) / 4              // GameCare.showCare: mean of three needs and cleanliness
        p.dance = nil
        for t in ShowTrickInfo.defaults { p.tricks[t] = 1 }
        let seed = UInt64(i + 1) &* 7919
        var s = ShowSim(rank: c.rank, theme: theme, dayKey: dk, player: p,
                        rivals: ShowRivalSource.rivals(dayKey: dk, rank: c.rank, theme: theme, firstShow: c.first), seed: seed)
        s.setOutfit(outfitTags(c.outfit, rank: c.rank, theme: theme))
        s.finishLook()
        s.beginDance(song: DanceSong.pick(seed: seed), songTime: 0)
        var g = RaceRNG(seed: seed &* 77 &+ 3)
        for pr in s.dance!.prompts where g.next() < c.dance {
            _ = s.tapDance(foot: pr.foot, at: pr.time + ShowDanceSim.latencyOffset)
        }
        _ = s.tickDance(songTime: s.dance!.endTime + ShowDanceSim.latencyOffset + DanceSong.ringOut + 2)
        s.finishDance()
        let menu = s.knownTricks
        for _ in 0..<ShowScoring.turns {
            let fresh = menu.filter { !s.usedTricks.contains($0) }
            let pool = fresh.isEmpty ? menu : fresh
            let best = pool.max { a, b in ev(&s, a) < ev(&s, b) }!
            if s.burstReady { s.armBurst() }
            s.perform(best, roll: g.next())
        }
        return (s, s.playerScores)
    }
    private static func ev(_ s: inout ShowSim, _ t: VoiceTrick) -> Float {
        let m = s.missChance(t)
        let tb = Float(s.theme.trickBonus(ShowTrickInfo.tags(t)))
        return (1 - m) * Float(s.points(t)) + m * (Float(ShowTuning.flopPoints) + tb)
    }

    static func pct(_ a: [Float], _ q: Float) -> Float {
        guard !a.isEmpty else { return 0 }
        let s = a.sorted(); return s[min(s.count - 1, Int(q * Float(s.count)))]
    }

    // MARK: 1. the Monte Carlo

    func testShowStressMonteCarlo() throws {
        var buf: [String] = []
        func print(_ s: String) { buf.append(s); Swift.print(s) }
        var results: [Cell: Result] = [:]
        var rivalMeans: [String: (mean: Float, best: Float, n: Int)] = [:]
        let t0 = Date()
        for rank in ShowRank.allCases {
            for outfit in Outfit.allCases {
                for bath in [true, false] {
                    for jar in [Float(0.25), 0.8] {
                        for dance in [Float(0.5), 0.7, 0.85, 0.95] {
                            for first in [false, true] {
                                let c = Cell(rank: rank, outfit: outfit, bath: bath, jar: jar, dance: dance, first: first)
                                var r = Result()
                                for i in 0..<Self.dayCount {
                                    let (s, sc) = Self.playShow(c, day: i)
                                    let rivalTotals = s.rivals.indices.map { s.rivalScores($0).totalPts }
                                    let best = Float(rivalTotals.max() ?? 0)
                                    let mine = Float(sc.lookPts + sc.dancePts + sc.trickPts)
                                    r.n += 1; if s.playerPlace == 1 { r.wins += 1 }
                                    r.margins.append(mine - best)
                                    r.player += mine; r.bestRival += best
                                    r.look += sc.look; r.danceS += sc.dance; r.trick += sc.trick
                                    if outfit == .none, bath, jar == 0.25, dance == 0.7 {
                                        let k = "\(rank.title) first=\(first)"
                                        let o = rivalMeans[k] ?? (0, 0, 0)
                                        rivalMeans[k] = (o.mean + Float(rivalTotals.reduce(0, +)) / 3, o.best + best, o.n + 1)
                                    }
                                }
                                results[c] = r
                            }
                        }
                    }
                }
            }
        }
        let secs = Date().timeIntervalSince(t0)

        // CSV
        func row(_ c: Cell, _ r: Result) -> String {
            let n = Float(r.n)
            return "\(c.rank.title),\(c.outfit.rawValue),\(c.bath ? "bath" : "dirty"),\(c.jar),\(c.dance),\(c.first ? "first" : "normal"),\(r.n),"
                + String(format: "%.3f,%.1f,%.1f,%.1f,%.1f,%.1f,%.1f,%.1f,%.1f", Float(r.wins) / n, Self.pct(r.margins, 0.1), r.margins.reduce(0, +) / n, Self.pct(r.margins, 0.9),
                         r.player / n, r.bestRival / n, r.look / n, r.danceS / n, r.trick / n)
        }
        let header = "rank,outfit,bath,jar,dance,show,n,winRate,marginP10,marginMean,marginP90,playerMean,bestRivalMean,lookMean,danceMean,trickMean"
        var lines = [header]
        let order = results.keys.sorted { ($0.rank.index, $0.outfit.rawValue, $0.bath ? 0 : 1, $0.jar, $0.dance, $0.first ? 1 : 0) < ($1.rank.index, $1.outfit.rawValue, $1.bath ? 0 : 1, $1.jar, $1.dance, $1.first ? 1 : 0) }
        for c in order { lines.append(row(c, results[c]!)) }
        for l in lines { print("SSCSV \(l)") }
        if let dir = ProcessInfo.processInfo.environment["SCRATCH"] {
            try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
            try? lines.joined(separator: "\n").write(toFile: dir + "/show_stress.csv", atomically: true, encoding: .utf8)
        }

        // compact tables
        func cellStr(_ c: Cell) -> String {
            let r = results[c]!; let n = Float(r.n)
            return String(format: "win%3.0f%% m%+4.0f [%+4.0f..%+4.0f]", 100 * Float(r.wins) / n, r.margins.reduce(0, +) / n, Self.pct(r.margins, 0.1), Self.pct(r.margins, 0.9))
        }
        print("SSTRESS ==== \(Self.dayCount) days per cell, \(results.count) cells, \(String(format: "%.0f", secs)) s. cell = win rate, mean margin vs best rival [p10..p90]")
        for first in [false, true] {
            for dance in [Float(0.7), 0.95] {
                print("SSTRESS ---- first show \(first ? "ON (rivals -0.10)" : "off"), dance accuracy \(dance)")
                for rank in ShowRank.allCases {
                    for jar in [Float(0.25), 0.8] {
                        for bath in [true, false] {
                            var s = "SSTRESS \(rank.title.padding(toLength: 6, withPad: " ", startingAt: 0)) jar \(jar) \(bath ? "bath " : "dirty")"
                            for o in Outfit.allCases { s += " | \(o.rawValue): " + cellStr(Cell(rank: rank, outfit: o, bath: bath, jar: jar, dance: dance, first: first)) }
                            print(s)
                        }
                    }
                }
            }
        }
        print("SSTRESS ---- dance sweep (normal show, bath, jar 0.25), none vs fullMain")
        for rank in ShowRank.allCases {
            for dance in [Float(0.5), 0.7, 0.85, 0.95] {
                print("SSTRESS \(rank.title) dance \(dance): none " + cellStr(Cell(rank: rank, outfit: .none, bath: true, jar: 0.25, dance: dance, first: false))
                      + " | fullMain " + cellStr(Cell(rank: rank, outfit: .fullMain, bath: true, jar: 0.25, dance: dance, first: false)))
            }
        }
        print("SSTRESS ---- clothing effect on win rate (fullMain minus none), normal show, dance 0.85")
        for rank in ShowRank.allCases {
            for jar in [Float(0.25), 0.8] {
                for bath in [true, false] {
                    let a = results[Cell(rank: rank, outfit: .none, bath: bath, jar: jar, dance: 0.85, first: false)]!
                    let b = results[Cell(rank: rank, outfit: .fullMain, bath: bath, jar: jar, dance: 0.85, first: false)]!
                    print(String(format: "SSTRESS %@ jar %.2f %@: win %.0f%% -> %.0f%%, mean margin %+.1f -> %+.1f (look %.1f -> %.1f)", rank.title, jar, bath ? "bath" : "dirty",
                                 100 * Float(a.wins) / Float(a.n), 100 * Float(b.wins) / Float(b.n), a.margins.reduce(0, +) / Float(a.n), b.margins.reduce(0, +) / Float(b.n), a.look / Float(a.n), b.look / Float(b.n)))
                }
            }
        }

        // 3. the lobby's rivalEstimate vs measured rival totals
        print("SSTRESS ---- lobby rivalEstimate vs measured (live tricks, ShowSim.rivalScores, \(Self.dayCount) days)")
        for rank in ShowRank.allCases {
            let a = rivalMeans["\(rank.title) first=false"]!, b = rivalMeans["\(rank.title) first=true"]!
            var staticMean: Float = 0
            for i in 0..<Self.dayCount {
                let dk = Self.dayKey(i)
                staticMean += ShowRivalSource.rivals(dayKey: dk, rank: rank, theme: ShowSchedule.theme(dayKey: dk)).map(\.scores.total).reduce(0, +) / 3
            }
            print(String(format: "SSTRESS %@: lobby says %d | measured mean rival %.1f (best of 3 %.1f) | first-show mean rival %.1f (best %.1f) | static-plan mean %.1f",
                         rank.title, rank.rivalEstimate, a.mean / Float(a.n), a.best / Float(a.n), b.mean / Float(b.n), b.best / Float(b.n), staticMean / Float(Self.dayCount)))
        }

        if let dir = ProcessInfo.processInfo.environment["SCRATCH"] {
            try? buf.filter { $0.hasPrefix("SSTRESS") }.joined(separator: "\n").write(toFile: dir + "/show_stress_summary.txt", atomically: true, encoding: .utf8)
        }

        // sanity only (a measurement must not be brittle): the sim ran every cell and more clothes never lowers the Look
        XCTAssertEqual(results.count, 4 * Outfit.allCases.count * 2 * 2 * 4 * 2)
        for rank in ShowRank.allCases {
            let a = results[Cell(rank: rank, outfit: .none, bath: true, jar: 0.25, dance: 0.7, first: false)]!
            let b = results[Cell(rank: rank, outfit: .fullMain, bath: true, jar: 0.25, dance: 0.7, first: false)]!
            XCTAssertGreaterThan(b.look, a.look)
        }
    }

    // MARK: 1b. the tuning targets (fast subset; also the pinned assertions)

    struct Target { var name: String; var c: Cell; var lo: Double; var hi: Double }
    static func tc(_ r: ShowRank, _ o: Outfit, bath: Bool = true, jar: Float = 0.25, dance: Float = 0.7, first: Bool = false) -> Cell {
        Cell(rank: r, outfit: o, bath: bath, jar: jar, dance: dance, first: first)
    }
    static let targets: [Target] = [
        Target(name: "Puddle undressed", c: tc(.puddle, .none), lo: 0.15, hi: 0.30),
        Target(name: "Puddle undressed FIRST", c: tc(.puddle, .none, first: true), lo: 0, hi: 0.45),
        Target(name: "Puddle 1 hat", c: tc(.puddle, .oneItem), lo: 0.45, hi: 0.65),
        Target(name: "Puddle full theme", c: tc(.puddle, .fullMain), lo: 0.85, hi: 1),
        Target(name: "Puddle full theme FIRST", c: tc(.puddle, .fullMain, first: true), lo: 0.95, hi: 1),
        Target(name: "Puddle off-theme", c: tc(.puddle, .offTheme), lo: 0.30, hi: 0.50),
        Target(name: "Puddle full dirty dance .5", c: tc(.puddle, .fullMain, bath: false, dance: 0.5), lo: 0, hi: 0.40),
        Target(name: "Pond fed undressed", c: tc(.pond, .none, jar: 0.8), lo: 0, hi: 0.15),
        Target(name: "Pond fed full", c: tc(.pond, .fullMain, jar: 0.8), lo: 0.70, hi: 0.85),
        Target(name: "Lagoon fed full dance .95", c: tc(.lagoon, .fullMain, jar: 0.8, dance: 0.95), lo: 0.80, hi: 1),
        Target(name: "Ocean fed full dance .95", c: tc(.ocean, .fullMain, jar: 0.8, dance: 0.95), lo: 0.10, hi: 0.30),
        Target(name: "Ocean untrained", c: tc(.ocean, .none, bath: false, jar: 0.25, dance: 0.5), lo: 0, hi: 0.05),
    ]

    func testShowTuningTargets() throws {
        var bad: [String] = [], lines: [String] = []
        defer { if let f = ProcessInfo.processInfo.environment["SCRATCH_FILE"] { try? lines.joined(separator: "\n").write(toFile: f, atomically: true, encoding: .utf8) } }
        for t in Self.targets {
            var wins = 0
            for i in 0..<Self.dayCount { if Self.playShow(t.c, day: i).0.playerPlace == 1 { wins += 1 } }
            let rate = Double(wins) / Double(Self.dayCount)
            let ok = rate >= t.lo - 0.03 && rate <= t.hi + 0.03          // 400 seeded days: a few points of tolerance
            let line = String(format: "STUNE %@ %@: %.1f%% (target %.0f-%.0f%%)", ok ? "ok " : "OUT", t.name, rate * 100, t.lo * 100, t.hi * 100)
            Swift.print(line); lines.append(line)
            if !ok { bad.append(t.name) }
        }
        XCTAssertTrue(bad.isEmpty, "outside target: \(bad)")
    }

    /// The lobby tip names the Look part with the most points left: a full outfit never gets "wear more".
    func testLobbyLookTipNamesTheTrulyWeakestPart() {
        let theme = ShowSchedule.theme(dayKey: Self.dayKey(0))
        var p = ShowPlayerInput(name: "T")
        for t in WearTag.allCases { p.condition[t] = 0.25 }
        p.glow = 1; p.dirt = 0
        XCTAssertEqual(GameCare.lookTip(match: 1, p: p, theme: theme), "Look is lowest. \(theme.main.title) food helps.", "full outfit + clean + empty jars: the jar is what is left")
        for t in WearTag.allCases { p.condition[t] = 0.9 }
        p.glow = 0.2; p.dirt = 0.8
        XCTAssertEqual(GameCare.lookTip(match: 1, p: p, theme: theme), "Look is lowest. A Clean adds Glow.")
        p.glow = 1; p.dirt = 0
        XCTAssertEqual(GameCare.lookTip(match: 0, p: p, theme: theme), "Look is lowest. Wear \(theme.main.title) things.")
        XCTAssertEqual(ShowScoring.weakestLookPart((outfit: ShowTuning.lookOutfit, stats: 10, glow: ShowTuning.lookGlow)), .stats)
        XCTAssertEqual(ShowTuning.lookOutfit + ShowTuning.lookStats + ShowTuning.lookGlow, 100)
    }

    // MARK: 2. the catalogue audit

    func testCatalogueAudit() throws {
        // what a player can actually buy: the Shop's wear items (not unlisted / retired), minus the award-only medal
        let rows = WearGenerated.rows.filter { !WearLook.unlisted.contains($0.look) && !WearLook.retired.contains($0.look) && $0.look != .medalGold }
        var out: [String] = []
        func log(_ s: String) { out.append(s); print("SSTRESS \(s)") }
        log("==== CATALOGUE AUDIT: \(rows.count) sellable pieces, starter purse \(StoreTuning.starterDrops)")
        for slot in ShowRank.allSlotOrder {
            var s = "slot \(slot.rawValue): \(rows.filter { $0.slot == slot }.count) pieces; per tag (count, cheapest):"
            for t in WearTag.allCases {
                let r = rows.filter { $0.slot == slot && $0.tags.contains(t) }
                s += " \(t.rawValue)=\(r.count)/\(r.map(\.price).min().map(String.init) ?? "-")"
            }
            log(s)
        }
        func cheapest(_ slot: WearSlot, _ ok: (WearGenerated.Row) -> Bool) -> WearGenerated.Row? { rows.filter { $0.slot == slot && ok($0) }.min { $0.price < $1.price } }
        var holes: [String] = []
        for theme in ShowTheme.allCases {
            log("---- \(theme.title) (main \(theme.main.rawValue), friend \(theme.friend.rawValue))")
            for rank in ShowRank.allCases {
                var mainCost = 0, friendCost = 0, mainHoles: [String] = [], friendHoles: [String] = []
                var bestSum: Float = 0, bestCost = 0
                var mainNames: [String] = []
                for slot in rank.slotOrder {
                    if let m = cheapest(slot, { $0.tags.contains(theme.main) }) { mainCost += m.price; mainNames.append("\(slot.rawValue):\(m.title)\(m.price)") } else { mainHoles.append(slot.rawValue) }
                    if let f = cheapest(slot, { $0.tags.contains(theme.main) || $0.tags.contains(theme.friend) }) { friendCost += f.price } else { friendHoles.append(slot.rawValue) }
                    // best affordable per slot (main, else friend, else cheapest anything at 0.15)
                    if let m = cheapest(slot, { $0.tags.contains(theme.main) }) { bestSum += 1; bestCost += m.price }
                    else if let f = cheapest(slot, { $0.tags.contains(theme.friend) }) { bestSum += 0.5; bestCost += f.price }
                    else if let a = cheapest(slot, { _ in true }) { bestSum += 0.15; bestCost += a.price }
                }
                let reach = mainHoles.isEmpty
                let fits = reach ? (mainCost <= StoreTuning.starterDrops ? "fits \(StoreTuning.starterDrops)" : "OVER \(StoreTuning.starterDrops)") : "n/a"
                log("\(rank.title.padding(toLength: 6, withPad: " ", startingAt: 0)) slots \(rank.slotOrder.map(\.rawValue).joined(separator: "+")): full-main outfit=1.0 \(reach ? "reachable, cheapest \(mainCost) (\(fits))" : "NOT reachable, no main-tag item in: \(mainHoles.joined(separator: ","))")"
                    + " | cheapest main-or-friend set \(friendHoles.isEmpty ? "\(friendCost)" : "holes \(friendHoles)")"
                    + " | best-affordable-by-slot outfit \(String(format: "%.2f", min(1, bestSum / Float(rank.slots)))) for \(bestCost)")
                if reach { log("      main set: \(mainNames.joined(separator: ", "))") }
                if !reach { holes.append("\(theme.title) @ \(rank.title): hole in \(mainHoles.joined(separator: ","))") }
            }
        }
        log("---- themes that cannot be fully matched (outfit 1.0 unreachable)")
        if holes.isEmpty { log("none") } else { for h in holes { log(h) } }
        log("---- Puddle (head+feet) full-main set vs the \(StoreTuning.starterDrops) starter purse")
        for theme in ShowTheme.allCases {
            let h = cheapest(.head, { $0.tags.contains(theme.main) }), f = cheapest(.feet, { $0.tags.contains(theme.main) })
            let cost = (h?.price ?? 0) + (f?.price ?? 0)
            log("\(theme.title): head \(h.map { "\($0.title) \($0.price)" } ?? "NONE") + feet \(f.map { "\($0.title) \($0.price)" } ?? "NONE") = \(cost) -> \(cost <= StoreTuning.starterDrops ? "fits" : "does not fit")")
        }
        if let dir = ProcessInfo.processInfo.environment["SCRATCH"] {
            try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
            try? out.joined(separator: "\n").write(toFile: dir + "/catalogue_audit.txt", atomically: true, encoding: .utf8)
        }
        XCTAssertFalse(rows.isEmpty)
    }
}
