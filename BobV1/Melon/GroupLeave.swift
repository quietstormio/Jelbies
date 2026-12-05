//
//  GroupLeave.swift
//  group-emotes-r1 (2026-12-05): coming apart cleanly after a group hug / circle dance (switch `GroupFix.leaveOn`, default ON; OFF = exactly the old behaviour).
//

import Foundation
import simd

//    leave    after the last beat of a group hug or circle dance the members stood pressed together (the break-apart hop was a hop IN PLACE, the jelly wobble left their skins overlapping by up to 25 cm
//             for about a second, and the skin wall, switched back on at the session end, shoved them apart). With the switch (1) the break-apart hop of the hug and the circle dance is an OUTWARD hop (it
//             keeps facing the middle: no turn on the spot, so no wide axis swings through a neighbour; the same joy hop, its face and chirp at the same beat, only landing `spread` further out
//             from the ring centre), and (2) for each member the wall stays off until none of its former crew touches it any more (nobody is shoved; at most 3 s), cleared in `groupLeaveTick`.
//             The hug / dance itself, its hearts, sounds and length are untouched (it is the break-apart after its last beat).
//    Switch: DevArgs `-GroupLeave 0` or env GROUPFIX_LEAVE=0.
extension GroupFix {
    nonisolated(unsafe) static var leaveOn: Bool = flag("GROUPFIX_LEAVE", "GroupLeave")
    static let spread: Float = 0.4, window: Float = 3.0
    /// Counters for the harness summary: outward hops tried / the ones that fell back to the in-place hop.
    nonisolated(unsafe) static var outwardTried = 0, outwardFell = 0
    /// The group hug's stance with the fix: the same press all through the huddle (phase 2), but in the break-apart (phase 3) it only keeps the bodies apart: the old row kept the press (and its
    /// shuffle steps toward the neighbours) on to the end, pulling the members back together after the break-apart hop.
    static let hugStance = ContactStance.holding(from: 2, walk0: false, until: 3, features: true, sound: .squish, volume: 0.7, pulses: [(2, 1.9, 2.4)])
}

struct GroupLeaveBook {
    var until: Float = -1
    var mates: [Int] = []
}

extension BlobBrain {
    /// The break-apart hop of `joyHop` (ring kinds only): outward from the ring centre, facing the middle, the same joy face. The landing gets the checks a ring place gets in `groupPlan`: the floor rules
    /// leave it where it is (within 0.12), `mixStopOK` (the HUD zones) when MoveMix is on, and no outsider within `peerGap * 0.9`; failing any, this member does the old in-place joy hop.
    func outwardJoyHop(_ sim: SoftBody, _ s: SocialSession, joy: Bool) {
        let out = position - s.home0, L = simd_length(out)
        let want = position + (L > 1e-3 ? out / L : SIMD2(0, 1)) * GroupFix.spread
        let was = socialBook.passThrough
        socialBook.passThrough = true          // (the floor rules only, as `groupPlan` does: the crew's own bodies are not obstacles for the landing)
        let q = fixed(want)
        socialBook.passThrough = was
        var ok = simd_distance(q, want) < 0.12
        if ok, MoveMix.on, !mixStopOK(q) { ok = false }
        if ok, socialOthers().contains(where: { o in !s.crewIDs.contains(o.steerID) && simd_distance(o.position, q) < peerGap * 0.9 }) { ok = false }
        GroupFix.outwardTried += 1
        if !ok { GroupFix.outwardFell += 1; hopJoy(sim, joy: joy); return }
        letGo()
        startHopTo(sim, q)
        if joy { face(.joyArc, hold: 1.0) }
    }

    /// A group hug / circle dance of this body just ended (end of `socialRelease`, not a hard stop).
    func groupLeaveBegin(_ s: SocialSession, hard: Bool) {
        guard GroupFix.leaveOn, s.groupFix, !hard, s.end == .done || s.end == .aborted, s.kind == .groupHug || s.kind == .circleDance, homeRoom else { return }
        let mates = s.crewIDs.filter { $0 != steerID }
        guard !mates.isEmpty else { return }
        socialBook.leave = GroupLeaveBook(until: variety.now + GroupFix.window, mates: mates)
        socialBook.passThrough = true          // (the wall stays off for me until my crew is no longer touching me: nobody is shoved)
    }

    func groupLeaveTick(_ dt: Float) {
        guard socialBook.leave.until > 0 else { return }
        func finish() { socialBook.leave.until = -1; if social == nil { socialBook.passThrough = false } }
        if social != nil || variety.now > socialBook.leave.until || socialTaken { finish(); return }
        let touching = socialBook.leave.mates.contains { id in
            guard let o = socialBrain(id) else { return false }
            if let g = ContactField.gap(steerID, id, features: false) { return g < 0.01 }
            return simd_distance(position, o.position) < peerGap
        }
        if !touching { finish() }
    }
}
