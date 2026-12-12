//
//  ShowCurtainFlowTests.swift
//  show-line-r1 pass 2: after the dance the curtain closes, the Trick round is set behind it, the curtain opens (the applause slot fires), and only then does the first turn start.
//

import XCTest
@testable import BobV1

@MainActor
final class ShowCurtainFlowTests: XCTestCase {
    private func input() -> ShowPlayerInput {
        var p = ShowPlayerInput(name: "Bob")
        for t in WearTag.allCases { p.condition[t] = 0.5 }
        p.glow = 0.8; p.dirt = 0; p.dance = .sway
        p.tricks = [.sit: 0.9, .jacks: 0.9, .flip: 0.9]; p.care = 1
        return p
    }
    private func run(_ f: ShowFlow, seconds: Float, until: () -> Bool = { false }) { for _ in 0..<Int(seconds * 60) { f.tick(dt: 1 / 60); if until() { return } } }

    func testCurtainClosesThenOpensThenTheFirstTurnStarts() {
        let f = ShowFlow.classic(); f.randomTurnOrder = false; f.songClock = { _ in nil }; f.audioReady = { _ in true }; f.cue = { _ in }
        f.curtainEnabled = true
        var opened = 0, enteredWhileClosed = false
        f.onCurtainOpen = { opened += 1 }
        f.onRival = { c in if case .enter = c { enteredWhileClosed = f.curtain >= 1 } }
        f.begin(playerID: 0, name: "Bob", character: 0, input: input(), rank: .puddle, dayKey: 20261021, bodies: 1, seed: 3)
        run(f, seconds: 2) { f.phase == .stage }
        f.finishLook()
        run(f, seconds: 6) { f.beat == .dancing }
        run(f, seconds: 30) { f.beat == .danced }
        f.finishDance()
        XCTAssertEqual(f.sim?.round, .dance, "the round changes behind the curtain, not before it")
        run(f, seconds: 2) { f.curtainMode == .held }
        XCTAssertEqual(f.curtain, 1, accuracy: 0.001, "shut")
        XCTAssertEqual(f.sim?.round, .trick)
        run(f, seconds: 3) { f.curtainMode == .opening }
        XCTAssertEqual(opened, 1, "the applause slot fires once, as it opens")
        XCTAssertTrue(f.trickEntering, "the first turn waits for the open curtain")
        run(f, seconds: 4) { f.curtainMode == .none }
        XCTAssertEqual(f.curtain, 0, accuracy: 0.001)
        XCTAssertTrue(enteredWhileClosed, "the entrants are placed while the curtain is shut")
        run(f, seconds: 6) { !f.trickEntering }
        XCTAssertFalse(f.trickEntering, "then the Trick round goes on as before")
        f.finishDance()
        XCTAssertEqual(f.curtainMode, .none, "a second press does nothing")
    }
}
