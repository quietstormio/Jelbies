//
//  StallLedger.swift
//  stuck-measure-r1 (2026-12-09). MEASURE ONLY, no behaviour. The owner: "they sometimes will just stop". Today's `pinned` count and the watchdog only see a body whose script is a walk and which stalls.
//  The ledger records EVERY time a body has somewhere to be, is not there and is not moving, whatever state it is in.
//
//  Definitions (as built):
//    STILL     the floor spot (`position`, the root) moved less than 3 cm over the last 0.4 s. A normal walk moves 0.25 u/s or more = 10 cm in 0.4 s, so it never reads as still between steps.
//              The heading counts too: a body that turned more than 0.05 rad over the window is not "blocked", it is turning on the spot (class `turning`, as `steerStall` does).
//    EPISODE   a still stretch of one body. It opens at the first frame the 0.4 s window is still (the start time is that frame minus 0.4 s, about when the body stopped) and ends the first frame
//              the window is not still any more. Durations carry about 0.1 s of fuzz at each end; the shortest stop it can see is about 0.4 s. A change of class / reason that lasts 0.3 s splits the episode.
//    CLASS     blocked  = it is trying to walk (script walk, walking / coming) and is still, not in a deliberate wait
//              waiting  = it has a destination, a partner or a turn to wait for and stands on purpose (peer hold, look-ahead yield, pair target waiting for the walker, a group gather, a toy queue turn, the dance line-up, a meal wait)
//              turning  = a body with a destination turning on the spot (a walk's first half turn): counted like rest, rows only from 2 s
//              rest     = nothing to get to (idle, an emote in place, eating, asleep, perched, in a session): counted per signature, rows only above 20 s
//              other    = a combination nobody named (full signature kept, never guessed)
//    CHAIN     the episodes of one body toward the same destination (within 0.5 u), also across a give-up and a new request for the same place; a chain ends when the body is within 0.25 u of the destination
//              ("arrived") or when no request for that place has been seen for 6 s, or the body stalls toward another destination ("never arrived").
//  Inert unless on: reads stored fields only (no steering call, no random stream, no game state written). Fed once per body per brain tick (BlobBrain.tick) and by guarded notes
//  from the stuck rules (MoveLog.note pinned, the watchdog, the requested re-plan) and the dance line-up (EarsReactor).
//
//  Switch: `-StallLedger 0|1` (DevArgs builds: ON by default; the store build: never on), harness env STALL_LEDGER=1 (RoomWatch sets `on` explicitly both ways).
//  App file: Documents/stall_ledger.tsv (episodes of 1.0 s or more, chains), appended on a background queue only when an episode ends, rotated at 2 MB.
//

import Foundation
import simd

@MainActor
final class StallLedger {
    nonisolated(unsafe) static var on = false
    /// The app's file (Documents/stall_ledger.tsv); the harness turns it off and keeps the rows in memory.
    nonisolated(unsafe) static var writeFile = true
    /// Keep every duration in memory (harness): medians / p95 and the pooled tables. Off in the app (counts, totals, maxima only).
    nonisolated(unsafe) static var store = false
    static let shared = StallLedger()
    nonisolated deinit {}

    // MARK: thresholds
    static let window: Double = 0.4, stillDist: Float = 0.03, yawStill: Float = 0.05
    static let debounce: Double = 0.3
    static let turnRowMin = 2.0, restRowMin = 20.0, fileRowMin = 1.0
    static let chainGrace = 6.0, sameDest: Float = 0.5, arriveDist: Float = 0.25, blockerReach: Float = 1.6
    static let buckets: [Double] = [1, 2.5, 5]          // 0.3-1 | 1-2.5 | 2.5-5 | 5 and more

    enum Cls: String { case blocked, waiting, rest, turning, other }
    enum R: String {
        case noRoute, stall, walkOther, peerHold, yield, turnOnSpot
        case pairWaitsForWalker, groupGather, toyQueue, lineUp, mealWait, requestNoWalk
        case asleep, perched, race, eating, touched, inSession, idle, inPlaceMove
    }
    enum Ev: String { case push, replan, giveUp }

    var tag = "", seed = "-"
    /// Where the bodies stand (the harness / tests name it; the app: the park flag, else home).
    var sceneOverride: String?
    /// The dance line-up spots the reactor handed out (body id -> spot): published by `EarsReactor.update` while the ledger is on.
    var lineUp: [Int: SIMD2<Float>] = [:]
    /// The diners the meal line-up HOLDS standing (lane hold, DiningGroup `held`): body ids, published by `DiningGroup.tick` while the ledger is on. Tells a lane hold from "at my place, waiting for the tray" (both are `mealWait`).
    var mealHold: Set<Int> = []

    final class Ep {
        var t0: Double, cls: Cls, reason: R, key: String, sig: String, dest: SIMD2<Float>?, destKind: String, dist: Float, blocker: String, blockerKind: String
        var walkType: String
        var pushed = false, replanned = false, gaveUp: String?
        nonisolated deinit {}
        init(t0: Double, cls: Cls, reason: R, key: String, sig: String, dest: SIMD2<Float>?, destKind: String, dist: Float, blocker: String, blockerKind: String, walkType: String) {
            self.t0 = t0; self.cls = cls; self.reason = reason; self.key = key; self.sig = sig; self.dest = dest; self.destKind = destKind; self.dist = dist; self.blocker = blocker; self.blockerKind = blockerKind; self.walkType = walkType
        }
    }
    final class Chain {
        let id: Int, body: Int, species: Int, scene: String, dest: SIMD2<Float>, walkType: String, t0: Double
        var eps = 0, still: Double = 0, lastMatch: Double
        nonisolated deinit {}
        init(id: Int, body: Int, species: Int, scene: String, dest: SIMD2<Float>, walkType: String, t0: Double) { self.id = id; self.body = body; self.species = species; self.scene = scene; self.dest = dest; self.walkType = walkType; self.t0 = t0; lastMatch = t0 }
    }
    final class Body {
        let id: Int
        var species = -1, scene = "home"
        var clock: Double = 0
        static let cap = 64
        var rp = [SIMD2<Float>](repeating: .zero, count: Body.cap), ry = [Float](repeating: 0, count: Body.cap), rt = [Double](repeating: 0, count: Body.cap)
        var tail = 0, count = 0
        var firstStillClock: Double?
        var ep: Ep?
        var candCls = Cls.rest, candReason = R.idle, candSince: Double = -1
        var chain: Chain?
        var lastEnd: Double = -10
        var wasStill = false
        // the notes since the episode opened
        var pushed = false, replanned = false, gaveUp: String?
        init(_ id: Int) { self.id = id }
        nonisolated deinit {}
    }

    private(set) var bodies: [Int: Body] = [:]
    private var chainSeq = 0
    // outputs
    private(set) var rows: [String] = []          // TSV rows, type E (episode) / T (turning over 2 s) / L (rest over 20 s) / C (chain)
    struct Stat { var n = 0, total: Double = 0, max: Double = 0, b = [0, 0, 0, 0]; var durs: [Double] = [] }
    private(set) var stats: [String: Stat] = [:]          // "class|key|blockerKind"
    private(set) var chainsTotal = 0, chainsNever = 0, chainsMulti = 0
    private(set) var chainByType: [String: (n: Int, never: Int)] = [:]
    private(set) var evCounts: [String: Int] = [:]          // "push" / "replan:<why>" / "giveUp:<why>"
    private(set) var sec: [Cls: Double] = [:]
    private var maxClock: Double = 0

    nonisolated static let header = "type\tgameT\twall\ttag\tseed\tbody\tspecies\tscene\troster\tclass\tkey\tsignature\tdest\tdist\tblocker\tdur\thow\textra"

    func reset() {
        bodies = [:]; chainSeq = 0; rows = []; stats = [:]; chainsTotal = 0; chainsNever = 0; chainsMulti = 0; chainByType = [:]; evCounts = [:]; sec = [:]; maxClock = 0; lineUp = [:]
    }

    // MARK: configure (the app)
    static func configure(defaults: UserDefaults = .standard, devArgs: Bool = DevArgs.enabled) {
        guard devArgs else { on = false; return }
        on = defaults.object(forKey: "StallLedger") != nil ? defaults.bool(forKey: "StallLedger") : true
        if on { shared.reset(); shared.tag = "app"; store = false; writeFile = true }
    }

    // MARK: notes from the stuck rules (guarded by the callers: `if StallLedger.on`)
    static func event(_ e: Ev, who: Int, why: String = "") {
        guard on else { return }
        shared.noteEvent(e, who, why)
    }
    private func noteEvent(_ e: Ev, _ who: Int, _ why: String) {
        evCounts[e == .push ? "push" : "\(e.rawValue):\(why)", default: 0] += 1
        guard let b = bodies[who] else { return }
        switch e {
        case .push: b.pushed = true
        case .replan: b.replanned = true
        case .giveUp: b.gaveUp = why.isEmpty ? "giveUp" : why
        }
    }

    // MARK: the per-frame feed (once per body per brain tick)
    func sample(_ b: BlobBrain, dt: Float) {
        guard b.enabled, dt > 0 else { return }
        let p = b.position
        guard p.x < 500 else { return }          // (a hidden body)
        let s: Body
        if let x = bodies[b.steerID] { s = x } else { s = Body(b.steerID); bodies[b.steerID] = s }
        s.clock += Double(dt)
        if s.clock > maxClock { maxClock = s.clock }
        // the ring of the last 0.4 s
        let cap = Body.cap
        if s.count == cap { s.tail = (s.tail + 1) % cap; s.count -= 1 }
        let w = (s.tail + s.count) % cap
        s.rp[w] = p; s.ry[w] = b.yaw; s.rt[w] = s.clock; s.count += 1
        while s.count >= 2, s.rt[(s.tail + 1) % cap] <= s.clock - Self.window { s.tail = (s.tail + 1) % cap; s.count -= 1 }
        let covered = s.clock - s.rt[s.tail] >= Self.window - Double(dt) * 0.5
        let rootStill = covered && simd_distance(p, s.rp[s.tail]) < Self.stillDist
        if s.chain != nil { chainUpkeep(s, b) }
        if !rootStill {
            s.firstStillClock = nil
            if s.ep != nil { closeEpisode(s, b, at: s.clock, how: nil) }
            return
        }
        // a still window
        var dy = b.yaw - s.ry[s.tail]; dy = abs(atan2f(sinf(dy), cosf(dy)))
        let yawMoving = dy >= Self.yawStill
        let (cls, reason) = classify(b, yawMoving: yawMoving)
        if s.ep == nil {
            s.firstStillClock = s.clock
            openEpisode(s, b, t0: max(s.clock - Self.window, s.lastEnd), cls: cls, reason: reason)
            s.candSince = -1
            return
        }
        guard let e = s.ep else { return }
        if cls == e.cls && reason == e.reason { s.candSince = -1; return }
        if s.candSince < 0 || s.candCls != cls || s.candReason != reason { s.candCls = cls; s.candReason = reason; s.candSince = s.clock; return }
        if s.clock - s.candSince >= Self.debounce {
            let at = s.candSince
            closeEpisode(s, b, at: at, how: "reclassed:\(cls.rawValue).\(reason.rawValue)")
            openEpisode(s, b, t0: at, cls: cls, reason: reason)
            s.candSince = -1
        }
    }

    // MARK: classification (stored fields only)
    private func classify(_ b: BlobBrain, yawMoving: Bool) -> (Cls, R) {
        if b.isSleeping || b.isNapping { return (.rest, .asleep) }
        if b.isPerched { return (.rest, .perched) }
        if b.race.active { return (.rest, .race) }
        if b.activity == .eating || b.activity == .drinking { return (.rest, .eating) }
        switch b.script {
        case .dine, .eat: return (.rest, .eating)
        case .walk:
            if b.activity == .walking || b.activity == .coming {
                if yawMoving { return (.turning, .turnOnSpot) }
                if b.heldByPeer { return (.waiting, .peerHold) }
                if b.yieldT > 0 { return (.waiting, .yield) }
                if b.steerWait > 0 { return (.blocked, .noRoute) }
                if b.steerStall > 0.2 { return (.blocked, .stall) }
                return (.other, .walkOther)
            }
        default: break
        }
        if b.activity == .touched || b.activity == .recovering { return (.rest, .touched) }
        let hasDest = requestPlace(b.job) != nil || requestPlace(b.pending) != nil
        if yawMoving, hasDest { return (.turning, .turnOnSpot) }
        if let s = b.social {
            if s.phase == 0 { return (.waiting, (s.idC >= 0 || s.crew.count >= 3) ? .groupGather : .pairWaitsForWalker) }
            return (.rest, .inSession)
        }
        if b.toy.waitUID >= 0 { return (.waiting, .toyQueue) }
        if let spot = lineUp[b.steerID], simd_distance(b.position, spot) > 0.3 { return (.waiting, .lineUp) }
        if b.reserved { return (.waiting, .mealWait) }
        if let p = requestPlace(b.job) ?? requestPlace(b.pending), simd_distance(p, b.position) > 0.5 { return (.other, .requestNoWalk) }
        if b.idleState.kind != nil { return (.rest, .inPlaceMove) }
        return (.rest, .idle)
    }

    private func requestPlace(_ r: BlobRequest?) -> SIMD2<Float>? {
        guard let r else { return nil }
        switch r {
        case .goTo(let p): return p
        case .come(let p): return p
        case .eat(let p): return p
        case .drink(let p): return p
        case .dine(let pl, _): return pl.stand
        case .sip(let pl, _): return pl.stand
        case .wave: return nil
        }
    }
    private func reqName(_ r: BlobRequest?) -> String {
        guard let r else { return "-" }
        switch r { case .wave: return "wave"; case .goTo: return "goTo"; case .eat: return "eat"; case .drink: return "drink"; case .come: return "come"; case .dine: return "dine"; case .sip: return "sip" }
    }
    /// The walk's target, else the request's place (cheap: used every frame while a chain is open).
    private func destCheap(_ b: BlobBrain) -> SIMD2<Float>? {
        if case .walk(let t, _) = b.script { return t }
        return requestPlace(b.job) ?? requestPlace(b.pending)
    }
    private func walkType(_ b: BlobBrain) -> String {
        if let s = b.social { return "social:\(s.kind.rawValue)" }
        if b.job != nil { return reqName(b.job) }
        if b.pending != nil { return "pending:" + reqName(b.pending) }
        if case .walk = b.script { return b.commanded ? "commanded" : "free" }
        return "-"
    }

    private func scene(_ b: BlobBrain) -> String { sceneOverride ?? (ParkClearSpot.inPark ? "park" : (b.homeRoom ? "home" : "other")) }

    // MARK: episodes
    private func openEpisode(_ s: Body, _ b: BlobBrain, t0: Double, cls: Cls, reason: R) {
        s.species = b.species; s.scene = scene(b)
        s.pushed = false; s.replanned = false; s.gaveUp = nil
        var dest: SIMD2<Float>?, destKind = "-"
        if case .walk(let t, _) = b.script { dest = t; destKind = "walk" }
        else if let p = requestPlace(b.job) ?? requestPlace(b.pending) { dest = p; destKind = "request" }
        let others = b.socialOthers().filter { $0 !== b }
        if dest == nil, cls == .waiting || cls == .other {
            if let sn = b.social, sn.phase == 0 {
                let partner = others.first { $0.steerID == (sn.idA == b.steerID ? sn.idB : sn.idA) }
                if let q = partner { dest = q.position; destKind = "partner" }
            } else if b.toy.waitUID >= 0, let f = DecorField.shared.foot(b.toy.waitUID) { dest = DecorField.shared.position(f); destKind = "toy" }
            else if let l = lineUp[b.steerID] { dest = l; destKind = "formation" }
        }
        let dist = dest.map { simd_distance($0, b.position) } ?? -1
        var blocker = "-", bk = "-"
        if cls == .blocked || cls == .waiting || cls == .other {
            let dir: SIMD2<Float> = {
                if let d = dest, simd_distance(d, b.position) > 0.05 { return simd_normalize(d - b.position) }
                return SIMD2(sinf(b.yaw), cosf(b.yaw))
            }()
            var best: BlobBrain?, bd = Self.blockerReach
            for o in others where o.enabled {
                let rel = o.position - b.position, d = simd_length(rel)
                guard d < bd, d > 1e-3, simd_dot(rel / d, dir) > 0.25 else { continue }
                best = o; bd = d
            }
            if let o = best {
                let moving = bodies[o.steerID].map { ob in ob.count >= 2 && simd_distance(ob.rp[(ob.tail + ob.count - 1) % Body.cap], ob.rp[ob.tail]) >= Self.stillDist } ?? o.isWalkScript
                var kind = moving ? "walker" : "still"
                var extra = ""
                if o.isSleeping { kind = "asleep"; extra += " asleep" }
                else if o.activity == .eating || o.activity == .drinking { kind = "eating"; extra += " eating" }
                else if o.social != nil { kind = "social"; extra += " session:\(o.social!.kind.rawValue)" }
                else if o.isPerched { kind = "perched" }
                blocker = "id=\(o.steerID) d=\(String(format: "%.2f", bd)) act=\(o.activity) \(moving ? "moving" : "still")\(extra)"; bk = kind
            } else {
                let goal = dest ?? (b.position + dir)
                let why = MoveLog.hardCause(b, p: b.position, goal: goal)
                if why == "solid" || why == "court" || why == "hud" || why == "edge" { blocker = why; bk = why } else { blocker = "none"; bk = "none" }
            }
        }
        let wt = walkType(b)
        // the signature
        var sig: [String] = []
        sig.append("act=\(b.activity)"); sig.append("script=\(b.scriptKindName)"); sig.append("job=\(reqName(b.job))"); sig.append("req=\(reqName(b.pending))")
        if let sn = b.social { sig.append("social=\(sn.kind.rawValue)/ph\(sn.phase)/\(b.steerID == sn.idA ? "A" : (b.steerID == sn.idB ? "B" : "crew"))") } else { sig.append("social=-") }
        sig.append("idle=\(b.idleState.kind?.rawValue ?? "-")")
        sig.append("steerWait=\(String(format: "%.2f", b.steerWait))"); sig.append("steerStall=\(String(format: "%.2f", b.steerStall))"); sig.append("stuckT=\(String(format: "%.2f", b.stuckT))"); sig.append("walkStallT=\(String(format: "%.2f", b.walkStallT))")
        sig.append("yieldT=\(String(format: "%.2f", b.yieldT))"); sig.append("held=\(b.heldByPeer ? 1 : 0)"); sig.append("giveUpFlag=\(b.steerGiveUp ? 1 : 0)"); sig.append("route=\(b.route.count)")
        sig.append("mealHold=\(mealHold.contains(b.steerID) ? 1 : 0)"); sig.append("commanded=\(b.commanded ? 1 : 0)"); sig.append("reserved=\(b.reserved ? 1 : 0)"); sig.append("perched=\(b.isPerched ? 1 : 0)"); sig.append("napping=\(b.isNapping ? 1 : 0)")
        sig.append("eat=\(b.activity == .eating ? 1 : 0)"); sig.append("drink=\(b.activity == .drinking ? 1 : 0)")
        sig.append("dine=\(b.job.map { r -> String in if case .dine = r { return "dine/\(b.dinePhaseName)" }; if case .sip = r { return "sip/\(b.dinePhaseName)" }; return "-" } ?? "-")")
        sig.append("toyWait=\(b.toy.waitUID)"); sig.append("toyChase=\(b.toy.chaseSpot != nil ? 1 : 0)"); sig.append("toyAud=\(b.toy.audUID)/\(b.toy.audStage)")
        sig.append("lineUp=\(lineUp[b.steerID].map { String(format: "%.1f,%.1f d%.2f", $0.x, $0.y, simd_distance($0, b.position)) } ?? "-")")
        sig.append("ears=\(b.ears.dancing ? 1 : 0)"); sig.append("scene=\(s.scene)"); sig.append("destKind=\(destKind)"); sig.append("mood=\(b.idleMood)")
        var discr = wt
        if cls == .rest || cls == .turning { discr = "\(b.activity)/\(b.idleState.kind?.rawValue ?? "-")/\(b.social?.kind.rawValue ?? "-")" }
        let key = "\(reason.rawValue).\(discr)"
        s.ep = Ep(t0: t0, cls: cls, reason: reason, key: key, sig: sig.joined(separator: ";"), dest: dest, destKind: destKind, dist: dist, blocker: blocker, blockerKind: bk, walkType: wt)
        s.wasStill = true
    }

    private func closeEpisode(_ s: Body, _ b: BlobBrain?, at end: Double, how howIn: String?) {
        guard let e = s.ep else { return }
        s.ep = nil; s.wasStill = false; s.candSince = -1
        let dur = max(0, end - e.t0)
        s.lastEnd = end
        var how = howIn ?? ""
        if howIn == nil || howIn == "runEnded" {
            if let g = s.gaveUp { how = "gaveUp:\(g)" }
            else if s.replanned { how = "replanned" }
            else if s.pushed { how = "pushed" }
            else if howIn == "runEnded" { how = "runEnded" }
            else if let b, let d = e.dest {
                let now = destCheap(b)
                if simd_distance(b.position, d) < Self.arriveDist { how = "arrived" }
                else if let n = now { how = simd_distance(n, d) > Self.sameDest ? "newDest" : "walkedOn" }
                else { how = "destDropped" }
            } else { how = "moved" }
        } else if let g = s.gaveUp, howIn!.hasPrefix("reclassed") { how = howIn! + "+gaveUp:\(g)" }
        s.pushed = false; s.replanned = false; s.gaveUp = nil
        // totals
        sec[e.cls, default: 0] += dur
        let statKey = "\(e.cls.rawValue)|\(e.key)|\(e.blockerKind)"
        var st = stats[statKey] ?? Stat()
        st.n += 1; st.total += dur; st.max = Swift.max(st.max, dur)
        st.b[dur < Self.buckets[0] ? 0 : (dur < Self.buckets[1] ? 1 : (dur < Self.buckets[2] ? 2 : 3))] += 1
        if Self.store { st.durs.append(dur) }
        stats[statKey] = st
        // rows
        let wallNow = Date().timeIntervalSince1970
        func row(_ type: String, extra: String = "") -> String {
            let dest = e.dest.map { String(format: "%.2f,%.2f", $0.x, $0.y) } ?? "-"
            return [type, String(format: "%.2f", e.t0), String(format: "%.2f", wallNow), tag, seed, "\(s.id)", "\(s.species)", s.scene, rosterText, e.cls.rawValue, e.key, e.sig, dest, String(format: "%.2f", e.dist), e.blocker, String(format: "%.2f", dur), how, extra].joined(separator: "\t")
        }
        var out: String?
        switch e.cls {
        case .blocked, .waiting, .other: out = row("E")
        case .turning: if dur >= Self.turnRowMin { out = row("T") }
        case .rest: if dur >= Self.restRowMin { out = row("L") }
        }
        if let o = out {
            if Self.store { rows.append(o) }
            if Self.writeFile, dur >= Self.fileRowMin { StallLedgerFile.append(o + "\n") }
        }
        // chains
        if (e.cls == .blocked || e.cls == .waiting || e.cls == .other), let d = e.dest { attach(s, b, e: e, dur: dur, end: end, dest: d) }
    }

    private var rosterText: String { bodies.values.sorted { $0.id < $1.id }.map { "\($0.id):\($0.species)" }.joined(separator: ",") }

    // MARK: chains
    private func attach(_ s: Body, _ b: BlobBrain?, e: Ep, dur: Double, end: Double, dest: SIMD2<Float>) {
        if let c = s.chain, simd_distance(c.dest, dest) <= Self.sameDest { c.eps += 1; c.still += dur; c.lastMatch = Swift.max(c.lastMatch, end) }
        else {
            if let c = s.chain { endChain(s, c, arrived: false, at: c.lastMatch) }
            chainSeq += 1
            let c = Chain(id: chainSeq, body: s.id, species: s.species, scene: s.scene, dest: dest, walkType: e.walkType, t0: e.t0)
            c.eps = 1; c.still = dur; c.lastMatch = end
            s.chain = c
        }
        if let b, let c = s.chain, simd_distance(b.position, c.dest) < Self.arriveDist { endChain(s, c, arrived: true, at: s.clock) }
    }
    private func chainUpkeep(_ s: Body, _ b: BlobBrain) {
        guard let c = s.chain else { return }
        if simd_distance(b.position, c.dest) < Self.arriveDist { endChain(s, c, arrived: true, at: s.clock); return }
        if let d = destCheap(b), simd_distance(d, c.dest) <= Self.sameDest { c.lastMatch = s.clock }
        else if s.clock - c.lastMatch >= Self.chainGrace { endChain(s, c, arrived: false, at: c.lastMatch) }
    }
    private func endChain(_ s: Body, _ c: Chain, arrived: Bool, at end: Double) {
        if s.chain === c { s.chain = nil }
        chainsTotal += 1; if !arrived { chainsNever += 1 }; if c.eps >= 2 { chainsMulti += 1 }
        var t = chainByType[c.walkType] ?? (0, 0); t.n += 1; if !arrived { t.never += 1 }; chainByType[c.walkType] = t
        let wall2wall = Swift.max(0, end - c.t0)
        let r = ["C", String(format: "%.2f", c.t0), String(format: "%.2f", Date().timeIntervalSince1970), tag, seed, "\(c.body)", "\(c.species)", c.scene, rosterText, "chain", c.walkType, "-", String(format: "%.2f,%.2f", c.dest.x, c.dest.y), "-", "-", String(format: "%.2f", c.still), arrived ? "arrived" : "never arrived", "episodes=\(c.eps) wall2wall=\(String(format: "%.2f", wall2wall))"].joined(separator: "\t")
        if Self.store { rows.append(r) }
        if Self.writeFile, c.still >= Self.fileRowMin || !arrived { StallLedgerFile.append(r + "\n") }
    }

    /// The run is over: every open episode and chain is closed ("runEnded").
    func finish() {
        for s in bodies.values.sorted(by: { $0.id < $1.id }) {
            if s.ep != nil { closeEpisode(s, nil, at: s.clock, how: "runEnded") }
            if let c = s.chain { endChain(s, c, arrived: false, at: Swift.max(c.lastMatch, s.clock)) }
        }
    }

    // MARK: report
    private static func pct(_ v: [Double], _ q: Double) -> Double { v.isEmpty ? 0 : v.sorted()[min(v.count - 1, Int(Double(v.count) * q))] }
    var gameSeconds: Double { maxClock }

    /// Machine-readable stat lines (one per class|key|blocker) and the human summary.
    var summaryText: String {
        let hours = Swift.max(maxClock / 3600, 1e-6)
        var l: [String] = []
        l.append("stallledger tag \(tag) seed \(seed) on \(Self.on) bodies \(bodies.count) gameSec \(String(format: "%.1f", maxClock)) gameHours \(String(format: "%.4f", hours))")
        l.append("stallledger thresholds window \(Self.window)s still<\(Self.stillDist)u yaw<\(Self.yawStill)rad debounce \(Self.debounce)s turnRows>=\(Self.turnRowMin)s restRows>=\(Self.restRowMin)s chainGrace \(Self.chainGrace)s sameDest \(Self.sameDest)u arrive<\(Self.arriveDist)u blockerReach \(Self.blockerReach)u")
        l.append("stallledger switches \(MoveCrowd.text) | \(RoomTraffic.switchesText)")
        l.append("stallledger per game hour: blockedSec \(String(format: "%.1f", (sec[.blocked] ?? 0) / hours)) waitingSec \(String(format: "%.1f", (sec[.waiting] ?? 0) / hours)) otherSec \(String(format: "%.1f", (sec[.other] ?? 0) / hours)) turningSec \(String(format: "%.1f", (sec[.turning] ?? 0) / hours)) restSec \(String(format: "%.1f", (sec[.rest] ?? 0) / hours))")
        var cc: [Cls: [Int]] = [:]
        for (k, v) in stats { if let c = Cls(rawValue: String(k.split(separator: "|")[0])) { var a = cc[c] ?? [0, 0, 0, 0]; for i in 0..<4 { a[i] += v.b[i] }; cc[c] = a } }
        for c in [Cls.blocked, .waiting, .other, .turning, .rest] { l.append("stallledger episodes \(c.rawValue) buckets[0.4-1|1-2.5|2.5-5|5+] \(cc[c] ?? [0, 0, 0, 0]) per game hour \((cc[c] ?? [0, 0, 0, 0]).map { String(format: "%.1f", Double($0) / hours) })") }
        l.append("stallledger chains total \(chainsTotal) neverArrived \(chainsNever) multiEpisode \(chainsMulti) byWalkType " + chainByType.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value.n)/\($0.value.never)" }.joined(separator: ","))
        l.append("stallledger events " + evCounts.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value)" }.joined(separator: ","))
        if MoveLog.shared.total.gameSec > 0 { l.append("movelog counts " + zip(MoveLog.names, MoveLog.shared.total.n).map { "\($0)=\($1)" }.joined(separator: " ")) }
        for (k, v) in stats.sorted(by: { $0.value.total > $1.value.total }) {
            let d = v.durs
            l.append("STAT\t\(k)\t\(v.n)\t\(String(format: "%.2f", v.total))\t\(String(format: "%.2f", Self.pct(d, 0.5)))\t\(String(format: "%.2f", Self.pct(d, 0.95)))\t\(String(format: "%.2f", v.max))\t\(v.b.map(String.init).joined(separator: "/"))\t" + d.map { String(format: "%.1f", $0) }.joined(separator: ","))
        }
        return l.joined(separator: "\n")
    }
}

/// The app's file: appended on a background queue (never on the render path), rotated at about 2 MB.
nonisolated enum StallLedgerFile {
    static let queue = DispatchQueue(label: "stallledger.file", qos: .utility)
    static func append(_ text: String) {
        queue.async {
            guard let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first, let d = text.data(using: .utf8) else { return }
            let url = dir.appendingPathComponent("stall_ledger.tsv")
            let fm = FileManager.default
            if let size = (try? fm.attributesOfItem(atPath: url.path))?[.size] as? Int, size > 2_000_000 {
                let old = dir.appendingPathComponent("stall_ledger.1.tsv")
                try? fm.removeItem(at: old); try? fm.moveItem(at: url, to: old)
            }
            if !fm.fileExists(atPath: url.path) { try? (StallLedger.header + "\n").data(using: .utf8)?.write(to: url) }
            if let h = try? FileHandle(forWritingTo: url) { h.seekToEndOfFile(); h.write(d); try? h.close() }
        }
    }
}
