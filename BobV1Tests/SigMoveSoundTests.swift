//
//  SigMoveSoundTests.swift
//  The 28 special-move clips (owner 2026-12-04): bundled and decodable, one for every species' signature move (a future species without one fails), requested exactly once per
//  performance at the planned time with the generic cues it replaced gone, the shared moves told apart by who does them, nothing else about the move changed, and every clip really PLAYED
//  (AudioHub.playedTap: after the mute / duck / hush guards) by the real hub.
//

import XCTest
import AVFoundation
@testable import BobV1

@MainActor
final class SigMoveSoundTests: XCTestCase {
    override func setUp() { super.setUp(); EmoteFeetTests.reset() }
    override func tearDown() { EmoteFeetTests.reset(); AudioHub.playedTap = nil; super.tearDown() }

    /// The generic effect cues each species' move fired before the clips (from a run of the base commit b51eb3dc): all of them are gone from the move now.
    static let replaced: [Int: Set<String>] = [
        0: ["sparkle"], 1: ["emote_tail"], 2: ["wobble", "boop", "sparkle"], 3: ["jump", "squish"], 4: ["emote_roar"], 5: ["sparkle"], 6: ["emote_roar"], 7: ["emote_roar"],
        8: ["boop", "sparkle"], 9: ["sparkle"], 10: ["sparkle"], 11: ["sparkle"], 12: ["sparkle"], 13: ["squish"], 14: ["boop"], 15: ["sparkle"], 16: ["sparkle"], 17: ["boop"],
        18: ["sparkle"], 19: ["sparkle"], 20: ["bubblepop"], 21: ["bubblepop"], 22: ["sparkle"], 23: ["sparkle", "boop"], 24: ["sparkle"], 25: ["sparkle"], 26: ["coin", "sparkle"], 27: ["sparkle"], 28: ["sparkle"],
    ]
    /// The clip lengths (README.txt of the review folder), seconds.
    static let lengths: [String: Double] = [
        "sigmove_blue_blue_flash": 0.59, "sigmove_lemondrop_tail_wag": 0.57, "sigmove_matcha_antenna_shake": 1.22, "sigmove_matcha_hover": 1.52, "sigmove_taro_flutter_hop": 0.99,
        "sigmove_teddy_roar": 0.97, "sigmove_panda_roar": 0.90, "sigmove_tiger_roar": 0.70, "sigmove_opal_rainbow_glow": 1.27, "sigmove_berry_berry_bloom": 0.94,
        "sigmove_cocoa_cosy_snuggle": 0.78, "sigmove_rosie_rosy_blush": 1.52, "sigmove_sunset_sunset_glow": 1.47, "sigmove_ocean_tide_sway": 1.06, "sigmove_lagoon_lagoon_glow": 0.62,
        "sigmove_marble_ribbon_swirl": 0.67, "sigmove_silver_mirror_shine": 1.24, "sigmove_ruby_ruby_glow": 1.97, "sigmove_fizzy_fizzy_bounce": 0.84, "sigmove_clover_clover_glow": 0.91,
        "sigmove_sapphire_sapphire_glow": 1.31, "sigmove_daydream_daydream_glow": 1.09, "sigmove_pearl_pearly_wings": 1.09, "sigmove_moomoo_patchy_jiggle": 0.89,
        "sigmove_goldie_golden_gleam": 1.67, "sigmove_stargazer_moonlit_sway": 0.91, "sigmove_sugarcloud_candy_swirl": 0.99, "sigmove_penny_penny_shine": 0.84,
    ]

    private func resourceURL(_ name: String) -> URL? {
        Bundle.main.url(forResource: name, withExtension: "m4a") ?? Bundle(for: SigMoveSoundTests.self).url(forResource: name, withExtension: "m4a")
    }
    private func clipSeconds(_ sfx: SFX) throws -> Double {
        let url = try XCTUnwrap(resourceURL("\(sfx.rawValue)_1"), "\(sfx.rawValue)_1.m4a is not in the bundle")
        let f = try AVAudioFile(forReading: url)
        XCTAssertGreaterThan(f.length, 1000, "\(sfx.rawValue) decodes to nothing")
        return Double(f.length) / f.processingFormat.sampleRate
    }

    // MARK: resources and coverage

    func testAll28ClipsAreBundledAndDecode() throws {
        let all = SFX.allCases.filter(\.isSigMove)
        XCTAssertEqual(all.count, 28)
        XCTAssertEqual(Set(SigMoveSound.clips.map(\.sfx)), Set(all), "every clip has a row and every row a clip")
        XCTAssertEqual(SigMoveSound.clips.count, 30)
        for c in all {
            XCTAssertEqual(c.firstTake, 1)
            let secs = try clipSeconds(c)
            XCTAssertEqual(secs, try XCTUnwrap(Self.lengths[c.rawValue]), accuracy: 0.03, "\(c.rawValue): not the approved clip's length")
            XCTAssertNil(resourceURL("\(c.rawValue)_2"), "\(c.rawValue): a second take would be picked at random")
        }
    }

    /// A species added later without a clip for its signature move fails here.
    func testEverySpeciesHasAClipForItsSignatureMove() {
        for sp in 0..<JellyRoster.knownCount {
            let info = SpeciesInfo.of(sp)
            guard let first = info.moves.first, case .idle(let k) = first.move else { XCTFail("\(info.name): no signature move row"); continue }
            XCTAssertNotNil(SigMoveSound.clip(kind: k, species: sp), "\(info.name) (\(sp)): no sound for its signature move \(first.title)")
        }
        XCTAssertNotNil(SigMoveSound.clip(kind: .alienHover, species: 2), "Matcha's Hover")
        XCTAssertNil(SigMoveSound.clip(kind: .flapHop, species: JellyRoster.pearlID), "only Taro's flutter hop has a clip")
        XCTAssertNil(SigMoveSound.clip(kind: .roar, species: 0), "only the three roarers")
    }

    // MARK: each move on a real brain

    func testEveryMoveRequestsItsClipOnceAtTheRightTimeAndNotTheReplacedCues() throws {
        var report: [String] = []
        for c in SigMoveRecorder.catalogue() where !(c.species == JellyRoster.pearlID && c.move == .idle(.flapHop)) {
            guard case .idle(let kind) = c.move else { XCTFail("\(c.title)"); continue }
            let clip = try XCTUnwrap(SigMoveSound.clip(kind: kind, species: c.species), "\(c.title) (\(c.species))")
            let rec = SigMoveRecorder.run(species: c.species, move: c.move, title: c.title)
            XCTAssertTrue(rec.started && rec.finished, "\(c.title): did not run to its end")
            let mine = rec.requests.filter { $0.name == clip.sfx.rawValue }
            XCTAssertEqual(mine.count, 1, "\(c.title) (\(c.species)): the clip was requested \(mine.count) times: \(rec.line)")
            if let m = mine.first {
                XCTAssertGreaterThanOrEqual(m.t, clip.start - 0.001, "\(c.title): early")
                XCTAssertLessThanOrEqual(m.t, clip.start + SigMoveRecorder.dt + 0.002, "\(c.title): late (\(m.t) vs \(clip.start))")
            }
            let gone = Self.replaced[c.species] ?? []
            for r in rec.requests where gone.contains(r.name) {
                // (Matcha's two moves share a species: Antenna shake's wobble / boop and the Hover's sparkle / boop are all gone from both)
                XCTFail("\(c.title) (\(c.species)): the replaced cue \(r.name) still plays at \(r.t)")
            }
            let secs = try clipSeconds(clip.sfx)
            XCTAssertGreaterThanOrEqual(clip.start, 0)
            XCTAssertLessThanOrEqual(Double(clip.start) + secs, Double(rec.duration) + 0.3, "\(c.title): the clip outlasts the move")
            report.append("\(c.species)|\(c.title)|\(clip.sfx.rawValue)|start=\(clip.start)|req@\(mine.first?.t ?? -1)|dur=\(String(format: "%.3f", rec.duration))|len=\(String(format: "%.2f", secs))")
        }
        print("SIGMOVE_TABLE\n" + report.joined(separator: "\n") + "\nSIGMOVE_TABLE_END")
        XCTAssertEqual(report.count, 30)
    }

    func testFizzysOrdinaryBounceHasNoClipAndKeepsItsHops() {
        // Fizzy's Signature move keeps its three hop sounds; only the old bubble pop at its start went. (An ordinary bounce of anyone has no clip.)
        let rec = SigMoveRecorder.run(species: JellyRoster.lemonLimeID, move: .idle(.zestyBounce), title: "Fizzy bounce")
        XCTAssertEqual(rec.requests.filter { $0.name == "jump" }.count, 3, rec.line)
        let plain = SigMoveRecorder.run(species: 0, move: .idle(.bounce), title: "Bob bounce")
        XCTAssertTrue(plain.requests.allSatisfy { !$0.name.hasPrefix("sigmove_") }, plain.line)
        XCTAssertEqual(plain.requests.filter { $0.name == "bubblepop" }.count, 0, "an ordinary bounce never had the pop")
    }

    // MARK: shared moves

    func testPearlsFlutterHopKeepsTodaysSounds() {
        let rec = SigMoveRecorder.run(species: JellyRoster.pearlID, move: .idle(.flapHop), title: "Flutter hop")
        XCTAssertEqual(rec.requests.map(\.name), ["jump", "squish"], rec.line)
        XCTAssertEqual(rec.requests[0].t, 0, accuracy: 0.001)
        XCTAssertEqual(rec.requests[1].t, 3.333, accuracy: 0.02)
        XCTAssertEqual(rec.duration, 4.1, accuracy: 0.05)
    }

    func testTaroAndOnlyTaroPlaysTheFlutterClip() {
        let taro = SigMoveRecorder.run(species: 3, move: .idle(.flapHop), title: "Flutter hop")
        XCTAssertEqual(taro.requests.map(\.name), ["sigmove_taro_flutter_hop"], taro.line)
        // the plop's haptic is kept (Taro's squish cue is silent now, its haptic stays)
        XCTAssertTrue(taro.haptics.contains { $0.name == "sfx.squish" }, taro.line)
    }

    func testEachBearRoarsItsOwnClip() {
        for (sp, sfx) in [(JellyRoster.teddyID, SFX.sigRoarTeddy), (JellyRoster.pandaID, .sigRoarPanda), (JellyRoster.tigerID, .sigRoarTiger)] {
            let rec = SigMoveRecorder.run(species: sp, move: .idle(.roar), title: "Roar")
            XCTAssertEqual(rec.requests.filter { $0.name.contains("roar") }.map(\.name), [sfx.rawValue], "species \(sp): \(rec.line)")
        }
    }

    func testARoarerWithoutAClipKeepsTheOldRoar() {
        // (a Bob wearing ears can roar: no clip for him, so today's roar sample plays)
        let rec = SigMoveRecorder.run(species: 0, move: .idle(.roar), title: "Roar", feature: .ears)
        XCTAssertEqual(rec.requests.filter { $0.name.contains("roar") }.map(\.name), ["emote_roar"], rec.line)
    }

    func testPipsFlourishKeepsItsTailSound() {
        // the Tail wag is Lemon Drop's clip; the same body's other tail move (the plain flourish) is untouched
        let wag = SigMoveRecorder.run(species: 1, move: .idle(.tailWag), title: "Tail wag")
        XCTAssertEqual(wag.requests.map(\.name), ["sigmove_lemondrop_tail_wag"], wag.line)
        let flourish = SigMoveRecorder.run(species: 1, move: .idle(.signatureFlourish), title: "Flourish")
        XCTAssertTrue(flourish.requests.allSatisfy { !$0.name.hasPrefix("sigmove_") }, flourish.line)
    }

    // MARK: nothing else changed (base commit b51eb3dc, same rig and seed: every move's length and room-haptic cues, at the move's own clock; -1 = the cue at the move's start)

    func testMoveLengthAndHapticsAreTheBaseCommits() {
        let moves = SigMoveRecorder.catalogue()
        XCTAssertEqual(moves.count, Self.base.count)
        for b in Self.base {
            guard let m = moves.first(where: { $0.species == b.species && $0.title == b.title }) else { XCTFail("no row \(b.title)"); continue }
            let rec = SigMoveRecorder.run(species: b.species, move: m.move, title: b.title)
            XCTAssertEqual(rec.duration, b.duration, accuracy: 0.001, "\(b.title) (\(b.species)): the move's length changed")
            XCTAssertEqual(rec.haptics.map { "\($0.name)@\(String(format: "%.3f", $0.t))" }, b.haptics, "\(b.title) (\(b.species)): the haptic calls changed")
        }
    }
    static let base: [(species: Int, title: String, duration: Float, haptics: [String])] = [
        (0, "Blue flash", 3.367, ["idle.blueFlash@-1.000"]),
        (1, "Tail wag", 3.200, ["idle.tailWag@-1.000"]),
        (2, "Antenna shake", 2.867, ["idle.antennaShake@-1.000", "sfx.boop@1.567"]),
        (3, "Flutter hop", 4.100, ["idle.flapHop@-1.000", "sfx.squish@3.333"]),
        (4, "Roar", 2.467, ["idle.roar@-1.000"]),
        (5, "Pearly wings", 2.967, ["idle.pearlyWings@-1.000"]),
        (6, "Roar", 2.467, ["idle.roar@-1.000"]),
        (7, "Tiger roar", 2.467, ["idle.roar@-1.000"]),
        (8, "Berry bloom", 3.067, ["idle.berryBloom@-1.000", "sfx.boop@1.817"]),
        (9, "Ribbon swirl", 3.367, ["idle.ribbonSwirl@-1.000"]),
        (10, "Golden gleam", 3.167, ["idle.goldenGleam@-1.000"]),
        (11, "Mirror shine", 3.067, ["idle.mirrorShine@-1.000"]),
        (12, "Rainbow glow", 2.967, ["idle.rainbowGlow@-1.000"]),
        (13, "Patchy jiggle", 2.767, ["idle.puddingJiggle@-1.000", "sfx.squish@1.017"]),
        (14, "Cosy snuggle", 3.367, ["idle.cosySnuggle@-1.000"]),
        (15, "Rosy blush", 3.067, ["idle.rosyBlush@-1.000"]),
        (16, "Sunset glow", 3.067, ["idle.sunsetGlow@-1.000"]),
        (17, "Ruby glow", 3.067, ["idle.rubyGlow@-1.000", "sfx.boop@0.650", "sfx.boop@1.367", "sfx.boop@2.067"]),
        (18, "Moonlit sway", 3.367, ["idle.moonlitSway@-1.000"]),
        (19, "Candy swirl", 3.067, ["idle.candySwirl@-1.000"]),
        (20, "Tide sway", 3.067, ["idle.tideSway@-1.000"]),
        (21, "Fizzy bounce", 1.900, ["idle.bounce@-1.000"]),
        (22, "Lagoon glow", 3.367, ["idle.lagoonGlow@-1.000"]),
        (23, "Clover glow", 3.067, ["idle.cloverLuck@-1.000", "sfx.boop@1.767"]),
        (24, "Sapphire glow", 3.367, ["idle.sapphireGlow@-1.000"]),
        (25, "Daydream glow", 3.367, ["idle.daydreamFloat@-1.000"]),
        (26, "Penny shine", 3.067, ["idle.pennyShine@-1.000"]),
        (27, "Rose gleam", 3.167, ["idle.roseGleam@-1.000"]),
        (28, "Titanium shine", 3.067, ["idle.titaniumShine@-1.000"]),
        (2, "Hover", 3.367, ["idle.alienHover@-1.000", "sfx.boop@2.967"]),
        (5, "Flutter hop", 4.100, ["idle.flapHop@-1.000", "sfx.squish@3.333"]),
    ]

    // MARK: really played, after the guards

    func testEveryClipReallyPlaysOnTheRealHub() async throws {
        let hub = AudioHub.shared
        hub._openForTest()
        AudioHub.dryRun = false
        var played: [String: Int] = [:]
        AudioHub.playedTap = { played[$0, default: 0] += 1 }
        defer { AudioHub.playedTap = nil }
        var ran = 0
        for c in SigMoveRecorder.catalogue() where !(c.species == JellyRoster.pearlID && c.move == .idle(.flapHop)) {
            _ = SigMoveRecorder.run(species: c.species, move: c.move, title: c.title)
            ran += 1
            try await Task.sleep(nanoseconds: 350_000_000)
        }
        try await Task.sleep(nanoseconds: 800_000_000)
        let mine = played.filter { $0.key.hasPrefix("sigmove_") }
        print("SIGMOVE_PLAYED \(mine.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value)" }.joined(separator: " ")) total=\(mine.values.reduce(0, +)) of \(ran)")
        XCTAssertEqual(ran, 30)
        for c in SFX.allCases.filter(\.isSigMove) { XCTAssertEqual(mine["\(c.rawValue)_1"], 1, "\(c.rawValue) played \(mine["\(c.rawValue)_1"] ?? 0) times") }
    }
}
