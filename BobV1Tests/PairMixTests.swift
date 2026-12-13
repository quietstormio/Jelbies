//
//  PairMixTests.swift
//  emote-mix-r2 (PairMix.swift): the look-alike family never starts twice within 6 pair sessions of a room (also at maximum closeness and when grumpy), orbit is picked,
//  upDown / jumpTurns / spinTogether are at weight 0, and with the old switch the table is today's (none of the four, no limit).
//  A long seeded pick sequence runs the same table steps as `socialMaybeStart` (base row, `socialPlayWeights`, no-repeat filter, `varietyScaleSocial`, `pairMixLimit`, weighted draw, `newSession`).
//

import XCTest
@testable import BobV1

@MainActor
final class PairMixTests: XCTestCase {
    private var savedOld = false
    /// The sessions of the last `run` where the limit found nothing left and the old table was used (the rule gives way there by design).
    private var fallbackAt: Set<Int> = []
    override func setUp() { super.setUp(); savedOld = PairMix.old }
    override func tearDown() { PairMix.old = savedOld; super.tearDown() }

    private func room(_ n: Int, close: Float, mood: IdleMood) -> [BlobBrain] {
        let bs = (0..<n).map { i -> BlobBrain in
            let b = BlobBrain(); b.steerID = 100 + i; b.anticsEnabled = true; b.idleMood = mood; b.seed = 77 &+ UInt64(i) * 13
            b.feature = [.none, .spines, .wings][i % 3]
            return b
        }
        for b in bs { b.socialOthers = { [unowned b] in bs.filter { $0 !== b } } }
        for a in bs { for o in bs where o !== a { a.socialBook.close[o.steerID] = close } }
        return bs
    }

    private func table(_ a: BlobBrain, _ o: BlobBrain, others: [BlobBrain]) -> [(SocialKind, Float)] {
        let grumpy = a.idleMood == .grumpy || o.idleMood == .grumpy
        var w: [(SocialKind, Float)] = [(.boop, 0.6), (.follow, 2), (.squabble, grumpy ? SocialTuning.squabbleGrumpy : SocialTuning.squabbleBase)]
        w = a.socialPlayWeights(base: w, partner: o, others: others, grumpy: grumpy)
        let recent = Set((a.socialBook.recentWith[o.steerID] ?? []) + (o.socialBook.recentWith[a.steerID] ?? []))
        let kept = w.filter { !recent.contains($0.0) }
        if kept.count >= 4 { w = kept } else if let last = a.socialBook.lastKind { w.removeAll { $0.0 == last } }
        a.varietyScaleSocial(&w, partner: o)
        return w
    }

    /// Runs `n` pair-session starts in the room; returns the kinds in order.
    private func run(_ bs: [BlobBrain], n: Int, limit: Bool) -> [SocialKind] {
        var seq: [SocialKind] = []
        var clock: Float = 0
        fallbackAt = []
        for step in 0..<n {
            let a = bs[step % bs.count], o = bs[(step + 1 + (step / bs.count) % (bs.count - 1)) % bs.count]
            clock += 20
            for b in bs { b.variety.now = clock }
            var w = table(a, o, others: bs.filter { $0 !== a })
            let fb0 = PairMix.fallbacks
            if limit { a.pairMixLimit(&w) }
            if PairMix.fallbacks > fb0 { fallbackAt.insert(step) }
            let total = w.reduce(0) { $0 + $1.1 }
            var x = a.rand() * total
            var kind = w[0].0
            for (k, wt) in w { if x < wt { kind = k; break }; x -= wt }
            a.socialBook.lastKind = kind
            for (p, q) in [(a, o), (o, a)] { var r = p.socialBook.recentWith[q.steerID] ?? []; r.append(kind); p.socialBook.recentWith[q.steerID] = Array(r.suffix(3)) }
            _ = a.newSession(kind, with: o, duration: 0)
            a.varietyNoteSocial(kind, with: o)
            a.social = nil; o.social = nil
            seq.append(kind)
        }
        return seq
    }

    private func checkSpacing(_ seq: [SocialKind], _ tag: String) {
        var last = -100
        for (i, k) in seq.enumerated() where PairMix.family.contains(k) {
            if fallbackAt.contains(i) { last = i; continue }          // (the limit found nothing else to pick: today's table, by design)
            XCTAssertGreaterThanOrEqual(i - last, 6, "\(tag): family kind \(k) at session \(i) after one at \(last)")
            last = i
        }
    }

    func testFamilyAtMostOnceInSixPairSessions() {
        PairMix.old = false
        for (n, close, mood, tag) in [(3, Float(1), IdleMood.happy, "three happy"), (3, 2.1, .happy, "three, closeness max"), (3, 2.1, .grumpy, "three grumpy, closeness max"), (2, 1, .happy, "two happy"), (2, 2.1, .grumpy, "two grumpy max")] {
            let bs = room(n, close: close, mood: mood)
            let seq = run(bs, n: 1500, limit: true)
            checkSpacing(seq, tag)
            let fam = seq.filter { PairMix.family.contains($0) }.count
            NSLog("[pairmix-test] %@: family %d of 1500, fallbacks %d", tag, fam, fallbackAt.count)
            XCTAssertGreaterThan(fam, 50, "\(tag): the family still runs (\(fam) of 1500)")
            XCTAssertLessThanOrEqual(Double(fam - fallbackAt.count) / 1500, 1.0 / 6 + 0.001, "\(tag): family share at most 1 in 6")
            // without the limit the same room breaks the rule (the test can fail)
            let bs2 = room(n, close: close, mood: mood)
            let free = run(bs2, n: 600, limit: false)
            var broke = false; var l = -100
            for (i, k) in free.enumerated() where PairMix.family.contains(k) { if i - l < 6 { broke = true }; l = i }
            XCTAssertTrue(broke, "\(tag): control: without the limit the family does come twice within 6")
        }
    }

    /// EM2c: the pick table WHILE the family is blocked, for two new friends (closeness 0.55) and two close friends (2.1), happy and grumpy, two or three at home: which kinds are left (weight > 0) and their shares.
    /// Fresh pair (no recent kinds, nothing recovering); plus over a long sequence the fewest kinds left at any blocked pick and how often the fallback fired. Prints `[pairmix-table]` lines; asserts only that something is left.
    func testTablesWhileBlocked() {
        PairMix.old = false
        for (n, close, mood) in [(3, Float(0.55), IdleMood.happy), (3, 0.55, .grumpy), (3, 2.1, .happy), (3, 2.1, .grumpy), (2, 0.55, .happy), (2, 0.55, .grumpy), (2, 2.1, .happy), (2, 2.1, .grumpy)] {
            let bs = room(n, close: close, mood: mood)
            let a = bs[0], o = bs[1]
            var w = table(a, o, others: bs.filter { $0 !== a })
            _ = a.newSession(.nuzzle, with: o, duration: 0); a.social = nil; o.social = nil          // a family start: now blocked
            w = table(a, o, others: bs.filter { $0 !== a })
            a.socialBook.lastKind = nil; o.socialBook.lastKind = nil; a.socialBook.recentWith = [:]; o.socialBook.recentWith = [:]
            w = table(a, o, others: bs.filter { $0 !== a })
            XCTAssertTrue(a.pairMixFamilyBlocked())
            a.pairMixLimit(&w)
            let tot = w.reduce(0) { $0 + $1.1 }
            let left = w.filter { $0.1 > 0 }.sorted { $0.1 > $1.1 }
            NSLog("[pairmix-table] %d at home, closeness %.2f, %@: %d kinds left: %@", n, close, mood == .grumpy ? "grumpy" : "happy", left.count, left.map { String(format: "%@ %.0f%%", $0.0.rawValue, 100 * $0.1 / max(tot, 0.0001)) }.joined(separator: ", "))
            XCTAssertGreaterThan(left.count, 0)
            let bs2 = room(n, close: close, mood: mood)
            _ = run(bs2, n: 1500, limit: true)
            NSLog("[pairmix-table] %d at home, closeness %.2f, %@: over 1500 picks the fallback fired %d times", n, close, mood == .grumpy ? "grumpy" : "happy", fallbackAt.count)
        }
    }

    func testRosterChangeResetsTheCount() {
        PairMix.old = false
        let bs = room(3, close: 1, mood: .happy)
        _ = bs[0].newSession(.nuzzle, with: bs[1], duration: 0); bs[0].social = nil; bs[1].social = nil
        XCTAssertTrue(bs[0].pairMixFamilyBlocked(), "family blocked right after a family start")
        let two = room(2, close: 1, mood: .happy)
        two[0].socialBook = bs[0].socialBook          // carries the mirrored counters and the old room key
        XCTAssertFalse(two[0].pairMixFamilyBlocked(), "a different roster starts a new count")
    }

    func testFourKindsAndTheOldSwitch() {
        let bs = room(3, close: 1, mood: .happy)
        let a = bs[0], o = bs[1]
        PairMix.old = true
        let old = table(a, o, others: [bs[2]])
        for k in SocialKind.newPair { XCTAssertFalse(old.contains { $0.0 == k }, "old switch: \(k) is not in the table") }
        var lim = old; a.pairMixLimit(&lim)
        XCTAssertEqual(lim.map { $0.1 }, old.map { $0.1 }, "old switch: no limit")
        PairMix.old = false
        let new = table(a, o, others: [bs[2]])
        XCTAssertEqual(new.filter { !SocialKind.newPair.contains($0.0) }.map { "\($0.0.rawValue)=\($0.1)" }, old.map { "\($0.0.rawValue)=\($0.1)" }, "the new table is today's plus the restored rows, nothing else changes")
        var raw: [(SocialKind, Float)] = []
        a.socialFriendWeights(into: &raw, partner: o, grumpy: false, night: 0, fastOK: true)
        XCTAssertEqual(raw.first { $0.0 == .orbit }?.1 ?? 0, 1.3, accuracy: 0.001, "orbit in the pick table at 1.3 (housemates, happy)"); XCTAssertNotNil(new.first { $0.0 == .orbit }, "orbit survives to the final table")
        XCTAssertNil(new.first { $0.0 == .upDown }, "upDown stays out (12-09 decision)")
        XCTAssertNil(new.first { $0.0 == .jumpTurns }, "jumpTurns stays out until proven")
        XCTAssertNil(new.first { $0.0 == .spinTogether }, "spinTogether stays out until proven")
        // each restored kind is really picked in a long sequence
        let seq = run(room(3, close: 1, mood: .happy), n: 1500, limit: true)
        XCTAssertGreaterThan(seq.filter { $0 == .orbit }.count, 20, "orbit is picked")
        for k in [SocialKind.upDown, .jumpTurns, .spinTogether] { XCTAssertEqual(seq.filter { $0 == k }.count, 0, "\(k) is never picked by the table") }
        // no animal-free anticsEnabled: the table at the Park-less / lab brain (no variety layer) is unchanged
        a.anticsEnabled = false
        var w: [(SocialKind, Float)] = []
        a.socialFriendWeights(into: &w, partner: o, grumpy: false, night: 0, fastOK: true)
        for k in SocialKind.newPair { XCTAssertFalse(w.contains { $0.0 == k }, "no variety layer: \(k) is not picked") }
    }
}
