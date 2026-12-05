//
//  GroupFix.swift
//  group-emotes-r1 (2026-12-05): fixes to the group emotes, each behind its own switch (default ON; OFF = exactly the old behaviour). This file: the circle dance (the leave fix is in GroupLeave.swift).
//    circle   the circle dance never completed in the real room: its contact stance held the whole ring TOUCHING from phase 2 (the hop rounds) on, so after every hop the settle's lean ran out
//             (the hop lands the bodies at the ring chord, a few cm off the touch) and each body took a forward SHUFFLE step (`ContactSettle.swift`, shuffleReq -> `contactStanceWalk` -> `socialWalk`):
//             a walk script, so `fxFree` was false, `driveCircle` never saw everyone landed, and the 4 s hop-round limit aborted the dance. With the switch the circle dance's stance only keeps the
//             neighbours apart (onlySeparate: a push, never a shuffle forward); the hug keeps its press.
//             The same switch also covers the gather abort (s55 57 s: phase 0 for 16 s): the ring's place can be too close to a neighbour's skin for the body to stand on, the stance's separation pushes the
//             landed hop away from it (63 cm off), and the 0.45 m arrival test never passed. A circle member that has stood still after its hop attempt, within 0.9 m of its place, counts as arrived
//             from 5 s on (the first hop round puts everybody on the ring places); the 16 s limit is unchanged.
//  Switches: DevArgs `-GroupCircle 0` or env GROUPFIX_CIRCLE=0 turns the circle fix off.
//

import Foundation
import simd

nonisolated enum GroupFix {
    private static let env = ProcessInfo.processInfo.environment
    static func flag(_ envKey: String, _ arg: String) -> Bool {
        if let e = env[envKey] { return e != "0" }
        guard DevArgs.enabled, let v = UserDefaults.standard.string(forKey: arg) else { return true }
        return !["0", "no", "false", "old", "off"].contains(v.lowercased())
    }
    nonisolated(unsafe) static var circleOn: Bool = flag("GROUPFIX_CIRCLE", "GroupCircle")
    /// Extra chord (m) for the circle dance's ring on top of the packed touch (0 = the packed ring, the design). env GROUPFIX_CIRCLE_EXTRA / `-GroupCircleExtra`; a measuring knob, home room only.
    nonisolated(unsafe) static var circleExtra: Float = Float(env["GROUPFIX_CIRCLE_EXTRA"] ?? UserDefaults.standard.string(forKey: "GroupCircleExtra") ?? "") ?? 0

    /// The circle dance's stance with the fix: neighbours kept apart (gap >= near) from the first phase to the last; never a press, never a shuffle step.
    static let circleStance = ContactStance(cls: .touching, steps: [ContactStance.Step(from: 0, target: ContactStance.near, onlySeparate: true, walks: false)], features: true)
}

extension BlobBrain {
    /// Phase 0 of a circle dance: true = this member has done its walk and its short hop, stands still, and is near enough (0.9 m) to its place for the hop rounds to take it from here.
    func gatherSettledShort(_ s: SocialSession) -> Bool {
        GroupFix.circleOn && s.groupFix && s.kind == .circleDance && socialBook.hopStarted && socialBook.hopStarted2 && fxFree && s.phaseT > 5 && simd_distance(position, slot(s)) < 0.9
    }
}
