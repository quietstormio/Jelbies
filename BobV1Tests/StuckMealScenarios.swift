//
//  StuckMealScenarios.swift
//  stuck-meal-r1 (2026-12-09): MEASURE ONLY. Start scenarios of the meal line-up where the three STAND TOGETHER (a player taps Feed when they are together):
//  meal-hug / meal-circle / meal-conga (tap during a group emote), meal-b2b (Drink right after a meal; second set: a Drink tapped during the meal),
//  meal-come (everybody called over, Feed 1-3 s after they arrive), meal-block (big furniture out, free tray spots scarce).
//  Own random streams per scenario; the plain `meal` scenario is untouched. Opt-in the same way (TEST_RUNNER_SOAK=meal-hug ...), plus
//  TEST_RUNNER_SOAK_LEDGER=1 (stall ledger rows to <log>.ledger.tsv).
//

import XCTest
import simd
@testable import BobV1

extension StuckSoakTests {
    static let mealScenarios: Set<String> = ["meal-hug", "meal-circle", "meal-conga", "meal-b2b", "meal-b2b2", "meal-come", "meal-block"]

    func runMealScn(_ room: SoakRoom, scn: String, n: Int, seed: UInt64, path: String) {
        let care = room.care, count = room.count
        let code: UInt64 = scn.utf8.reduce(0) { ($0 &* 131) &+ UInt64($1) } % 1000
        room.run(60)
        for k in 0..<n {
            var rng = SoakRNG(seed &* 100003 &+ UInt64(k) &* 17 &+ 9000 &+ code)
            DiningGroup.varianceSeed = seed &* 1000 &+ UInt64(k) &+ 700000 &+ code * 1000
            var pickRNG = SoakRNG(seed &* 7777 &+ UInt64(k) &+ code)
            DiningSpot.pickOpen = { opts in opts.isEmpty ? nil : opts[pickRNG.int(opts.count)] }
            let free = rng.range(15, 40)
            let full = (count > 1 && rng.chance(0.20)) ? rng.int(count) : -1
            room.ev("free", -1, "k=\(k) seconds=\(f(free)) sleeper=-1 full=\(full) scn=\(scn)")
            if scn == "meal-block" { putFurniture(room, k: k, rng: &rng) }
            room.run(free)
            if care.groupActive || care.trayOut { room.run(40) { !care.groupActive && !care.trayOut }; room.ev("pre-wait", -1, "k=\(k) tray/group still on from before") }
            switch scn {
            case "meal-hug", "meal-circle", "meal-conga":
                let kind: SocialKind = scn == "meal-hug" ? .groupHug : (scn == "meal-circle" ? .circleDance : .conga)
                var ok = false, tries = 0
                for a in room.actors { if let b = a.brain { b.autonomy = false; b.idleForced = true; b.abortScript(a.sim, a.skinner); b.pending = nil; b.idleReset(a.skinner) } }
                while !ok, tries < 20 {
                    let a0 = room.actors[0]
                    ok = a0.brain!.socialStartGroup(kind, with: room.actors.dropFirst().compactMap { $0.brain }, a0.sim); tries += 1
                    if !ok { room.run(0.5) }
                }
                for a in room.actors { a.brain?.autonomy = true; a.brain?.idleForced = false }
                var reached = false
                if ok {
                    reached = room.run2(14) { room.actors.allSatisfy { ($0.brain?.social?.phase ?? 0) >= 2 } }
                    room.run(rng.range(0, 1.5))
                }
                room.ev("scn", -1, "k=\(k) kind=\(kind.rawValue) started=\(ok ? 1 : 0) tries=\(tries) phase2=\(reached ? 1 : 0) social=" + room.actors.map { $0.brain?.social.map { "\($0.kind.rawValue):ph\($0.phase)" } ?? "-" }.joined(separator: ","))
            case "meal-come":
                care.comeHereEveryone()
                let arrived = room.run2(25) { care.focus.isFocused }
                room.ev("scn", -1, "k=\(k) come arrived=\(arrived ? 1 : 0) phase=\(care.focus.phase)")
                room.run(rng.range(1, 3))
            default: break
            }
            // the tap (food), as the plain meal scenario
            doMeal(room, k: k, drink: false, full: full, rng: &rng, path: path, second: scn == "meal-b2b2" ? "drink" : nil)
            if scn == "meal-b2b" {
                room.run(rng.range(0.5, 3.0))
                room.ev("scn", -1, "k=\(k) b2b drink ordered after the meal")
                doMeal(room, k: k, drink: true, full: -1, rng: &rng, path: path, second: nil)
            }
            if room.out.count > 20000 { room.writeLog(path, append: FileManager.default.fileExists(atPath: path)) }
        }
    }

    /// One tap, one meal to its end; the same lines as the plain scenario's step 2 / 3. `second` = the second tap while the first runs (a Drink asked during the food: refused by the game).
    func doMeal(_ room: SoakRoom, k: Int, drink: Bool, full: Int, rng: inout SoakRNG, path: String, second: String?) {
        let care = room.care
        let kind: NeedKind = drink ? .thirst : .hunger
        for a in room.actors { a.profile?.needs.set(.hunger, 0.9); a.profile?.needs.set(.thirst, 0.9) }
        for a in room.actors { a.profile?.needs.set(kind, a.id == full ? 1.0 : rng.range(0.05, 0.7)) }
        for a in room.actors { a.profile?.needs.set(.attention, 0.9) }
        care.store.grant("berries", 3)
        let rec = MealRecorder(room: room, k: k, drink: drink)
        rec.snapshotAtTap(full: full, sleeper: -1)
        room.observers.append { rec.step() }
        var tapped = false, trayAt: Float?
        if second != nil {
            room.observers.append {
                guard care.dining.isPresent else { return }
                if trayAt == nil { trayAt = room.t }
                if !tapped, room.t - (trayAt ?? 0) > 1.5 { tapped = true; care.drink(); room.ev("scn", -1, "k=\(k) drink tapped during the food: groupWanted=\(care.groupWanted != nil ? 1 : 0) notice=\(care.notice ?? "-")") }
            }
        }
        if drink { care.drink() } else { care.feed() }
        rec.began()
        room.run(130) { rec.finished && room.t > rec.endT + 4 }
        if !rec.finished { room.ev("meal-cap", -1, "k=\(k) not finished after 130 s: cancelGroup()"); rec.cap(); care.cancelGroup(); room.run(10) }
        room.observers.removeLast()
        if second != nil { room.observers.removeLast() }
        rec.summary()
    }

    /// Big furniture out at seeded places on the home floor, so the free tray spots are scarce (5 pieces, redrawn per meal).
    func putFurniture(_ room: SoakRoom, k: Int, rng: inout SoakRNG) {
        let kinds: [DecorKind] = [.loveseat, .bookshelf, .wardrobe, .armchair, .rockingchair, .diningset, .divider, .playtunnel, .slide, .toybox]
        var list: [PlacedDecor] = []
        for j in 0..<5 {
            let kd = kinds[rng.int(kinds.count)]
            list.append(PlacedDecor(uid: 200 + j, kind: kd, x: rng.range(-3.0, 3.0), z: rng.range(-1.0, 3.5)))
        }
        DecorField.shared.set(list)
        room.ev("furniture", -1, "k=\(k) " + list.map { "\($0.kind.rawValue)@(\(f($0.x)),\(f($0.z)))" }.joined(separator: " "))
    }
}

extension SoakRoom {
    /// `run` that reports whether `until` became true.
    @discardableResult
    func run2(_ s: Float, until: @escaping () -> Bool) -> Bool {
        let n = Int(s * 60)
        for _ in 0..<n { tick(); if until() { return true } }
        return false
    }
}
