//
//  GameCare+CardKeepOut.swift
//  While a tutorial / tip card is drawn over the HOME room, no Jelmiko stands where his on-screen body would be under it (owner 12-11: "during the tutorial card right there make
//  the Jelmiko not go under it somehow"). The card stays where it is; they keep roaming in the part of the room that stays visible.
//  Same pattern as the close-up's wedge (GameCare+FocusKeepOut.swift): one more step in the floor resolver (`applyCardKeepOut`) and a walk-out request for one who stands inside
//  (`evictFromCard`). The keep-out is a coarse floor grid: a cell is blocked when a body standing there (feet to head top, ears / antenna allowance, width) projects into the card's
//  frame grown by 8 pt. It is OFF with no card, outside the home room, in a close-up or any trip, during a meal (feeding is locked), and when too little floor would be left.
//

import Foundation
import simd
import CoreGraphics
import UIKit

enum CardKeepOutTuning {
    /// The card's frame is grown by this much (points) before the body box is tested against it.
    static let grow: CGFloat = 8
    /// A body: half width (x and z) and height with the ears / antenna / hat allowance, world units.
    static let halfWidth: Float = 0.65, height: Float = 1.6
    /// Grid cell, world units.
    static let cell: Float = 0.1
    /// The ring is NOT a number here: its radius is the tour's own (`TutorialTargets.jelmikoSpot(size:).holeRadius` + `SidewaysTour.ringReach`, Tutorial/TutorialOverlay.swift:126), and the clear distance is `SidewaysTour.gap` (12, TutorialOverlay.swift:125).
    /// The ring's clear distance to the card, widest first (the tour's own 12 pt, then smaller), and the share of the visible floor that must stay free outside the zone.
    static let marginLadder: [CGFloat] = [SidewaysTour.gap, 8, 4, 0]
    /// The floor share each margin must leave (8 pt is accepted at 55 %).
    static func minFloorShare(forMargin m: CGFloat) -> Float { m == 8 ? 0.55 : 0.6 }
    /// Seconds between walk-out requests for a Jelmiko standing under the card.
    static let evictEvery: Float = 1.2
    /// The card's resting frame: the frame that has stayed the same for this long (wall seconds). While it moves (a swell, a step change) the last settled one is used.
    static let settle: Double = 0.3
    /// The rules' floor patches (cells of 0.1 m): the ringed Jelmiko needs 1.0 x 0.8 m free of the ring rule, else the body rule; the body rule needs room for one body to stand (0.8 x 0.8 m).
    static let ringPatch = (w: 10, d: 8), bodyPatch = (w: 8, d: 8)
    /// Rebuild at most this often (wall seconds) when only the camera moved (the room swipe).
    static let rebuildGap: Double = 0.25
    /// The pen (owner 12-12): with no free patch on a "jelmiko" step the Jelmiko the ring follows idles in ONE spot of this radius (world units); needs a band under the card at least this high (points).
    static let penRadius: Float = 0.22, penMinBand: CGFloat = 120
    /// The rectangle (window points) a Jelmiko and his ring must sit in to be seen whole: below the card + 8 pt, right of the left rail, left of the heart button, above the bottom edge.
    static func visibleRect(size: CGSize, card: CGRect) -> CGRect {
        let l: CGFloat = 122, r: CGFloat = 130, top = card.maxY + 8, bot = size.height - 6
        return CGRect(x: l, y: top, width: max(size.width - l - r, 1), height: max(bot - top, 1))
    }
    /// Rebuild at least this often (wall seconds) while a card is up: the roaming floor may change under an unchanged card (a turn, decor).
    static let refresh: Double = 1.0
}

/// What the stage tells the sim: the camera in use and the stage's size (window points), once per frame. Nothing here when the stage is not the home game view.
enum CardKeepOutFeed {
    nonisolated(unsafe) static var viewProj = matrix_identity_float4x4
    nonisolated(unsafe) static var size = CGSize.zero
    nonisolated(unsafe) static weak var stage: MelonController?
    nonisolated(unsafe) static var valid = false
}

/// The pure geometry: a floor grid of blocked cells for one camera, window size and card frame.
struct CardKeepOutField {
    let lo: SIMD2<Float>
    let nx: Int, nz: Int
    var blocked: [Bool]          // the card covers a body standing here
    var floor: [Bool]            // the roaming floor (a cell off it is neither blocked nor a place to go)
    var ringBlocked: [Bool]      // the same for a Jelmiko the spotlight ring follows: the ring (plus its clearance) would touch the card
    let ring: (radius: CGFloat, diameter: CGFloat)?
    private(set) var ringOK = false, bodyOK = true
    private(set) var freeBody = 0, freeRing = 0          // free cells (x 0.01 = m2)
    private(set) var visFloor = 0, visBody8 = 0, visBody12 = 0, visRing = 0          // cells (x 0.01 m2) of the floor that is on screen: all, outside the card + body + 8, outside the card + body + 12, outside the card + ring + 12
    let viewProj: simd_float4x4
    let size: CGSize
    let card: CGRect             // already grown
    let halfWidth: Float, height: Float

    init(viewProj: simd_float4x4, size: CGSize, card: CGRect, bounds: (min: SIMD2<Float>, max: SIMD2<Float>), onFloor: (SIMD2<Float>) -> Bool, ring: (radius: CGFloat, diameter: CGFloat)? = nil,
         halfWidth: Float = CardKeepOutTuning.halfWidth, height: Float = CardKeepOutTuning.height, cell: Float = CardKeepOutTuning.cell) {
        self.ring = ring; self.viewProj = viewProj; self.size = size; self.halfWidth = halfWidth; self.height = height
        self.card = card.insetBy(dx: -CardKeepOutTuning.grow, dy: -CardKeepOutTuning.grow)
        lo = bounds.min
        nx = max(Int(((bounds.max.x - bounds.min.x) / cell).rounded(.up)), 1)
        nz = max(Int(((bounds.max.y - bounds.min.y) / cell).rounded(.up)), 1)
        ringBlocked = Array(repeating: false, count: nx * nz); blocked = Array(repeating: false, count: nx * nz); floor = Array(repeating: false, count: nx * nz)
        for j in 0..<nz { for i in 0..<nx {
            let p = SIMD2(lo.x + (Float(i) + 0.5) * cell, lo.y + (Float(j) + 0.5) * cell)
            floor[j * nx + i] = onFloor(p)
            if floor[j * nx + i], let r = bodyRect(at: p), r.intersects(self.card) { blocked[j * nx + i] = true }
            if floor[j * nx + i], let g = ringGap(at: p), g < 0 { ringBlocked[j * nx + i] = true }
            if floor[j * nx + i], let r = bodyRect(at: p), let c = Self.project(viewProj, size, SIMD3(p.x, 0, p.y)), c.x >= 0, c.x <= size.width, c.y >= 0, c.y <= size.height {          // (the share of the floor you can SEE that stays free)
                visFloor += 1
                if !r.intersects(self.card) { visBody8 += 1 }
                if !r.intersects(card.insetBy(dx: -12, dy: -12)) { visBody12 += 1 }
                if ring != nil, !ringBlocked[j * nx + i] { visRing += 1 }
            }
        } }
        let fb = (0..<(nx * nz)).map { floor[$0] && !blocked[$0] }
        freeBody = fb.filter { $0 }.count
        bodyOK = Self.hasPatch(free: fb, nx: nx, nz: nz, patch: CardKeepOutTuning.bodyPatch)
        if ring != nil {
            let fr = (0..<(nx * nz)).map { floor[$0] && !ringBlocked[$0] }
            freeRing = fr.filter { $0 }.count
            ringOK = Self.hasPatch(free: fr, nx: nx, nz: nz, patch: CardKeepOutTuning.ringPatch)
        }
    }

    /// The Jelmiko's on-screen height (points) standing at `p`.
    func bodyPoints(at p: SIMD2<Float>) -> CGFloat {
        guard let a = Self.project(viewProj, size, SIMD3(p.x, 0, p.y)), let b = Self.project(viewProj, size, SIMD3(p.x, BlobShape.H, p.y)) else { return 60 }
        return abs(a.y - b.y)
    }
    /// Slack (points, negative = outside) of the WHOLE Jelmiko (real body height) and his ring inside `rect` when he stands at `p`.
    func fitSlack(at p: SIMD2<Float>, rect: CGRect, ringR: CGFloat) -> CGFloat? {
        var lo = CGPoint(x: CGFloat.infinity, y: CGFloat.infinity), hi = CGPoint(x: -CGFloat.infinity, y: -CGFloat.infinity)
        for dx in [Float(-0.5), 0.5] { for dz in [Float(-0.5), 0.5] { for y in [Float(0), BlobShape.H + 0.1] {
            guard let c = Self.project(viewProj, size, SIMD3(p.x + dx, y, p.y + dz)) else { return nil }
            lo.x = min(lo.x, c.x); lo.y = min(lo.y, c.y); hi.x = max(hi.x, c.x); hi.y = max(hi.y, c.y)
        } } }
        guard let m = Self.project(viewProj, size, SIMD3(p.x, BlobShape.H * 0.5, p.y)) else { return nil }
        let ringR = min(ringR, (bodyPoints(at: p) + 24) / 2)          // (the smallest ring the pen draws: his height + 24 pt, never more than the tour's own)
        let bodyS = min(lo.x - rect.minX, lo.y - rect.minY, rect.maxX - hi.x, rect.maxY - hi.y)
        let ringS = min(m.x - ringR - rect.minX, m.y - ringR - rect.minY, rect.maxX - m.x - ringR, rect.maxY - m.y - ringR)
        return min(bodyS, ringS)
    }
    /// The best idle spot for the ringed Jelmiko: the floor point (with the pen's radius all round) where his whole body and ring sit most centred in `rect`. nil when no floor is on screen.
    func penSpot(rect: CGRect, ringR: CGFloat, radius: Float) -> (p: SIMD2<Float>, slack: CGFloat)? {
        var best: (SIMD2<Float>, CGFloat)?
        for j in 0..<nz { for i in 0..<nx where floor[j * nx + i] {
            let p = SIMD2(lo.x + (Float(i) + 0.5) * CardKeepOutTuning.cell, lo.y + (Float(j) + 0.5) * CardKeepOutTuning.cell)
            var worst = CGFloat.infinity, ok = true
            for o in [SIMD2<Float>(0, 0), SIMD2(radius, 0), SIMD2(-radius, 0), SIMD2(0, radius), SIMD2(0, -radius)] {
                guard let sl = fitSlack(at: p + o, rect: rect, ringR: ringR) else { ok = false; break }
                worst = min(worst, sl)
            }
            if ok, best == nil || worst > best!.1 { best = (p, worst) }
        } }
        return best.map { ($0.0, $0.1) }
    }
    /// Pen mode: only the disc round `c` is free for the ringed Jelmiko (the walk-out and the floor step then bring him there and hold him).
    mutating func pen(centre c: SIMD2<Float>, radius: Float) {
        for j in 0..<nz { for i in 0..<nx {
            let p = SIMD2(lo.x + (Float(i) + 0.5) * CardKeepOutTuning.cell, lo.y + (Float(j) + 0.5) * CardKeepOutTuning.cell)
            ringBlocked[j * nx + i] = simd_distance(p, c) > radius
        } }
        ringOK = true
    }

    static func project(_ vp: simd_float4x4, _ size: CGSize, _ w: SIMD3<Float>) -> CGPoint? {
        let c = vp * SIMD4<Float>(w.x, w.y, w.z, 1)
        guard c.w > 1e-4 else { return nil }
        return CGPoint(x: CGFloat(c.x / c.w * 0.5 + 0.5) * size.width, y: CGFloat(0.5 - c.y / c.w * 0.5) * size.height)
    }
    /// The screen box (points) of a body standing at floor point `p`: the 8 corners of its box, projected. nil when any corner is behind the camera.
    func bodyRect(at p: SIMD2<Float>) -> CGRect? {
        var lo = CGPoint(x: CGFloat.infinity, y: CGFloat.infinity), hi = CGPoint(x: -CGFloat.infinity, y: -CGFloat.infinity)
        for dx in [-halfWidth, halfWidth] { for dz in [-halfWidth, halfWidth] { for y in [Float(0), height] {
            let c = viewProj * SIMD4<Float>(p.x + dx, y, p.y + dz, 1)
            guard c.w > 1e-4 else { return nil }
            let x = CGFloat(c.x / c.w * 0.5 + 0.5) * size.width, yy = CGFloat(0.5 - c.y / c.w * 0.5) * size.height
            lo.x = min(lo.x, x); lo.y = min(lo.y, yy); hi.x = max(hi.x, x); hi.y = max(hi.y, yy)
        } } }
        return CGRect(x: lo.x, y: lo.y, width: hi.x - lo.x, height: hi.y - lo.y)
    }

    /// Where the ring round a Jelmiko standing at `p` is drawn (window points): the body's middle projected, kept on screen like the tutorial does.
    static func ringCentre(viewProj: simd_float4x4, size: CGSize, diameter d: CGFloat, at p: SIMD2<Float>) -> CGPoint? {
        let c = viewProj * SIMD4<Float>(p.x, BlobShape.H * 0.5, p.y, 1)
        guard c.w > 1e-4 else { return nil }
        let x = CGFloat(c.x / c.w * 0.5 + 0.5) * size.width, y = CGFloat(0.5 - c.y / c.w * 0.5) * size.height
        return CGPoint(x: min(max(x, 8 + d / 2), max(size.width - d / 2 - 8, 8 + d / 2)), y: min(max(y, 8 + d / 2), max(size.height - d / 2 - 8, 8 + d / 2)))
    }
    /// The gap (points) between the ring circle of `radius` (clearance included) and the card: negative = they touch / overlap.
    static func ringGap(viewProj: simd_float4x4, size: CGSize, card: CGRect, diameter: CGFloat, radius: CGFloat, at p: SIMD2<Float>) -> CGFloat? {
        guard let c = ringCentre(viewProj: viewProj, size: size, diameter: diameter, at: p) else { return nil }
        let dx = max(card.minX - c.x, 0, c.x - card.maxX), dy = max(card.minY - c.y, 0, c.y - card.maxY)
        return hypot(dx, dy) - radius
    }
    func ringGap(at p: SIMD2<Float>) -> CGFloat? {
        guard let ring else { return nil }
        return Self.ringGap(viewProj: viewProj, size: size, card: card.insetBy(dx: CardKeepOutTuning.grow, dy: CardKeepOutTuning.grow), diameter: ring.diameter, radius: ring.radius, at: p)
    }

    private func index(_ p: SIMD2<Float>, cell: Float = CardKeepOutTuning.cell) -> (Int, Int)? {
        let i = Int(floorf((p.x - lo.x) / cell)), j = Int(floorf((p.y - lo.y) / cell))
        return i >= 0 && i < nx && j >= 0 && j < nz ? (i, j) : nil
    }

    /// True when a body standing at `p` would be (partly) under the card.
    func contains(_ p: SIMD2<Float>, ring useRing: Bool = false) -> Bool {
        guard let (i, j) = index(p), floor[j * nx + i] else { return direct(p, ring: useRing) }          // (off the grid or off the modelled floor: the live position is tested by geometry, never assumed free)
        if useRing, ring != nil, ringOK { return ringBlocked[j * nx + i] }          // (the ring rule when it leaves room, else the body box)
        return bodyOK && blocked[j * nx + i]          // (and no patch to stand in at all: off)
    }
    /// The same test without the grid: the body box (or the ring) against the card, for a point the floor model does not cover.
    private func direct(_ p: SIMD2<Float>, ring useRing: Bool) -> Bool {
        if useRing, ring != nil, ringOK { return (ringGap(at: p) ?? 1) < 0 }
        guard bodyOK, let r = bodyRect(at: p) else { return false }
        return r.intersects(card)
    }
    /// Diagnostic code for the log: 0 off the grid, 1 off the floor model, 2 floor and free, 3 floor and blocked (body), 4 floor and ring-blocked.
    func cellCode(_ p: SIMD2<Float>) -> Int {
        guard let (i, j) = index(p) else { return 0 }
        guard floor[j * nx + i] else { return 1 }
        return ringBlocked[j * nx + i] ? 4 : (blocked[j * nx + i] ? 3 : 2)
    }

    private func isClear(_ i: Int, _ j: Int, _ r0: Bool = false) -> Bool {
        guard i >= 0, i < nx, j >= 0, j < nz else { return false }
        let r = r0 && ring != nil && ringOK
        return floor[j * nx + i] && !(r ? ringBlocked[j * nx + i] : blocked[j * nx + i])
    }
    /// A free floor cell whose four neighbours are free too (a body-sized margin so he does not step out onto the edge).
    private func isClearish(_ i: Int, _ j: Int, _ r: Bool) -> Bool { isClear(i, j, r) && isClear(i - 1, j, r) && isClear(i + 1, j, r) && isClear(i, j - 1, r) && isClear(i, j + 1, r) }

    /// The nearest floor point outside (cell centre), or nil when none exists. Searches outward in rings.
    func exit(_ p: SIMD2<Float>, ring rg: Bool = false) -> SIMD2<Float>? {
        let cell = CardKeepOutTuning.cell
        let ci = Int(floorf((p.x - lo.x) / cell)), cj = Int(floorf((p.y - lo.y) / cell))
        for margin in [true, false] {
            var best: (Float, SIMD2<Float>)?
            let maxR = max(nx, nz)
            for r in 0...maxR {
                if let b = best, Float(r - 1) * cell > b.0 { break }
                for j in (cj - r)...(cj + r) { for i in (ci - r)...(ci + r) where max(abs(i - ci), abs(j - cj)) == r {
                    guard margin ? isClearish(i, j, rg) : isClear(i, j, rg) else { continue }
                    let c = SIMD2(lo.x + (Float(i) + 0.5) * cell, lo.y + (Float(j) + 0.5) * cell)
                    let d = simd_distance(c, p)
                    if best == nil || d < best!.0 { best = (d, c) }
                } }
            }
            if let b = best { return b.1 }
        }
        return nil
    }

    /// True when `free` holds a rectangle of patchW x patchD cells (or patchD x patchW) that is entirely free.
    static func hasPatch(free: [Bool], nx: Int, nz: Int, patch: (w: Int, d: Int)) -> Bool {
        var sum = [Int](repeating: 0, count: (nx + 1) * (nz + 1))
        for j in 0..<nz { for i in 0..<nx { sum[(j + 1) * (nx + 1) + i + 1] = (free[j * nx + i] ? 1 : 0) + sum[j * (nx + 1) + i + 1] + sum[(j + 1) * (nx + 1) + i] - sum[j * (nx + 1) + i] } }
        func full(_ w: Int, _ d: Int) -> Bool {
            guard w <= nx, d <= nz else { return false }
            for j in 0...(nz - d) { for i in 0...(nx - w) where sum[(j + d) * (nx + 1) + i + w] - sum[j * (nx + 1) + i + w] - sum[(j + d) * (nx + 1) + i] + sum[j * (nx + 1) + i] == w * d { return true } }
            return false
        }
        return full(patch.w, patch.d) || full(patch.d, patch.w)
    }

    /// False only when there is no free patch at all (neither rule can hold): the keep-out is off.
    var hasEnoughFloor: Bool { bodyOK || ringOK }
}

/// Everything GameCare keeps for the card keep-out (one object, so GameCare.swift gets a single stored line).
final class CardKeepOutState {
    // Not isolated: Swift 6.2's implicit isolated deinit (swift_task_deinitOnExecutor) aborts on the iOS 26.2 runtime when GameCare releases this object (same as GameCare.swift's `nonisolated deinit {}`; see MelonModel).
    nonisolated deinit {}
    var field: CardKeepOutField?
    var key: (vp: simd_float4x4, size: CGSize, card: CGRect, ring: CGFloat)?
    var builtAt: Double = 0
    var evictT: [Int: Float] = [:]
    var valveOff = false
    var valveNote = ""
    var lastRaw: CGRect = .zero, lastRawAt: Double = 0, settled: CGRect = .zero
    var firstClear: [Int: Float] = [:], ovlAfter: [Int: Float] = [:], ovlSettled: [Int: Float] = [:], ringSecs: Float = 0
    // dev-args measurement only (JELBIES_DEV_ARGS / simulator / DEBUG): per Jelmiko roaming numbers while a card is up
    var simT: Float = 0, nextLog: Float = 1
    var walked: [Int: Float] = [:], walks: [Int: Int] = [:], still: [Int: Float] = [:], longestStill: [Int: Float] = [:], last: [Int: SIMD2<Float>] = [:], overlapSecs: [Int: Float] = [:]
    var minGap: [Int: CGFloat] = [:]
    var wasOn = false
    var penOn: Bool { UserDefaults.standard.object(forKey: "CardKOPen") == nil || UserDefaults.standard.integer(forKey: "CardKOPen") != 0 }
    var fitSecs: Float = 0, fitArrive: Float = -1
    var ringUnder12 = 0
    var avoidRect: CGRect = .zero
    var ringMargin: CGFloat = 12
    var focusLogAt: Double = 0
    var gateT: Float = 0, gateNext: Float = 0
    var minRing: CGFloat = .infinity
    var insetNow: Float = 0
    var posT: Float = 0, posNext: Float = 1
    static let posLog: Bool = DevArgs.enabled && UserDefaults.standard.integer(forKey: "CardKOPos") == 1
    static let enabledArg: Bool = !DevArgs.enabled || UserDefaults.standard.object(forKey: "CardKeepOut") == nil || UserDefaults.standard.integer(forKey: "CardKeepOut") != 0
}

extension GameCare {
    /// The first-day tour steps the keep-out serves: exactly `Tutorial.homeSteps` (arrive, intro, cuddle.*, care.*, out.*, bag.show, finale). NOT the first-hungry reminder (hungry.*), NOT a tip card.
    static let tourStepIDs: Set<String> = Set(Tutorial.homeSteps.map(\.id))
    /// The pure rule behind `cardFrameNow()`: a card counts only when it is a first-day tour step (not the hint-style reminder) with a real frame.
    static func tourCardCounts(stepID: String?, isHint: Bool, frame: CGRect) -> Bool {
        guard let id = stepID, !isHint, tourStepIDs.contains(id) else { return false }
        return frame.width > 1 && frame.height > 1
    }
    /// The first-day tour card now drawn over the room (window points); nil when none is up (no tour, the hungry reminder, a tip card, between steps).
    /// iPad: the Bag side panel's frame while it is open (window points; .zero = none). It is kept clear like a tour card, so a Jelmiko is not cut by its edge.
    nonisolated(unsafe) static var bagPanel: CGRect = .zero
    func cardFrameNow() -> CGRect? {
        if Self.bagPanel.width > 1, Self.bagPanel.height > 1 { return Self.bagPanel }
        let t = Tutorial.shared, st = Self.tourProbe()
        return Self.tourCardCounts(stepID: st.id, isHint: st.hint, frame: t.cardFrame) ? t.cardFrame : nil
    }
    /// What the tour is showing (the step id, its target, whether it is the hint-style reminder). A seam so the unit tests can name a step without running the tour.
    nonisolated(unsafe) static var tourProbe: @MainActor () -> (id: String?, target: String?, hint: Bool) = { (Tutorial.shared.shownStep?.id, Tutorial.shared.shownStep?.target, Tutorial.shared.isHint) }
    /// The ring the tour draws round the Jelmiko, from the tour's own numbers: the radius as drawn at its biggest (hole radius + pulse and half the stroke) and the circle's diameter.
    static func tourRing(size: CGSize) -> (drawn: CGFloat, diameter: CGFloat)? {
        guard let r = (origJelmiko ?? TutorialTargets.shared.jelmiko)?(size) else { return nil }
        let spot = CoachSpot(rect: r, shape: .capsule)
        return (spot.holeRadius + SidewaysTour.ringReach, spot.rect.width)
    }
    /// The ring as drawn right now (smaller inside a pen).
    static func tourRingDrawn(size: CGSize) -> (drawn: CGFloat, diameter: CGFloat)? {
        guard let spot = TutorialTargets.shared.jelmikoSpot(size: size) else { return nil }
        return (spot.holeRadius + SidewaysTour.ringReach, spot.rect.width)
    }
    /// The pen's ring (owner 12-12): while a pen holds the Jelmiko the ring is drawn smaller so it fits between the card (+ 8 pt) and the bottom (- 6 pt) and clear of the rail (+ 12 pt) and the heart,
    /// never under his on-screen height + 24 pt (then the card covers the ring's top). Eased ~0.4 s. Outside a pen `ringAdjusted` returns the tour's own circle untouched.
    nonisolated(unsafe) static var origJelmiko: ((CGSize) -> CGRect?)?
    nonisolated(unsafe) static var penRing: (rect: CGRect, bodyPt: CGFloat)?
    nonisolated(unsafe) static var penRho: CGFloat?, penRhoAt: Double = 0
    static func installRingWrap() {
        guard origJelmiko == nil, let o = TutorialTargets.shared.jelmiko else { return }
        origJelmiko = o
        TutorialTargets.shared.jelmiko = { size in Self.ringAdjusted(o(size), size: size) }
    }
    static func ringAdjusted(_ r: CGRect?, size: CGSize, now: Double = CACurrentMediaTime()) -> CGRect? {
        guard let r else { return nil }
        guard let pen = penRing else { penRho = nil; return r }
        let spot = CoachSpot(rect: r, shape: .capsule)
        let extra = spot.holeRadius + SidewaysTour.ringReach - r.width / 2          // (hole clearance, pulse and stroke beyond the circle)
        let c = CGPoint(x: r.midX, y: r.midY), v = pen.rect
        let D = r.width / 2 + extra
        let fit = min(c.x - v.minX, v.maxX - c.x, c.y - v.minY, v.maxY - c.y)
        let target = max((pen.bodyPt + 24) / 2, min(D, fit))
        let from = penRho ?? D
        let k = penRho == nil ? 0 : CGFloat(1 - exp(-max(now - penRhoAt, 0) / 0.13))
        let rho = from + (target - from) * k
        penRho = rho; penRhoAt = now
        let d = max(2 * (rho - extra), 10)
        return CGRect(x: c.x - d / 2, y: c.y - d / 2, width: d, height: d)
    }

    /// Whether the situation allows the keep-out at all (the card is checked first by the callers): the home room on screen, no meal, nothing else owning the stage.
    private var cardKeepOutScene: Bool {
        guard !isPreview, roomID == .home, !tripActive, !raceBusy, !bath.active, !focus.isActive, !roomSwitch.active, !arranging, !play.active, !show.active, !show.onStage else { return false }
        guard !TutorialSignals.shared.townOpen, !outing.waking, outing.lifted.isEmpty, !park.inScene else { return false }
        guard !trayOut, !dining.isPresent, !groupActive, !(0..<jellies.count).contains(where: { brainFor($0)?.reserved == true }) else { return false }          // (a meal: feeding is locked, the keep-out is simply off)
        return true
    }

    /// The card's resting frame: the one that has stayed put for `settle` seconds; while it moves, the last settled one (the first frame counts until one has settled).
    func settledCard(_ raw: CGRect) -> CGRect {
        let st = cardKO, now = CACurrentMediaTime()
        func same(_ a: CGRect, _ b: CGRect) -> Bool { abs(a.minX - b.minX) < 0.5 && abs(a.minY - b.minY) < 0.5 && abs(a.maxX - b.maxX) < 0.5 && abs(a.maxY - b.maxY) < 0.5 }
        if st.settled == .zero { st.settled = raw; st.lastRaw = raw; st.lastRawAt = now }
        else if same(raw, st.lastRaw) { if now - st.lastRawAt >= CardKeepOutTuning.settle { st.settled = raw } }
        else { st.lastRaw = raw; st.lastRawAt = now }
        return st.settled
    }

    /// The field that applies now, or nil (no card / wrong scene / a meal / the valve). Cached on (card, window, camera).
    func cardKeepOutField() -> CardKeepOutField? {
        Self.installRingWrap()
        guard let raw = cardFrameNow() else { Self.penRing = nil; cardKO.field = nil; cardKO.key = nil; cardKO.settled = .zero; cardKO.lastRaw = .zero; return nil }
        guard CardKeepOutState.enabledArg, CardKeepOutFeed.valid, cardKeepOutScene else { Self.penRing = nil; return nil }
        let st = cardKO
        let t0 = CACurrentMediaTime()
        let card = settledCard(raw)
        let vp = CardKeepOutFeed.viewProj, size = CardKeepOutFeed.size
        // the spotlight ring follows Jelmiko 0 on the tour's "jelmiko" steps: then his ring (drawn circle + 12 pt), not his body, must clear the card
        var ringSpec: (radius: CGFloat, diameter: CGFloat)?
        let tourRing = Self.tourProbe().target == "jelmiko" ? Self.tourRing(size: size) : nil
        if let r = tourRing { ringSpec = (r.drawn + SidewaysTour.gap, r.diameter) }
        let rr = ringSpec?.radius ?? 0
        let now = CACurrentMediaTime()
        // (the floor can change under an unchanged card: a turn of the phone, a rebuilt roaming floor, moved decor: so the grid is rebuilt at least every second)
        if let k = st.key, let f = st.field, simd_equal(k.vp, vp), k.size == size, k.card == card, k.ring == rr, now - st.builtAt < CardKeepOutTuning.refresh { return st.valveOff ? nil : f }
        if let k = st.key, let f = st.field, k.size == size, k.card == card, k.ring == rr, now - st.builtAt < CardKeepOutTuning.rebuildGap { return st.valveOff ? nil : f }          // (only the swipe moved the camera: a few rebuilds a second are enough)
        let b = GameCamera.roamRectWide
        let onFloor: (SIMD2<Float>) -> Bool = { p in
            let q = GameCamera.constrain(SIMD3(p.x, 0, p.y), radius: 0.55, lowPropScale: RoomLayout.lowPropRadiusScale)
            return abs(q.x - p.x) < 0.04 && abs(q.z - p.y) < 0.04
        }
        var f = CardKeepOutField(viewProj: vp, size: size, card: card, bounds: b, onFloor: onFloor, ring: ringSpec)
        // tie-break: the body is never under the card; if the full 12 pt margin round the ring would leave under `minFloorShare` of the visible floor, the ring's margin shrinks (8, 4, 0 pt) before the Jelmiko's room does
        var margin = SidewaysTour.gap
        if let r = tourRing {
            for m in CardKeepOutTuning.marginLadder {
                margin = m; ringSpec = (r.drawn + m, r.diameter)
                f = CardKeepOutField(viewProj: vp, size: size, card: card, bounds: b, onFloor: onFloor, ring: ringSpec)
                if f.ringOK, Float(f.visRing) >= CardKeepOutTuning.minFloorShare(forMargin: m) * Float(max(f.visFloor, 1)) { break }
            }
        }
        st.ringMargin = margin
        st.field = f; st.key = (vp, size, card, rr); st.builtAt = now          // (rr = the full-margin radius: the cache key; the margin itself is a function of card + camera)
        let buildMs = (CACurrentMediaTime() - now) * 1000
        var off = !f.hasEnoughFloor
        Self.penRing = nil
        if off, let r = tourRing, st.penOn, size.height - card.maxY - 8 >= CardKeepOutTuning.penMinBand,
           let sp = f.penSpot(rect: CardKeepOutTuning.visibleRect(size: size, card: card), ringR: r.drawn, radius: CardKeepOutTuning.penRadius) {
            f.pen(centre: sp.p, radius: CardKeepOutTuning.penRadius); st.field = f; off = false
            Self.penRing = (CardKeepOutTuning.visibleRect(size: size, card: card), f.bodyPoints(at: sp.p))
            if DevArgs.enabled { NSLog("[cardko] PEN spot=(%.2f,%.2f) slack=%.0f band=%.0f", sp.p.x, sp.p.y, Double(sp.slack), Double(size.height - card.maxY - 8)) }
        }
        if DevArgs.enabled { NSLog("[cardko] RULE %@ card %@ window %@ aspect %.3f freeBody %.2f m2 freeRing %.2f m2 ringRule %d bodyRule %d build %.1f ms visFloor %.2f m2 free%%: body8 %.0f body12 %.0f ring %.0f ringMargin %.0f", off ? "OFF (no free patch)" : (ringSpec != nil && !f.ringOK ? "body (ring cannot hold)" : (ringSpec != nil ? "ring" : "body")), NSCoder.string(for: card), NSCoder.string(for: size), GameCamera.aspect, Double(f.freeBody) * 0.01, Double(f.freeRing) * 0.01, f.ringOK ? 1 : 0, f.bodyOK ? 1 : 0, buildMs, Double(f.visFloor) * 0.01, 100 * Double(f.visBody8) / Double(max(f.visFloor, 1)), 100 * Double(f.visBody12) / Double(max(f.visFloor, 1)), 100 * Double(f.visRing) / Double(max(f.visFloor, 1)), Double(margin)) }
        st.valveOff = off
        return off ? nil : f
    }

    /// The floor rules' extra step (after the wedge): a point under the card is pushed to the nearest floor point outside, unless the Jelmiko himself stands under it (he can walk out without a jump).
    func applyCardKeepOut(_ q: SIMD3<Float>, id: Int, brain: BlobBrain?) -> SIMD3<Float> {
        guard let f = cardKeepOutField() else { return q }
        let rg = id == 0 && f.ring != nil
        if let b = brain, f.contains(b.position, ring: rg) { return q }
        let p2 = SIMD2(q.x, q.z)
        guard f.contains(p2, ring: rg), let e = f.exit(p2, ring: rg) else { return q }
        return SIMD3(e.x, q.y, e.y)
    }

    /// A Jelmiko standing under the card walks out of it (awake, nothing asked of him, not in a pair, not held).
    func evictFromCard(id: Int, brain: BlobBrain, dt: Float) {
        let rg = id == 0
        guard let f = cardKeepOutField(), f.contains(brain.position, ring: rg && f.ring != nil), !brain.isSleeping, brain.pending == nil, !brain.commanded, brain.job == nil, !brain.held, brain.social == nil else {
            cardKO.evictT[id] = nil; return
        }
        cardKO.evictT[id, default: 0] -= dt
        if cardKO.evictT[id]! <= 0 {
            cardKO.evictT[id] = CardKeepOutTuning.evictEvery
            if let e = f.exit(brain.position, ring: rg && f.ring != nil) {
                let go = brain.fixed(e)
                if !f.contains(go, ring: rg && f.ring != nil) { brain.requestNow(.goTo(go)) }
            }
        }
    }

    /// Once per fixed step for each Jelmiko (Jelmiko 0 from `tick`, the others from `tickOthers`): the walk-out, plus the dev-args roaming numbers. One cheap check when no card is up.
    func tickCardKeepOut(id: Int, brain: BlobBrain, dt: Float) {
        guard cardFrameNow() != nil else {
            if cardKO.wasOn { cardKO.wasOn = false }
            return
        }
        evictFromCard(id: id, brain: brain, dt: dt)
        if DevArgs.enabled { cardKODevTrack(id: id, brain: brain, dt: dt) }
    }

    // MARK: dev-args measurement (never in a store build)

    private func cardKODevTrack(id: Int, brain: BlobBrain, dt: Float) {
        let st = cardKO, p = brain.position
        if id == 0 { st.simT += dt }
        if let l = st.last[id] {
            let d = simd_distance(l, p)
            st.walked[id, default: 0] += d
            if d > 0.2 * dt {          // moving (> 0.2 m/s)
                if st.still[id, default: 0] > 1.0 { st.walks[id, default: 0] += 1 }
                st.still[id] = 0
            } else {
                st.still[id, default: 0] += dt
                st.longestStill[id] = max(st.longestStill[id] ?? 0, st.still[id]!)
            }
        } else { st.walks[id] = 0; st.still[id] = 0 }
        st.last[id] = p
    }

    /// Once per fixed step from `tickOthers`: the once-a-second log line (sim seconds) with the real projected body boxes.
    func cardKeepOutLog(_ actors: [JellyActor], dt: Float) {
        guard DevArgs.enabled else { return }
        guard let card = cardFrameNow() else {
            if let ts = Tutorial.shared.shownStep {          // (a card is up but the keep-out does not serve it: the hungry reminder; one line per sim second, `on=0` by the scope rule)
                let st = cardKO; st.gateT += dt
                if st.gateT >= st.gateNext { st.gateNext = st.gateT.rounded(.down) + 1; NSLog("[cardko] gate off step=%@ hint=%d trayOut=%d dining=%d card=%@ on=0", ts.id, Tutorial.shared.isHint ? 1 : 0, trayOut ? 1 : 0, dining.isPresent ? 1 : 0, NSCoder.string(for: Tutorial.shared.cardFrame)) }
            }
            // (`-CardKOPos 1`: the no-card comparison, a position line per sim second, same format with the flag on or off)
            if CardKeepOutState.posLog { let st = cardKO; st.posT += dt; if st.posT >= st.posNext { st.posNext = st.posT.rounded(.down) + 1; NSLog("[cardko] pos t=%.0f %@", st.posT, actors.compactMap { a in a.brain.map { String(format: "j%d(%.3f,%.3f)", a.id, $0.position.x, $0.position.y) } }.joined(separator: " ")) } }
            return
        }
        let st = cardKO
        guard st.simT >= st.nextLog else { return }
        st.nextLog = st.simT.rounded(.down) + 1
        let f = cardKeepOutField()
        let size = CardKeepOutFeed.size
        var parts: [String] = []
        for a in actors where !parkHides(a.id) {
            guard let b = a.brain, !b.isSleeping, let real = CardKeepOutFeed.stage?.a11yScreenRect(of: a.id, size: size) else { continue }
            let dx = max(card.minX - real.maxX, real.minX - card.maxX), dy = max(card.minY - real.maxY, real.minY - card.maxY)
            let gap = max(dx, dy)
            if gap < 0 { st.overlapSecs[a.id, default: 0] += 1; if st.firstClear[a.id] != nil { st.ovlAfter[a.id, default: 0] += 1 } }
            else if st.firstClear[a.id] == nil { st.firstClear[a.id] = st.simT }
            let sc = st.settled, sgap = max(max(sc.minX - real.maxX, real.minX - sc.maxX), max(sc.minY - real.maxY, real.minY - sc.maxY))
            if sgap < 0 { st.ovlSettled[a.id, default: 0] += 1 }
            st.minGap[a.id] = min(st.minGap[a.id] ?? .infinity, gap)
            let model = f?.bodyRect(at: b.position) ?? CGRect.zero
            var ringNote = ""
            if a.id == 0, Self.tourProbe().target == "jelmiko", let r = Self.tourRingDrawn(size: size) {
                if let g = CardKeepOutField.ringGap(viewProj: CardKeepOutFeed.viewProj, size: size, card: card, diameter: r.diameter, radius: r.drawn, at: b.position) {
                    st.minRing = min(st.minRing, g); if g < 0 { st.ringSecs += 1 }
                    if g < 12 { st.ringUnder12 += 1 }
                    let rc = CardKeepOutField.ringCentre(viewProj: CardKeepOutFeed.viewProj, size: size, diameter: r.diameter, at: b.position) ?? .zero
                    let vr = CardKeepOutTuning.visibleRect(size: size, card: card)
                    let fit = vr.contains(real) && vr.contains(CGRect(x: rc.x - r.drawn, y: rc.y - r.drawn, width: 2 * r.drawn, height: 2 * r.drawn))
                    if fit { st.fitSecs += 1; if st.fitArrive < 0 { st.fitArrive = st.simT } }
                    ringNote = String(format: " fit=%d fitS=%.0f fitAt=%.0f body=%.0fpt ringC=(%.0f,%.0f) ringR=%.1f ringGap=%.0f minRingGap=%.0f ringS=%.0f ringU12=%.0f", fit ? 1 : 0, Double(st.fitSecs), Double(st.fitArrive), Double(real.height), Double(rc.x), Double(rc.y), Double(r.drawn), Double(g), Double(st.minRing), Double(st.ringSecs), Double(st.ringUnder12))
                }
            }
            parts.append(String(format: "j%d pos(%.2f,%.2f) real=%@ model=%@ ovl=%d gap=%.0f walked=%.1f walks=%d still=%.0f maxStill=%.0f ovlS=%.0f minGap=%.0f firstClear=%.0f ovlAfter=%.0f ovlSet=%.0f cell=%d%@", a.id, b.position.x, b.position.y, NSCoder.string(for: real), NSCoder.string(for: model), gap < 0 ? 1 : 0, gap, st.walked[a.id] ?? 0, st.walks[a.id] ?? 0, st.still[a.id] ?? 0, st.longestStill[a.id] ?? 0, st.overlapSecs[a.id] ?? 0, st.minGap[a.id] ?? 0, st.firstClear[a.id] ?? -1, st.ovlAfter[a.id] ?? 0, st.ovlSettled[a.id] ?? 0, f?.cellCode(b.position) ?? -1, ringNote))
        }
        NSLog("[cardko] t=%.0f on=%d valveOff=%d card=%@ window=%@ %@", st.simT, f != nil ? 1 : 0, st.valveOff ? 1 : 0, NSCoder.string(for: card), NSCoder.string(for: size), parts.joined(separator: " | "))
    }

    /// The close-up's room for a card: the card (settled frame) grown by 12 pt as fractions of the window, and a weight 0...1 eased in / out over ~0.3 s. Weight 0 = no card or no close-up: the pose is the plain close-up.
    private func now1s() -> Bool { let n = CACurrentMediaTime(); if n - cardKO.focusLogAt >= 1 { cardKO.focusLogAt = n; return true }; return false }
    func focusCardAvoidEased(size: CGSize, dt: Float) -> (rect: CGRect, weight: Float) {
        var target: Float = 0
        let st = cardKO
        if focus.blend > 0, size.width > 1, size.height > 1, let raw = cardFrameNow(), CardKeepOutState.enabledArg {
            let c = settledCard(raw).insetBy(dx: -SidewaysTour.gap, dy: -SidewaysTour.gap)          // (the tour's own 12 pt)
            st.avoidRect = CGRect(x: c.minX / size.width, y: c.minY / size.height, width: c.width / size.width, height: c.height / size.height)
            target = 1
            GameCamera.focusHeadNow = focusGroup.ids.contains(where: { brainFor($0)?.species == 2 }) ? 0.36 : 0.02          // (Matcha's antennas reach 0.38 above the head: they stay clear of the card too)
        }
        let v = st.insetNow
        if target == 0 && v == 0 { return (.zero, 0) }
        let k = 1 - expf(-dt / 0.1)
        let n = v + (target - v) * k
        st.insetNow = (target == 0 && n < 0.002) ? 0 : n
        if DevArgs.enabled, focus.blend > 0, now1s() { NSLog("[cardko] FOCUS step=%@ w=%.2f target=%.0f rect=%@ card=%@", Self.tourProbe().id ?? "-", st.insetNow, target, NSCoder.string(for: st.avoidRect), NSCoder.string(for: cardFrameNow() ?? .zero)) }
        return (st.avoidRect, st.insetNow)
    }
}
