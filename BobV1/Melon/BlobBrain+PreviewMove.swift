//
//  BlobBrain+PreviewMove.swift
//  A move the player tapped in the Jelly Spring's Tricks tab. It always plays: whatever he was doing (the hello wave, an idle, a hop) is stopped and the tapped move starts in the
//  same tick, so a second tap on the same row replays it. The old path dropped a tap silently while he was busy.
//

import Foundation
import simd

/// What a tapped move does on the stage: the in-place hop, or a commanded idle.
enum PreviewMove: Equatable {
    case hop
    case idle(IdleKind)

    /// The tapped `StageMove` as the stage plays it. The flap-hop is the winged species' own (an unwinged or folded body hops instead). nil = not a trick (blink / face).
    static func route(_ move: StageMove, feature: JellyFeature, wingsFolded: Bool) -> PreviewMove? {
        switch move {
        case .hop: return .hop
        case .idle(let k):
            if k == .flapHop, feature != .wings || wingsFolded { return .hop }
            return .idle(k)
        case .blink, .face: return nil
        }
    }
}

extension BlobBrain {
    func runPreviewMove(_ r: PreviewMove, _ sim: SoftBody, _ skinner: Skinner) {
        if previewMark == nil { previewMark = SIMD2(px, pz) }
        var busy = idleState.kind != nil
        if case .none = script {} else { busy = true }
        if busy || armActive { abortAll(sim, skinner) }
        commandedIdle = nil
        pending = nil
        switch r {
        case .hop: startHopPlay(sim: sim, distance: 0.0001)
        case .idle(let k): startCommanded(k, sim, skinner)
        }
    }

    /// Called now and then while the stage is idle: a move that carried him off his mark walks him back (the stage then turns him to face the camera).
    func previewSettle() {
        guard let m = previewMark, idleState.kind == nil, previewMoveReq == nil, pending == nil, case .none = script else { return }
        if simd_distance(SIMD2(px, pz), m) > 0.06 { pending = .goTo(m) }
    }
}
