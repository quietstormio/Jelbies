//
//  SignatureMoveTests.swift
//  Wave 1 of the species signature moves (BlobBrain+SigMoves.swift): Pearl's Pearly wings, Opal's Rainbow glow, Moomoo's Patchy jiggle, Goldie's Golden gleam, Stargazer's Moonlit sway and Sugar Cloud's
//  Candy swirl. Each is its species' own (the brain refuses it for everyone else, no mood table / treat slot carries it for another), sits first in that species' Tricks tab as "Signature move" with the
//  old shared row (Sway / Twirl) below, runs 2-5 s on planted feet, and shows what it promises (wings fanned, a body effect, a jiggle, arms, sparkles) and PLAYS an existing sound.
//

import XCTest
import simd
import QuartzCore
@testable import BobV1

@MainActor
final class SignatureMoveTests: XCTestCase {
    override func setUp() { super.setUp(); EmoteFeetTests.reset() }
    override func tearDown() { EmoteFeetTests.reset(); super.tearDown() }

    private func rig(_ species: Int) -> MotionRig {
        let r = WaveInterruptTests.rig(JellyRoster.feature(species))
        r.brain.autonomy = false
        r.brain.species = species
        return r
    }

    static let all: [(kind: IdleKind, species: Int, title: String)] = [
        (.pearlyWings, JellyRoster.pearlID, "Pearly wings"), (.rainbowGlow, JellyRoster.opalID, "Rainbow glow"), (.puddingJiggle, JellyRoster.mooID, "Patchy jiggle"),
        (.goldenGleam, JellyRoster.goldID, "Golden gleam"), (.moonlitSway, JellyRoster.midnightID, "Moonlit sway"), (.candySwirl, JellyRoster.cottonCandyID, "Candy swirl"),
        (.antennaShake, 2, "Antenna shake"), (.roseGleam, JellyRoster.roseGoldID, "Rose gleam")]          // (Rose Gold: Goldie's gleam under its own kind)
    /// Wave 2 (the held-back specials) and Berry: kind, species, title, FxSweep mode (0 = none), sparkle style (0 = none).
    static let wave2: [(kind: IdleKind, species: Int, title: String, fx: Int, style: Int)] = [
        (.cosySnuggle, JellyRoster.cocoaID, "Cosy snuggle", 14, 5), (.rosyBlush, JellyRoster.blushID, "Rosy blush", 13, 6), (.sunsetGlow, JellyRoster.sunsetID, "Sunset glow", 5, 0),
        (.tideSway, JellyRoster.oceanID, "Tide sway", 6, 8), (.lagoonGlow, JellyRoster.lagoonID, "Lagoon glow", 7, 17), (.ribbonSwirl, JellyRoster.marbleID, "Ribbon swirl", 8, 9),
        (.mirrorShine, JellyRoster.silverID, "Mirror shine", 9, 10), (.rubyGlow, JellyRoster.rubyID, "Ruby glow", 10, 11), (.zestyBounce, JellyRoster.lemonLimeID, "Fizzy bounce", 0, 16),
        (.cloverLuck, JellyRoster.emeraldID, "Clover glow", 15, 12), (.sapphireGlow, JellyRoster.sapphireID, "Sapphire glow", 11, 13), (.daydreamFloat, JellyRoster.amethystID, "Daydream glow", 16, 14),
        (.pennyShine, JellyRoster.bronzeID, "Penny shine", 12, 15), (.berryBloom, JellyRoster.berryID, "Berry bloom", 17, 18), (.blueFlash, 0, "Blue flash", 18, 0),
        (.titaniumShine, JellyRoster.titaniumID, "Titanium shine", 9, 10)]          // (Titanium: Silver's mirror shine under its own kind)
    /// Matcha's second row (owner 2026-12-03: "the big stretch is boring"): not a first-row signature, so it is kept out of `everything` (whose rows are checked as row 1).
    static let hoverMove: (kind: IdleKind, species: Int, title: String) = (.alienHover, 2, "Hover")
    static var everything: [(kind: IdleKind, species: Int, title: String)] { all + wave2.map { ($0.kind, $0.species, $0.title) } }
    /// The kind that actually runs: Fizzy's zesty bounce is the existing happy bounce under the species guard.
    static func runKind(_ k: IdleKind) -> IdleKind { k == .zestyBounce ? .bounce : k }

    func testOnlyTheOwnerCanPlayEachMove() {
        XCTAssertEqual(SigMoves.owner.count, 23)
        for m in Self.everything + [Self.hoverMove] {
            XCTAssertEqual(SigMoves.owner[m.kind], m.species)
            for sp in [0, 1, 3, 4, 5, 7, 8, 12, m.species, (m.species + 1) % JellyRoster.knownCount] {          // (a spread of species: the starters, the bears, Pearl and all the wave-1 six, a few more specials)
                let r = rig(sp)
                r.brain.idleForced = true
                let ok = r.brain.idleStart(m.kind, r.sim)
                XCTAssertEqual(ok, sp == m.species, "\(m.kind) for species \(sp)")
                if sp != m.species { XCTAssertNil(r.brain.idleState.kind); XCTAssertEqual(r.brain.varietyScale(m.kind), 0, "species \(sp) never picks \(m.kind)") }
            }
            let unknown = rig(m.species); unknown.brain.species = -1; unknown.brain.idleForced = true
            XCTAssertFalse(unknown.brain.idleStart(m.kind, unknown.sim), "a brain that was never told its species refuses \(m.kind)")
        }
        for mood in [IdleMood.happy, .okay, .grumpy] {
            for m in Self.everything {
                XCTAssertFalse(IdleTable.weights(mood).contains { $0.kind == m.kind }); XCTAssertFalse(IdleTable.treatWeights(mood).contains { $0.kind == m.kind })
                XCTAssertFalse(IdleTable.anticWeights(mood, base: [], music: true).contains { $0.kind == m.kind })
            }
        }
    }

    /// Owner 2026-12-04: "why do they all have happy hops ... some two moves, some three, some one." No species lists the generic hop; the counts vary; the idle scheduler draws from the same page.
    func testSpecialMovesVaryAndNoHappyHop() {
        var counts = Set<Int>()
        for id in 0..<JellyRoster.knownCount {
            let info = SpeciesInfo.of(id); XCTAssertEqual(info.character, id)
            XCTAssertFalse(info.moves.isEmpty, info.name); XCTAssertLessThanOrEqual(info.moves.count, 3, info.name)
            XCTAssertFalse(info.moves.contains { $0.move == .hop || $0.title.lowercased().contains("happy hop") }, "\(info.name) lists the generic hop")
            counts.insert(info.moves.count)
            let listed = info.moves.compactMap { m -> IdleKind? in if case .idle(let k) = m.move, SigMoves.allSig.contains(k) { return k }; return nil }
            XCTAssertEqual(Set(SigMoves.autoKinds(species: id, canRoar: true)), Set(listed), "\(info.name): the scheduler and the tab agree")
            if id != 3 { XCTAssertFalse(listed.isEmpty, "\(info.name): a signature move to play on its own") }          // (Taro's Flutter hop has its own urge clock, BlobBrain+FlapHop.swift)
        }
        XCTAssertEqual(counts, [1, 2, 3])
    }

    func testRowsFirstWithSignatureSubtitleAndOldRowBelow() {
        for m in Self.everything {
            let info = SpeciesInfo.of(m.species)
            if m.kind != .antennaShake { XCTAssertEqual(info.signature, m.title, "\(info.name): the row title is the species' signature string") }          // (Matcha's species line is "Antennas"; its row is the owner's "Antenna shake")
            XCTAssertEqual(info.moves[0].title, m.title); XCTAssertEqual(info.moves[0].subtitle, "Signature move"); XCTAssertEqual(info.moves[0].move, .idle(m.kind))
            XCTAssertLessThanOrEqual(info.moves.count, 3, "\(info.name): the Tricks tab holds three rows")
            for other in SpeciesInfo.all where other.character != m.species { XCTAssertFalse(other.moves.contains { $0.move == .idle(m.kind) }, "\(other.name) has \(m.kind)") }
            for row in info.moves.dropFirst() { XCTAssertNotEqual(row.subtitle, "Signature move", "\(info.name): \(row.title) is not a signature row") }
        }
        XCTAssertEqual(SpeciesInfo.of(JellyRoster.mooID).moves.map(\.title), ["Patchy jiggle"])
        XCTAssertEqual(SpeciesInfo.of(JellyRoster.midnightID).moves.map(\.title), ["Moonlit sway"])
        for id in [JellyRoster.opalID, JellyRoster.goldID, JellyRoster.cottonCandyID] {
            let mv = SpeciesInfo.of(id).moves; XCTAssertEqual(mv[1].title, "Twirl"); XCTAssertEqual(mv[1].subtitle, "A dreamy spin")
        }
        XCTAssertEqual(SpeciesInfo.of(0).moves.map(\.title), ["Blue flash", "Side-eye"]); XCTAssertEqual(SpeciesInfo.of(0).moves[1].move, .idle(.look))
        XCTAssertEqual(SpeciesInfo.of(JellyRoster.lemonLimeID).moves[0].title, "Fizzy bounce")
        XCTAssertEqual(SpeciesInfo.of(2).moves.map(\.title), ["Antenna shake", "Hover", "Sleepy sway"]); XCTAssertEqual(SpeciesInfo.of(2).moves[1].subtitle, "Lifts off for a moment"); XCTAssertEqual(SpeciesInfo.of(2).moves[1].move, .idle(.alienHover))
        XCTAssertEqual(SpeciesInfo.of(JellyRoster.pearlID).moves.map(\.title), ["Pearly wings", "Flutter hop", "Twirl"])
        // Pearl's old shared row stays below, plain: Flutter hop is Taro's signature alone now
        XCTAssertEqual(SpeciesInfo.of(3).moves[0].move, .idle(.flapHop)); XCTAssertEqual(SpeciesInfo.of(3).moves[0].subtitle, "Signature move")
        XCTAssertEqual(SpeciesInfo.of(JellyRoster.pearlID).moves[1].move, .idle(.flapHop)); XCTAssertEqual(SpeciesInfo.of(JellyRoster.pearlID).moves[1].subtitle, "A fluttery little hop")
        // no signature move is a shop trick (StoreCatalog trickPage / TrickCatalog)
        let shopKinds: Set<String> = Set(TrickCatalog.forSale.map { String(describing: $0.trick) })
        for m in Self.everything { XCTAssertFalse(shopKinds.contains(m.kind.rawValue), "\(m.kind) is a shop trick") }
    }

    struct Seen { var seconds: Float = 0, maxFX: Float = 0, minSquash: Float = 9, maxSquash: Float = 0, maxArm: Float = 0, maxGap: Float = 0, minFlap: Float = 99, maxFlap: Float = 0, maxTwist: Float = 0, sparkle = 0, maxMove: Float = 0, turned: Float = 0, fxModes = Set<Int>(), maxAir: Float = 0, maxRise: Float = 0 }

    private func runMove(_ m: (kind: IdleKind, species: Int, title: String)) -> (Seen, MotionRig) {
        let r = rig(m.species)
        r.brain.idleForced = true
        XCTAssertTrue(r.brain.idleStart(m.kind, r.sim), "\(m.kind) starts")
        let rk = Self.runKind(m.kind)
        let p0 = SIMD2(r.brain.px, r.brain.pz), y0 = r.sim.centroid().y
        var s = Seen(), frames = 0
        while r.brain.idleState.kind == rk && frames < 60 * 12 {
            r.tick(); frames += 1
            s.maxFX = max(s.maxFX, r.brain.sigFX.body); if r.brain.sigFX.body > 0.5 { s.fxModes.insert(Int(r.brain.sigFX.body / 10)) }
            s.minSquash = min(s.minSquash, r.brain.squash); s.maxSquash = max(s.maxSquash, r.brain.squash)
            s.maxArm = max(s.maxArm, r.brain.armDirW)
            s.maxGap = max(s.maxGap, r.groundGap); s.maxAir = max(s.maxAir, r.brain.runAir); s.maxRise = max(s.maxRise, r.sim.centroid().y - y0)
            if r.brain.sig.active { s.minFlap = min(s.minFlap, r.brain.sig.wingFlap) }; s.maxFlap = max(s.maxFlap, r.brain.sig.wingFlap)
            s.maxTwist = max(s.maxTwist, abs(r.brain.twist))
            if r.brain.sigFX.style > 0 && (r.brain.sigFX.age >= 0 || r.brain.sigFX.style == 16) { s.sparkle += 1 }
            s.maxMove = max(s.maxMove, simd_distance(SIMD2(r.brain.px, r.brain.pz), p0))
            s.turned = max(s.turned, r.brain.sigFX.turned)
        }
        s.seconds = Float(frames) / 60
        XCTAssertNil(r.brain.idleState.kind, "\(m.kind) ends (\(s.seconds) s)")
        return (s, r)
    }

    func testEveryMoveRunsTwoToFiveSecondsOnPlantedFeet() {
        for m in Self.everything {
            let (s, r) = runMove(m)
            print("[signature] \(m.kind): \(s.seconds) s, fx \(s.maxFX), squash \(s.minSquash)...\(s.maxSquash), arm \(s.maxArm), gap \(s.maxGap), flap \(s.minFlap)...\(s.maxFlap), twist \(s.maxTwist), sparkle frames \(s.sparkle), move \(s.maxMove), turned \(s.turned)")
            XCTAssertGreaterThan(s.seconds, m.kind == .zestyBounce ? 1.5 : 2.0, "\(m.kind) lasts \(s.seconds) s"); XCTAssertLessThan(s.seconds, 5.6, "\(m.kind) lasts \(s.seconds) s")
            if m.kind != .zestyBounce { XCTAssertLessThan(s.maxGap, 0.03, "\(m.kind): the feet stay planted (max gap \(s.maxGap))") }          // (Fizzy's three bounces are the one deliberate hop)
            XCTAssertLessThan(r.groundGap, 0.02, "\(m.kind): ends on its feet")
            XCTAssertEqual(r.brain.sigFX, SigFXState(), "\(m.kind): the effects are cleared at the end"); XCTAssertEqual(r.brain.sig, SignatureDrive())
            XCTAssertEqual(r.brain.armDirW, 0, "arms let go")
            XCTAssertLessThan(s.maxMove, m.kind == .zestyBounce ? 0.3 : 0.12, "\(m.kind) stays on its spot (\(s.maxMove) m)")
        }
    }

    func testPearlFansItsWingsAndSparklesWithoutHopping() {
        let (s, _) = runMove(Self.all[0])
        XCTAssertGreaterThan(s.maxFlap, 60, "the wings lift high"); XCTAssertGreaterThan(s.maxFlap - s.minFlap, 30, "and flutter")
        XCTAssertGreaterThan(s.sparkle, 90, "a sparkle burst is up for 1.5 s or more"); XCTAssertLessThan(s.maxGap, 0.02, "no hop")
        XCTAssertEqual(s.fxModes, [4], "mode 4 = the pearl sheen")
    }
    func testOpalSweepsARainbowUpTheBodyTwice() {
        let (s, _) = runMove(Self.all[1])
        XCTAssertEqual(s.fxModes, [1], "mode 1 = the rainbow band"); XCTAssertGreaterThan(s.maxFX, 10.9, "the band reaches the top"); XCTAssertGreaterThan(s.maxTwist, 0.3, "the little turn")
    }
    func testMoomooWobblesWholeBody() {
        let (s, _) = runMove(Self.all[2])
        XCTAssertGreaterThan(s.maxSquash - s.minSquash, 0.15, "a big squash-stretch wobble (\(s.minSquash)...\(s.maxSquash))")
        XCTAssertEqual(s.maxFX, 0)
    }
    func testGoldieGleamsWithArmsOutAndATing() {
        let (s, _) = runMove(Self.all[3])
        XCTAssertEqual(s.fxModes, [2], "mode 2 = the gleam"); XCTAssertGreaterThan(s.maxFX, 20.9); XCTAssertGreaterThan(s.maxArm, 0.7, "proud arms out")
    }
    func testStargazerReachesUpAndTwinklesStars() {
        let (s, _) = runMove(Self.all[4])
        XCTAssertGreaterThan(s.maxArm, 0.6, "arms reach up"); XCTAssertGreaterThan(s.sparkle, 150, "stars for ~3 s")
    }
    func testSugarCloudTurnsOnceAroundWithASwirl() {
        let (s, r) = runMove(Self.all[5])
        XCTAssertEqual(s.fxModes, [3], "mode 3 = the candy swirl"); XCTAssertGreaterThan(s.turned, 2 * Float.pi - 0.5, "one full turn (\(s.turned) rad)")
        var d = r.brain.yaw - r.brain.faceCameraYaw(); d = atan2f(sinf(d), cosf(d))
        XCTAssertLessThan(abs(d), 0.5, "ends facing the camera")
    }

    /// Every move plays an existing sound (the sparkle / squish SFX) past the audio guards, also when tapped twice in a row.
    func testMatchaShakesBothAntennasThenSettlesAndNothingElseDoes() {
        let r = rig(2); r.brain.idleForced = true
        XCTAssertTrue(r.brain.idleStart(.antennaShake, r.sim))
        var maxA: Float = 0, maxB: Float = 0, signFlipsA = 0, last: Float = 0, f = 0, lateMax: Float = 0
        while r.brain.idleState.kind == .antennaShake && f < 60 * 8 {
            r.tick(); f += 1
            let a = r.brain.sigFX.antennaA.x, b = r.brain.sigFX.antennaB.x
            maxA = max(maxA, abs(a)); maxB = max(maxB, abs(b))
            if (a - 0.3) * (last - 0.3) < 0 { signFlipsA += 1 }; last = a
            if r.brain.idleState.phase == 1, r.brain.idleState.phaseT > 2.0 { lateMax = max(lateMax, abs(a)) }
        }
        print("[signature] antennaShake: \(Float(f) / 60) s, antenna drive \(maxA) / \(maxB), flips \(signFlipsA)")
        XCTAssertGreaterThan(maxA, 0.3); XCTAssertGreaterThan(maxB, 0.3); XCTAssertLessThan(maxA, 0.6, "subtle: the owner found the first version too much"); XCTAssertGreaterThan(signFlipsA, 6, "a smooth wiggle, then a couple of bobs")
        XCTAssertLessThan(lateMax, 0.2, "settled")
        for sp in [0, 1, 3, 4, 5, 12] { let o = rig(sp); o.brain.idleForced = true; XCTAssertFalse(o.brain.idleStart(.antennaShake, o.sim), "species \(sp)") }
    }

    func testMatchaHoverBeepsRisesAboutSixCmAndLandsOnItsFeet() {
        let (s, r) = runMove(Self.hoverMove)
        print("[signature] alienHover: \(s.seconds) s, max ground gap \(s.maxGap), max air \(s.maxAir), centroid rise \(s.maxRise), fx \(s.fxModes), sparkle frames \(s.sparkle), squash \(s.minSquash)...\(s.maxSquash), moved \(s.maxMove)")
        XCTAssertEqual(s.fxModes, [19], "mode 19 = the glowing antenna tips"); XCTAssertGreaterThan(s.sparkle, 150, "rings and light cone for ~3 s")
        XCTAssertGreaterThan(s.seconds, 3.0); XCTAssertLessThan(s.seconds, 4.4)
        XCTAssertGreaterThan(s.maxAir, 0.08, "the drawn body and feet rise (\(s.maxAir))"); XCTAssertLessThan(s.maxAir, 0.10, "a few cm, not a jump (\(s.maxAir))")
        XCTAssertGreaterThan(s.maxRise, 0.04, "the soft body itself comes up ~5 cm (\(s.maxRise))"); XCTAssertLessThan(s.maxRise, 0.07, "(\(s.maxRise))"); XCTAssertLessThan(s.maxGap, 0.04, "the feet never open a gap under the body (the sim sole is capped at 3 cm)")
        XCTAssertLessThan(r.groundGap, 0.02, "soft landing on its feet"); XCTAssertLessThan(s.maxMove, 0.35, "on the spot (a turn to the camera only)")
        XCTAssertLessThan(s.minSquash, 0.97, "a little squash (gather / landing)")
        XCTAssertEqual(SpeciesInfo.of(2).moves[1].move, .idle(.alienHover)); XCTAssertEqual(SpeciesInfo.of(2).moves[1].title, "Hover")
        XCTAssertTrue(SpeciesInfo.all.filter { $0.character != 2 }.allSatisfy { !$0.moves.contains { $0.move == .idle(.alienHover) } })
    }

    func testEveryMovePlaysAnExistingSound() {
        let hub = AudioHub.shared
        hub._openForTest(); AudioHub.dryRun = true
        var now: Double = CACurrentMediaTime() + 10_000; AudioHub.clock = { now }          // (ahead of every play the other suites stamped with the real clock: the min-gap guard compares against them)
        var played: [String] = [], dropped: [String] = []
        AudioHub.dropTap = { what, why in if what.hasPrefix("play:") { if why == nil { played.append(what) } else { dropped.append("\(what): \(why!)") } } }
        defer { AudioHub.dropTap = nil; AudioHub.dryRun = false; AudioHub.clock = { CACurrentMediaTime() } }
        for m in Self.everything {
            for _ in 0..<2 {
                played = []; dropped = []
                let r = rig(m.species)
                r.brain.idleForced = true
                XCTAssertTrue(r.brain.idleStart(m.kind, r.sim))
                var n = 0
                while r.brain.idleState.kind == Self.runKind(m.kind) && n < 60 * 12 { r.tick(); now += 1.0 / 60; n += 1 }
                now += 3
                XCTAssertTrue(played.contains { ["play:sparkle", "play:squish", "play:wobble", "play:boop", "play:coin", "play:bubblepop", "play:jump"].contains($0) || $0.hasPrefix("play:sigmove_") }, "\(m.kind) played \(played), dropped \(Set(dropped))")
                XCTAssertTrue(played.allSatisfy { !$0.lowercased().contains("giggle") && !$0.lowercased().contains("laugh") && !$0.lowercased().contains("achoo") && !$0.lowercased().contains("kiss") })
            }
        }
    }

    /// Wave 2 + Berry: each shows what it promises (its soft body effect mode, its sparkle style) for a believable time.
    func testWave2MovesShowTheirEffects() {
        for m in Self.wave2 {
            let (s, _) = runMove((m.kind, m.species, m.title))
            print("[signature] \(m.kind): \(s.seconds) s, fx modes \(s.fxModes), sparkle frames \(s.sparkle), squash \(s.minSquash)...\(s.maxSquash), arm \(s.maxArm), twist \(s.maxTwist), gap \(s.maxGap)")
            if m.fx > 0 { XCTAssertEqual(s.fxModes, [m.fx], "\(m.kind): body effect mode") }
            if m.style > 0 { XCTAssertGreaterThan(s.sparkle, m.kind == .zestyBounce ? 30 : 90, "\(m.kind): sparkles are up for a while") }
            XCTAssertGreaterThan(max(s.maxSquash - s.minSquash, s.maxArm, s.maxTwist, s.maxFX > 0 ? 1 : 0), 0.04, "\(m.kind) visibly moves or glows")
        }
    }
}
