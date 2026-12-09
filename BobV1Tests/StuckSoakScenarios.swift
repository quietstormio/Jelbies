//
//  StuckSoakScenarios.swift
//  stuck-soak-r1: scenarios 3-7 on `SoakRoom` (single feeds, toys, music line-up, Play homes, a mixed evening). MEASURE ONLY.
//

import XCTest
import simd
@testable import BobV1

/// Per-body "stood still while he had somewhere to be" episodes (a walk script or a job, root speed under 0.05 u/s for 0.8 s or more), for every scenario.
@MainActor
final class StallWatch {
    let room: SoakRoom
    var run: [Int: Float] = [:], prev: [Int: SIMD2<Float>] = [:]
    var total: [Int: Float] = [:], episodes: [Int: Int] = [:], longest: [Int: Float] = [:]
    init(room: SoakRoom) { self.room = room }
    func nearest(_ id: Int, _ p: SIMD2<Float>) -> String {
        var best: (Float, JellyActor)?
        for o in room.actors where o.id != id { let d = simd_distance(o.floor, p); if best == nil || d < best!.0 { best = (d, o) } }
        guard let (d, o) = best, let ob = o.brain else { return "-" }
        return "\(o.id)@\(String(format: "%.2f", d))/\(ob.activity)/\(ob.isNapping ? "asleep" : "up")/\(ob.reserved ? "res" : "free")"
    }
    func step() {
        for a in room.actors {
            guard let b = a.brain else { continue }
            let id = a.id, p = a.floor
            let sp = (prev[id].map { simd_distance($0, p) } ?? 1) / a.sim.stepDt
            prev[id] = p
            let hasGoal = (b.isWalkScript || b.job != nil || b.pending != nil) && !b.isNapping && b.social == nil
            if hasGoal, sp < 0.05 { run[id, default: 0] += a.sim.stepDt }
            else if let r = run[id], r > 0 {
                if r >= 0.8 {
                    var g = "-"
                    if case .walk(let t, _) = b.script { g = String(format: "%.2f,%.2f d=%.2f", t.x, t.y, simd_distance(t, p)) }
                    room.ev("stall", id, String(format: "dur=%.2f x=%.2f z=%.2f", r, p.x, p.y) + " act=\(b.activity) job=\(String((b.job.map { "\($0)" } ?? "-").prefix(18))) goal=\(g) held=\(b.held ? 1 : 0) wd=\(String(format: "%.1f", room.watchdog.stuck[min(id, 11)])) nearest=\(nearest(id, p))")
                    total[id, default: 0] += r; episodes[id, default: 0] += 1; longest[id] = max(longest[id] ?? 0, r)
                }
                run[id] = 0
            }
        }
    }
}

extension StuckSoakTests {
    func fmt(_ v: Float, _ d: Int = 2) -> String { v.isFinite ? String(format: "%.\(d)f", v) : "nan" }

    // MARK: toys on the floor

    func putToys(_ room: SoakRoom, _ toys: [String]) {
        var list: [PlacedDecor] = []
        var uid = 100
        for t in toys {
            switch t {
            case "ball": list.append(PlacedDecor(uid: uid, kind: .ball, x: 1.3, z: 0.6))
            case "beach": list.append(PlacedDecor(uid: uid, kind: .beachball, x: -1.3, z: 0.9))
            case "big": list.append(PlacedDecor(uid: uid, kind: .playtunnel, x: 0.0, z: -1.2))
            default: break
            }
            uid += 1
        }
        if !list.isEmpty { DecorField.shared.set(list) }
        room.ev("toys", -1, toys.joined(separator: ",") + " uids=" + list.map { "\($0.uid):\($0.kind)" }.joined(separator: ","))
    }

    // MARK: single feeds

    func runSingles(_ room: SoakRoom, n: Int, drink: Bool, seed: UInt64, path: String) {
        let care = room.care, count = room.count
        var forced: [Int] = []
        room.run(60)
        for k in 0..<n {
            var rng = SoakRNG(seed &* 100003 &+ UInt64(k) &* 17 &+ (drink ? 55 : 11))
            DiningGroup.varianceSeed = seed &* 1000 &+ UInt64(k) &+ 900000
            var pickRNG = SoakRNG(seed &* 7777 &+ UInt64(k))
            DiningSpot.pickOpen = { opts in opts.isEmpty ? nil : opts[pickRNG.int(opts.count)] }
            for id in forced { care.wakeSleeper(id, groggy: false, fast: true) }
            forced = []
            let target = rng.int(count)
            var sleeper = -1
            if rng.chance(0.15), count > 1 { sleeper = (target + 1 + rng.int(count - 1)) % count }
            if sleeper >= 0, let a = room.actors.first(where: { $0.id == sleeper }), let b = a.brain { b.startGoodnight(a.sim, a.skinner); forced.append(sleeper) }
            let free = rng.range(15, 40)
            room.ev("free", -1, "k=\(k) seconds=\(fmt(free)) target=\(target) sleeper=\(sleeper)")
            room.run(free)
            if sleeper >= 0 { room.run(20) { room.actors[sleeper].brain?.isNapping ?? true } }
            if care.groupActive || care.trayOut || care.wanted != nil || care.meal != nil { room.run(40) { !care.groupActive && !care.trayOut && care.wanted == nil && care.meal == nil }; room.ev("pre-wait", -1, "k=\(k)") }
            for a in room.actors { a.profile?.needs.set(.hunger, 0.9); a.profile?.needs.set(.thirst, 0.9); a.profile?.needs.set(.attention, 0.9) }
            room.actors[target].profile?.needs.set(drink ? .thirst : .hunger, rng.range(0.05, 0.6))
            care.store.grant("berries", 3)
            let tap = room.t
            room.ev("meal-start", -1, "k=\(k) kind=single-\(drink ? "drink" : "food") target=\(target) sleeper=\(sleeper)")
            for a in room.actors { if let b = a.brain { room.ev("tapstate", a.id, "x=\(fmt(a.floor.x)) z=\(fmt(a.floor.y)) act=\(b.activity) idle=\(b.idleState.kind?.rawValue ?? "-") social=\(b.social?.kind.rawValue ?? "-") asleep=\(b.isSleeping ? 1 : 0) toywait=\(b.toy.waitUID)") } }
            if drink { care.drink(jelly: target) } else { care.feed(jelly: target) }
            var trayT: Float?, biteT: Float?, endT: Float?, began = false, tick = 0
            let tb = room.actors[target].brain!
            room.observers.append {
                tick += 1
                if care.wanted != nil || care.meal != nil { began = true }
                if trayT == nil, care.dining.isPresent { trayT = room.t - tap }
                if biteT == nil, tb.activity == .eating || tb.activity == .drinking { biteT = room.t - tap }
                if endT == nil, began, care.wanted == nil, care.meal == nil, room.t - tap > 1 { endT = room.t - tap }
                if tick % 6 == 0, endT == nil || room.t - tap < (endT ?? 0) + 3 {
                    for a in room.actors { if let b = a.brain { room.ev("pos", a.id, "x=\(self.fmt(a.floor.x, 3)) z=\(self.fmt(a.floor.y, 3)) act=\(b.activity) soc=\(b.social?.kind.rawValue ?? "-") job=\(b.job == nil ? 0 : 1) stall=\(self.fmt(b.steerStall)) wdst=\(self.fmt(room.watchdog.stuck[min(a.id, 11)]))") } }
                }
            }
            let sw = StallWatch(room: room); room.observers.append { sw.step() }
            room.run(110) { endT != nil && room.t - tap > (endT ?? 0) + 3 }
            room.observers.removeLast(2)
            var outcome = "ok"
            if endT == nil { outcome = "timed out"; care.cancelGroup() } else if biteT == nil { outcome = "dropped (never ate)" }
            room.ev("meal-end", -1, "k=\(k) kind=single-\(drink ? "drink" : "food") outcome=\(outcome) target=\(target) tray=\(trayT.map { fmt($0) } ?? "none") bite=\(biteT.map { fmt($0) } ?? "none") end=\(endT.map { fmt($0) } ?? "none") wdreplans=\(room.wdReplanByBody[target]) wdgiveups=\(room.wdGiveUpByBody[target]) stall=\(fmt(sw.total[target] ?? 0)) stalllongest=\(fmt(sw.longest[target] ?? 0))")
            if room.out.count > 20000 { room.writeLog(path, append: FileManager.default.fileExists(atPath: path)) }
        }
    }

    // MARK: toys: the ball queue

    func runToys(_ room: SoakRoom, seconds: Float, toys: [String], seed: UInt64, forced: Bool) {
        putToys(room, toys)
        let sw = StallWatch(room: room); room.observers.append { sw.step() }
        var waitStart: [Int: (t: Float, uid: Int)] = [:]
        var lastCrowd: [Int: String] = [:]
        var lastLog: [Int: Float] = [:]
        let f = DecorField.shared
        func crowd(_ id: Int, _ uid: Int) -> String {
            guard let foot = f.foot(uid) else { return "-" }
            let c = f.position(foot)
            var s: [String] = []
            for o in room.actors where o.id != id {
                guard let ob = o.brain else { continue }
                let d = simd_distance(o.floor, c)
                if d < 1.25, ob.toy.waitUID != uid { s.append("\(o.id)@\(String(format: "%.2f", d)):\(ob.isNapping ? "asleep" : (ob.activity == .eating || ob.activity == .drinking ? "eating" : (ob.activity == .playing ? "playing" : "idle")))") }
            }
            return s.isEmpty ? "none" : s.joined(separator: ",")
        }
        room.observers.append {
            for a in room.actors {
                guard let b = a.brain else { continue }
                let id = a.id, w = b.toy.waitUID
                if let ws = waitStart[id] {
                    if w != ws.uid {
                        let dur = room.t - ws.t
                        let took = b.activity == .playing || b.idleState.decorUID == ws.uid || b.toy.handled > 0 && b.toy.noticeUID == ws.uid
                        let bored = b.toy.bored[ws.uid] != nil
                        let kind = f.foot(ws.uid)?.kind.rawValue ?? "?"
                        room.ev("toywait-end", id, "uid=\(ws.uid) kind=\(kind) dur=\(self.fmt(dur)) end=\(bored ? "bored" : (took ? "took" : "other:\(b.activity)/\(b.job == nil ? "nojob" : "job")")) crowd=\(lastCrowd[id] ?? "-")")
                        waitStart[id] = nil
                        if w >= 0 { waitStart[id] = (room.t, w); room.ev("toywait-start", id, "uid=\(w) crowd=\(crowd(id, w))") }
                    } else if room.t - (lastLog[id] ?? 0) > 2 { lastLog[id] = room.t; lastCrowd[id] = crowd(id, w) }
                } else if w >= 0 { waitStart[id] = (room.t, w); lastCrowd[id] = crowd(id, w); lastLog[id] = room.t; room.ev("toywait-start", id, "uid=\(w) crowd=\(lastCrowd[id] ?? "-")") }
            }
        }
        if forced, let beach = f.feet.first(where: { $0.kind.isBallLike }) {
            // a body asleep within 1.25 of the ball
            let c = f.position(beach)
            let s = room.actors[1]
            s.brain?.requestNow(.goTo(c + SIMD2(0.9, 0.2)))
            room.run(12) { simd_distance(s.floor, c) < 1.1 && !s.isWalking }
            s.brain?.startGoodnight(s.sim, s.skinner)
            room.ev("forced", 1, "sleeper placed at \(fmt(s.floor.x)),\(fmt(s.floor.y)) ball at \(fmt(c.x)),\(fmt(c.y))")
        }
        room.run(seconds)
        room.observers.removeLast(2)
        for a in room.actors { room.ev("stall-total", a.id, "episodes=\(sw.episodes[a.id] ?? 0) seconds=\(fmt(sw.total[a.id] ?? 0)) longest=\(fmt(sw.longest[a.id] ?? 0)) wdreplans=\(room.wdReplanByBody[a.id]) wdgiveups=\(room.wdGiveUpByBody[a.id])") }
    }

    // MARK: music line-up

    func runMusic(_ room: SoakRoom, rounds: Int, seed: UInt64) {
        var rng = SoakRNG(seed &* 4243 &+ 9)
        let reactor = EarsReactor()
        room.reactor = reactor
        room.earsOn = true
        room.run(30)
        let bpm: Float = 110
        for r in 0..<rounds {
            let offDur = rng.range(20, 60)
            room.musicOn = false
            room.run(offDur)
            // music on 40 s
            let startT = room.t
            room.musicOn = true
            let jell = room.actors.map { EarsReactor.Jelly(id: $0.id, brain: $0.brain!, sim: $0.sim) }
            let anchor = Double(room.t) + 0.2
            reactor.handle(.musicStarted(EarBeat(bpm: bpm, anchor: anchor, strength: 3)), jellies: jell, now: Double(room.t))
            room.ev("music-start", -1, "round=\(r) off=\(fmt(offDur))")
            var lineStart: Float?
            var placedAt: [Int: Float] = [:]
            var notDancing: [Int: Float] = [:]
            var lastBeat: Float = room.t
            var spotsSeen = false
            var maxAsks: [Int: Int] = [:]
            var spotOf: [Int: SIMD2<Float>] = [:]
            var gaveUp: [Int: Float] = [:]
            let sw = StallWatch(room: room)
            room.observers.append {
                sw.step()
                if room.t - lastBeat >= 0.5 { lastBeat = room.t; reactor.handle(.musicBeat(EarBeat(bpm: bpm, anchor: anchor, strength: 3)), jellies: jell, now: Double(room.t)) }
                let ph = reactor.placing
                if !ph.isEmpty, lineStart == nil { lineStart = room.t }
                if !spotsSeen, !ph.isEmpty {
                    spotsSeen = true
                    for (id, pl) in ph { spotOf[id] = pl.spot }
                    var minD = Float.infinity
                    let ids = Array(spotOf.keys)
                    for i in 0..<ids.count { for j in (i + 1)..<ids.count { minD = min(minD, simd_distance(spotOf[ids[i]]!, spotOf[ids[j]]!)) } }
                    var occ: [String] = []
                    for (id, sp) in spotOf { for o in room.actors where o.id != id && o.brain?.ears.dancing == true && simd_distance(o.floor, sp) < 0.6 { occ.append("\(id)->\(o.id)") } }
                    room.ev("lineup-spots", -1, spotOf.sorted { $0.key < $1.key }.map { "\($0.key):(\(self.fmt($0.value.x)),\(self.fmt($0.value.y)))" }.joined(separator: " ") + " minSpotGap=\(self.fmt(minD)) occupied=\(occ)")
                }
                for (id, pl) in ph { maxAsks[id] = max(maxAsks[id] ?? 0, pl.asks) }
                if let ls = lineStart {
                    for a in room.actors where a.brain?.ears.dancing == true {
                        let walking = ph[a.id] != nil
                        if walking { notDancing[a.id, default: 0] += a.sim.stepDt }
                    }
                    for id in spotOf.keys where ph[id] == nil && placedAt[id] == nil && gaveUp[id] == nil {
                        let a = room.actors[id]
                        if simd_distance(a.floor, spotOf[id]!) < 0.4 { placedAt[id] = room.t - ls } else { gaveUp[id] = room.t - ls }
                    }
                }
            }
            room.run(40)
            room.observers.removeLast()
            let atEnd = spotOf.map { (id, sp) in simd_distance(room.actors[id].floor, sp) < 0.4 }
            room.ev("music-round", -1, "round=\(r) lineup=\(lineStart.map { fmt($0 - startT) } ?? "none") dancers=\(room.actors.filter { $0.brain?.ears.dancing == true }.count) placed=\(placedAt.sorted { $0.key < $1.key }.map { "\($0.key):\(self.fmt($0.value))" }) gaveup=\(gaveUp.sorted { $0.key < $1.key }.map { "\($0.key):\(self.fmt($0.value))" }) asks=\(maxAsks.sorted { $0.key < $1.key }.map { "\($0.key):\($0.value)" }) notdancing=\(notDancing.sorted { $0.key < $1.key }.map { "\($0.key):\(self.fmt($0.value))" }) rowreached=\(atEnd.isEmpty ? "n/a" : (atEnd.allSatisfy { $0 } ? "yes" : "no")) stalltotal=\(fmt(sw.total.values.reduce(0, +))) stalllongest=\(fmt(sw.longest.values.max() ?? 0))")
            room.musicOn = false
            reactor.handle(.musicStopped, jellies: jell, now: Double(room.t))
        }
        room.earsOn = false
    }

    // MARK: Play: homes with the ball in the hand

    func runPlay(_ room: SoakRoom, throws n: Int, seed: UInt64) {
        let care = room.care
        var rng = SoakRNG(seed &* 977 &+ 3)
        room.run(40)
        for k in 0..<n {
            let pinned = rng.chance(0.2)
            let free = rng.range(8, 20)
            room.ev("play-throw", -1, "k=\(k) pinned=\(pinned ? 1 : 0)")
            room.run(free)
            var sleeperID = -1
            if pinned {
                // one body goes to sleep on a home spot of the two-body line (the sleeper is not on the line, so his lying place is somebody's home)
                let spots = PlayToss.playSpots(count: 2, size: care.play.viewSize)
                let s = room.actors[2], sp = spots[rng.int(2)] ?? .zero
                s.brain?.requestNow(.goTo(sp))
                room.run(14) { simd_distance(s.floor, sp) < 0.3 && !s.isWalking }
                s.brain?.startGoodnight(s.sim, s.skinner)
                room.run(20) { s.brain?.isNapping ?? true }
                sleeperID = s.id
            }
            guard care.canPlay else { room.ev("play-refused", -1, "k=\(k) canPlay false"); room.run(10); continue }
            care.beginPlay(ball: .beachball)
            let t0 = room.t
            var sends: [Int: Int] = [:], prevJob: [Int: String] = [:], away: [Int: Float] = [:]
            let sw = StallWatch(room: room)
            let wd0 = room.watchdog.giveUps
            room.observers.append {
                sw.step()
                for j in care.play.jellies where !j.free {
                    let key = j.brain.job.map { "\($0)" } ?? "-"
                    if key != "-", key != prevJob[j.id], j.brain.job.map({ if case .goTo = $0 { return true } else { return false } }) == true { sends[j.id, default: 0] += 1 }
                    prevJob[j.id] = key
                }
            }
            room.run(20)
            room.observers.removeLast()
            let jn = care.play.jellies.filter { !$0.free }.map { $0.id }
            room.ev("play-end", -1, "k=\(k) pinned=\(pinned ? 1 : 0) sleeper=\(sleeperID) line=\(jn) rehomes=\(sends.sorted { $0.key < $1.key }.map { "\($0.key):\($0.value)" }) wdgiveups=\(room.watchdog.giveUps - wd0) stall=\(fmt(sw.total.values.reduce(0, +))) stalllongest=\(fmt(sw.longest.values.max() ?? 0))")
            _ = away; _ = t0
            care.endPlay()
            if sleeperID >= 0 { care.wakeSleeper(sleeperID, groggy: false, fast: true) }
            room.run(5)
        }
    }

    // MARK: a mixed evening

    func runMix(_ room: SoakRoom, seconds: Float, seed: UInt64, path: String) {
        let care = room.care
        var rng = SoakRNG(seed &* 31337 &+ 5)
        let sw = StallWatch(room: room); room.observers.append { sw.step() }
        var next = rng.range(60, 120), nextMusic = rng.range(200, 400)
        var step = 0
        var toysOut = false
        room.run(30)
        let end = room.t + seconds
        while room.t < end {
            let slot = rng.int(5)
            room.ev("mix-action", -1, "slot=\(slot) n=\(step)")
            care.store.grant("berries", 3)
            for a in room.actors { a.profile?.needs.set(.hunger, rng.range(0.05, 0.6)); a.profile?.needs.set(.thirst, rng.range(0.05, 0.6)) }
            DiningGroup.varianceSeed = seed &* 1000 &+ UInt64(step)
            switch slot {
            case 0: if !care.groupActive && !care.trayOut { care.feed() }
            case 1: if !care.groupActive && !care.trayOut { care.drink() }
            case 2: if !care.groupActive && !care.trayOut && care.wanted == nil { care.feed(jelly: rng.int(room.count)) }
            case 3: if !care.trayOut { care.comeHere(jelly: rng.int(room.count)); room.run(8); care.release(); room.run(4) }
            default:
                if toysOut { DecorField.shared.set([]); toysOut = false } else { putToys(room, ["ball", "beach"]); toysOut = true }
            }
            step += 1
            room.run(rng.range(30, 60) )
            if room.t > nextMusic {
                nextMusic = room.t + rng.range(200, 400)
            }
            next = room.t + rng.range(60, 120)
            if room.out.count > 20000 { room.writeLog(path, append: FileManager.default.fileExists(atPath: path)) }
        }
        room.observers.removeLast()
        for a in room.actors { room.ev("stall-total", a.id, "episodes=\(sw.episodes[a.id] ?? 0) seconds=\(fmt(sw.total[a.id] ?? 0)) longest=\(fmt(sw.longest[a.id] ?? 0)) wdreplans=\(room.wdReplanByBody[a.id]) wdgiveups=\(room.wdGiveUpByBody[a.id])") }
        _ = next
    }
}
