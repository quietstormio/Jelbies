//
//  NoGiggleSoundTests.swift
//  Owner 2026-11-29: the giggle sounds were removed on his word. No clip file, JellyVoice, SFX case or cheer may bring them back.
//  The words are assembled from pieces so this file itself never contains them.
//

import XCTest
@testable import BobV1

final class NoGiggleSoundTests: XCTestCase {
    private let words = ["gig" + "gle", "lau" + "gh", "tee" + "hee", "tee-" + "hee", "chu" + "ckle"]
    private let removedClips = ["bubblewand_" + "chirp"]

    private var repoRoot: URL { URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent() }

    func testNoVoiceOrSFXRawValueNamesIt() {
        for v in JellyVoice.allCases { for w in words { XCTAssertFalse(v.rawValue.lowercased().contains(w), "JellyVoice \(v) names \(w)") } }
        for s in SFX.allCases {
            for w in words + removedClips { XCTAssertFalse(s.rawValue.lowercased().contains(w), "SFX \(s) names \(w)") }
        }
    }

    func testNoVoiceFileOfAnyCharacterNamesIt() {
        for c in JellyVoiceSet.voiceCharacters + [JellyRoster.pearlID] { for v in JellyVoice.allCases { for k in 1...3 {
            let f = JellyVoiceSet.file(character: c, v, variant: k).lowercased()
            for w in words { XCTAssertFalse(f.contains(w), "\(f) names \(w)") }
        } } }
    }

    func testNoResourceFileNamesIt() throws {
        for bundle in [Bundle.main, Bundle(for: NoGiggleSoundTests.self)] {
            let names = (bundle.urls(forResourcesWithExtension: nil, subdirectory: nil) ?? []).map { $0.lastPathComponent.lowercased() }
            for n in names { for w in words + removedClips { XCTAssertFalse(n.contains(w), "bundled file \(n) names \(w)") } }
        }
        let src = repoRoot.appendingPathComponent("BobV1/Audio/Resources")
        guard FileManager.default.fileExists(atPath: src.path) else { throw XCTSkip("sources not reachable from the test host") }
        let files = try FileManager.default.contentsOfDirectory(atPath: src.path).map { $0.lowercased() }
        XCTAssertGreaterThan(files.count, 100, "the resource folder was found")
        for n in files { for w in words + removedClips { XCTAssertFalse(n.contains(w), "resource file \(n) names \(w)") } }
    }

    /// The idle context voices (the moments the removed clips used to fill) are all existing voices, and the playful ones still speak.
    func testPlayfulIdleMovesStillHaveAVoice() {
        for k in IdleKind.allCases {
            guard let c = JellyVoiceSet.contextVoice(forIdle: k) else { continue }
            for w in words { XCTAssertFalse(c.voice.rawValue.contains(w), "idle \(k)") }
        }
        for k in [IdleKind.skipHop, .bounce, .joy, .jacks, .trot] + [IdleKind(rawValue: words[0])].compactMap({ $0 }) { XCTAssertEqual(JellyVoiceSet.contextVoice(forIdle: k)?.voice, .happy, "\(k)"); XCTAssertEqual(JellyVoiceSet.contextVoice(forIdle: k)?.chance, 0.15) }
        for _ in 0..<50 { XCTAssertEqual(JellyVoiceSet.contextVoice(forIdle: .zoomies)?.voice, .wheee); XCTAssertEqual(JellyVoiceSet.contextVoice(forIdle: .run)?.voice, .wheee) }
    }

    /// The filler, the sleep murmurs and the bath never pick a removed voice.
    func testFillerMurmurAndBathNeverPickIt() {
        var rnd = SystemRandomNumberGenerator()
        for night in [0.0, 0.5] { for grumpy in [false, true] { for _ in 0..<300 {
            let v = AmbientVoiceTuning.pick(night: night, grumpy: grumpy, random: { Double.random(in: $0, using: &rnd) })
            for w in words { XCTAssertFalse(v.rawValue.contains(w)) }
        } } }
        for _ in 0..<300 {
            let v = SleepMurmurTuning.pick(random: { Double.random(in: $0, using: &rnd) })
            XCTAssertTrue(v == .hum || v == .ooh, "a sleep murmur is hum or ooh, got \(v)")
        }
        for m in BathMoment.allCases { for v in m.pool { for w in words { XCTAssertFalse(v.rawValue.contains(w), "bath \(m)") } } }
    }

    /// The bubble-wand cheer is always the happy chirp: its source holds no removed clip and no random split.
    func testBubbleCheerNeverPicksARemovedClip() throws {
        let u = repoRoot.appendingPathComponent("BobV1/Toys/BubbleWand.swift")
        guard let text = try? String(contentsOf: u, encoding: .utf8) else { throw XCTSkip("sources not reachable from the test host") }
        for w in removedClips + ["bubble" + "Chirp"] { XCTAssertFalse(text.contains(w), "BubbleWand still names \(w)") }
        let cheer = text.components(separatedBy: "private func cheerTick").dropFirst().first?.components(separatedBy: "private func addFX").first ?? ""
        XCTAssertTrue(cheer.contains("a.chirp(jelly: id, .happy"), "the cheer is the happy chirp")
        XCTAssertFalse(cheer.contains("random"), "the cheer has no random split")
    }
}
