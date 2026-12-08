//
//  ToyMenuAutoCloseTests.swift
//  The toy menu closes by itself after 1.5 s with no touch; a touch restarts the wait; a held finger keeps it open.
//

import XCTest
@testable import BobV1

@MainActor
final class ToyMenuAutoCloseTests: XCTestCase {
    func testDelayIsOnePointFiveSeconds() { XCTAssertEqual(IdleCloser.toyMenuDelay, .milliseconds(1500)) }

    func testClosesAfterTheDelayWithNoTouch() async throws {
        let c = IdleCloser(delay: .milliseconds(150)); var closed = 0; c.close = { closed += 1 }
        c.arm()
        try await Task.sleep(for: .milliseconds(60)); XCTAssertEqual(closed, 0, "still open before the delay")
        try await Task.sleep(for: .milliseconds(250)); XCTAssertEqual(closed, 1, "closed once after the delay")
    }

    func testTouchesRestartTheWaitAndAHeldFingerKeepsItOpen() async throws {
        let c = IdleCloser(delay: .milliseconds(200)); var closed = 0; c.close = { closed += 1 }
        c.arm()
        for _ in 0..<3 { try await Task.sleep(for: .milliseconds(100)); c.poke() }          // 300 ms of taps, each inside the delay
        XCTAssertEqual(closed, 0)
        c.touchBegan()
        try await Task.sleep(for: .milliseconds(450)); XCTAssertEqual(closed, 0, "a held finger keeps it open")
        c.touchEnded()
        try await Task.sleep(for: .milliseconds(100)); XCTAssertEqual(closed, 0, "the wait restarts when the finger lifts")
        try await Task.sleep(for: .milliseconds(250)); XCTAssertEqual(closed, 1)
    }

    func testCancelLeavesNoTimer() async throws {
        let c = IdleCloser(delay: .milliseconds(100)); var closed = 0; c.close = { closed += 1 }
        c.arm(); c.cancel()
        XCTAssertFalse(c.isArmed)
        try await Task.sleep(for: .milliseconds(250)); XCTAssertEqual(closed, 0)
    }
}
