//
//  RosterCoverageTests.swift
//  NO SKIN IS EVER FORGOTTEN (owner 2026-12-02). One loop over 0..<JellyRoster.knownCount: every species must have a base name, a SpeciesInfo (lore, epithet, signature), a unique signature move in
//  row 1 that can actually start on it (the Roar family Teddy / Panda / Tiger is the one shared group), a rare-colour decision, a body look that renders, a hat / wear fit decision, a Park-visitor
//  decision and a Jelly Spring decision. The decisions are EXPLICIT lists below: a species in none of them (a new or forgotten skin) fails here, so nothing falls through silently.
//  Also pinned: rare / instance ids resolve to the base species and so get its move. One log line per species.
//

import XCTest
import simd
@testable import BobV1

@MainActor
final class RosterCoverageTests: XCTestCase {
    override func setUp() { super.setUp(); EmoteFeetTests.reset() }
    override func tearDown() { EmoteFeetTests.reset(); super.tearDown() }

    // MARK: the explicit decisions (add a species here, with its reason, or this test fails)

    /// Rare jewel-tone colour: the four originals each have one (JellyVariantBook.exclusives). Every special is classic-only BY RULE (AdoptionPrice: "a special never carries a rare colour";
    /// JellyCandidates.make classic: true for specials), so it needs no rare, and a rare id still resolves to its base species' move (below).
    static let rareDefined: Set<Int> = [0, 1, 2, 3]
    static let rareNone = "special: classic colour only by the Jelly Spring rule (a special never carries a rare colour)"

    /// Park visitors: the four originals come by kind; Teddy, Pearl, Panda and Tiger have their own visitors (specials need to be unlocked: ParkBook.pickCast).
    static let parkByKind: Set<Int> = [0, 1, 2, 3]
    static let parkSpecialVisitors: Set<Int> = [JellyRoster.teddyID, JellyRoster.pearlID, JellyRoster.pandaID, JellyRoster.tigerID]
    /// Not in the park pool (yet): the player's own Jelmiko of that species still plays there; no visitor of it exists.
    static let parkHeldBack: [Int: String] = {
        var d: [Int: String] = [:]
        for id in [JellyRoster.opalID, JellyRoster.mooID, JellyRoster.cottonCandyID, JellyRoster.goldID, JellyRoster.midnightID, JellyRoster.roseGoldID, JellyRoster.titaniumID] { d[id] = "launch special without a park visitor (the park shows only the player's own)" }
        for id in [9, 11, 14, 15, 16, 17, 20, 21, 22, 23, 24, 25, 26] { d[id] = "held back from 1.0 with the species" }
        d[JellyRoster.berryID] = "held back from 1.0: never for sale"
        return d
    }()

    /// Jelly Spring: on sale (the four starters + `SpeciesInfo.special`), or held back from 1.0 with a reason.
    static let springHeldBack: [Int: String] = {
        var d: [Int: String] = [:]
        for id in [9, 11, 14, 15, 16, 17, 20, 21, 22, 23, 24, 25, 26] { d[id] = "held back from 1.0: release 2-4 per update (project-held-back-specials)" }
        d[JellyRoster.berryID] = "held back: never for sale until the owner says"
        return d
    }()

    /// Wear / hat fit: decided by the species' feature (FeatureCompat.solve): each feature has its rule or the explicit default (a plain body).
    /// Matcha (species 2): row 1 is the Antenna shake signature, row 2 the Hover (owner 2026-12-03); the Big stretch stays in the general idle pool, just not listed.
    func testMatchaRowsAreAntennaShakeAndHover() {
        XCTAssertEqual(SpeciesInfo.of(2).moves.map(\.move), [.idle(.antennaShake), .idle(.alienHover), .idle(.sway)])
        XCTAssertTrue(IdleTable.anticWeights(.okay, base: [], music: false).contains { $0.kind == .stretch }, "the Big stretch idle is still in the pool")
    }

    static let fitByFeature: [JellyFeature: String] = [.none: "default: plain body, every hat sits on the crown", .spines: "Pip: spikes + tail rule", .daisy: "Matcha: antennas poke through hats",
                                                      .wings: "wings fold under back items", .ears: "bear ears: the ears hat rule"]

    // MARK: the loop

    func testEverySpeciesIsCovered() throws {
        XCTAssertEqual(JellyRoster.knownCount, 29, "the roster is 29 species: update the decision lists above (and the clips / moves) before this number changes")
        let pool = ParkPool.all()
        let poolSpecies = Set(pool.compactMap(\.species))
        let onSale = Set(SpeciesInfo.pages(includingSpecial: true))
        var byMove: [String: [Int]] = [:]
        var table: [String] = []
        for id in 0..<JellyRoster.knownCount {
            let tag = "species \(id)"
            // name + info
            XCTAssertTrue(JellyRoster.baseNames.indices.contains(id), "\(tag): a base name"); let name = JellyRoster.baseNames[id]
            XCTAssertFalse(name.isEmpty, tag)
            let info = SpeciesInfo.of(id)
            XCTAssertEqual(info.character, id, "\(tag): a SpeciesInfo entry (SpeciesInfo.of fell back to another)")
            XCTAssertFalse(info.lore.isEmpty, "\(tag) lore"); XCTAssertFalse(info.epithet.isEmpty, "\(tag) epithet"); XCTAssertFalse(info.signature.isEmpty, "\(tag) signature")
            XCTAssertFalse(info.about.isEmpty, "\(tag): About text (SkinAbout)")
            // signature move: row 1, unique, can start (also from a rare / instance id)
            let row = try XCTUnwrap(info.moves.first, "\(tag): moves")
            XCTAssertEqual(row.subtitle, "Signature move", "\(tag): row 1 is the signature move")
            XCTAssertLessThanOrEqual(info.moves.count, 3, "\(tag): at most three rows")
            byMove[String(describing: row.move), default: []].append(id)
            for sp in [id, JellyRoster.previewBase + id] {          // (a species id and a preview scratch instance of it: the rare / adopted ids resolve to the base species)
                XCTAssertEqual(JellyRoster.species(sp), id, "\(tag): \(sp) resolves to the base species")
                let r = WaveInterruptTests.rig(JellyRoster.feature(id)); r.brain.autonomy = false; r.brain.species = sp; r.brain.idleForced = true
                if case .idle(let k) = row.move {
                    if k == .tailWag { r.skinner.tailOn = true }
                    XCTAssertTrue(r.brain.idleStart(k, r.sim), "\(tag) (\(sp)): its signature move \(k) starts")
                } else { XCTFail("\(tag): row 1 is not an idle move") }
            }
            // rare colour decision
            let rare = Self.rareDefined.contains(id)
            if rare { XCTAssertTrue(JellyVariantBook.exclusives.indices.contains(id), "\(tag): a rare jewel tone") }
            else { XCTAssertTrue(id >= 4, "\(tag): a classic original must have a rare: \(Self.rareNone)") }
            // body look renders
            if id >= 4 { XCTAssertNotNil(JellyRoster.palette(id), "\(tag): a palette") }
            XCTAssertNotNil(Self.fitByFeature[JellyRoster.feature(id)], "\(tag): a wear / hat fit decision for feature \(JellyRoster.feature(id))")
            _ = FeatureCompat.solve(JellyRoster.feature(id), worn: [], spec: .shared)
            // park decision: exactly one
            let park: String = Self.parkByKind.contains(id) ? "by kind" : Self.parkSpecialVisitors.contains(id) ? "visitor" : (Self.parkHeldBack[id] != nil ? "held back" : "NONE")
            XCTAssertNotEqual(park, "NONE", "\(tag) \(name): no park-visitor decision (pool, or Self.parkHeldBack with a reason)")
            XCTAssertEqual(Self.parkSpecialVisitors.contains(id), poolSpecies.contains(id), "\(tag): the park pool and the explicit list disagree")
            if Self.parkByKind.contains(id) { XCTAssertTrue(pool.contains { $0.species == nil && $0.kind == id }, "\(tag): classic visitors of its kind") }
            XCTAssertFalse(Self.parkHeldBack[id] != nil && (Self.parkByKind.contains(id) || Self.parkSpecialVisitors.contains(id)), "\(tag): both held back and in the pool")
            // spring decision: exactly one
            let spring = onSale.contains(id) ? "on sale" : (Self.springHeldBack[id] != nil ? "held back" : "NONE")
            XCTAssertNotEqual(spring, "NONE", "\(tag) \(name): no Jelly Spring decision (on sale, or Self.springHeldBack)")
            XCTAssertFalse(onSale.contains(id) && Self.springHeldBack[id] != nil, "\(tag): both on sale and held back")
            table.append("\(id) \(name) | sig \"\(row.title)\" \(row.move) | rare \(rare ? "yes" : "classic-only") | park \(park) | spring \(spring) | fit \(JellyRoster.feature(id))")
        }
        print("[roster] 29 species:\n" + table.joined(separator: "\n"))
        // unique signature moves: the Roar family is the only shared group
        for (move, who) in byMove where who.count > 1 { XCTAssertEqual(Set(who), [JellyRoster.teddyID, JellyRoster.pandaID, JellyRoster.tigerID], "\(move) is shared by \(who) and it is not the Roar family") }
        XCTAssertEqual(byMove.filter { $0.value.count > 1 }.count, 1, "exactly one shared signature move (Roar)")
    }

    /// Every listed species in every decision list really exists (no stale ids).
    func testDecisionListsHaveNoStaleIds() {
        for id in Set(Self.parkHeldBack.keys).union(Self.springHeldBack.keys).union(Self.rareDefined).union(Self.parkSpecialVisitors).union(Self.parkByKind) { XCTAssertTrue((0..<JellyRoster.knownCount).contains(id), "stale id \(id)") }
    }
}
