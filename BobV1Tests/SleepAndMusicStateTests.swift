//
//  SleepAndMusicStateTests.swift
//  Pure state logic: the home-ambience gate (cafe mute clears), the recovery watchdog (music comes back after an interruption), the sleep sounds.
//

import XCTest
import AVFoundation
@testable import BobV1

final class SleepAndMusicStateTests: XCTestCase {
    func testCafeMuteClearsOnAnyExit() {
        var a: Float = 1
        for _ in 0..<60 { a = HomeAmbience.slew(a, scene: .cafe, dt: 0.05) }
        XCTAssertEqual(a, 0, accuracy: 0.001)
        for scene in [MusicScene.none, .town, .park, .volley] {          // Go home, a town screen or any trip: all bring it back
            var b: Float = 0
            for _ in 0..<60 { b = HomeAmbience.slew(b, scene: scene, dt: 0.05) }
            XCTAssertEqual(b, 1, accuracy: 0.001, "\(scene)")
        }
        XCTAssertEqual(HomeAmbience.slew(1, scene: .cafe, dt: 0.05), 1 - 0.05 / HomeAmbience.fadeSeconds, accuracy: 0.001)          // a fade, not a step
    }

    @MainActor
    func testOnlyShopAndStudioScreensPlayTheirOwnMusic() {
        for t: TownScreen? in [nil, .town, .track, .friends, .volley] { XCTAssertEqual(GameScreen.townMusic(t), MusicScene.none, "\(String(describing: t))") }          // the menu and the plain lobbies: the home music carries on
        XCTAssertEqual(GameScreen.townMusic(.shop), .shop)
        XCTAssertEqual(GameScreen.townMusic(.studio), .studio)
        XCTAssertEqual(GameScreen.townMusic(.condition), .profile)          // the Profile has its own loop
        XCTAssertEqual(MusicScene.profile.track, .profile1)
        XCTAssertEqual(MusicScene.studio.track, .studioPractice)          // the Studio keeps its track (the dance drill's beat grid)
        XCTAssertEqual(SceneTrack.profile1.rawValue, "profile_1")
    }

    /// The species picker's loop (2026-11-30): its own scene on the Profile's path, in over 1.5 s, out over 1 s, no room music until the room sets its scene.
    func testPickerSceneFadesInOutAndLeavesTheRoomToTheRoom() throws {
        XCTAssertEqual(MusicScene.picker.track, .picker1)
        XCTAssertEqual(SceneTrack.picker1.rawValue, "picker_1")
        XCTAssertNil(MusicScene.pickerOff.track)
        XCTAssertTrue(MusicScene.pickerOff.isSilentScreen)
        XCTAssertEqual(HomeAmbience.target(scene: .picker), 0)          // no room bed under it
        var d = MusicDirector(length: { _ in 60 }, rand: { 0 })
        for _ in 0..<20 { _ = d.update(dt: 0.25, input: MusicInput(phase: .day)) }          // the room's music is playing
        let into = d.update(dt: 0.03, input: MusicInput(phase: .day, scene: .picker))
        XCTAssertTrue(into.contains(.sceneOn(.picker1, fade: MusicDirector.pickerFadeIn)), "\(into)")
        XCTAssertTrue(into.contains(.fadeOutMain(fade: MusicDirector.sceneFade)), "the room theme leaves while it comes in")
        XCTAssertEqual(MusicDirector.pickerFadeIn, 1.5); XCTAssertEqual(MusicDirector.pickerFadeOut, 1.0)
        XCTAssertTrue(d.update(dt: 0.03, input: MusicInput(phase: .day, scene: .picker)).isEmpty, "nothing more while it plays")
        var toMenu = d
        XCTAssertEqual(toMenu.update(dt: 0.03, input: MusicInput(phase: .day, scene: .pickerOff)), [.sceneOff(fade: MusicDirector.pickerFadeOut)], "left for the menu: out in 1 s, no room music")
        let home = d.update(dt: 0.03, input: MusicInput(phase: .day, scene: .none))
        XCTAssertTrue(home.contains(.sceneOff(fade: MusicDirector.pickerFadeOut)), "\(home)")
        XCTAssertTrue(home.contains { if case .playTrack = $0 { return true }; return false }, "the room theme takes over")
    }

    /// picker_1.m4a loops whole (past the 2000-frame lead-in); the loop end is the file's decoded length, like the park / café / profile tracks.
    func testPickerLoopEndIsTheDecodedLengthOfTheFile() throws {
        let url = try XCTUnwrap(Bundle(for: AudioHub.self).url(forResource: "picker_1", withExtension: "m4a") ?? Bundle.main.url(forResource: "picker_1", withExtension: "m4a"))
        let f = try AVAudioFile(forReading: url)
        XCTAssertEqual(f.processingFormat.sampleRate, 44_100)
        XCTAssertEqual(SceneTrack.picker1.loopEndFrame, Int(f.length))
        XCTAssertEqual(SceneTrack.picker1.loopStartFrame, 2_000)
    }

    func testWatchdogRestartsSilentMusicThenRetriesSlowly() {
        var w = MusicWatchdog()
        var fires = 0
        for _ in 0..<(Int(MusicWatchdog.grace / 0.1) + 2) { if w.update(dt: 0.1, shouldPlay: true, isPlaying: false) { fires += 1 } }
        XCTAssertEqual(fires, 1)
        for _ in 0..<40 { if w.update(dt: 0.1, shouldPlay: true, isPlaying: false) { fires += 1 } }          // 4 s later: still waiting
        XCTAssertEqual(fires, 1)
        for _ in 0..<40 { if w.update(dt: 0.1, shouldPlay: true, isPlaying: false) { fires += 1 } }
        XCTAssertEqual(fires, 2)
    }

    func testWatchdogQuietWhenPlayingOrNotWanted() {
        var w = MusicWatchdog()
        for _ in 0..<200 {
            XCTAssertFalse(w.update(dt: 0.1, shouldPlay: true, isPlaying: true))
            XCTAssertFalse(w.update(dt: 0.1, shouldPlay: false, isPlaying: false))
        }
    }

    func testDirectorPlaysAfterInterruptionWhenDecksDied() {
        var d = MusicDirector(length: { _ in 60 }, rand: { 0 })
        for _ in 0..<20 { _ = d.update(dt: 0.25, input: MusicInput(phase: .day)) }
        XCTAssertEqual(d.resumed(deckPlaying: false).count, 1)
    }

    func testSleepSoundsAreRareQuietAndOnlyWhileNapping() {
        var s = SleepSoundScheduler()
        var n = 0, soft = 0
        var t = 100.0
        while t < 400 { for e in s.due(napping: [true, false, false], now: t, random: { $0.lowerBound + ($0.upperBound - $0.lowerBound) * 0.5 }) { n += 1; if e.sound == .softSnore { soft += 1 } }; t += 0.1 }
        XCTAssertGreaterThan(n, 15); XCTAssertLessThan(n, 40)          // about one per 13 s
        XCTAssertLessThanOrEqual(soft, n / 2)
        XCTAssertTrue(s.due(napping: [false, false, false], now: 500, random: { $0.lowerBound }).isEmpty)
        XCTAssertEqual(JellyVoiceSet.sleepCooFile(character: 0, roll: 0.99), "sleep_coo_jelly1_3")
    }
}
