//
//  StuckSoakTests.swift
//  stuck-soak-r1 (2026-12-09): MEASURE ONLY. Scenarios on `SoakRoom` (StuckSoakRig.swift). Opt-in:
//  TEST_RUNNER_SOAK=<meal|drink|single|toys|music|play|mix>  TEST_RUNNER_SOAK_OUT=<dir>  TEST_RUNNER_SOAK_SEED (1)  TEST_RUNNER_SOAK_COUNT (3)  TEST_RUNNER_SOAK_N (30)
//  TEST_RUNNER_SOAK_LANDSCAPE (0|1)  TEST_RUNNER_SOAK_TOYS (comma list: ball, bounce, big)  TEST_RUNNER_SOAK_TAG  TEST_RUNNER_SOAK_FIRST (index of the first meal to log in full, default 0)
//  TEST_RUNNER_SWIFT_DETERMINISTIC_HASHING=1 always.
//

import XCTest
import simd
@testable import BobV1

@MainActor
final class StuckSoakTests: XCTestCase {
    func f(_ v: Float, _ d: Int = 2) -> String { v.isFinite ? String(format: "%.\(d)f", v) : "nan" }

    func testSoak() throws {
        let env = ProcessInfo.processInfo.environment
        guard let name = env["SOAK"], let out = env["SOAK_OUT"] else { throw XCTSkip("set TEST_RUNNER_SOAK=<scenario> and TEST_RUNNER_SOAK_OUT=<dir>") }
        try FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)
        let seed = UInt64(env["SOAK_SEED"] ?? "1") ?? 1
        let count = Int(env["SOAK_COUNT"] ?? "3") ?? 3
        let n = Int(env["SOAK_N"] ?? "30") ?? 30
        let landscape = env["SOAK_LANDSCAPE"] == "1"
        let toys = (env["SOAK_TOYS"] ?? "").split(separator: ",").map(String.init)
        let tag = "\(name)_c\(count)\(landscape ? "L" : "P")\(toys.isEmpty ? "" : "T")_s\(seed)" + (env["SOAK_TAG"].map { "_" + $0 } ?? "")
        let ledgerOn = env["SOAK_LEDGER"] == "1"          // (stuck-meal-r1: the stall ledger, rows to <log>.ledger.tsv; off = nothing changes)
        StallLedger.shared.reset(); StallLedger.shared.tag = name; StallLedger.shared.seed = "\(seed)"; StallLedger.shared.sceneOverride = "home"; StallLedger.writeFile = false; StallLedger.store = true; StallLedger.on = ledgerOn
        let room = SoakRoom(count: count, landscape: landscape, seed: seed)
        defer { room.teardown(); StallLedger.on = false; StallLedger.writeFile = true; StallLedger.store = false; StallLedger.shared.sceneOverride = nil; StallLedger.shared.reset() }
        room.floorHeader()
        let switches = "switches: seed=\(seed) count=\(count) n=\(n) landscape=\(landscape) toys=\(toys) homeSeats=\(DiningGroup.homeSeats) orderedPlaces=\(DiningGroup.orderedPlaces) laneHold=\(DiningGroup.laneHold) holdRing=\(DiningGroup.holdRing) holdAhead=\(DiningGroup.holdAhead) holdAheadWide=\(DiningGroup.holdAheadWide) holdDelay=\(DiningGroup.holdStartDelay) holdMargin=\(DiningGroup.holdMargin) endsLayout=\(DiningGroup.endsLayout) rolling=\(DiningGroup.rolling) trayAtOrder=\(DiningGroup.trayAtOrder) variance=\(DiningGroup.variance) pickBudget=inf pace=0.56+9 sink=\(env["SOAK_NOSINK"] == "1" ? "off" : "on")"
        room.ev("switches", -1, switches)
        if env["SOAK_NOSINK"] == "1" { MealTrace.sink = nil }
        let path = out + "/" + tag + ".tsv"
        switch name {
        case "meal": runMeals(room, n: n, drink: false, toys: toys, seed: seed, path: path)
        case "drink": runMeals(room, n: n, drink: true, toys: toys, seed: seed, path: path)
        case "single": runSingles(room, n: n, drink: env["SOAK_DRINK"] == "1", seed: seed, path: path)
        case "toys":
            let secs = Float(env["SOAK_SECONDS"] ?? "1200") ?? 1200
            runToys(room, seconds: secs, toys: toys.isEmpty ? ["beach", "ball"] : toys, seed: seed, forced: env["SOAK_FORCED"] == "1")
        case "music": runMusic(room, rounds: n, seed: seed)
        case "play": runPlay(room, throws: n, seed: seed)
        case "mix": runMix(room, seconds: Float(env["SOAK_SECONDS"] ?? "1200") ?? 1200, seed: seed, path: path)
        case _ where Self.mealScenarios.contains(name): runMealScn(room, scn: name, n: n, seed: seed, path: path)
        default: XCTFail("scenario \(name) not built")
        }
        room.writeLog(path, append: FileManager.default.fileExists(atPath: path))
        if ledgerOn {
            StallLedger.shared.finish()
            try? ([StallLedger.header] + StallLedger.shared.rows).joined(separator: "\n").appending("\n").write(toFile: path + ".ledger.tsv", atomically: true, encoding: .utf8)
        }
        print("SOAK wrote \(path) game seconds \(room.t) \(switches)")
    }

    // MARK: group meals / drinks

    func runMeals(_ room: SoakRoom, n: Int, drink: Bool, toys: [String], seed: UInt64, path: String) {
        let care = room.care
        let count = room.count
        putToys(room, toys)
        var rng0 = SoakRNG(seed &* 31 &+ (drink ? 7 : 3))
        room.run(60)          // (warm-up: the room's own life settles in; not logged as a meal)
        var forcedSleepers: [Int] = []
        for k in 0..<n {
            var rng = SoakRNG(seed &* 100003 &+ UInt64(k) &* 17 &+ (drink ? 5 : 1))
            _ = rng0.next()
            DiningGroup.varianceSeed = seed &* 1000 &+ UInt64(k) &+ (drink ? 500000 : 0)
            var pickRNG = SoakRNG(seed &* 7777 &+ UInt64(k))
            DiningSpot.pickOpen = { opts in opts.isEmpty ? nil : opts[pickRNG.int(opts.count)] }
            // 1. free time; maybe one body is put to sleep, maybe one is full
            for id in forcedSleepers { care.wakeSleeper(id, groggy: false, fast: true) }
            forcedSleepers = []
            let free = rng.range(15, 40)
            var sleeper = -1, full = -1
            if rng.chance(0.15) { sleeper = rng.int(count) }
            if count > 1, rng.chance(0.20) { full = rng.int(count); if full == sleeper { full = (full + 1) % count } }
            if sleeper >= 0, let a = room.actors.first(where: { $0.id == sleeper }), let b = a.brain { b.startGoodnight(a.sim, a.skinner); forcedSleepers.append(sleeper) }
            room.ev("free", -1, "k=\(k) seconds=\(f(free)) sleeper=\(sleeper) full=\(full)")
            room.run(free)
            if sleeper >= 0 { room.run(20) { room.actors[sleeper].brain?.isNapping ?? true } }
            // 2. the tap
            if care.groupActive || care.trayOut { room.run(40) { !care.groupActive && !care.trayOut }; room.ev("pre-wait", -1, "k=\(k) tray/group still on from before") }
            let kind: NeedKind = drink ? .thirst : .hunger
            for a in room.actors { a.profile?.needs.set(.hunger, 0.9); a.profile?.needs.set(.thirst, 0.9) }
            for a in room.actors { a.profile?.needs.set(kind, a.id == full ? 1.0 : rng.range(0.05, 0.7)) }
            for a in room.actors { a.profile?.needs.set(.attention, 0.9) }
            care.store.grant("berries", 3)
            let rec = MealRecorder(room: room, k: k, drink: drink)
            rec.snapshotAtTap(full: full, sleeper: sleeper)
            room.observers.append { rec.step() }
            if drink { care.drink() } else { care.feed() }
            rec.began()
            // 3. until the meal ends (+ a few seconds of walk-off), capped
            room.run(130) { rec.finished && room.t > rec.endT + 4 }
            if !rec.finished { room.ev("meal-cap", -1, "k=\(k) not finished after 130 s: cancelGroup()"); rec.cap(); care.cancelGroup(); room.run(10) }
            room.observers.removeLast()
            rec.summary()
            if room.out.count > 20000 { room.writeLog(path, append: FileManager.default.fileExists(atPath: path)) }
        }
    }
}

/// Everything one meal leaves in the log: the state at the tap, 10 Hz rows, who stood still with a place to be, the times, the outcome.
@MainActor
final class MealRecorder {
    let room: SoakRoom
    let k: Int
    let drink: Bool
    var tapT: Float = 0
    var ids: [Int] = []                       // the sitting's members (roster ids), once the group has started
    var startedT: Float?                      // the group's start (everyone placed)
    var trayT: Float?
    var firstBite: [Int: Float] = [:]
    var eating: [Int: Bool] = [:]
    var piecesFor: [Int: Int] = [:]
    var lastLeft: [Int: Int] = [:]
    var retries: [Int: Int] = [:]
    var still: [Int: Float] = [:], stillRun: [Int: Float] = [:], stillMax: [Int: Float] = [:], stillStart: [Int: Float] = [:]
    var prevPos: [Int: SIMD2<Float>] = [:]
    var finished = false
    var endT: Float = 0
    var wasActive = false
    var gaveUp = false
    var reserves = 0
    var lastNotice: String?
    var trayWas = false
    var capped = false
    var wd0: [Int] = [], wg0: [Int] = []
    var wdr0 = 0, wdg0 = 0
    var tick = 0
    var order: Float?

    init(room: SoakRoom, k: Int, drink: Bool) {
        self.room = room; self.k = k; self.drink = drink
        wd0 = room.wdReplanByBody; wg0 = room.wdGiveUpByBody
    }

    func actStr(_ b: BlobBrain) -> String { "\(b.activity)" }

    func snapshotAtTap(full: Int, sleeper: Int) {
        tapT = room.t
        room.ev("meal-start", -1, "k=\(k) kind=\(drink ? "drink" : "food") full=\(full) sleeper=\(sleeper)")
        for a in room.actors {
            guard let b = a.brain else { continue }
            let soc = b.social.map { "\($0.kind.rawValue):ph\($0.phase):" + ($0.a === b ? "a" : ($0.b === b ? "b" : "m")) } ?? "-"
            let p = a.floor
            let dec = room.care.dining
            _ = dec
            room.ev("tapstate", a.id, "x=\(f(p.x)) z=\(f(p.y)) act=\(actStr(b)) idle=\(b.idleState.kind?.rawValue ?? "-") social=\(soc) walk=\(b.isWalkScript ? 1 : 0) job=\(b.job == nil ? 0 : 1) asleep=\(b.isSleeping ? 1 : 0) napping=\(b.isNapping ? 1 : 0) toywait=\(b.toy.waitUID) reserved=\(b.reserved ? 1 : 0) full=\(a.id == full ? 1 : 0) hunger=\(f(a.profile?.needs.level(.hunger) ?? -1)) thirst=\(f(a.profile?.needs.level(.thirst) ?? -1))")
        }
    }
    func f(_ v: Float, _ d: Int = 2) -> String { v.isFinite ? String(format: "%.\(d)f", v) : "nan" }

    func began() { order = room.t }

    func step() {
        let care = room.care, g = care.group
        tick += 1
        // the sitting's members, once it has started
        if g.isActive, !wasActive {
            wasActive = true; startedT = room.t; ids = g.memberIDs
            for (i, id) in ids.enumerated() where g.piecesFor.indices.contains(i) { piecesFor[id] = g.piecesFor[i] }
            room.ev("group-start", -1, "ids=\(ids) places=\(g.placeOf) piecesFor=\(piecesFor.sorted { $0.key < $1.key }.map { "\($0.key):\($0.value)" }) stands=" + g.standsNow.map { "(\(f($0.x)),\(f($0.y)))" }.joined(separator: ";"))
        }
        if care.dining.isPresent, !trayWas { trayWas = true; trayT = room.t; room.ev("tray-pop", -1, "stands=" + g.standsNow.map { "(\(f($0.x)),\(f($0.y)))" }.joined(separator: ";")) }
        if g.isActive {
            for (i, id) in g.memberIDs.enumerated() {
                lastLeft[id] = g.piecesLeft(id: id)
                if g.walkRetries.indices.contains(i) { retries[id] = g.walkRetries[i] }
            }
            if g.piecesFor.count == ids.count { for (i, id) in ids.enumerated() { piecesFor[id] = g.piecesFor[i] } }
            gaveUp = g.gaveUp; reserves = g.reserves
        } else if wasActive { gaveUp = gaveUp || g.gaveUp }
        if care.notice != lastNotice { lastNotice = care.notice; if let nt = care.notice { room.ev("toast", -1, nt) } }
        // per body
        for a in room.actors {
            guard let b = a.brain else { continue }
            let id = a.id, p = a.floor
            let eatingNow = b.activity == .eating || b.activity == .drinking
            if eatingNow, firstBite[id] == nil { firstBite[id] = room.t; room.ev("eat-start", id, "") }
            if !eatingNow, eating[id] == true { room.ev("eat-stop", id, "") }
            eating[id] = eatingNow
            // stood still with a place to be
            var wants = false
            if g.isActive, let i = g.memberIDs.firstIndex(of: id), g.placeOf.indices.contains(i), !eatingNow, !b.isNapping {
                let stand = g.standsNow.indices.contains(g.placeOf[i]) ? g.standsNow[g.placeOf[i]] : p
                let ap = g.approachPoint(blob: i)
                if g.isHolding(id), simd_distance(p, stand) > 0.3, simd_distance(p, ap) > 0.3 { wants = true }
            }
            let sp = (prevPos[id].map { simd_distance($0, p) } ?? 1) / room.actors[0].sim.stepDt
            prevPos[id] = p
            if wants, sp < 0.05 { stillRun[id, default: 0] += 1.0 / 60 } else if let r = stillRun[id], r > 0 {
                if r >= 0.5 { room.ev("still", id, "dur=\(f(r)) end x=\(f(p.x)) z=\(f(p.y)) act=\(actStr(b)) nearest=\(nearest(id, p))"); stillMax[id] = max(stillMax[id] ?? 0, r) }
                still[id, default: 0] += r; stillRun[id] = 0
            }
            // 10 Hz rows while the meal runs
            if tick % 6 == 0, order != nil, (!finished || room.t < endT + 4) {
                let soc = b.social?.kind.rawValue ?? "-"
                var gl = "-"
                if case .walk(let t, _) = b.script { gl = "\(f(t.x)),\(f(t.y))" }
                room.ev("pos", id, "x=\(f(p.x, 3)) z=\(f(p.y, 3)) act=\(actStr(b)) soc=\(soc) goal=\(gl) job=\(b.job == nil ? 0 : 1) stall=\(f(b.steerStall)) wdst=\(f(room.watchdog.stuck[min(id, 11)])) route=\(b.route.count) held=\(g.isActive && g.isHolding(id) ? 1 : 0) started=\(g.hasStarted(id) ? 1 : 0)")
            }
        }
        // the end: the sitting is over and no order / queue / tray remains
        if order != nil, !finished, care.afterRelease == nil, (room.t - (order ?? 0)) > 0.5, wasActive || care.groupWanted == nil, !g.isActive, care.groupWanted == nil, care.groupQueue.isEmpty, !care.trayOut {
            finished = true; endT = room.t; room.ev("meal-over", -1, "gaveUp=\(g.gaveUp) reserves=\(g.reserves)")
        }
        // a sitting that never began and has no order any more
        if order != nil, !finished, care.afterRelease == nil, !wasActive, care.groupWanted == nil, !care.groupActive, (room.t - (order ?? 0)) > 1 {
            finished = true; endT = room.t; room.ev("meal-over", -1, "never-started")
        }
    }

    func nearest(_ id: Int, _ p: SIMD2<Float>) -> String {
        var best: (Float, Int)?
        for o in room.actors where o.id != id { let d = simd_distance(o.floor, p); if best == nil || d < best!.0 { best = (d, o.id) } }
        guard let (d, oid) = best, let ob = room.actors.first(where: { $0.id == oid })?.brain else { return "-" }
        return "\(oid)@\(f(d))/\(actStr(ob))/\(ob.isNapping ? "asleep" : "up")"
    }

    func cap() { capped = true }

    func summary() {
        let n = room.actors.count
        var parts: [String] = ["k=\(k)", "kind=\(drink ? "drink" : "food")"]
        parts.append("tap=\(f(tapT))")
        parts.append("start=\(startedT.map { f($0 - tapT) } ?? "none")")
        parts.append("tray=\(trayT.map { f($0 - tapT) } ?? "none")")
        let feeders = ids.filter { (piecesFor[$0] ?? 0) > 0 }
        let bites = feeders.compactMap { firstBite[$0] }
        parts.append("firstbite=\(bites.min().map { f($0 - tapT) } ?? "none")")
        parts.append("alleating=\(bites.count == feeders.count && !feeders.isEmpty ? f(bites.max()! - tapT) : "none")")
        parts.append("end=\(finished ? f(endT - tapT) : "none")")
        parts.append("capped=\(capped ? 1 : 0)")
        parts.append("gaveUp=\(gaveUp ? 1 : 0)")
        parts.append("reserves=\(reserves)")
        parts.append("diners=\(ids)")
        parts.append("feeders=\(feeders)")
        let neverAte = feeders.filter { firstBite[$0] == nil }
        parts.append("neverate=\(neverAte)")
        room.ev("meal-end", -1, parts.joined(separator: " "))
        for id in ids {
            let w = id < room.wdReplanByBody.count ? room.wdReplanByBody[id] - wd0[id] : 0
            let gg = id < room.wdGiveUpByBody.count ? room.wdGiveUpByBody[id] - wg0[id] : 0
            room.ev("diner-end", id, "pieces=\(piecesFor[id] ?? -1) eaten=\((piecesFor[id] ?? 0) - (lastLeft[id] ?? 0)) firstbite=\(firstBite[id].map { f($0 - tapT) } ?? "none") walkretries=\(retries[id] ?? 0) wdreplans=\(w) wdgiveups=\(gg) still=\(f((still[id] ?? 0) + (stillRun[id] ?? 0))) stillmax=\(f(max(stillMax[id] ?? 0, stillRun[id] ?? 0)))")
        }
        _ = n
    }
}
