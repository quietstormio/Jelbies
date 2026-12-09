//
//  RoomWatchTests.swift
//  room-watch-r1 (2026-12-04): MEASURE-ONLY study of the home room. Nothing here changes game behaviour: it ticks the same lab the other soak suites use (SocialTests.Lab: the real brain, the real
//  soft body, the real scheduler, the stage's peer / makeRoom wiring), builds the contact profiles of the DRAWN skin every tick (as the stage does after its skin pass: `JellyActor.swift:143`),
//  and writes raw rows (walks, emote episodes, awkward moments, pair overlaps, meetings, a 1 Hz trace) as TSV files for scripts to aggregate.
//  Opt-in: TEST_RUNNER_ROOMWATCH=1  TEST_RUNNER_RW_OUT=<dir>  TEST_RUNNER_RW_SECONDS (1200)  TEST_RUNNER_RW_SEED (41)  TEST_RUNNER_RW_COUNT (3: species 0, 1, 3; 2: 0, 1; 1: 0)
//  TEST_RUNNER_RW_WATCHING (1: the player is looking at the room, as the stage sets it while no menu is open).
//

import XCTest
import simd
@testable import BobV1

@MainActor
final class RoomWatchTests: XCTestCase {
    nonisolated(unsafe) static var keep: [AnyObject] = []

    override func setUp() { BlobBrain.pickBudgetSeconds = .infinity }
    override func tearDown() {
        MoveLog.on = false; MoveLog.writeFile = true
        StallLedger.on = false; StallLedger.writeFile = true; StallLedger.store = false; StallLedger.shared.sceneOverride = nil; StallLedger.shared.reset()
        BlobBrain.pickBudgetSeconds = BlobBrain.defaultPickBudgetSeconds
        DecorField.shared.clear(); HopscotchLine.shared.prune(keeping: [])
        GameCamera.endPark(count: 3); _ = GameCamera.camera(aspect: 440.0 / 956.0)
        GameCamera.homeRailCutouts = false
        GameCamera.configureRoom(count: 1); GameCamera.clearRoam(); RoomLayout.apply(RoomCatalog.home)
    }

    // MARK: row types

    final class Walk {
        let t0: Float, start: SIMD2<Float>, goal: SIMD2<Float>
        var path: Float = 0, turn: Float = 0, hard = 0, backT: Float = 0, sideT: Float = 0, standT: Float = 0, hesMax: Float = 0, dur: Float = 0, last: SIMD2<Float>
        var speedSum: Float = 0
        init(t0: Float, start: SIMD2<Float>, goal: SIMD2<Float>) { self.t0 = t0; self.start = start; self.goal = goal; last = start }
    }
    final class Ep {
        let rig: Int, scope: String, kind: String, t0: Float, sid: Int, closeOK: Bool
        var partners: [Int] = [], dur: Float = 0, end = "done"
        var clearBody: Float = 9, clearWall: Float = 9, clearFurn: Float = 9
        var unT: Float = 0, unDepth: Float = 0, unWho = Set<Int>()
        var path: Float = 0, maxSpeed: Float = 0, start = SIMD2<Float>.zero, maxDisp: Float = 0
        var frames = 0, planted = 0, slipFrames = 0, slipMax: Float = 0, sinkMin: Float = 9, maxLift: Float = 0, airFrames = 0, bothUpT: Float = 0, bothUpMax: Float = 0
        var engaged = false, frozenT: Float = 0, frozenMax: Float = 0, firstContact: Float?, contactGaps: [Float] = [], facing: Float?, gapMin: Float = 9
        var gapAtContact: Float?
        var slotInfo = "-", ucInfo = "-", endPhase = -1, endT: Float = 0, endPhaseT: Float = 0, rounds = 0, crew = 0, minWall: Float = 9
        init(rig: Int, scope: String, kind: String, t0: Float, sid: Int, closeOK: Bool) { self.rig = rig; self.scope = scope; self.kind = kind; self.t0 = t0; self.sid = sid; self.closeOK = closeOK }
    }
    final class T {
        var prevD: Float = 0, prevDR: Float = 0, first2 = true
        var prevPos = SIMD2<Float>.zero, prevRoot = SIMD2<Float>.zero, prevYaw: Float = 0, speed: Float = 0, prevSpeed: Float = 0, first = true
        var hist: [SIMD2<Float>] = []
        var cat = -1, catT: Float = 0, nothingT: Float = 0, nothingMax: Float = 0
        var w: Walk?
        var post: (t0: Float, p0: SIMD2<Float>, maxd: Float)?
        var sideT: Float = 0, backT: Float = 0, sideDone = false, backDone = false, hardCool: Float = 0, slowT: Float = 0
        var ep: Ep?; var epKey = ""; var lastIdleT: Float = 0
        var foot: [SIMD2<Float>?] = [nil, nil]
        var evIdx = 0; var lastEnd = "?"; var lastEndT: Float = -9
        var starts: [(t: Float, kind: String)] = []
        var epEndedAt: Float = -9
        var ring: [Snap] = []; var lastLabel = ""; var labelSince: Float = 0; var hadSocial = false; var lastSocialEnd: Float = -99
        // emote-mix-r1 probe (measure only): the last 0.2 s window of this body (path length, summed |yaw change| in degrees, highest foot gaps, where the window began)
        var winPath: Float = 0, winYaw: Float = 0, winGap: [Float] = [0, 0], winP0 = SIMD2<Float>.zero, winFirst = true
    }
    struct Over { var t0: Float; var depth: Float; var intended: Bool; var tag: String; var x: Float; var z: Float; var ctxA = "", ctxB = "", lift: [Float] = [0, 0], startDist: Float = 0, startGap: Float = 0 }
    struct Snap { var t: Float; var pos: SIMD2<Float>; var yaw: Float; var speed: Float; var cat: Int; var label: String; var lift: Float }
    final class Meet {
        let t0: Float, mode: String, p0: [SIMD2<Float>]
        var minGap: Float = 9, push = 0, hard = 0, speed0: [Float], minSpeed: [Float], dev: [Float] = [0, 0], dir0: [SIMD2<Float>], onset: Float = -1, quiet = 0
        var i = 0, j = 0
        init(t0: Float, mode: String, p0: [SIMD2<Float>], speed0: [Float], dir0: [SIMD2<Float>]) { self.t0 = t0; self.mode = mode; self.p0 = p0; self.speed0 = speed0; minSpeed = speed0; self.dir0 = dir0 }
    }

    func f(_ v: Float, _ d: Int = 2) -> String { v.isFinite ? String(format: "%.\(d)f", v) : "nan" }

    func testRoomWatch() throws {
        let env = ProcessInfo.processInfo.environment
        guard env["ROOMWATCH"] != nil, let out = env["RW_OUT"] else { throw XCTSkip("set TEST_RUNNER_ROOMWATCH=1 and TEST_RUNNER_RW_OUT=<dir>") }
        let seconds = Float(env["RW_SECONDS"].flatMap { Float($0) } ?? 1200)
        let seed = UInt64(env["RW_SEED"].flatMap { UInt64($0) } ?? 41)
        let n = env["RW_COUNT"].flatMap { Int($0) } ?? 3
        let watching = (env["RW_WATCHING"] ?? "1") == "1"
        let speciesIDs = [0, 1, 3]
        try FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)
        let defaultBudget = env["RW_BUDGET"] == "1", rails = env["RW_RAILS"] == "1", sleepOn = env["RW_SLEEP"] == "1"
        let moodName = env["RW_MOOD"] ?? "happy"
        let musicOn = env["RW_MUSIC"] == "1"
        let forceKind = env["RW_FORCE"].flatMap { SocialKind(rawValue: $0) }
        var forceAt = Float(env["RW_FORCE_AT"].flatMap { Float($0) } ?? 4)
        var forced = false, forceTries = 0
        let mood: IdleMood = moodName == "grumpy" ? .grumpy : (moodName == "okay" ? .okay : .happy)
        let tagName = "c\(n)_s\(seed)" + (env["RW_TAG"].map { "_" + $0 } ?? "")
        if defaultBudget { BlobBrain.pickBudgetSeconds = BlobBrain.defaultPickBudgetSeconds }
        GameCamera.homeRailCutouts = rails

        GameCamera.configureRoom(count: n, option: .A, wide: 2); _ = GameCamera.camera(aspect: 440 / 956)
        _ = GameCamera.refreshRoam(aspect: 440 / 956)
        RoomLayout.dynamicBoxes = []
        RoomLayout.apply(RoomCatalog.home)
        let lab = SocialTests.Lab(n: n, positions: Array(JellyRoster.spawnSpots(count: n).prefix(n)), quiet: false, seed: seed)
        Self.keep.append(lab)
        for (i, r) in lab.rigs.enumerated() {
            r.skinner.autoBlink = false
            let b = r.brain
            let sp = speciesIDs[i]
            b.species = JellyRoster.species(sp); b.feature = JellyRoster.feature(sp)
            r.skinner.configureTail(MotionRig.renderMesh); r.skinner.tailOn = b.feature == .spines; b.skinnerRef = r.skinner
            b.sleepEnabled = sleepOn; b.anticsEnabled = true; b.watching = watching; b.homeRoom = true; b.musicPlaying = musicOn
            b.idleMood = mood; b.idleNight = 0; b.idleDeepNight = 0; b.idleMorning = 0
            b.socialBook.cooldown = 6 + Float(i) * 3; b.idleState.cooldown = 8 + Float(i) * 2; b.restTimer = 0.5 + Float(i)
            r.sim.arenaCenter = GameCamera.arenaCenter; r.sim.arenaRadius = GameCamera.arenaRadius
        }
        func buildProfiles() {
            for r in lab.rigs { r.render(); r.dyn.withUnsafeBufferPointer { ContactField.build(id: r.brain.steerID, dyn: $0.baseAddress!, count: r.skinner.vertexCount, root: r.root, blocks: r.skinner.contactBlocks) } }
        }
        for _ in 0..<3 { lab.tick(watching: false); buildProfiles() }

        var gapNil = 0
        func gap(_ i: Int, _ j: Int) -> Float {
            if let g = ContactField.gap(lab.rigs[i].brain.steerID, lab.rigs[j].brain.steerID, features: false) { return g }
            gapNil += 1
            return simd_distance(lab.rigs[i].brain.position, lab.rigs[j].brain.position) - 0.5 * lab.rigs[i].brain.peerGap
        }
        func wallClear(_ p: SIMD2<Float>, _ fp: Float) -> Float {
            guard let rf = GameCamera.roamFloor else { return 9 }
            _ = fp; return min(rf.halfWidth(at: p.y) - abs(p.x), p.y - rf.minZ, rf.maxZ - p.y)          // (root to the edge of the roaming floor: the polygon is already the root's floor)
        }
        func furnClear(_ p: SIMD2<Float>, _ fp: Float) -> Float {
            var d = RoomLayout.sofaDistanceXZ(p)
            for c in RoomLayout.cylinders { d = min(d, simd_distance(p, c.centre) - c.radius) }
            let t = RoomLayout.table; d = min(d, simd_distance(p, t.centre) - t.radius)
            _ = fp; return d          // (root to the furniture surface; the floor rules keep the root at least `footprint` + a pad away)
        }

        let tr = (0..<n).map { _ in T() }
        var walks: [String] = [], emotes: [String] = [], events: [String] = [], overs: [String] = [], meets: [String] = [], secs: [String] = []
        var minuteRows: [String] = []
        func ev(_ t: Float, _ kind: String, _ ids: String, _ p: SIMD2<Float>, _ v: Float, _ thr: Float, _ note: String) { events.append("\(tagName)\t\(f(t, 2))\t\(kind)\t\(ids)\t\(f(p.x))\t\(f(p.y))\t\(f(v, 3))\t\(f(v / thr, 2))\t\(note)") }
        func actName(_ b: BlobBrain) -> String { "\(b.activity)" }
        func snapAgo(_ i: Int, _ sec: Float) -> Snap? { let r = tr[i].ring; let k = r.count - 1 - Int(sec * 60); return k >= 0 ? r[k] : nil }
        func stillSecs(_ i: Int) -> Float { var c = 0; for q in tr[i].ring.reversed() { if q.speed < 0.1 { c += 1 } else { break } }; return Float(c) / 60 }
        func ctxFor(_ i: Int, _ j: Int, _ t: Float) -> String {
            let b = lab.rigs[i].brain, s = tr[i], o = lab.rigs[j].brain
            var kv: [String] = []
            guard let now = s.ring.last else { return "none" }
            kv.append("label=\(now.label)"); kv.append("cat=\(now.cat)"); kv.append("speed=\(f(now.speed))"); kv.append("yaw=\(f(now.yaw * 180 / .pi, 0))")
            if let a = snapAgo(i, 0.1) { let v = (now.pos - a.pos) / 0.1; kv.append("vhead=\(simd_length(v) > 0.3 ? f(atan2f(v.x, v.y) * 180 / .pi, 0) : "nan")") }
            kv.append("stillS=\(f(stillSecs(i)))"); kv.append("labelAge=\(f(t - s.labelSince))")
            if let a = snapAgo(i, 2) { kv.append("label2=\(a.label)"); kv.append("speed2=\(f(a.speed))") }
            if let a = snapAgo(i, 1) { kv.append("label1=\(a.label)"); kv.append("speed1=\(f(a.speed))") }
            kv.append("lift=\(f(now.lift * 100, 1))")
            kv.append("inClose=\(b.inCloseSocial ? 1 : 0)"); kv.append("closePending=\(b.socialBook.closePending ? 1 : 0)"); kv.append("pass=\(b.socialBook.passThrough ? 1 : 0)")
            kv.append("partner=\(b.contactPartnerIDs().contains(o.steerID) ? 1 : 0)")
            kv.append("sameSess=\(b.social != nil && b.social === o.social ? (b.social!.kind.rawValue + "/ph" + String(b.social!.phase)) : "0")")
            kv.append("sinceSocial=\(f(t - s.lastSocialEnd, 1))")
            if let l = MoveLog.shared.lookSeen[b.steerID] { kv.append("look=\(l.peer == o.steerID ? "other" : "p\(l.peer)"),lead\(f(MoveLog.shared.now - l.first, 2)),d0\(f(l.dist0 * 100, 0)),age\(f(MoveLog.shared.now - l.last, 2))") } else { kv.append("look=none") }
            let pk = MoveLog.shared.noteLog.suffix(40).filter { $0.who == b.steerID && $0.kind == .push && $0.t >= MoveLog.shared.now - 2 }.count
            if case .walk(let g, _) = b.script { kv.append("goalD=\(f(simd_distance(b.position, g) * 100, 0))"); kv.append("goalOther=\(f(simd_distance(g, o.position) * 100, 0))") }
            if case .walk = o.script { if case .walk(let g2, _) = o.script { kv.append("hisGoalD=\(f(simd_distance(o.position, g2) * 100, 0))"); kv.append("hisGoalMe=\(f(simd_distance(g2, b.position) * 100, 0))") } }
            kv.append("push2s=\(pk)"); kv.append("wallCm=\(f(wallClear(now.pos, 0) * 100, 0))")
            return kv.joined(separator: ";")
        }

        var overState: [Int: Over] = [:], nearState: [Int: (t0: Float, minG: Float)] = [:], meetState: [Int: Meet] = [:]
        var bunchedTicks = 0, totalTicks = 0, rugTicks = [Int](repeating: 0, count: 4), bodyTicks = 0
        var cellTicks = [[Int]](repeating: [Int](repeating: 0, count: 9), count: n)
        var sideTicks = [[Int]](repeating: [0, 0, 0, 0], count: n)          // front, back, left, right halves of the floor
        var prevN = [Int](repeating: 0, count: 6)
        var pushT: Float = -9; var pushAt = 0
        var overCtx: [String] = []
        var mixRows: [String] = [], mixSess: [ObjectIdentifier: Int] = [:], mixSessN = 0          // (emote-mix-r1 probe)

        let perfOn = env["RW_PERF"] == "1"          // (travel-goals-r1: PerfProbe on for the run; the summary gets its pick / leg lines)
        if perfOn { PerfProbe.reset(); PerfProbe.on = true }
        MoveCrowd.travelStats = (0, 0, 0, 0); MoveCrowd.travelAborts = []
        MoveLog.shared.reset(); MoveLog.shared.tag = "roomwatch \(tagName)"; MoveLog.writeFile = false; MoveLog.on = true
        // stuck-measure-r1: the stall ledger. STALL_LEDGER=1 turns it on; anything else turns it OFF explicitly (the app's default is on in dev builds). RW_WATCHDOG=1 ticks a StuckWatchdog as MelonStage does (the lab has none).
        let ledgerOn = env["STALL_LEDGER"] == "1", watchdogOn = env["RW_WATCHDOG"] == "1"
        StallLedger.shared.reset(); StallLedger.shared.tag = tagName; StallLedger.shared.seed = "\(seed)"; StallLedger.shared.sceneOverride = "home"; StallLedger.writeFile = false; StallLedger.store = true; StallLedger.on = ledgerOn
        let watchdog = StuckWatchdog()
        // RW_PACE=<wall s per sim s> (e.g. 0.56) + RW_PACE_OFFSET (wall s the process had already run, 9): the check-in gate (`BlobBrain+Emotes2.swift`: 75 s on the WALL clock) is driven from the sim clock, so the run repeats
        let pace = Double(env["RW_PACE"] ?? "") ?? 0, paceOff = Double(env["RW_PACE_OFFSET"] ?? "") ?? 9
        var ciWritten: Double = -1000, ciVirtual: Double?
        if pace > 0 { PlayerPresence.lastCheckIn = -1000 }
        let dt: Float = 1.0 / 60
        let ticks = Int(seconds * 60)
        var lo = SIMD2<Float>(-3, -3), hi = SIMD2<Float>(3, 3)
        if let fl = GameCamera.roamFloor { let b = fl.bounds; lo = b.min; hi = b.max }
        let wallStart = Date()

        func closeEp(_ i: Int, _ t: Float) {
            let s = tr[i]
            guard let e = s.ep else { return }
            s.ep = nil; s.epKey = ""
            if e.scope == "pair" || e.scope == "group" { e.end = (t - s.lastEndT) < 0.2 ? s.lastEnd : "?" }
            let med: Float = e.contactGaps.isEmpty ? .nan : e.contactGaps.sorted()[e.contactGaps.count / 2]
            var row: [String] = [tagName, "\(i)", "\(e.sid)", e.scope, e.kind, f(e.t0), f(e.dur), e.end, e.closeOK ? "1" : "0"]
            row.append(e.partners.map(String.init).joined(separator: ","))
            row += [f(e.clearBody * 100, 0), f(e.clearWall * 100, 0), f(e.clearFurn * 100, 0), f(e.unT), f(e.unDepth * 100, 1)]
            row.append(e.unWho.map(String.init).joined(separator: ","))
            row += [f(e.path), f(e.maxSpeed), f(e.maxDisp), String(e.frames), String(e.planted), String(e.slipFrames), f(e.slipMax)]
            row += [f(e.sinkMin * 100, 1), f(e.maxLift * 100, 1), String(e.airFrames), f(e.bothUpMax)]
            row.append(e.firstContact.map { f($0) } ?? "nan")
            row.append(e.gapAtContact.map { f($0 * 100, 1) } ?? "nan")
            row += [f(med * 100, 1), f(e.gapMin * 100, 1)]
            row.append(e.facing.map { f($0, 0) } ?? "nan")
            row.append(f(e.frozenMax))
            row += [e.ucInfo, String(e.endPhase), f(e.endT, 1), f(e.endPhaseT, 1), String(e.rounds), String(e.crew), f(e.minWall * 100, 0), e.slotInfo]
            emotes.append(row.joined(separator: "\t"))
            if e.frozenMax > 1.5 { ev(e.t0 + e.dur, "frozen-wait", "\(i)", lab.rigs[i].brain.position, e.frozenMax, 1.5, "\(e.kind) \(e.scope)") }
            if e.unT > 0 && e.unDepth > 0.005 { ev(e.t0, "emote-contact", "\(i)", lab.rigs[i].brain.position, e.unDepth * 100, 3, "\(e.kind) \(e.scope) with \(e.unWho.sorted()) \(f(e.unT))s") }
        }

        for k in 0..<ticks {
            if watchdogOn { watchdog.tick(pos: lab.snapshot, brains: lab.rigs.map { Optional($0.brain) }, dt: dt) }          // (as MelonStage.hopTick: after the peer snapshot and makeRoom, before the brains tick)
            lab.tick(watching: false); buildProfiles()
            let t = Float(k + 1) * dt
            if pace > 0 {
                let real = CACurrentMediaTime(), V = Double(t) * pace + paceOff
                PlayerPresence.last = real - V
                if PlayerPresence.lastCheckIn != ciWritten { ciVirtual = V }          // (the brain set it: real now)
                if let cv = ciVirtual { PlayerPresence.lastCheckIn = real - (V - cv) } else { PlayerPresence.lastCheckIn = -1000 }
                ciWritten = PlayerPresence.lastCheckIn
            }
            let nowN = MoveLog.shared.total.n
            let dPush = nowN[0] - prevN[0], dHard = nowN[1] - prevN[1], dPinned = nowN[5] - prevN[5]
            prevN = nowN
            if dPush > 0 { pushT = t; pushAt += dPush }
            if dPinned > 0 { ev(t, "pinned-walk", "?", SIMD2<Float>(0, 0), Float(dPinned), 1, "stuck / timeout rule (MoveLog.note(.pinned)); body not attributed") }
            if let fk = forceKind, !forced, t >= forceAt {          // (the real app's `-ContactDemo <kind>`: the cast leaves autonomy, rig 0 starts the group with the others)
                forceTries += 1
                for r in lab.rigs { r.brain.autonomy = false; r.brain.idleForced = true; r.brain.abortScript(r.sim, r.skinner); r.brain.pending = nil; r.brain.idleReset(r.skinner) }          // (the cast leaves whatever it was doing, as the demo does)
                let a = lab.rigs[0]
                let ok = a.brain.socialStartGroup(fk, with: lab.rigs.dropFirst().map { $0.brain }, a.sim)
                if ok || forceTries >= 20 { forced = true; ev(t, "forced-start", "0", a.brain.position, ok ? 1 : 0, 1, "\(fk.rawValue) started=\(ok) after \(forceTries) tries") }
                forceAt = t + 0.5
            }
            // 1. per body
            var cats = [Int](repeating: 9, count: n)
            for i in 0..<n {
                let r = lab.rigs[i], b = r.brain, s = tr[i]
                let p = b.position, root = r.root, yaw = b.yaw
                while s.evIdx < lab.events[i].count { if case .ended(_, _, let how) = lab.events[i][s.evIdx] { s.lastEnd = "\(how)"; s.lastEndT = t }; s.evIdx += 1 }
                if s.first { s.prevPos = p; s.prevRoot = root; s.prevYaw = yaw; s.first = false }
                let speed = simd_distance(p, s.prevPos) / dt
                let dpos = simd_distance(p, s.prevPos), droot = simd_distance(root, s.prevRoot)
                let dyaw = abs(wrapPi(yaw - s.prevYaw)) * 180 / .pi
                let dspeed = abs(speed - s.speed)
                let acc = abs(dpos - s.prevD), accR = abs(droot - s.prevDR)
                if !s.first2 && accR > 0.035 { ev(t, "snap-pos", "\(i)", root, accR * 100, 3.5, "per-tick change of the per-tick step (cm; 3.5 = 1.3 g) act \(actName(b)) idle \(b.idleState.kind?.rawValue ?? "-") social \(b.social?.kind.rawValue ?? "-")") }
                if dyaw > 35 { ev(t, "snap-yaw", "\(i)", p, dyaw, 35, "per-tick turn (deg) act \(actName(b)) idle \(b.idleState.kind?.rawValue ?? "-") social \(b.social?.kind.rawValue ?? "-")") }
                _ = dspeed; _ = acc
                s.prevD = dpos; s.prevDR = droot; s.first2 = false
                s.prevPos = p; s.prevRoot = root; s.prevYaw = yaw; s.prevSpeed = s.speed; s.speed = speed
                // activity category (the MoveLog budget classes)
                let kidle = b.idleState.kind
                let walkingAct = b.activity == .walking || b.activity == .coming
                let isWS = b.isWalkScript
                if walkingAct, isWS, b.social == nil { s.slowT = speed < 0.1 ? s.slowT + dt : 0 } else { s.slowT = 0 }
                var cat = 9
                if let sn = b.social { cat = sn.kind == .pass ? 6 : ((sn.crew.count >= 3 || sn.idC >= 0) ? 5 : 4) }
                else if kidle == .soccerKick { cat = 6 }
                else if let k2 = kidle, BlobBrain.travelKinds.contains(k2) { cat = 10 }
                else if let k2 = kidle, k2 == .sleep || k2 == .sit || k2 == .slump || k2 == .flop { cat = 7 }
                else if walkingAct && isWS {
                    if s.slowT > 0.25 { cat = 8 } else if b.job != nil || b.pending != nil || b.commanded { cat = 1 } else if let k2 = kidle, k2 != .wander, k2 != .run { cat = 1 } else { cat = 0 }
                }
                else if b.activity == .playing || b.toy.waitUID >= 0 || b.toy.chaseSpot != nil { cat = 6 }
                else if b.activity == .eating || b.activity == .drinking || b.activity == .touched || b.activity == .recovering { cat = 9 }
                else if let k2 = kidle { cat = (k2 == .wander || k2 == .run) ? 0 : 3 }
                else { cat = b.mix.sess ? 6 : 2 }
                cats[i] = cat
                if cat == 2 { s.nothingT += dt; s.nothingMax = max(s.nothingMax, s.nothingT) } else { s.nothingT = 0 }
                if cat != s.cat { s.cat = cat; s.catT = 0 }
                s.catT += dt
                // floor use
                let cx = min(2, max(0, Int((p.x - lo.x) / max(hi.x - lo.x, 0.1) * 3))), cz = min(2, max(0, Int((p.y - lo.y) / max(hi.y - lo.y, 0.1) * 3)))
                cellTicks[i][cz * 3 + cx] += 1
                sideTicks[i][p.y > (lo.y + hi.y) / 2 ? 0 : 1] += 1; sideTicks[i][p.x < (lo.x + hi.x) / 2 ? 2 : 3] += 1
                bodyTicks += 1; if simd_length(p - RoomLayout.rugCentre) < RoomLayout.rugRadius { rugTicks[0] += 1 }
                // clearances
                let wc = wallClear(p, b.footprint), fc = furnClear(p, b.footprint)
                if wc < -0.02 { ev(t, "wall-into", "\(i)", p, -wc * 100, 3, "cm outside the roaming floor") }
                if fc < 0.25 { ev(t, "furniture-close", "\(i)", p, (0.25 - fc) * 100, 5, "root only \(f(fc * 100, 0)) cm from furniture (rule keeps >= footprint \(f(b.footprint * 100, 0)) cm)") }

                // 2. walks
                var goal: SIMD2<Float>?
                if case .walk(let g, _) = b.script, walkingAct, b.social == nil { goal = g }
                if let w = s.w, goal == nil || simd_distance(w.goal, goal!) > 0.01 {
                    let d = simd_distance(w.start, w.goal), endD = simd_distance(w.last, w.goal)
                    let straight = simd_distance(w.start, w.last)
                    let arrived = endD < 0.5, timedOut = w.dur > 14 + d / 0.25
                    var why = "none"
                    if goal != nil { why = "retarget" } else if let sn = b.social { why = "social:\(sn.kind.rawValue)" } else if let k2 = b.idleState.kind, k2 != .wander { why = "idle:\(k2.rawValue)" } else if b.activity != .idle && b.activity != .walking && b.activity != .coming { why = "act:\(b.activity)" }
                    var wr: [String] = [tagName, String(i), f(w.t0), f(w.dur), f(w.path), f(straight), f(d)]
                    wr += [f(w.turn * 180 / .pi / max(w.dur, 0.1), 1), String(w.hard), f(w.backT), f(w.sideT), f(w.hesMax), f(endD), arrived ? "1" : "0", timedOut ? "1" : "0", why]
                    walks.append(wr.joined(separator: "\t"))
                    if !arrived && d > 0.3 && why == "none" { ev(w.t0 + w.dur, "walk-unfinished", "\(i)", w.last, endD, 0.5, "ended \(f(endD * 100, 0)) cm from the goal after \(f(w.dur, 1)) s (goal dist \(f(d)))") }
                    if timedOut { ev(w.t0 + w.dur, "walk-timeout", "\(i)", w.last, w.dur, 14, "walk longer than the timeout rule") }
                    s.post = arrived ? (t, p, 0) : nil
                    s.w = nil; s.hist.removeAll(keepingCapacity: true); s.sideT = 0; s.backT = 0; s.sideDone = false; s.backDone = false
                }
                if let g = goal {
                    if s.w == nil { s.w = Walk(t0: t, start: p, goal: g); s.post = nil }
                    let w = s.w!
                    w.dur += dt; w.path += dpos; w.turn += dyaw * .pi / 180; w.last = p; w.speedSum += speed
                    if speed < 0.1 { w.standT += dt; if w.standT > w.hesMax { w.hesMax = w.standT; if w.standT > 1.0 && w.standT - dt <= 1.0 { ev(t, "hesitation", "\(i)", p, w.standT, 1, "standing with a goal set, \(f(simd_distance(p, g))) u from it, act \(actName(b))") } } } else { w.standT = 0 }
                    s.hist.append(p); if s.hist.count > 25 { s.hist.removeFirst() }
                    let h = s.hist, yawDir = SIMD2<Float>(sinf(b.yaw), cosf(b.yaw))
                    var sideNow = false, backNow = false
                    if h.count >= 7 {
                        let v = (h[h.count - 1] - h[h.count - 7]) / 0.1, sp = simd_length(v)
                        if sp > 0.3 { let ang = acosf(max(-1, min(1, simd_dot(v / sp, yawDir)))) * 180 / .pi; sideNow = ang >= 60 && ang <= 120; backNow = ang > 120 }
                    }
                    if sideNow { s.sideT += dt; w.sideT += dt; if s.sideT > 0.2, !s.sideDone { s.sideDone = true; ev(t, "sideways", "\(i)", p, s.sideT, 0.2, "velocity 60-120 deg off the facing") } } else { s.sideT = 0; s.sideDone = false }
                    if backNow { s.backT += dt; w.backT += dt; if s.backT > 0.2, !s.backDone { s.backDone = true; ev(t, "backwards", "\(i)", p, s.backT, 0.2, "velocity > 120 deg off the facing") } } else { s.backT = 0; s.backDone = false }
                    s.hardCool -= dt
                    if h.count >= 25, s.hardCool <= 0, simd_distance(p, g) > 0.5 {
                        let v1 = simd_distance(h[24], h[12]) / 0.2, v0 = simd_distance(h[12], h[0]) / 0.2
                        if v0 > 0.5, v1 < 0.3 * v0 { w.hard += 1; s.hardCool = 0.5; ev(t, "hard-stop", "\(i)", p, 1 - v1 / v0, 0.7, "cause \(MoveLog.hardCause(b, p: p, goal: g)), speed \(f(v0)) -> \(f(v1)) u/s") }
                    }
                } else if var po = s.post {
                    po.maxd = max(po.maxd, simd_distance(p, po.p0))
                    s.post = po
                    if b.idleState.kind != nil || b.social != nil || b.activity != .idle && b.activity != .turning && b.activity != .lookingAround && b.activity != .steppingInPlace { s.post = nil }
                    else if t - po.t0 >= 0.6 { s.post = nil; walks.append("\(tagName)\t\(i)\tSLIDE\t\(f(po.t0))\t\(f(po.maxd * 100, 1))"); if po.maxd > 0.05 { ev(po.t0, "slide-after-arrival", "\(i)", p, po.maxd * 100, 5, "cm moved in the 0.6 s after arriving") } }
                }

                // 3. emote episodes
                var key = "", scope = "", kindName = "", sid = -1, closeOK = false
                if let sn = b.social {
                    key = "S\(ObjectIdentifier(sn).hashValue)"; scope = (sn.crew.count >= 3 || sn.idC >= 0) ? "group" : "pair"; kindName = sn.kind.rawValue; sid = ObjectIdentifier(sn).hashValue & 0xFFFFFF; closeOK = sn.closeOK
                } else if let k2 = kidle, k2 != .wander, k2 != .sleep {
                    scope = BlobBrain.travelKinds.contains(k2) ? "travel" : ((k2 == .sit || k2 == .slump || k2 == .flop) ? "rest" : "solo"); kindName = k2.rawValue; key = "I\(k2.rawValue)"
                    if b.idleState.t < s.lastIdleT - 0.1 { s.epKey = "" }          // the same kind begun again
                }
                s.lastIdleT = b.idleState.t
                if key != s.epKey { closeEp(i, t) }
                if !key.isEmpty, s.ep == nil {
                    let e = Ep(rig: i, scope: scope, kind: kindName, t0: t, sid: sid, closeOK: closeOK)
                    e.start = p
                    var cb: Float = 9
                    for j in 0..<n where j != i { cb = min(cb, gap(i, j)) }
                    e.clearBody = cb; e.clearWall = wallClear(p, b.footprint); e.clearFurn = fc
                    if let sn = b.social { e.partners = (sn.crew.isEmpty ? [sn.idA, sn.idB] : sn.crewIDs).filter { $0 != b.steerID } }
                    s.ep = e; s.epKey = key
                    do { s.starts.append((t, scope == "pair" || scope == "group" ? "social:\(kindName)" : "\(scope):\(kindName)")) }
                }
                if let e = s.ep {
                    e.minWall = min(e.minWall, wc)
                    if let sn = b.social { e.endPhase = sn.phase; e.endT = sn.t; e.endPhaseT = sn.phaseT; e.rounds = sn.round; e.crew = sn.crewIDs.count; if sn.kind.isGroup { e.slotInfo = "slotD=\(f(simd_distance(b.position, b.slot(sn)) * 100, 0)) hop=\(b.socialBook.hopStarted ? 1 : 0) fx=\(b.fxFree ? 1 : 0) script=\(b.isWalkScript ? "walk" : "none") act=\(b.activity) pass=\(b.socialBook.passThrough ? 1 : 0) wait=\(f(sn.phaseT))" } }
                    e.dur += dt; e.frames += 1; e.path += dpos; e.maxSpeed = max(e.maxSpeed, speed); e.maxDisp = max(e.maxDisp, simd_distance(p, e.start))
                    if let sn = b.social {
                        // partner gaps
                        var gMin: Float = 9, near: Int = -1
                        for pid in e.partners where pid < n && pid != i { let g = gap(i, pid); if g < gMin { gMin = g; near = pid } }
                        if near >= 0 {
                            e.gapMin = min(e.gapMin, gMin)
                            if e.closeOK {
                                if gMin < 0.03 { e.contactGaps.append(gMin) }
                                if gMin <= 0.005, e.firstContact == nil {
                                    e.firstContact = t - e.t0; e.gapAtContact = gMin
                                    let d = lab.rigs[near].brain.position - p, L = simd_length(d)
                                    if L > 1e-4 { let fw = SIMD2<Float>(sinf(b.yaw), cosf(b.yaw)); e.facing = acosf(max(-1, min(1, simd_dot(fw, d / L)))) * 180 / .pi }
                                    e.engaged = true
                                }
                            }
                        }
                        if sn.phase > 0 { e.engaged = true }
                        if !e.engaged, speed < 0.05 { e.frozenT += dt; e.frozenMax = max(e.frozenMax, e.frozenT) } else { e.frozenT = 0 }
                    }
                    // unintended contact with a body outside the session (or inside a non-contact session)
                    for j in 0..<n where j != i {
                        let o = lab.rigs[j].brain
                        let same = b.social != nil && b.social === o.social
                        if same && b.social!.closeOK { continue }
                        if b.isPerched || o.isPerched { continue }
                        let g = gap(i, j)
                        if g < 0 {
                            if e.unT == 0 {
                                var info: [String] = ["other=\(j)", "epAge=\(f(t - e.t0))", "gapStartCm=\(f(e.clearBody * 100, 0))", "me=\(s.ring.last?.label ?? "-")", "him=\(tr[j].ring.last?.label ?? "-")"]
                                info.append("spdMe=\(f(speed))"); info.append("spdHim=\(f(tr[j].speed))")
                                if let a = snapAgo(i, 1), let c = snapAgo(j, 1) { info.append("spdMe1=\(f(a.speed))"); info.append("spdHim1=\(f(c.speed))"); info.append("movedMe1=\(f(simd_distance(a.pos, root) * 100, 0))"); info.append("movedHim1=\(f(simd_distance(c.pos, lab.rigs[j].root) * 100, 0))") }
                                info.append("himStill=\(f(stillSecs(j)))")
                                e.ucInfo = info.joined(separator: ";")
                            }
                            e.unT += dt; e.unDepth = max(e.unDepth, -g); e.unWho.insert(j)
                        }
                    }
                }
                // feet (stance foot slip, floating, sinking), every tick, on the DRAWN feet
                var planted = [false, false], gaps: [Float] = [0, 0]
                for sd in 0..<2 {
                    let g = r.renderedFootGap(sd); gaps[sd] = g
                    planted[sd] = g < 0.012
                    let xz = r.renderedFootXZ(sd)
                    if let e = s.ep {
                        e.sinkMin = min(e.sinkMin, g); e.maxLift = max(e.maxLift, g)
                        if planted[sd], let pr = s.foot[sd] {
                            e.planted += 1
                            let fs = simd_distance(xz, pr) / dt
                            if fs > 0.25 { e.slipFrames += 1 }; e.slipMax = max(e.slipMax, fs)
                        }
                    }
                    s.foot[sd] = planted[sd] ? xz : nil
                }
                if let e = s.ep {
                    if gaps[0] > 0.03 && gaps[1] > 0.03 { e.airFrames += 1; e.bothUpT += dt; e.bothUpMax = max(e.bothUpMax, e.bothUpT) } else { e.bothUpT = 0 }
                }
                if s.winFirst { s.winP0 = p; s.winFirst = false }
                s.winPath += dpos; s.winYaw += dyaw; s.winGap[0] = max(s.winGap[0], gaps[0]); s.winGap[1] = max(s.winGap[1], gaps[1])          // (emote-mix probe)
                var label = "idle:\(b.activity)"
                if let sn = b.social { label = "social:\(sn.kind.rawValue)/ph\(sn.phase)" }
                else if let k2 = kidle, k2 != .wander { label = (BlobBrain.travelKinds.contains(k2) ? "travel:" : "solo:") + k2.rawValue + (b.isWalkScript ? "+walk" : "") }
                else if walkingAct && isWS { label = cat == 1 ? "walk->task" : (cat == 8 ? "walk-waiting" : "walk") }
                if label != s.lastLabel { s.lastLabel = label; s.labelSince = t }
                if b.social != nil { s.hadSocial = true } else if s.hadSocial { s.hadSocial = false; s.lastSocialEnd = t }
                s.ring.append(Snap(t: t, pos: root, yaw: yaw, speed: speed, cat: cat, label: label, lift: min(gaps[0], gaps[1])))
                if s.ring.count > 140 { s.ring.removeFirst() }
            }
            // 3b. emote-mix-r1 probe (measure only): every 0.2 s, one row per body in a pair / group session (raw numbers; the geometry classes are made offline)
            if (k + 1) % 12 == 0 {
                var live = Set<ObjectIdentifier>()
                for i in 0..<n {
                    let b = lab.rigs[i].brain, s = tr[i]
                    if let sn = b.social {
                        let oid = ObjectIdentifier(sn); live.insert(oid)
                        if mixSess[oid] == nil { mixSessN += 1; mixSess[oid] = mixSessN }
                        let scope = (sn.crew.count >= 3 || sn.idC >= 0) ? "group" : "pair"
                        let r = lab.rigs[i]
                        var row: [String] = [tagName, String(mixSess[oid]!), sn.kind.rawValue, scope, f(t, 2), String(sn.phase), f(sn.t, 2), f(sn.phaseT, 2), String(i)]
                        row += [f(b.position.x, 3), f(b.position.y, 3), f(b.yaw, 3), f(b.faceCameraYaw(), 3), f(b.cameraPosXZ.x, 2), f(b.cameraPosXZ.y, 2)]
                        row += [f(s.winPath, 4), f(simd_distance(b.position, s.winP0), 4), f(s.winYaw, 1), f(r.renderedFootGap(0), 4), f(r.renderedFootGap(1), 4), f(s.winGap[0], 4), f(s.winGap[1], 4)]
                        row += [b.idleState.kind?.rawValue ?? "-", b.isPerched ? "1" : "0", "\(b.activity)", String(sn.crew.isEmpty ? 2 : sn.crew.count)]
                        mixRows.append(row.joined(separator: "\t"))
                    }
                }
                for key in mixSess.keys where !live.contains(key) { mixSess[key] = nil }
                for i in 0..<n { let s = tr[i]; s.winPath = 0; s.winYaw = 0; s.winGap = [0, 0]; s.winP0 = lab.rigs[i].brain.position }
            }
            // 4. pairs
            var allClose = n >= 2
            for i in 0..<n { for j in (i + 1)..<n {
                let bi = lab.rigs[i].brain, bj = lab.rigs[j].brain, key = i * 10 + j
                let g = gap(i, j)
                if g > 0.6 { allClose = false }
                let same = bi.social != nil && bi.social === bj.social
                let intended = same && bi.social!.closeOK
                let perched = bi.isPerched || bj.isPerched
                let mid = (bi.position + bj.position) / 2
                if g < 0 && !perched {
                    if overState[key] == nil {
                        var ov = Over(t0: t, depth: -g, intended: intended, tag: same ? "same-session:\(bi.social!.kind.rawValue)" : "\(cats[i])/\(cats[j])", x: mid.x, z: mid.y)
                        ov.ctxA = ctxFor(i, j, t); ov.ctxB = ctxFor(j, i, t); ov.startDist = simd_distance(lab.rigs[i].root, lab.rigs[j].root); ov.startGap = g
                        overState[key] = ov
                    } else { overState[key]!.depth = max(overState[key]!.depth, -g) }
                    if let a = tr[i].ring.last, let c = tr[j].ring.last { overState[key]!.lift[0] = max(overState[key]!.lift[0], a.lift); overState[key]!.lift[1] = max(overState[key]!.lift[1], c.lift) }
                } else if g > 0.01, let o = overState[key] {
                    overState[key] = nil
                    overs.append("\(tagName)\t\(i)-\(j)\t\(f(o.t0))\t\(f(t - o.t0))\t\(f(o.depth * 100, 1))\t\(o.intended ? 1 : 0)\t\(o.tag)")
                    let pushes = MoveLog.shared.noteLog.filter { $0.kind == .push && ($0.who == i || $0.who == j) && $0.t >= o.t0 - 2.1 && $0.t <= t }.map { "\($0.who)@\(f($0.t - o.t0, 2))" }.joined(separator: ",")
                    var orow: [String] = [tagName, "\(i)-\(j)", f(o.t0), f(t - o.t0), f(o.depth * 100, 1), o.intended ? "1" : "0", o.tag, f(o.x), f(o.z), f(o.startDist * 100, 0), f(o.startGap * 100, 1)]
                    orow += [f(o.lift[0] * 100, 1), f(o.lift[1] * 100, 1), pushes.isEmpty ? "-" : pushes, o.ctxA, o.ctxB]
                    overCtx.append(orow.joined(separator: "\t"))
                    if !o.intended { ev(o.t0, "overlap", "\(i)-\(j)", SIMD2(o.x, o.z), o.depth * 100, 3, "\(f(t - o.t0, 2)) s, \(o.tag) (activity classes)") }
                }
                // near misses: both walking, gap in 0...5 cm
                let wi = bi.activity == .walking && bi.isWalkScript && bi.social == nil && tr[i].speed > 0.2, wj = bj.activity == .walking && bj.isWalkScript && bj.social == nil && tr[j].speed > 0.2
                if wi && wj && g >= 0 && g < 0.05 { if nearState[key] == nil { nearState[key] = (t, g) } else { nearState[key]!.minG = min(nearState[key]!.minG, g) } }
                else if g > 0.10, let ns = nearState[key] { nearState[key] = nil; ev(ns.t0, "near-miss", "\(i)-\(j)", mid, (0.05 - ns.minG) * 100, 5, "both walking, closest skin gap \(f(ns.minG * 100, 1)) cm") }
                // meetings of two free bodies (no shared session), at least one walking
                let free = !same
                let wAny = tr[i].speed > 0.3 || tr[j].speed > 0.3
                if free && !perched && g < 0.8 && wAny && meetState[key] == nil {
                    let vi = tr[i].speed > 0.1 ? (bi.position - tr[i].prevPos) : SIMD2<Float>.zero
                    _ = vi
                    let di = SIMD2<Float>(sinf(bi.yaw), cosf(bi.yaw)), dj = SIMD2<Float>(sinf(bj.yaw), cosf(bj.yaw))
                    let wi2 = tr[i].speed > 0.3, wj2 = tr[j].speed > 0.3
                    let toJ = simd_normalize(bj.position - bi.position + SIMD2(1e-5, 0))
                    let closing = (wi2 ? simd_dot(di, toJ) > 0.2 : true) && (wj2 ? simd_dot(dj, -toJ) > 0.2 : true)
                    if closing {
                        let mode = (wi2 && wj2) ? (simd_dot(di, dj) < -0.5 ? "head-on" : "crossing") : "one-walks"
                        let m = Meet(t0: t, mode: mode, p0: [bi.position, bj.position], speed0: [tr[i].speed, tr[j].speed], dir0: [di, dj])
                        m.i = i; m.j = j; meetState[key] = m
                    }
                }
                if let m = meetState[key] {
                    m.minGap = min(m.minGap, g)
                    if t - pushT < 0.1 { m.push += 1 }
                    if dHard > 0 { m.hard += dHard }
                    m.minSpeed[0] = min(m.minSpeed[0], tr[i].speed); m.minSpeed[1] = min(m.minSpeed[1], tr[j].speed)
                    for (q, bb) in [bi, bj].enumerated() where m.speed0[q] > 0.3 {
                        let rel = bb.position - m.p0[q], cross = abs(rel.x * m.dir0[q].y - rel.y * m.dir0[q].x)
                        if cross > m.dev[q] { m.dev[q] = cross }
                        if m.onset < 0 && cross > 0.05 { m.onset = g }
                    }
                    if g > 1.0 || free == false {
                        meetState[key] = nil
                        var mr: [String] = [tagName, "\(i)-\(j)", f(m.t0), m.mode, f(m.minGap * 100, 1), String(m.push), String(m.hard)]
                        mr += [f(m.speed0[0]), f(m.minSpeed[0]), f(m.speed0[1]), f(m.minSpeed[1]), f(m.dev[0] * 100, 0), f(m.dev[1] * 100, 0)]
                        mr += [m.onset < 0 ? "nan" : f(m.onset * 100, 0), f(t - m.t0)]
                        meets.append(mr.joined(separator: "\t"))
                    }
                }
            } }
            totalTicks += 1; if allClose { bunchedTicks += 1 }
            // 5. 1 Hz trace
            if (k + 1) % 60 == 0 {
                var row = [tagName, "\(Int(t))"]
                for i in 0..<n { let b = lab.rigs[i].brain; row += [f(b.position.x), f(b.position.y), "\(cats[i])", b.social?.kind.rawValue ?? b.idleState.kind?.rawValue ?? "-", f(tr[i].speed)] }
                secs.append(row.joined(separator: "\t"))
            }
            if (k + 1) % 3600 == 0 { minuteRows.append("\(Int(t / 60))min wall \(Int(Date().timeIntervalSince(wallStart))) s") }
        }
        for i in 0..<n { closeEp(i, Float(ticks) * dt) }
        for (key, o) in overState { overs.append("\(tagName)\t\(key / 10)-\(key % 10)\t\(f(o.t0))\topen\t\(f(o.depth * 100, 1))\t\(o.intended ? 1 : 0)\t\(o.tag)") }
        if ledgerOn { StallLedger.shared.finish() }
        MoveLog.on = false
        for r in lab.rigs { r.brain.abortScript(r.sim, r.skinner) }

        // 6. write
        func w(_ name: String, _ header: String, _ rows: [String]) throws { try ([header] + rows).joined(separator: "\n").write(toFile: "\(out)/\(tagName)_\(name).tsv", atomically: true, encoding: .utf8) }
        try w("walks", "tag\trig\tt0\tdur\tpath\tstraight\tgoalDist\tturnDegPerS\thard\tbackS\tsideS\thesMax\tendDist\tarrived\ttimedOut\tendWhy  (rows with SLIDE: tag rig SLIDE t0 cm)", walks)
        try w("emotes", "tag\trig\tsid\tscope\tkind\tt0\tdur\tend\tcloseOK\tpartners\tclearBodyCm\tclearWallCm\tclearFurnCm\tunT\tunDepthCm\tunWho\tpath\tmaxSpeed\tmaxDisp\tframes\tplanted\tslipFrames\tslipMax\tsinkMinCm\tliftMaxCm\tairFrames\tbothUpMax\tfirstContact\tgapAtContactCm\tgapMedCm\tgapMinCm\tfacingDeg\tfrozenMax\tucInfo\tendPhase\tendT\tendPhaseT\trounds\tcrew\tminWallCm\tslotInfo", emotes)
        try w("events", "tag\tt\tkind\tids\tx\tz\tvalue\tsev\tnote", events)
        try w("overlaps", "tag\tpair\tt0\tdur\tdepthCm\tintended\ttag2", overs)
        try w("meets", "tag\tpair\tt0\tmode\tminGapCm\tpush\thard\tspeed0a\tminSpeedA\tspeed0b\tminSpeedB\tdevACm\tdevBCm\tveerOnsetGapCm\tdur", meets)
        try w("overctx", "tag\tpair\tt0\tdur\tdepthCm\tintended\ttag2\tx\tz\tcentreDistCm\tgapStartCm\tliftMaxA\tliftMaxB\tpushes(who@sec rel start)\tctxA\tctxB", overCtx)
        try w("frozen", "tag\tt\tid\tkind\tsecs", MoveLog.shared.frozenLog.map { "\(tagName)\t\(f($0.t, 2))\t\($0.id)\t\($0.kind)\t\(f($0.secs, 1))" })
        try w("sessions", "tag\tgameT kind how phase phaseT t round crew", MoveLog.shared.sessionLog.map { "\(tagName)\t\($0)" })
        try w("sec", "tag\tt\t(x z cat kind speed) per rig", secs)
        try w("mixsamples", "tag\tsess\tkind\tscope\tt\tphase\tsessT\tphaseT\trig\tx\tz\tyaw\tfaceCamYaw\tcamX\tcamZ\twinPath\twinDisp\twinYawDeg\tgapL\tgapR\twinGapMaxL\twinGapMaxR\tidleKind\tperched\tactivity\tcrew", mixRows)
        try SigMoves.owner.keys.map { $0.rawValue }.sorted().joined(separator: "\n").write(toFile: "\(out)/\(tagName)_sigkinds.txt", atomically: true, encoding: .utf8)
        if ledgerOn { try w("stall", StallLedger.header, StallLedger.shared.rows) }
        let mt = MoveLog.shared.total
        var sum: [String] = []
        sum.append("tag \(tagName) seconds \(seconds) n \(n) watching \(watching) wall \(Int(Date().timeIntervalSince(wallStart))) s gapNilFallbacks \(gapNil)")
        sum.append("SWITCHES seed \(seed) n \(n) seconds \(seconds) mood \(moodName) pace \(pace) paceOffset \(paceOff) hashing \(env["SWIFT_DETERMINISTIC_HASHING"] ?? "UNSET") sleep \(sleepOn) rails \(rails) watching \(watching) music \(musicOn) force \(forceKind?.rawValue ?? "-") budgetDefault \(defaultBudget) species \(speciesIDs.prefix(n))")
        sum.append("movelog counts per name: " + zip(MoveLog.names, mt.n).map { "\($0)=\($1)" }.joined(separator: " ") + " bump(standing/one walking/both walking)=\(mt.bump) gameSec \(mt.gameSec)")
        sum.append("groupfix circle=\(GroupFix.circleOn) leave=\(GroupFix.leaveOn) circleExtra=\(GroupFix.circleExtra) outwardHops=\(GroupFix.outwardTried) fellBack=\(GroupFix.outwardFell)")          // (group-emotes-r1: proves which switches this run had)
        sum.append("stallLedger on=\(ledgerOn) watchdog on=\(watchdogOn) pushes \(watchdog.pushes) replans \(watchdog.replans) giveUps \(watchdog.giveUps)")
        if ledgerOn { sum.append(StallLedger.shared.summaryText) }
        sum.append("movelog summary: " + MoveLog.shared.summary)
        sum.append("floor \(MoveLog.floorText)")
        sum.append("walkSec \(mt.walkSec) walkN \(mt.walkN) picks \(lab.rigs.map { "\($0.brain.pickCount)/\($0.brain.pickTimeoutCount)" }) music \(musicOn) flags budgetDefault \(defaultBudget) rails \(rails) mood \(moodName) sleep \(sleepOn)")
        sum.append("pushEpisodeTicks \(pushAt) bunched(all pairs skin gap < 60 cm) ticks \(bunchedTicks) of \(totalTicks)")
        sum.append("cells (rig: 9 cells back-left .. front-right in ticks): " + cellTicks.enumerated().map { "r\($0.offset) \($0.element)" }.joined(separator: " | "))
        sum.append("floor halves per rig [front, back, left, right] ticks: \(sideTicks) ; ticks on the rug \(rugTicks[0]) of \(bodyTicks)")
        sum.append("longest 'nothing' stretch per rig (s): " + tr.enumerated().map { "r\($0.offset) \(f($0.element.nothingMax))" }.joined(separator: " "))
        sum.append("emote starts per rig: " + tr.enumerated().map { "r\($0.offset) " + $0.element.starts.map { "\(f($0.t, 1)):\($0.kind)" }.joined(separator: ",") }.joined(separator: " || "))
        sum.append("moveCrowd: \(MoveCrowd.text) travelStats picks \(MoveCrowd.travelStats.picks) refusedStart \(MoveCrowd.travelStats.refusedStart) noGoal \(MoveCrowd.travelStats.noGoal) tries \(MoveCrowd.travelStats.tries)")
        sum.append("travelAborts \(MoveCrowd.travelAborts.count): " + MoveCrowd.travelAborts.map { "\(f($0.0, 1)):\($0.1):\($0.2)" }.joined(separator: ","))
        if perfOn { PerfProbe.on = false; sum.append("perf: " + PerfProbe.report.split(separator: "\n").filter { $0.hasPrefix("pickRunGoal") || $0.hasPrefix("legClear") || $0.hasPrefix("reachable") || $0.hasPrefix("idleMaybeStart") }.joined(separator: " || ")) }
        try sum.joined(separator: "\n").write(toFile: "\(out)/\(tagName)_summary.txt", atomically: true, encoding: .utf8)
        MotionLog.write("ROOMWATCH \(tagName) done: walks \(walks.count) emote rows \(emotes.count) events \(events.count) overlaps \(overs.count) meets \(meets.count) gapNil \(gapNil) wall \(Int(Date().timeIntervalSince(wallStart))) s")
    }
}
