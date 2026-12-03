//
//  BearRoarTests.swift
//  The bears' Roar (IdleKind.roar, BlobBrain+Roar.swift): only Teddy (4) and Panda (6) can ever play it; their Tricks tab has the Roar row first ("Signature move"), nobody else has it;
//  it runs to the end with the arms up and a wide mouth, the bubble shows while it runs, the rawr PLAYS past every audio guard, and no two species share a signature move
//  (Teddy and Panda sharing Roar is the one allowed pair; the rest sit on a temporary, named allow-list that later waves empty).
//

import XCTest
import simd
import UIKit
@testable import BobV1

@MainActor
final class BearRoarTests: XCTestCase {
    private func rig(_ feature: JellyFeature) -> MotionRig {
        let r = WaveInterruptTests.rig(feature)
        r.brain.autonomy = false
        return r
    }

    func testOnlySpecies4And6CanRoar() {
        for sp in 0..<JellyRoster.knownCount {
            let bear = sp == JellyRoster.teddyID || sp == JellyRoster.pandaID || sp == JellyRoster.tigerID
            XCTAssertEqual(RoarTuning.canRoar(species: sp), bear, "species \(sp)")
            XCTAssertEqual(JellyRoster.feature(sp) == .ears, sp == JellyRoster.teddyID || sp == JellyRoster.pandaID, "species \(sp): the ears feature is the bears' (Tiger has no feature: its species is the guard)")
        }
        XCTAssertEqual(RoarTuning.species, [4, 6, 7])
        // the brain refuses it for every feature but the bears' ears, and starts it for the ears
        for f in [JellyFeature.none, .spines, .daisy, .wings] {
            let r = rig(f)
            r.brain.idleForced = true
            XCTAssertFalse(r.brain.idleStart(.roar, r.sim), "\(f) cannot roar")
            XCTAssertNil(r.brain.idleState.kind)
            XCTAssertEqual(r.brain.varietyScale(.roar), 0, "\(f) never picks it")
        }
        let b = rig(.ears)
        b.brain.idleForced = true
        XCTAssertTrue(b.brain.idleStart(.roar, b.sim), "a bear can")
        let tg = rig(.none); tg.brain.species = JellyRoster.tigerID; tg.brain.idleForced = true
        XCTAssertTrue(tg.brain.idleStart(.roar, tg.sim), "Tiger can (its species, no ears)")
        // no mood table carries it for anyone (the bears get it in the treat slot only)
        for m in [IdleMood.happy, .okay, .grumpy] {
            XCTAssertFalse(IdleTable.weights(m).contains { $0.kind == .roar }); XCTAssertFalse(IdleTable.treatWeights(m).contains { $0.kind == .roar })
            XCTAssertFalse(IdleTable.anticWeights(m, base: [], music: true).contains { $0.kind == .roar })
        }
    }

    /// The bubble picture is per species: Teddy's brown bear, Panda's panda; both are in the asset catalog as real, non-empty renders (and the old shared picture is gone).
    func testBubblePictureIsPerSpecies() throws {
        XCTAssertEqual(RoarBubbleView.imageName(species: JellyRoster.teddyID), "bear_roar_teddy")
        XCTAssertEqual(RoarBubbleView.imageName(species: JellyRoster.pandaID), "bear_roar_panda")
        for n in ["bear_roar_teddy", "bear_roar_panda"] {
            let img = try XCTUnwrap(UIImage(named: n), "\(n) is in the asset catalog")
            XCTAssertEqual(img.size.width * img.scale, 512, accuracy: 1, n)
            XCTAssertEqual(img.size.height * img.scale, 512, accuracy: 1, n)
        }
        XCTAssertEqual(RoarBubbleView.imageName(species: JellyRoster.tigerID), "bear_roar_tiger")
        let tiger = try XCTUnwrap(UIImage(named: "bear_roar_tiger"), "the tiger is in the asset catalog")
        XCTAssertEqual(tiger.size.width * tiger.scale, 512, accuracy: 1); XCTAssertEqual(tiger.size.height * tiger.scale, 512, accuracy: 1)
        XCTAssertNil(UIImage(named: "bear_roar_bubble"), "the shared picture was replaced by the three's")
    }

    func testRoarRowOnlyForTheRoarFamily() {
        for info in SpeciesInfo.all {
            let has = info.moves.contains { $0.move == .idle(.roar) }
            let bear = info.character == JellyRoster.teddyID || info.character == JellyRoster.pandaID || info.character == JellyRoster.tigerID
            XCTAssertEqual(has, bear, "\(info.name)")
            XCTAssertEqual(info.emotes.contains { $0 == .idle(.roar) }, bear, "\(info.name) emotes")
            if bear {
                let row = info.moves[0]
                XCTAssertEqual(row.title, info.character == JellyRoster.tigerID ? "Tiger roar" : "Roar"); XCTAssertEqual(row.subtitle, "Signature move"); XCTAssertEqual(row.move, .idle(.roar))
                XCTAssertLessThanOrEqual(info.moves.count, 3, "the Tricks tab has three rows")
            }
        }
        let t = SpeciesInfo.of(JellyRoster.teddyID).moves, p = SpeciesInfo.of(JellyRoster.pandaID).moves
        XCTAssertEqual(t.map(\.title), ["Roar", "Sway", "Happy hop"]); XCTAssertEqual(t[1].subtitle, "A cosy little sway")
        XCTAssertEqual(p.map(\.title), ["Roar", "Stretch", "Happy hop"]); XCTAssertEqual(p[1].subtitle, "A big lazy stretch")
        XCTAssertEqual(SpeciesInfo.of(JellyRoster.tigerID).moves.map(\.title), ["Tiger roar", "Sway", "Happy hop"])
    }

    /// Temporary: the signature moves that two species still share, each named. Later waves empty this list.
    /// The allow-list ENDED EMPTY with wave 2 (2026-12-02): every species has its own signature move; the Roar family below is the one shared group.
    static let sharedSignatureAllowList: [(move: String, who: Set<String>, why: String)] = []

    func testNoTwoSpeciesShareASignatureMove() {
        XCTAssertTrue(Self.sharedSignatureAllowList.isEmpty, "the temporary allow-list is gone")
        var by: [String: [String]] = [:]
        for info in SpeciesInfo.all {
            for m in info.moves where m.subtitle == "Signature move" { by[String(describing: m.move), default: []].append(info.name) }
        }
        var shared: [String: Set<String>] = [:]
        for (k, v) in by where v.count > 1 { shared[k] = Set(v) }
        print("[signature] shared signature moves: \(shared)")
        for (k, who) in shared {
            if k == "idle(BobV1.IdleKind.roar)" { XCTAssertEqual(who, ["Teddy", "Panda", "Tiger"], "only the Roar family shares Roar"); continue }
            let allowed = Self.sharedSignatureAllowList.contains { k.contains($0.move) && $0.who == who }
            XCTAssertTrue(allowed, "\(who.sorted().joined(separator: ", ")) share the signature move \(k) and it is not on the temporary allow-list")
        }
        for e in Self.sharedSignatureAllowList { XCTAssertTrue(shared.contains { $0.key.contains(e.move) && $0.value == e.who }, "stale allow-list entry: \(e.why)") }
    }

    func testRoarRunsArmsUpMouthWideFeetDown() {
        let r = rig(.ears)
        r.brain.idleForced = true
        XCTAssertTrue(r.brain.idleStart(.roar, r.sim))
        var maxMouth: Float = 0, maxArm: Float = 0, bubble = 0, frames = 0, maxLift: Float = 0
        let floor = r.sim.floorY
        var started = false
        while r.brain.idleState.kind == .roar && frames < 60 * 8 {
            r.tick(); frames += 1
            started = started || r.brain.idleState.phase == 1
            maxMouth = max(maxMouth, r.brain.mouthOpen); maxArm = max(maxArm, r.brain.armDirW)
            if r.brain.roarBubbleAge >= 0 { bubble += 1 }
            maxLift = max(maxLift, r.groundGap)
        }
        XCTAssertTrue(started); XCTAssertNil(r.brain.idleState.kind, "the roar ends")
        XCTAssertGreaterThan(maxMouth, 0.6, "a wide rawr mouth"); XCTAssertGreaterThan(maxArm, 0.9, "the claws go up")
        XCTAssertGreaterThan(bubble, 60, "the bubble is up for over a second"); XCTAssertLessThan(Float(frames) / 60, 6, "about 2-4 s with the turn")
        XCTAssertLessThan(maxLift - floor, 0.03 + 1, "sanity")
        XCTAssertLessThan(r.groundGap, 0.02, "he settles on his feet")
        XCTAssertEqual(r.brain.mouthOpen, 0, "the mouth closes"); XCTAssertEqual(r.brain.roarBubbleAge, -1)
    }

    /// The rawr is the bears' own sound from existing chirp voices and it PLAYS past every guard, also twice in a row (a re-tapped Roar).
    func testRawrPlaysPastEveryGuard() throws {
        XCTAssertNotNil(Bundle.main.url(forResource: "emote_roar_1", withExtension: "m4a"), "the clip is bundled")
        let hub = AudioHub.shared
        hub._openForTest(); AudioHub.dryRun = true
        var now: Double = 50_000; AudioHub.clock = { now }
        var played = 0, dropped: [String] = []
        AudioHub.dropTap = { what, why in if what == "play:emote_roar" { if why == nil { played += 1 } else { dropped.append(why!) } } }
        defer { AudioHub.dropTap = nil; AudioHub.dryRun = false; AudioHub.clock = { CACurrentMediaTime() } }
        for _ in 0..<2 {
            let r = rig(.ears)
            r.brain.idleForced = true
            XCTAssertTrue(r.brain.idleStart(.roar, r.sim))
            var n = 0
            while r.brain.idleState.kind == .roar && n < 60 * 8 { r.tick(); now += 1.0 / 60; n += 1 }
            now += 3
        }
        XCTAssertEqual(played, 2, "PLAYED once per roar (guards that dropped it: \(dropped))")
    }
}
