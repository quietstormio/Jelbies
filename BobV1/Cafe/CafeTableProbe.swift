//
//  CafeTableProbe.swift
//  cafe-tables-r1: simulator-only diagnosis log (`[cafetables]`): every café table's phase changes (player's and each customer slot) and, once a second, each body's clearance
//  to the nearest table footprint (the drawn table mesh). Log only: nothing here changes any state.
//

import Foundation
import simd

@MainActor
final class CafeTableProbe {
    nonisolated deinit {}          // (not an isolated deinit: it aborts on the iOS 26.2 runtime, see RoomSwitchTeardownTests)
    static let shared = CafeTableProbe()
    private var last: [String: String] = [:]
    private var clock: Float = 0
    private var nextLog: Float = 0

    /// The drawn footprint of a table set: the floor rectangle (x, z) its mesh covers, in world floor coordinates (the mesh's top is a few long quads, so its vertices are the rectangle's corners).
    static func footprint(_ set: DiningSet, mesh id: String) -> (lo: SIMD2<Float>, hi: SIMD2<Float>)? {
        guard let m = FoodMeshes.loaded[id], !m.positions.isEmpty else { return nil }
        let xs = m.positions.map(\.x), zs = m.positions.map(\.z)
        return (SIMD2(xs.min()! + set.origin.x, zs.min()! + set.origin.y), SIMD2(xs.max()! + set.origin.x, zs.max()! + set.origin.y))
    }
    /// Distance from a body centre to that rectangle (0 inside).
    static func clearance(of p: SIMD2<Float>, to r: (lo: SIMD2<Float>, hi: SIMD2<Float>)) -> Float {
        let d = simd_max(simd_max(r.lo - p, p - r.hi), SIMD2<Float>(repeating: 0))
        return simd_length(d)
    }

    func tick(_ care: GameCare, dt: Float) {
        #if targetEnvironment(simulator)
        guard DevArgs.enabled, UserDefaults.standard.integer(forKey: "CafeTableLog") != 0 else { return }
        let book = care.cafeBook, cs = book.crowd
        clock += dt
        var names: [(String, DiningSet, String)] = [("player", care.dining, DiningLayout.ends && care.dining.n == 3 ? "cafetable_ends" : "cafetable_\(care.dining.n)")]
        for t in cs.tables { names.append(("slot\(t.slot)", t.table, "cafetable_ends")) }
        for (n, s, _) in names {
            let ph = "\(s.phase)"
            if last[n] != ph { NSLog("[cafetables] t=%.1f %@ %@ -> %@", clock, n, last[n] ?? "-", ph); last[n] = ph }
        }
        guard clock >= nextLog else { return }
        nextLog = clock + 1
        let live = names.filter { $0.1.phase != .absent }
        let fp = live.compactMap { s in Self.footprint(s.1, mesh: s.2).map { (s.0, $0) } }
        var line = String(format: "[cafetables] t=%.0f phase=%@ aspect=%.2f", clock, "\(care.cafe.phase)", GameCamera.aspect)
        for a in book.actors where a.brain != nil {
            let p = GameCare.floorPos(a.brain!, a.sim)
            let best = fp.map { ($0.0, Self.clearance(of: p, to: $0.1)) }.min { $0.1 < $1.1 }
            line += String(format: " | P%d (%.2f,%.2f) %@ %.2f", a.id, p.x, p.y, best?.0 ?? "-", best?.1 ?? 0)
        }
        for g in cs.live.values { for m in g.members where m.state == .seated {
            let p = GameCare.floorPos(m.actor.brain!, m.actor.sim)
            let best = fp.map { ($0.0, Self.clearance(of: p, to: $0.1)) }.min { $0.1 < $1.1 }
            line += String(format: " | G%d (%.2f,%.2f) %@ %.2f", m.actor.id, p.x, p.y, best?.0 ?? "-", best?.1 ?? 0)
        } }
        NSLog("%@", line)
        #endif
    }
}
