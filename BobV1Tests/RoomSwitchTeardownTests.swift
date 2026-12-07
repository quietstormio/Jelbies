//
//  RoomSwitchTeardownTests.swift
//  The app builds with SWIFT_DEFAULT_ACTOR_ISOLATION = MainActor, so a class with no explicit deinit gets an ISOLATED deinit: the compiler calls
//  swift_task_deinitOnExecutor. Measured on the iOS 26.2 simulator runtime (DeinitTriggerTests, one xcodebuild call per way, 20 releases each):
//    the LAST release on the MAIN THREAD, outside any task (a plain synchronous call, or inside a synchronous TaskLocal.withValue)  ABORTS
//      ("pointer being freed was not allocated");
//    the last release off the main thread (a Thread), inside Task.detached, or on the main actor inside a Task  is fine.
//  iOS 27.2 survives all five ways. A `nonisolated deinit {}` survives all five on both. So on a 26.2 device any class that still had the implicit
//  isolated deinit and was dropped by ordinary synchronous main-thread code (a view going away, a model reassigned, a test's GameCare) could abort the app.
//  Every class that carried an isolated deinit in the Release binary now opts out (`nonisolated deinit {}`); the list of 64 is in the commit message.
//  This file pins RoomSwitch, LaunchGate and GameCare, and every one of those classes that a test can build, to "dropping them any way, on any thread, is safe".
//  (SceneMusicEngine.Voice / PeakBox are private to their file and ResourceBundleClass is generated: not covered here.)
//

import XCTest
import AVFoundation
@testable import BobV1

final class RoomSwitchTeardownTests: XCTestCase {
    /// Released off the main actor, in bulk, the way a test's GameCare goes away.
    func testRoomSwitchCanBeReleasedOffTheMainActor() async {
        for _ in 0..<20 {
            let box = await MainActor.run { Box(RoomSwitch()) }
            await Task.detached { _ = box.value; box.value = nil }.value
        }
    }

    func testLaunchGateCanBeReleasedOffTheMainActor() async {
        for _ in 0..<20 {
            let box = await MainActor.run { Box(LaunchGate(clock: { 0 })) }
            await Task.detached { box.value = nil }.value
        }
    }

    @MainActor func testGameCareTeardownLoop() {
        for _ in 0..<25 {
            var care: GameCare? = GameCare(jellyCount: 1, persistent: false)
            care?.roomSwitch.begin(to: .loft)
            care = nil
        }
    }

    // MARK: every class that used to carry an isolated deinit: the last release in three ways, 20 times each
    // (way A: main thread, synchronous, outside any task. Way C: off the main thread, outside any task. Way D: inside Task.detached.)

    @MainActor func testEditedClassesReleasedOnMainOutsideAnyTask() {
        for (_, make) in Self.edited { for _ in 0..<20 { let b = Box(make()); b.value = nil } }
    }

    @MainActor func testEditedClassesReleasedOffMainOutsideAnyTask() {
        for (name, make) in Self.edited {
            for _ in 0..<20 {
                let b = Box(make())
                let done = expectation(description: "off-main release of \(name)")
                Thread { b.value = nil; DispatchQueue.main.async { done.fulfill() } }.start()
                wait(for: [done], timeout: 10)
            }
        }
    }

    @MainActor func testEditedClassesReleasedInsideDetachedTask() async {
        for (_, make) in Self.edited {
            for _ in 0..<20 {
                let b = Box(make())
                await Task.detached { b.value = nil }.value
            }
        }
        await MainActor.run {}
    }

    // MARK: the classes that carried an isolated deinit (the 17 audited ones; SceneMusicEngine.Voice is private to its file)
    private static let edited: [(String, @MainActor () -> AnyObject)] = [
        ("CafeStampBook", { CafeStampBook(persists: false) }),
        ("LobbyHint", { LobbyHint() }),
        ("RoarBubbleHub", { RoarBubbleHub() }),
        ("SigBubbleHub", { SigBubbleHub() }),
        ("WardrobePictures", { WardrobePictures() }),
        ("FirstDayState", { FirstDayState() }),
        ("FirstDayTour", { FirstDayTour() }),
        ("IntroFlow", { IntroFlow() }),
        ("OpeningState", { OpeningState() }),
        ("PickerWarm", { PickerWarm() }),
        ("TipBook", { TipBook() }),
        ("SpringStore", { SpringStore(defaults: UserDefaults(suiteName: "RoomSwitchTeardownTests")!) }),
        ("Tutorial", { Tutorial() }),
        ("TutorialSignals", { TutorialSignals() }),
        ("TutorialTargets", { TutorialTargets() }),
        ("AudioPipe", { AudioPipe(format: AVAudioFormat(standardFormatWithSampleRate: 16000, channels: 1)!) }),
    ]

    private final class Box<T: AnyObject>: @unchecked Sendable {
        var value: T?
        init(_ v: T) { value = v }
    }
}
