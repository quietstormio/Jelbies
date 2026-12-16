import XCTest
@testable import BobV1

/// park-friend-r2 (owner 12-15: "make friends easier ... first time I went took 3 minutes to make a friend and it was 4 other Jelmiko there making me the 5th"):
/// seconds from the start of a FIRST park visit until the player's Jelmiko (rig 0) reaches "friend" with any visitor, for 1, 2 and 4 visitors, over seeds.
/// Friendship points follow GameCare.tickFriends (passive + social + friendly start lump, ParkPlayTuning.friendGain, the closeness weight of the level feeds back into the pick like the game).
@MainActor final class ParkFirstFriendTests: XCTestCase {
    static let starts: [SIMD2<Float>] = [SIMD2(-2.1, -1.35), SIMD2(-0.7, 0.2), SIMD2(0.4, -0.4), SIMD2(1.6, 0.9), SIMD2(-1.4, 1.3)]

    struct Out { var friendAt: Float = .infinity, playerSessions = 0, visitorOnly = 0 }

    private func run(seed: UInt64, visitors: Int, seconds: Int) -> Out {
        ParkPlayTuning.friendlierNew = true
        DecorField.shared.clear(); DecorField.shared.toys = ToyBook(); HopscotchLine.shared.prune(keeping: [])
        RoomLayout.apply(RoomCatalog.park); GameCamera.configurePark(); _ = GameCamera.refreshRoam(aspect: 440.0 / 956.0)
        let n = visitors + 1
        let lab = SocialTests.Lab(n: n, positions: ParkLayout.spots(count: n), quiet: false, seed: seed)
        for r in lab.rigs {
            r.sim.arenaCenter = GameCamera.arenaCenter; r.sim.arenaRadius = GameCamera.arenaRadius
            r.brain.anticsEnabled = true; r.brain.idleMood = .happy; r.brain.outingPlay = true; r.brain.parkVisitBegan()
        }
        // the player's Jelmiko is a first-visit one: it tells the pairing (ParkPlayTuning.firstVisit) through `parkFirstVisit`
        lab.rigs[0].brain.socialBook.parkFirst = true
        DecorField.shared.set(ParkToys.placed); DecorField.shared.toys.news.removeAll()
        var o = Out()
        var pts = [Float](repeating: 0, count: n)
        var started = Set<ObjectIdentifier>(), seen = Set<ObjectIdentifier>()
        let gain = ParkPlayTuning.friendGain * (ParkPlayTuning.firstVisitNew ? ParkPlayTuning.firstGainMul : 1)
        for tick in 0..<(60 * seconds) {
            lab.tick(watching: false); DecorField.shared.tick(dt: 1.0 / 60)
            let now = Float(tick + 1) / 60
            for r in lab.rigs { if let s = r.brain.social, s.end == nil, !seen.contains(ObjectIdentifier(s)) {
                seen.insert(ObjectIdentifier(s))
                if s.involves(0) { o.playerSessions += 1 } else { o.visitorOnly += 1 } } }
            let me = lab.rigs[0]
            for j in 1..<n {
                guard lab.brainGap(0, j) < ParkTuning.nearRadius else { continue }
                let before = ParkFriendLevel.of(pts[j])
                let closeness = FriendTuning.closeMul[before.rawValue]
                me.brain.socialBook.close[j] = closeness; lab.rigs[j].brain.socialBook.close[0] = closeness
                var rate = ParkTuning.pointsPerSecond * (1.0 / 60) * gain
                if let s = me.brain.social, s.end == nil, s.involves(j) {
                    if s.kind.isFriendly {
                        rate *= ParkTuning.friendlyMul
                        if started.insert(ObjectIdentifier(s)).inserted { pts[j] += ParkTuning.friendlyStartBonus * gain }
                    } else { rate *= ParkTuning.socialMul }
                }
                pts[j] += rate
                if pts[j] >= ParkTuning.friendAt, o.friendAt == .infinity { o.friendAt = now }
            }
            if o.friendAt.isFinite { break }
        }
        return o
    }

    private func med(_ a: [Float]) -> Float { let s = a.sorted(); return s.isEmpty ? 0 : s[s.count / 2] }

    func testSecondsToFirstFriend() {
        let env = ProcessInfo.processInfo.environment
        let n = Int(env["PFF_SEEDS"] ?? "10") ?? 10, secs = Int(env["PFF_SECS"] ?? "300") ?? 300, base = UInt64(env["PFF_BASE"] ?? "300") ?? 300
        let modes: [Bool] = (env["PFF_MODES"] ?? "new").split(separator: ",").map { $0 == "new" }
        var medNew: [Int: Float] = [:], worstNew: [Int: Float] = [:]
        for new in modes {
            ParkPlayTuning.firstVisitNew = new
            for v in [1, 2, 4] {
                var xs: [Float] = [], sess: [Int] = [], vis: [Int] = []
                for k in 0..<n { let o = run(seed: base + UInt64(k) * 17, visitors: v, seconds: secs); xs.append(min(o.friendAt, Float(secs))); sess.append(o.playerSessions); vis.append(o.visitorOnly)
                    print("[firstfriend] \(new ? "NEW" : "OLD") visitors \(v) seed \(base + UInt64(k) * 17): \(o.friendAt)") }
                print("[firstfriend] \(new ? "NEW" : "OLD") SUMMARY visitors \(v) | median \(med(xs)) mean \(xs.reduce(0, +) / Float(n)) worst \(xs.max() ?? 0) best \(xs.min() ?? 0) | not reached \(xs.filter { $0 >= Float(secs) }.count)/\(n) | player sessions \(sess.reduce(0, +)) visitor-only sessions \(vis.reduce(0, +))")
                if new { medNew[v] = med(xs); worstNew[v] = xs.max() }
            }
        }
        ParkPlayTuning.firstVisitNew = true
        if modes.last == true { for v in [1, 2, 4] { XCTAssertLessThanOrEqual(medNew[v] ?? 999, 75, "median seconds to first friend with \(v) visitors") } }
    }
}
