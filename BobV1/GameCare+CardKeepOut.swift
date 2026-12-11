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
    static let halfWidth: Float = 0.65, height: Float = 1.9
    /// Grid cell, world units.
    static let cell: Float = 0.1
    /// The safety valve: the free floor must hold at least this patch (metres), either way round.
    static let patchW = 15, patchD = 10
    /// Seconds between walk-out requests for a Jelmiko standing under the card.
    static let evictEvery: Float = 1.2
    /// Rebuild at most this often (wall seconds) when only the camera moved (the room swipe).
    static let rebuildGap: Double = 0.25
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
    let viewProj: simd_float4x4
    let size: CGSize
    let card: CGRect             // already grown
    let halfWidth: Float, height: Float
    private(set) var enough = true

    init(viewProj: simd_float4x4, size: CGSize, card: CGRect, bounds: (min: SIMD2<Float>, max: SIMD2<Float>), onFloor: (SIMD2<Float>) -> Bool,
         halfWidth: Float = CardKeepOutTuning.halfWidth, height: Float = CardKeepOutTuning.height, cell: Float = CardKeepOutTuning.cell) {
        self.viewProj = viewProj; self.size = size; self.halfWidth = halfWidth; self.height = height
        self.card = card.insetBy(dx: -CardKeepOutTuning.grow, dy: -CardKeepOutTuning.grow)
        lo = bounds.min
        nx = max(Int(((bounds.max.x - bounds.min.x) / cell).rounded(.up)), 1)
        nz = max(Int(((bounds.max.y - bounds.min.y) / cell).rounded(.up)), 1)
        blocked = Array(repeating: false, count: nx * nz); floor = Array(repeating: false, count: nx * nz)
        for j in 0..<nz { for i in 0..<nx {
            let p = SIMD2(lo.x + (Float(i) + 0.5) * cell, lo.y + (Float(j) + 0.5) * cell)
            floor[j * nx + i] = onFloor(p)
            if floor[j * nx + i], let r = bodyRect(at: p), r.intersects(self.card) { blocked[j * nx + i] = true }
        } }
        enough = Self.hasPatch(free: (0..<(nx * nz)).map { floor[$0] && !blocked[$0] }, nx: nx, nz: nz)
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

    private func index(_ p: SIMD2<Float>, cell: Float = CardKeepOutTuning.cell) -> (Int, Int)? {
        let i = Int(floorf((p.x - lo.x) / cell)), j = Int(floorf((p.y - lo.y) / cell))
        return i >= 0 && i < nx && j >= 0 && j < nz ? (i, j) : nil
    }

    /// True when a body standing at `p` would be (partly) under the card.
    func contains(_ p: SIMD2<Float>) -> Bool {
        guard let (i, j) = index(p) else { return false }
        return blocked[j * nx + i]
    }

    private func isClear(_ i: Int, _ j: Int) -> Bool {
        guard i >= 0, i < nx, j >= 0, j < nz else { return false }
        return floor[j * nx + i] && !blocked[j * nx + i]
    }
    /// A free floor cell whose four neighbours are free too (a body-sized margin so he does not step out onto the edge).
    private func isClearish(_ i: Int, _ j: Int) -> Bool { isClear(i, j) && isClear(i - 1, j) && isClear(i + 1, j) && isClear(i, j - 1) && isClear(i, j + 1) }

    /// The nearest floor point outside (cell centre), or nil when none exists. Searches outward in rings.
    func exit(_ p: SIMD2<Float>) -> SIMD2<Float>? {
        let cell = CardKeepOutTuning.cell
        let ci = Int(floorf((p.x - lo.x) / cell)), cj = Int(floorf((p.y - lo.y) / cell))
        for margin in [true, false] {
            var best: (Float, SIMD2<Float>)?
            let maxR = max(nx, nz)
            for r in 0...maxR {
                if let b = best, Float(r - 1) * cell > b.0 { break }
                for j in (cj - r)...(cj + r) { for i in (ci - r)...(ci + r) where max(abs(i - ci), abs(j - cj)) == r {
                    guard margin ? isClearish(i, j) : isClear(i, j) else { continue }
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
    static func hasPatch(free: [Bool], nx: Int, nz: Int) -> Bool {
        var sum = [Int](repeating: 0, count: (nx + 1) * (nz + 1))
        for j in 0..<nz { for i in 0..<nx { sum[(j + 1) * (nx + 1) + i + 1] = (free[j * nx + i] ? 1 : 0) + sum[j * (nx + 1) + i + 1] + sum[(j + 1) * (nx + 1) + i] - sum[j * (nx + 1) + i] } }
        func full(_ w: Int, _ d: Int) -> Bool {
            guard w <= nx, d <= nz else { return false }
            for j in 0...(nz - d) { for i in 0...(nx - w) where sum[(j + d) * (nx + 1) + i + w] - sum[j * (nx + 1) + i + w] - sum[(j + d) * (nx + 1) + i] + sum[j * (nx + 1) + i] == w * d { return true } }
            return false
        }
        return full(CardKeepOutTuning.patchW, CardKeepOutTuning.patchD) || full(CardKeepOutTuning.patchD, CardKeepOutTuning.patchW)
    }

    /// The valve: false when too little floor is left outside the keep-out.
    var hasEnoughFloor: Bool { enough }
}

/// Everything GameCare keeps for the card keep-out (one object, so GameCare.swift gets a single stored line).
final class CardKeepOutState {
    var field: CardKeepOutField?
    var key: (vp: simd_float4x4, size: CGSize, card: CGRect)?
    var builtAt: Double = 0
    var evictT: [Int: Float] = [:]
    var valveOff = false
    var valveNote = ""
    // dev-args measurement only (JELBIES_DEV_ARGS / simulator / DEBUG): per Jelmiko roaming numbers while a card is up
    var simT: Float = 0, nextLog: Float = 1
    var walked: [Int: Float] = [:], walks: [Int: Int] = [:], still: [Int: Float] = [:], longestStill: [Int: Float] = [:], last: [Int: SIMD2<Float>] = [:], overlapSecs: [Int: Float] = [:]
    var minGap: [Int: CGFloat] = [:]
    var wasOn = false
    static let enabledArg: Bool = !DevArgs.enabled || UserDefaults.standard.object(forKey: "CardKeepOut") == nil || UserDefaults.standard.integer(forKey: "CardKeepOut") != 0
}

extension GameCare {
    /// The card now drawn over the room (window points): the tour / tip card. nil when none is up. The first thing every call checks: two plain reads.
    func cardFrameNow() -> CGRect? {
        let t = Tutorial.shared.cardFrame
        if t.width > 1, t.height > 1 { return t }
        let b = TipBook.shared
        if b.current != nil, b.cardFrame.width > 1, b.cardFrame.height > 1 { return b.cardFrame }
        return nil
    }

    /// Whether the situation allows the keep-out at all (the card is checked first by the callers): the home room on screen, no meal, nothing else owning the stage.
    private var cardKeepOutScene: Bool {
        guard !isPreview, roomID == .home, !tripActive, !raceBusy, !bath.active, !focus.isActive, !roomSwitch.active, !arranging, !play.active, !show.active, !show.onStage else { return false }
        guard !TutorialSignals.shared.townOpen, !outing.waking, outing.lifted.isEmpty, !park.inScene else { return false }
        guard !trayOut, !dining.isPresent, !groupActive, !(0..<jellies.count).contains(where: { brainFor($0)?.reserved == true }) else { return false }          // (a meal: feeding is locked, the keep-out is simply off)
        return true
    }

    /// The field that applies now, or nil (no card / wrong scene / a meal / the valve). Cached on (card, window, camera).
    func cardKeepOutField() -> CardKeepOutField? {
        guard let card = cardFrameNow() else { cardKO.field = nil; cardKO.key = nil; return nil }
        guard CardKeepOutState.enabledArg, CardKeepOutFeed.valid, cardKeepOutScene else { return nil }
        let st = cardKO
        let vp = CardKeepOutFeed.viewProj, size = CardKeepOutFeed.size
        if let k = st.key, let f = st.field, simd_equal(k.vp, vp), k.size == size, k.card == card { return st.valveOff ? nil : f }
        let now = CACurrentMediaTime()
        if let k = st.key, let f = st.field, k.size == size, k.card == card, now - st.builtAt < CardKeepOutTuning.rebuildGap { return st.valveOff ? nil : f }          // (only the swipe moved the camera: a few rebuilds a second are enough)
        let b = GameCamera.roamRectWide
        let f = CardKeepOutField(viewProj: vp, size: size, card: card, bounds: b, onFloor: { p in
            let q = GameCamera.constrain(SIMD3(p.x, 0, p.y), radius: 0.55, lowPropScale: RoomLayout.lowPropRadiusScale)
            return abs(q.x - p.x) < 0.04 && abs(q.z - p.y) < 0.04
        })
        st.field = f; st.key = (vp, size, card); st.builtAt = now
        let off = !f.hasEnoughFloor
        if off != st.valveOff || off {
            st.valveOff = off
            if off, DevArgs.enabled { NSLog("[cardko] VALVE OFF: too little floor left outside the card. card %@ window %@ aspect %.3f", NSCoder.string(for: card), NSCoder.string(for: size), GameCamera.aspect) }
        }
        st.valveOff = off
        return off ? nil : f
    }

    /// The floor rules' extra step (after the wedge): a point under the card is pushed to the nearest floor point outside, unless the Jelmiko himself stands under it (he can walk out without a jump).
    func applyCardKeepOut(_ q: SIMD3<Float>, id: Int, brain: BlobBrain?) -> SIMD3<Float> {
        guard let f = cardKeepOutField() else { return q }
        if let b = brain, f.contains(b.position) { return q }
        let p2 = SIMD2(q.x, q.z)
        guard f.contains(p2), let e = f.exit(p2) else { return q }
        return SIMD3(e.x, q.y, e.y)
    }

    /// A Jelmiko standing under the card walks out of it (awake, nothing asked of him, not in a pair, not held).
    func evictFromCard(id: Int, brain: BlobBrain, dt: Float) {
        guard let f = cardKeepOutField(), f.contains(brain.position), !brain.isSleeping, brain.pending == nil, !brain.commanded, brain.job == nil, !brain.held, brain.social == nil else {
            cardKO.evictT[id] = nil; return
        }
        cardKO.evictT[id, default: 0] -= dt
        if cardKO.evictT[id]! <= 0 {
            cardKO.evictT[id] = CardKeepOutTuning.evictEvery
            if let e = f.exit(brain.position) {
                let go = brain.fixed(e)
                if !f.contains(go) { brain.requestNow(.goTo(go)) }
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
        guard DevArgs.enabled, let card = cardFrameNow() else { return }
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
            if gap < 0 { st.overlapSecs[a.id, default: 0] += 1 }
            st.minGap[a.id] = min(st.minGap[a.id] ?? .infinity, gap)
            let model = f?.bodyRect(at: b.position) ?? CGRect.zero
            parts.append(String(format: "j%d pos(%.2f,%.2f) real=%@ model=%@ ovl=%d gap=%.0f walked=%.1f walks=%d still=%.0f maxStill=%.0f ovlS=%.0f minGap=%.0f", a.id, b.position.x, b.position.y, NSCoder.string(for: real), NSCoder.string(for: model), gap < 0 ? 1 : 0, gap, st.walked[a.id] ?? 0, st.walks[a.id] ?? 0, st.still[a.id] ?? 0, st.longestStill[a.id] ?? 0, st.overlapSecs[a.id] ?? 0, st.minGap[a.id] ?? 0))
        }
        NSLog("[cardko] t=%.0f on=%d valveOff=%d card=%@ window=%@ %@", st.simT, f != nil ? 1 : 0, st.valveOff ? 1 : 0, NSCoder.string(for: card), NSCoder.string(for: size), parts.joined(separator: " | "))
    }
}
