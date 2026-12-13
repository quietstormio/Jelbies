import XCTest
@testable import BobV1

/// parkfriend-r1 (owner 12-13): the park's two-person emotes ~1.5x as often, friendships a little faster; the room and home visits unchanged.
@MainActor final class ParkFriendlierTests: XCTestCase {
    struct Tally { var pairs = 0, groups = 0, friendlyPairs = 0, points: Float = 0, maxSameRun = 0, overlapTicks = 0, minGap: Float = .infinity, kinds = Set<String>() }

    private func run(new: Bool, park: Bool, seed: UInt64, seconds: Int) -> Tally {
        ParkPlayTuning.friendlierNew = new
        DecorField.shared.clear(); DecorField.shared.toys = ToyBook(); HopscotchLine.shared.prune(keeping: [])
        if park { RoomLayout.apply(RoomCatalog.park); GameCamera.configurePark(); _ = GameCamera.refreshRoam(aspect: 440.0 / 956.0) }
        let starts: [SIMD2<Float>] = [SIMD2(-2.1, -1.35), SIMD2(-0.7, 0.2), SIMD2(0.4, -0.4)]
        let lab = SocialTests.Lab(n: 3, positions: starts, quiet: false, seed: seed)
        for r in lab.rigs {
            if park { r.sim.arenaCenter = GameCamera.arenaCenter; r.sim.arenaRadius = GameCamera.arenaRadius }
            r.brain.anticsEnabled = true; r.brain.idleMood = .happy; r.brain.outingPlay = park
        }
        if park { DecorField.shared.set(ParkToys.placed); DecorField.shared.toys.news.removeAll() }
        var t = Tally()
        var seen: [ObjectIdentifier?] = [nil, nil, nil], lastPartnerKind: [Int: (SocialKind, Int)] = [:]
        let gain: Float = park && new ? ParkPlayTuning.friendGainMul : 1
        var counted = Set<ObjectIdentifier>(), friendlySession = Set<ObjectIdentifier>()
        for _ in 0..<(60 * seconds) {
            lab.tick(watching: false); DecorField.shared.tick(dt: 1.0 / 60)
            for i in 0..<3 { for j in (i + 1)..<3 { let g = lab.brainGap(i, j); t.minGap = min(t.minGap, g); if g < 0.5 { t.overlapTicks += 1 } } }          // (overlap counter: two bodies centre to centre under 0.5)
            // friendship model: the GameCare.tickFriends formula for the pairs in the lab (one visitor pair counted once)
            for (i, r) in lab.rigs.enumerated() {
                guard let s = r.brain.social, s.end == nil else { seen[i] = nil; continue }
                let id = ObjectIdentifier(s)
                if seen[i] != id, s.a === r.brain, counted.insert(id).inserted {
                    if s.kind.isGroup { t.groups += 1 } else {
                        t.pairs += 1; t.kinds.insert(s.kind.rawValue)
                        let key = min(s.a?.steerID ?? 0, s.b?.steerID ?? 0) * 10 + max(s.a?.steerID ?? 0, s.b?.steerID ?? 0)
                        if let l = lastPartnerKind[key], l.0 == s.kind { lastPartnerKind[key] = (l.0, l.1 + 1); t.maxSameRun = max(t.maxSameRun, l.1 + 1) } else { lastPartnerKind[key] = (s.kind, 1) }
                    }
                }
                seen[i] = id
                if s.kind.isFriendly { if friendlySession.insert(id).inserted { t.friendlyPairs += 1; t.points += ParkTuning.friendlyStartBonus * gain } }
                let rate = ParkTuning.pointsPerSecond * (1.0 / 60) * gain
                t.points += s.kind.isFriendly ? rate * ParkTuning.friendlyMul : rate * ParkTuning.socialMul
            }
        }
        return t
    }

    /// One seed per call (env PF_SEED via TEST_RUNNER_PF_SEED, default 11), old then new, 600 sim-s each.
    func testParkPairEmotesAndFriendshipBeforeAfter() {
        defer { ParkPlayTuning.friendlierNew = true }
        let seed = UInt64(ProcessInfo.processInfo.environment["PF_SEED"] ?? "11") ?? 11
        let o = run(new: false, park: true, seed: seed, seconds: 600), n = run(new: true, park: true, seed: seed, seconds: 600)
        print("[parkfriendlier] seed \(seed): old pairs \(o.pairs) groups \(o.groups) friendly \(o.friendlyPairs) pts \(o.points) sameRun \(o.maxSameRun) overlapTicks \(o.overlapTicks) minGap \(o.minGap) | new pairs \(n.pairs) groups \(n.groups) friendly \(n.friendlyPairs) pts \(n.points) sameRun \(n.maxSameRun) overlapTicks \(n.overlapTicks) minGap \(n.minGap) kinds \(n.kinds.count)")
        let ra = run(new: false, park: false, seed: seed, seconds: 60), rb = run(new: true, park: false, seed: seed, seconds: 60)
        print("[parkfriendlier] seed \(seed) room pairs 1min \(ra.pairs) -> \(rb.pairs)")
        // measurement only: the lab is not repeatable run to run (see BEFORE_AFTER.md), so no ratio is asserted
        XCTAssertGreaterThan(n.pairs, 0)
    }
}
