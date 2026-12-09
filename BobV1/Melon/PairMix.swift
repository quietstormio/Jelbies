//
//  PairMix.swift
//  emote-mix-r2 (2026-12-09): the two-Jelmiko emotes mostly look alike (two upright bodies side by side facing the camera). Two changes to the PICK only (no animation, stance, sound or timing change):
//    1 the four pair kinds of 11-20 (orbit, upDown, jumpTurns, spinTogether) lost their pick weights in c67b29ae: orbit (one circles the other) is back at 1.3; upDown stays at 0 (its stills are the side-by-side picture, 12-09 decision), only where the variety layer
//      runs (`anticsEnabled`: home room and park). jumpTurns and spinTogether stay at weight 0 until their gap suites over all 27 species and their real-app sheets are clean (see `restored`).
//    2 a room-level limit on the look-alike family: after one of its kinds STARTS, the family's pick weight is 0 for the room's next 5 pair-session starts (a family kind at most once in any 6 pair sessions).
//      The count belongs to the room (all brains of `socialOthers`), counts sessions in `newSession` (two bodies, no group kind, no `look`), resets when the roster changes, uses no clock and no random.
//      A pick that would leave nothing falls back to the unlimited table, so no pair emote is ever lost to the limit. A family kind that is already planned (invite / meeting walk) counts as started for the limit.
//  Switch: launch argument `-PairMixOld 1`, env `PAIRMIX_OLD=1` (tests: TEST_RUNNER_PAIRMIX_OLD=1) = exactly the old picking (no new kinds, no limit). Dev arguments only: the store build always runs the new picking.
//

import Foundation

nonisolated enum PairMix {
    nonisolated(unsafe) static var old: Bool = read()
    private static func read() -> Bool {
        guard DevArgs.enabled else { return false }
        if let e = ProcessInfo.processInfo.environment["PAIRMIX_OLD"] { return e != "0" }
        guard let v = UserDefaults.standard.string(forKey: "PairMixOld") else { return false }
        return !["0", "no", "false", "off", "new"].contains(v.lowercased())
    }
    /// env PAIRMIX_LOG=1 (dev builds): one NSLog line per counted start and per family pick, for measuring.
    static let logOn: Bool = DevArgs.enabled && ProcessInfo.processInfo.environment["PAIRMIX_LOG"] == "1"
    /// The look-alike family: kinds where the emote itself lines the two up next to each other across the screen (measured: nuzzle, backToBack, highFive, boop, swayHug, cuddleLean, sitTogether are across the screen in
    /// every session; cheekSquish and bellyBounce, weight 0 already, and whisperGiggle likewise). From EM2c also backToBack. NOT in it: mirrorDance, danceOff, twirl, chestBump, squabble (they stand at whatever angle they met),
    /// peekaboo (one behind the other), greet (a one-second hello).
    static let family: Set<SocialKind> = [.nuzzle, .boop, .cuddleLean, .swayHug, .highFive, .whisperGiggle, .sitTogether, .cheekSquish, .bellyBounce, .backToBack]
    /// Measuring: how often the limit found nothing left and the old table was used (also logged with PAIRMIX_LOG=1).
    nonisolated(unsafe) static var fallbacks = 0
    /// After a family start this many further pair sessions start before the next family kind may be picked (a family kind at most once in `window` pair sessions).
    static let window = 6
    /// The four kinds of 11-20 (BlobSocial+Pair2.swift), one line each. jumpTurns / spinTogether at 0: they start from the side-by-side line; they come back only after proof (EM2_RESULT.md).
    static let restoredAll: [(SocialKind, Float)] = [(.orbit, 1.3), (.upDown, 0), (.jumpTurns, 0), (.spinTogether, 0)]
    /// What `socialFriendWeights` appends after `FriendTuning.base`: nothing with the old switch, never a zero row.
    static var restored: [(SocialKind, Float)] { old ? [] : restoredAll.filter { $0.1 > 0 } }
    /// Counts as a pair session for the limit: two bodies, not a group kind, not the 12 s glance.
    static func countsAsPair(_ k: SocialKind) -> Bool { !k.isGroup && k != .look }
}

extension BlobBrain {
    /// This brain and the rest of the room; the room's mirrored counters are reset when the roster changes.
    private func pairMixRoom() -> [BlobBrain] {
        let room = [self] + socialOthers().filter { $0 !== self }
        let key = room.map { $0.steerID }.sorted()
        if room.contains(where: { $0.socialBook.roomKey != key }) {
            for b in room { b.socialBook.roomKey = key; b.socialBook.pairTick = 0; b.socialBook.familyTick = nil }
        }
        return room
    }

    /// A pair session really starts (newSession, two bodies): the room's count goes up by one; a family kind marks the count.
    func pairMixNoteStart(_ kind: SocialKind) {
        guard !PairMix.old, PairMix.countsAsPair(kind) else { return }
        let room = pairMixRoom()
        let tick = (room.map { $0.socialBook.pairTick }.max() ?? 0) + 1
        for b in room { b.socialBook.pairTick = tick; if PairMix.family.contains(kind) { b.socialBook.familyTick = tick } }
        if PairMix.logOn { NSLog("[pairmix] startpath %@", Thread.callStackSymbols.dropFirst(2).prefix(7).map { String($0.split(separator: " ", omittingEmptySubsequences: true).dropFirst(3).first ?? "?").prefix(70) }.joined(separator: " < ")) }
        if PairMix.logOn { NSLog("[pairmix] start tick=%d kind=%@ family=%d by=%d room=%@ game=%.1f", tick, kind.rawValue, PairMix.family.contains(kind) ? 1 : 0, steerID, room.map { String($0.steerID) }.sorted().joined(separator: ","), variety.now) }
    }

    /// True while the family may not be picked in this room: fewer than 5 pair sessions have started since the last family start, or a family kind is planned and not started yet.
    func pairMixFamilyBlocked() -> Bool {
        let room = pairMixRoom()
        let tick = room.map { $0.socialBook.pairTick }.max() ?? 0
        if let f = room.compactMap({ $0.socialBook.familyTick }).max(), tick - f < PairMix.window - 1 { return true }
        for b in room {
            if let i = b.socialBook.invite, PairMix.family.contains(i.kind) { return true }
            if let m = b.socialBook.meet, PairMix.family.contains(m.kind) { return true }
        }
        return false
    }

    /// Zeroes the family's weights in a pick table (rows stay, so the table's size and order are the old ones); if that leaves nothing, the table stays as it was.
    func pairMixLimit(_ w: inout [(SocialKind, Float)]) {
        guard !PairMix.old else { return }
        let blocked = pairMixFamilyBlocked()
        if PairMix.logOn { NSLog("[pairmix] pick by=%d blocked=%d tickMax=%d fam=%@", steerID, blocked ? 1 : 0, ([self] + socialOthers()).map { $0.socialBook.pairTick }.max() ?? -1, ([self] + socialOthers()).map { String($0.socialBook.familyTick ?? -1) }.joined(separator: ",")) }
        guard blocked else { return }
        var z = w
        for i in z.indices where PairMix.family.contains(z[i].0) { z[i].1 = 0 }
        if z.reduce(0, { $0 + $1.1 }) > 0 { w = z } else { PairMix.fallbacks += 1; if PairMix.logOn { NSLog("[pairmix] fallback by=%d (the limit would leave nothing: old table)", steerID) } }
    }
}
