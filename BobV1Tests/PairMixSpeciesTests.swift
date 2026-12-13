//
//  PairMixSpeciesTests.swift
//  emote-mix-r2: the gap check of the four 11-20 pair kinds (orbit, upDown, jumpTurns, spinTogether) over ALL 27 species (ids 0..<27, enumerated, never a sale list): every species is in the cast twice
//  (with the next id and with the id 13 further on), plus Matcha (2, the antenna one) with Teddy (4) both ways. Rows to TEST_RUNNER_PAIR_OUT/table_species.tsv. Skins never overlap (>= 0), the kind runs to its end.
//

import XCTest
@testable import BobV1

@MainActor
final class PairMixSpeciesTests: XCTestCase {
    override func setUp() { super.setUp(); PairProbe.setUpGlobals() }
    override func tearDown() { PairProbe.tearDownGlobals(); super.tearDown() }

    static func row(_ r: PairProbe.Result) -> String {
        let ph = r.perf
        let travel = ph.isEmpty ? 0 : (ph.map { $0.sepRoot }.max() ?? 0) - (ph.map { $0.sepRoot }.min() ?? 0)
        let worst = r.samples.min { $0.skin < $1.skin }
        let at = worst.map { String(format: "t%.1f/ph%d", $0.t, $0.phase) } ?? "-"
        let c = PairDistinctTests.cm
        return [r.kind, r.cast, "\(r.started)", "\(r.completed)", String(format: "%.1f", r.seconds), c(r.minSkinPerf), c(r.minSkin), c(r.minBody), c(r.minArmArmPerf), c(r.minArmLevelPerf), c(r.minHeadPerf),
                String(format: "%.0f", travel * 100), r.touchGaps.map { c($0) }.joined(separator: ","), r.sounds.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value)" }.joined(separator: ","),
                r.haps.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value)" }.joined(separator: ","), "\(r.hearts)", at].joined(separator: "\t")
    }

    func testFourKindsAllSpecies() {
        var rows = [PairDistinctTests.header + "\tfootSlide_cm"]
        var casts: [(String, [Int])] = []
        for i in 0..<27 { casts.append(("s\(i)+s\((i + 1) % 27)", [i, (i + 1) % 27])); casts.append(("s\(i)+s\((i + 13) % 27)", [i, (i + 13) % 27])) }
        casts.append(("Matcha+Teddy", [2, 4])); casts.append(("Teddy+Matcha", [4, 2]))
        var fails: [String] = []
        let only = (ProcessInfo.processInfo.environment["PAIR_KINDS"] ?? "").split(separator: ",").map(String.init)          // (optional: a comma list of kinds, default all four)
        for k in SocialKind.newPair where only.isEmpty || only.contains(k.rawValue) { for c in casts {
            NSLog("[pairmix] begin %@ %@", k.rawValue, c.0)
            let r = PairProbe.run(kind: k, cast: c.1, castName: c.0, maxSec: 45, bySpecies: true)
            PairProbe.tearDownGlobals()
            rows.append(Self.row(r) + String(format: "\t%.1f", r.footSlide * 100))
            let tag = "\(k.rawValue) \(c.0)"
            NSLog("[pairmix] done %@ started=%d completed=%d skin=%.1f", tag, r.started ? 1 : 0, r.completed ? 1 : 0, r.minSkin * 100)
            if !(r.started && r.completed) { fails.append("\(tag): did not run to its end") }
            if r.minSkin < 0 { fails.append("\(tag): skins overlap \(r.minSkin * 100) cm") }
        } }
        if let dir = ProcessInfo.processInfo.environment["PAIR_OUT"], !dir.isEmpty {
            try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
            try? rows.joined(separator: "\n").write(toFile: dir + "/table_species.tsv", atomically: true, encoding: .utf8)
        }
        XCTAssertTrue(fails.isEmpty, fails.prefix(40).joined(separator: "\n"))
    }
}
