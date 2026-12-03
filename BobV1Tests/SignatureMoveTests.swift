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
        (.antennaShake, 2, "Antenna shake")]

    func testOnlyTheOwnerCanPlayEachMove() {
        XCTAssertEqual(SigMoves.owner.count, 7)
        for m in Self.all {
            XCTAssertEqual(SigMoves.owner[m.kind], m.species)
            for sp in [0, 1, 2, 3, 4, 5, 6, 12, 13, 10, 18, 19, 20, 21] {          // (a spread of species: the starters, the bears, Pearl and all the wave-1 six, a few more specials)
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
            for m in Self.all {
                XCTAssertFalse(IdleTable.weights(mood).contains { $0.kind == m.kind }); XCTAssertFalse(IdleTable.treatWeights(mood).contains { $0.kind == m.kind })
                XCTAssertFalse(IdleTable.anticWeights(mood, base: [], music: true).contains { $0.kind == m.kind })
            }
        }
    }

    func testRowsFirstWithSignatureSubtitleAndOldRowBelow() {
        for m in Self.all {
            let info = SpeciesInfo.of(m.species)
            if m.kind != .antennaShake { XCTAssertEqual(info.signature, m.title, "\(info.name): the row title is the species' signature string") }          // (Matcha's species line is "Antennas"; its row is the owner's "Antenna shake")
            XCTAssertEqual(info.moves[0].title, m.title); XCTAssertEqual(info.moves[0].subtitle, "Signature move"); XCTAssertEqual(info.moves[0].move, .idle(m.kind))
            XCTAssertLessThanOrEqual(info.moves.count, 3, "\(info.name): the Tricks tab holds three rows")
            for other in SpeciesInfo.all where other.character != m.species { XCTAssertFalse(other.moves.contains { $0.move == .idle(m.kind) }, "\(other.name) has \(m.kind)") }
            for row in info.moves.dropFirst() { XCTAssertNotEqual(row.subtitle, "Signature move", "\(info.name): \(row.title) is not a signature row") }
        }
        XCTAssertEqual(SpeciesInfo.of(JellyRoster.mooID).moves.map(\.title), ["Patchy jiggle", "Sway", "Happy hop"]); XCTAssertEqual(SpeciesInfo.of(JellyRoster.mooID).moves[1].subtitle, "A cosy little sway")
        XCTAssertEqual(SpeciesInfo.of(JellyRoster.midnightID).moves.map(\.title), ["Moonlit sway", "Sway", "Happy hop"])
        for id in [JellyRoster.opalID, JellyRoster.goldID, JellyRoster.cottonCandyID] {
            let mv = SpeciesInfo.of(id).moves; XCTAssertEqual(mv[1].title, "Twirl"); XCTAssertEqual(mv[1].subtitle, "A dreamy spin")
        }
        XCTAssertEqual(SpeciesInfo.of(2).moves.map(\.title), ["Antenna shake", "Big stretch", "Sleepy sway"]); XCTAssertEqual(SpeciesInfo.of(2).moves[1].subtitle, "A big sleepy stretch")
        XCTAssertEqual(SpeciesInfo.of(JellyRoster.pearlID).moves.map(\.title), ["Pearly wings", "Flutter hop", "Happy hop"])
        // Pearl's old shared row stays below, plain: Flutter hop is Taro's signature alone now
        XCTAssertEqual(SpeciesInfo.of(3).moves[0].move, .idle(.flapHop)); XCTAssertEqual(SpeciesInfo.of(3).moves[0].subtitle, "Signature move")
        XCTAssertEqual(SpeciesInfo.of(JellyRoster.pearlID).moves[1].move, .idle(.flapHop)); XCTAssertEqual(SpeciesInfo.of(JellyRoster.pearlID).moves[1].subtitle, "A fluttery little hop")
        // no signature move is a shop trick (StoreCatalog trickPage / TrickCatalog)
        let shopKinds: Set<String> = Set(TrickCatalog.forSale.map { String(describing: $0.trick) })
        for m in Self.all { XCTAssertFalse(shopKinds.contains(m.kind.rawValue), "\(m.kind) is a shop trick") }
    }

    struct Seen { var seconds: Float = 0, maxFX: Float = 0, minSquash: Float = 9, maxSquash: Float = 0, maxArm: Float = 0, maxGap: Float = 0, minFlap: Float = 99, maxFlap: Float = 0, maxTwist: Float = 0, sparkle = 0, maxMove: Float = 0, turned: Float = 0, fxModes = Set<Int>() }

    private func runMove(_ m: (kind: IdleKind, species: Int, title: String)) -> (Seen, MotionRig) {
        let r = rig(m.species)
        r.brain.idleForced = true
        XCTAssertTrue(r.brain.idleStart(m.kind, r.sim), "\(m.kind) starts")
        let p0 = SIMD2(r.brain.px, r.brain.pz)
        var s = Seen(), frames = 0
        while r.brain.idleState.kind == m.kind && frames < 60 * 12 {
            r.tick(); frames += 1
            s.maxFX = max(s.maxFX, r.brain.sigFX.body); if r.brain.sigFX.body > 0.5 { s.fxModes.insert(Int(r.brain.sigFX.body / 10)) }
            s.minSquash = min(s.minSquash, r.brain.squash); s.maxSquash = max(s.maxSquash, r.brain.squash)
            s.maxArm = max(s.maxArm, r.brain.armDirW)
            s.maxGap = max(s.maxGap, r.groundGap)
            if r.brain.sig.active { s.minFlap = min(s.minFlap, r.brain.sig.wingFlap) }; s.maxFlap = max(s.maxFlap, r.brain.sig.wingFlap)
            s.maxTwist = max(s.maxTwist, abs(r.brain.twist))
            if r.brain.sigFX.style > 0 && r.brain.sigFX.age >= 0 { s.sparkle += 1 }
            s.maxMove = max(s.maxMove, simd_distance(SIMD2(r.brain.px, r.brain.pz), p0))
            s.turned = max(s.turned, r.brain.sigFX.turned)
        }
        s.seconds = Float(frames) / 60
        XCTAssertNil(r.brain.idleState.kind, "\(m.kind) ends (\(s.seconds) s)")
        return (s, r)
    }

    func testEveryMoveRunsTwoToFiveSecondsOnPlantedFeet() {
        for m in Self.all {
            let (s, r) = runMove(m)
            print("[signature] \(m.kind): \(s.seconds) s, fx \(s.maxFX), squash \(s.minSquash)...\(s.maxSquash), arm \(s.maxArm), gap \(s.maxGap), flap \(s.minFlap)...\(s.maxFlap), twist \(s.maxTwist), sparkle frames \(s.sparkle), move \(s.maxMove), turned \(s.turned)")
            XCTAssertGreaterThan(s.seconds, 2.0, "\(m.kind) lasts \(s.seconds) s"); XCTAssertLessThan(s.seconds, 5.6, "\(m.kind) lasts \(s.seconds) s")
            XCTAssertLessThan(s.maxGap, 0.03, "\(m.kind): the feet stay planted (max gap \(s.maxGap))")
            XCTAssertLessThan(r.groundGap, 0.02, "\(m.kind): ends on its feet")
            XCTAssertEqual(r.brain.sigFX, SigFXState(), "\(m.kind): the effects are cleared at the end")
            XCTAssertEqual(r.brain.armDirW, 0, "arms let go")
            XCTAssertLessThan(s.maxMove, 0.12, "\(m.kind) stays on its spot (\(s.maxMove) m)")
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
        XCTAssertGreaterThan(maxA, 0.5); XCTAssertGreaterThan(maxB, 0.5); XCTAssertGreaterThan(signFlipsA, 10, "a fast shiver")
        XCTAssertLessThan(lateMax, 0.2, "settled")
        for sp in [0, 1, 3, 4, 5, 12] { let o = rig(sp); o.brain.idleForced = true; XCTAssertFalse(o.brain.idleStart(.antennaShake, o.sim), "species \(sp)") }
    }

    func testEveryMovePlaysAnExistingSound() {
        let hub = AudioHub.shared
        hub._openForTest(); AudioHub.dryRun = true
        var now: Double = CACurrentMediaTime() + 10_000; AudioHub.clock = { now }          // (ahead of every play the other suites stamped with the real clock: the min-gap guard compares against them)
        var played: [String] = [], dropped: [String] = []
        AudioHub.dropTap = { what, why in if what.hasPrefix("play:") { if why == nil { played.append(what) } else { dropped.append("\(what): \(why!)") } } }
        defer { AudioHub.dropTap = nil; AudioHub.dryRun = false; AudioHub.clock = { CACurrentMediaTime() } }
        for m in Self.all {
            for _ in 0..<2 {
                played = []; dropped = []
                let r = rig(m.species)
                r.brain.idleForced = true
                XCTAssertTrue(r.brain.idleStart(m.kind, r.sim))
                var n = 0
                while r.brain.idleState.kind == m.kind && n < 60 * 12 { r.tick(); now += 1.0 / 60; n += 1 }
                now += 3
                XCTAssertTrue(played.contains { $0 == "play:sparkle" || $0 == "play:squish" || $0 == "play:wobble" }, "\(m.kind) played \(played), dropped \(Set(dropped))")
                XCTAssertTrue(played.allSatisfy { !$0.lowercased().contains("giggle") && !$0.lowercased().contains("laugh") && !$0.lowercased().contains("achoo") && !$0.lowercased().contains("kiss") })
            }
        }
    }
}
