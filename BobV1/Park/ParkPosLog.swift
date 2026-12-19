//
//  ParkPosLog.swift
//  park-open-r1: capture aid (simulator, `-ParkPosLog 1`): five times a second, one `[parkpos]` line per body in the park (the ones who came and the visitors): park time, id, floor x / z and what he is doing.
//  Log only; the takes' closest approach and the share of time any pair is closer than 1.2 are read from it. Nothing in the game reads it.
//

import Foundation
import simd

#if targetEnvironment(simulator)
enum ParkPosLog {
    nonisolated(unsafe) static var on: Bool = DevArgs.enabled && UserDefaults.standard.integer(forKey: "ParkPosLog") != 0
    nonisolated(unsafe) static var clock: Double = 0
    nonisolated(unsafe) static var next: Double = 0
    /// park-props-r1: the visit number (counts up at every park entry, so a `-ParkLoop` run reads as visits 1...n).
    nonisolated(unsafe) static var visit = 0
}

extension GameCare {
    func parkPosLog(_ bodies: [JellyActor], dt: Float) {
        ParkPosLog.clock += Double(dt)
        guard ParkPosLog.clock >= ParkPosLog.next else { return }
        ParkPosLog.next = ParkPosLog.clock + 0.2
        for a in bodies {
            var st = "stand", partner = -1, r: Float = 0.55, hop = -1
            if let b = a.brain {
                r = b.footprint
                if let s = b.social { st = "social:\(s.kind.rawValue)"; partner = s.idA == a.id ? s.idB : s.idA }
                else if let k = b.idleState.kind { st = "idle:\(k.rawValue)" }
                else if b.activity == .walking || b.activity == .coming { st = "walk" }
                if let pl = HopscotchLine.shared.players(ParkToys.hopscotchUID).first(where: { $0.id == a.id }) { hop = pl.slot }
            }
            NSLog("[parkpos] v=%d t=%.1f id=%d x=%.2f z=%.2f r=%.2f hop=%d partner=%d %@", ParkPosLog.visit, ParkPosLog.clock, a.id, a.floor.x, a.floor.y, r, hop, partner, st)
        }
    }
}
#endif
