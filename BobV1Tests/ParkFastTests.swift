import XCTest
@testable import BobV1

/// parkfast-r1 (owner 12-14, third ask: "Make them interact and become friends a little faster at the park"): a seeded measurement of the park lab over many seeds.
/// Numbers: seconds from the start of a visit to the first session, sessions per minute, seconds until a pair first reaches "friend" (the GameCare.tickFriends points formula, one pair), share of body-time not in a session.
@MainActor final class ParkFastTests: XCTestCase {
    struct Res { var first: Float = .infinity, sessions = 0, friendAt: Float = .infinity, palAt: Float = .infinity, aloneTicks = 0, totalTicks = 0, overlapTicks = 0, minGap: Float = .infinity, kinds = Set<String>(), maxSameRun = 0, allBusyTicks = 0, gaps: [Float] = [], pts300: [Float] = [] }

    private func run(seed: UInt64, seconds: Int, fast: Bool) -> Res {
        ParkPlayTuning.fasterNew = fast; ParkPlayTuning.friendlierNew = true
        DecorField.shared.clear(); DecorField.shared.toys = ToyBook(); HopscotchLine.shared.prune(keeping: [])
        RoomLayout.apply(RoomCatalog.park); GameCamera.configurePark(); _ = GameCamera.refreshRoam(aspect: 440.0 / 956.0)
        let starts: [SIMD2<Float>] = [SIMD2(-2.1, -1.35), SIMD2(-0.7, 0.2), SIMD2(0.4, -0.4)]
        let lab = SocialTests.Lab(n: 3, positions: starts, quiet: false, seed: seed)
        for r in lab.rigs {
            r.sim.arenaCenter = GameCamera.arenaCenter; r.sim.arenaRadius = GameCamera.arenaRadius
            r.brain.anticsEnabled = true; r.brain.idleMood = .happy; r.brain.outingPlay = true; r.brain.parkVisitBegan()
        }
        var lastEnd: [Float?] = [nil, nil, nil]
        DecorField.shared.set(ParkToys.placed); DecorField.shared.toys.news.removeAll()
        var t = Res()
        var kept: [SocialSession] = [], seen: [ObjectIdentifier?] = [nil, nil, nil]
        var pts: [Float] = [0, 0, 0], friendlyStarted = Set<ObjectIdentifier>()
        let pairs = [(0, 1), (0, 2), (1, 2)]
        let gain: Float = ParkPlayTuning.friendlierNew ? ParkPlayTuning.friendGainMul : 1
        var lastKind: [Int: SocialKind] = [:], run = 0
        for tick in 0..<(60 * seconds) {
            lab.tick(watching: false); DecorField.shared.tick(dt: 1.0 / 60)
            let now = Float(tick + 1) / 60
            if lab.rigs.allSatisfy({ $0.brain.social != nil && $0.brain.social?.end == nil }) { t.allBusyTicks += 1 }
            for (i, r) in lab.rigs.enumerated() {
                t.totalTicks += 1
                guard let s = r.brain.social, s.end == nil else { if seen[i] != nil { lastEnd[i] = now }; seen[i] = nil; t.aloneTicks += 1; continue }
                if seen[i] == nil, let e = lastEnd[i] { t.gaps.append(now - e); lastEnd[i] = nil }
                let id = ObjectIdentifier(s)
                if seen[i] != id, !kept.contains(where: { $0 === s }) {
                    kept.append(s); t.sessions += 1; t.kinds.insert(s.kind.rawValue)
                    if t.first == .infinity { t.first = now }
                    if !s.kind.isGroup { let key = min(s.idA, s.idB) * 10 + max(s.idA, s.idB); if lastKind[key] == s.kind { run += 1; t.maxSameRun = max(t.maxSameRun, run) } else { lastKind[key] = s.kind; run = 0 } }
                }
                seen[i] = id
            }
            for (p, (i, j)) in pairs.enumerated() {
                t.minGap = min(t.minGap, lab.brainGap(i, j)); if lab.brainGap(i, j) < 0.5 { t.overlapTicks += 1 }
                guard lab.brainGap(i, j) < ParkTuning.nearRadius else { continue }
                var rate = ParkTuning.pointsPerSecond * (1.0 / 60) * gain
                if let s = lab.rigs[i].brain.social, s.end == nil, s.involves(lab.rigs[j].brain.steerID) {
                    if s.kind.isFriendly {
                        rate *= ParkTuning.friendlyMul
                        if friendlyStarted.insert(ObjectIdentifier(s)).inserted { pts[p] += ParkTuning.friendlyStartBonus * gain }
                    } else { rate *= ParkTuning.socialMul }
                }
                pts[p] += rate
                if pts[p] >= ParkTuning.palAt, t.palAt == .infinity { t.palAt = now }
                if pts[p] >= ParkTuning.friendAt, t.friendAt == .infinity { t.friendAt = now }
            }
            if tick + 1 == 300 * 60 { t.pts300 = pts }
        }
        return t
    }

    private func med(_ a: [Float]) -> Float { let s = a.sorted(); return s.isEmpty ? 0 : s[s.count / 2] }

    func testParkSpeedOverSeeds() {
        defer { ParkPlayTuning.fasterNew = true }
        let env = ProcessInfo.processInfo.environment
        let n = Int(env["PFAST_SEEDS"] ?? "8") ?? 8, secs = Int(env["PFAST_SECS"] ?? "420") ?? 420, base = UInt64(env["PFAST_BASE"] ?? "100") ?? 100
        for fast in [false, true] {
            var rs: [Res] = []
            for k in 0..<n { let r = run(seed: base + UInt64(k) * 13, seconds: secs, fast: fast); rs.append(r)
                print("[parkfast] \(fast ? "NEW" : "OLD") seed \(base + UInt64(k) * 13): first \(r.first) sessions \(r.sessions) pal \(r.palAt) friend \(r.friendAt) alone \(Float(r.aloneTicks) / Float(max(1, r.totalTicks))) overlap \(r.overlapTicks) minGap \(r.minGap) kinds \(r.kinds.count) sameRun \(r.maxSameRun) pts300 \(r.pts300.map { Int($0) })") }
            let cap = Float(secs)
            let firsts = rs.map { min($0.first, cap) }, friends = rs.map { min($0.friendAt, cap) }, pals = rs.map { min($0.palAt, cap) }
            let perMin = Float(rs.map { $0.sessions }.reduce(0, +)) / Float(n) / (Float(secs) / 60)
            let ticks = Float(max(1, rs.map { $0.totalTicks }.reduce(0, +)))
            let alone = Float(rs.map { $0.aloneTicks }.reduce(0, +)) / ticks
            let gaps = rs.flatMap { $0.gaps }
            let p300 = rs.flatMap { $0.pts300 }
            print("[parkfast] \(fast ? "NEW" : "OLD") SUMMARY seeds \(n) secs \(secs) | first median \(med(firsts)) mean \(firsts.reduce(0, +) / Float(n)) | sessions/min \(perMin) | pal median \(med(pals)) | friends median \(med(friends)) reached \(rs.filter { $0.friendAt.isFinite }.count)/\(n) | alone \(alone) | allBusy \(Float(rs.map { $0.allBusyTicks }.reduce(0, +)) * 3 / ticks) | own-gap median \(med(gaps)) min \(gaps.min() ?? 0) | pts@300s median \(med(p300)) mean \(p300.reduce(0, +) / Float(max(1, p300.count))) | overlapTicks \(rs.map { $0.overlapTicks }.reduce(0, +)) minGap \(rs.map { $0.minGap }.min() ?? 0) maxSameRun \(rs.map { $0.maxSameRun }.max() ?? 0)")
        }
    }
}
