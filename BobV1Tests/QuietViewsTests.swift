//
//  QuietViewsTests.swift
//  Views that redraw nothing: `nightSkipOn` always equals `nightSkip.active`, and the voice bubble's poll rate follows "a bubble is alive".
//

import XCTest
@testable import BobV1

@MainActor
final class QuietViewsTests: XCTestCase {
    nonisolated(unsafe) static var keep: [AnyObject] = []

    private func runSkip(reduce: Bool) {
        let care = GameCare(jellyCount: 1, persistent: false, defaults: UserDefaults(suiteName: "QuietViews.\(UUID().uuidString)")!); Self.keep.append(care)
        XCTAssertFalse(care.nightSkipOn); XCTAssertEqual(care.nightSkipOn, care.nightSkip.active)
        care.nightSkip = NightSkipState(active: true, t: 0, reduce: reduce)
        XCTAssertTrue(care.nightSkipOn, "on at once")
        var steps = 0
        while care.nightSkip.active, steps < 2000 {
            care.tickNightSkip(dt: 1.0 / 30)
            XCTAssertEqual(care.nightSkipOn, care.nightSkip.active, "step \(steps) t=\(care.nightSkip.t)")
            steps += 1
        }
        XCTAssertFalse(care.nightSkip.active, "the skip ended"); XCTAssertFalse(care.nightSkipOn)
        // a tap-to-finish path and a restart
        care.nightSkip = NightSkipState(active: true, t: 0, reduce: reduce)
        care.skipNightCutscene(force: true)
        XCTAssertEqual(care.nightSkipOn, care.nightSkip.active)
        XCTAssertFalse(care.nightSkipOn)
    }

    func testNightSkipOnFollowsActiveThroughAFullSkip() { runSkip(reduce: false) }
    func testNightSkipOnFollowsActiveThroughAFullReduceMotionSkip() { runSkip(reduce: true) }

    func testTheVoiceBubblePollsFastOnlyWhileABubbleIsAlive() {
        XCTAssertFalse(VoiceFeedbackView.isBusy(feedbackID: nil, expiredID: 0), "nothing said yet")
        XCTAssertTrue(VoiceFeedbackView.isBusy(feedbackID: 1, expiredID: 0), "a new bubble")
        XCTAssertFalse(VoiceFeedbackView.isBusy(feedbackID: 1, expiredID: 1), "its life is over: slow poll")
        XCTAssertTrue(VoiceFeedbackView.isBusy(feedbackID: 2, expiredID: 1), "the next bubble is fast again at once")
    }
}
