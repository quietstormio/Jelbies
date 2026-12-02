//
//  ShowRivalOutfitTests.swift
//  show-rivals-dress-r1: a rival's outfit is a real set of catalogue pieces whose own match is the number she is scored with.
//

import XCTest
@testable import BobV1

final class ShowRivalOutfitTests: XCTestCase {
    private let days = [20261201, 20261202, 20261203, 20261204, 20261205, 20261206, 20261207, 20261208, 20261209, 20261210, 20270115, 20270320]

    /// Every value the catalogue can make for a rank and theme (each scored slot empty or one of the tiers it has a piece of), independent of the picker.
    private func reachable(_ rank: ShowRank, _ theme: ShowTheme) -> [Float] {
        var sums: [Float] = [0]
        for s in rank.slotOrder {
            var tiers: [Float] = [0]
            for f in [Float(0.15), 0.5, 1] where ShowRivalOutfit.pool(s).contains(where: { theme.match($0.tags) == f }) { tiers.append(f) }
            sums = sums.flatMap { a in tiers.map { a + $0 } }
        }
        return sums.map { min(1, $0 / Float(rank.slots)) }
    }

    func testDerivedOutfitIsTheClosestTheCatalogueCanMake() {
        var worst: Float = 0, over = 0, total = 0
        for rank in ShowRank.allCases { for theme in ShowTheme.allCases {
            let reach = reachable(rank, theme)
            for persona in ShowPersona.allCases { for seed in 0..<20 {
                for target in stride(from: Float(0), through: 1, by: 0.05) {
                    let o = ShowRivalOutfit.derive(target: target, persona: persona, rank: rank, theme: theme, seed: UInt64(seed + 1))
                    let s = ShowRivalOutfit.score(o, rank: rank, theme: theme)
                    let err = abs(s - target), best = reach.map { abs($0 - target) }.min() ?? 0
                    XCTAssertLessThanOrEqual(err, best + 0.011, "\(rank) \(theme) target \(target): \(s) is not the closest (\(best) away is possible)")
                    worst = max(worst, err); total += 1
                    if err > 0.1 { over += 1 }
                    XCTAssertTrue(Set(o.keys).isSubset(of: Set(rank.slotOrder)), "only the rank's scored slots are dressed")
                    for (slot, look) in o { XCTAssertEqual(look.slot, slot) }
                }
            } }
        } }
        print("[rival-outfit] targets \(total), worst error \(worst), over 0.1: \(over) (the catalogue's granularity: Puddle has two slots)")
    }

    func testRivalsAreDressedAndScoredByWhatTheyWear() {
        var shifts: [ShowRank: [Float]] = [:]
        for rank in ShowRank.allCases { for day in days { for first in [false, true] {
            let theme = ShowSchedule.theme(dayKey: day)
            for r in ShowRivalSource.rivals(dayKey: day, rank: rank, theme: theme, firstShow: first) {
                XCTAssertEqual(r.stats.outfit, ShowRivalOutfit.score(r.outfit, rank: rank, theme: theme), accuracy: 1e-5, "the score used IS the worn outfit's")
                let reach = ShowRivalOutfit.score(ShowRivalOutfit.derive(target: 1, persona: r.persona, rank: rank, theme: theme, seed: 1), rank: rank, theme: theme)
                XCTAssertLessThanOrEqual(abs(r.stats.outfit - min(r.outfitTarget, reach)), 0.1, "\(r.name) \(rank) \(theme)")
                XCTAssertEqual(r.scores.look, ShowScoring.look(outfit: r.stats.outfit, main: r.stats.main, friend: r.stats.friend, glow: r.stats.glow, dirt: 0), accuracy: 1e-4)
                shifts[rank, default: []].append(40 * (r.stats.outfit - r.outfitTarget))
                XCTAssertFalse(r.outfit.isEmpty || r.outfitTarget < 0.1, "a rival with an outfit number wears something")
            }
        } } }
        var report = ""
        for rank in ShowRank.allCases { let v = shifts[rank] ?? []; report += String(format: "%@ look shift mean %+.2f, max abs %.2f, over %d rivals\n", rank.title, v.reduce(0, +) / Float(max(v.count, 1)), v.map { abs($0) }.max() ?? 0, v.count) }
        try? report.write(toFile: "/tmp/rival_outfit_shift.txt", atomically: true, encoding: .utf8)
        XCTContext.runActivity(named: report) { _ in }
    }

    func testDeterministicAndPoserIsBestDressed() {
        let a = ShowRivalSource.rivals(dayKey: 20261202, rank: .ocean, theme: .coolCats)
        let b = ShowRivalSource.rivals(dayKey: 20261202, rank: .ocean, theme: .coolCats)
        XCTAssertEqual(a, b)
        var poser = 0, other = 0, n = 0
        for rank in ShowRank.allCases { for day in days { for r in ShowRivalSource.rivals(dayKey: day, rank: rank, theme: ShowSchedule.theme(dayKey: day)) {
            if r.persona == .poser { poser += r.outfit.count } else { other += r.outfit.count }; n += 1
        } } }
        XCTAssertGreaterThanOrEqual(Double(poser) / Double(n / 3), Double(other) / Double(n * 2 / 3), "the Poser wears at least as many pieces")
    }

    func testPoolIsSoldAndNeverTheMedal() {
        for s in WearSlot.allCases { for l in ShowRivalOutfit.pool(s) { XCTAssertNotEqual(l, .medalGold); XCTAssertFalse(WearLook.retired.contains(l)); XCTAssertFalse(WearLook.unlisted.contains(l)) } }
    }
}
