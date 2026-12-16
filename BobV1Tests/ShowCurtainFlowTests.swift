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
    private var now: Float = 0
    private func run(_ f: ShowFlow, seconds: Float, until: () -> Bool = { false }) { for _ in 0..<Int(seconds * 60) { f.tick(dt: 1 / 60); now += 1 / 60; if until() { return } } }

    func testCurtainClosesThenOpensThenTheFirstTurnStarts() {
        let f = ShowFlow.classic(); f.randomTurnOrder = false; f.songClock = { _ in nil }; f.audioReady = { _ in true }; f.cue = { _ in }
        f.curtainEnabled = true
        var opened = 0, enteredWhileClosed = false
        f.onCurtainOpen = { opened += 1 }
        var openEnd: Float?, firstTurn: Float?, camAtFirstTurn: Float = -1
        f.onRival = { c in
            if case .enter = c { enteredWhileClosed = f.curtain >= 1 }
            if case .playerAside = c, firstTurn == nil { firstTurn = self.now; camAtFirstTurn = f.curtain }
            if case .walkIn = c, firstTurn == nil { firstTurn = self.now }
        }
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
        openEnd = now
        XCTAssertNil(firstTurn, "no turn has started while the curtain / camera is still moving")
        XCTAssertEqual(f.frame, ShowFrame.trick(pad: PadLayout.isPad), "the camera has settled on the Trick frame when the curtain is out")
        XCTAssertEqual(f.curtain, 0, accuracy: 0.001)
        XCTAssertTrue(enteredWhileClosed, "the entrants are placed while the curtain is shut")
        run(f, seconds: 6) { !f.trickEntering }
        XCTAssertFalse(f.trickEntering, "then the Trick round goes on as before")
        run(f, seconds: 2) { firstTurn != nil }
        if let t = firstTurn, let o = openEnd { XCTAssertGreaterThanOrEqual(t - o, ShowFlow.curtainBeat - 0.05, "the first turn starts only after the beat with everyone in the row") } else { XCTFail("a first turn starts") }
        f.finishDance()
        XCTAssertEqual(f.curtainMode, .none, "a second press does nothing")
    }

    /// Prints the show seeds whose first turn has no entrant before the player (the player goes first), to launch the real app with `-ShowSeed N`.
    func testListPlayerFirstSeeds() {
        var first: [Int] = []
        for seed in 1...40 {
            let f = ShowFlow.classic(); f.songClock = { _ in nil }; f.audioReady = { _ in true }; f.cue = { _ in }
            f.begin(playerID: 0, name: "Bob", character: 0, input: input(), rank: .puddle, dayKey: 20261021, bodies: 3, seed: UInt64(seed))
            if f.preCount(turn: 0) == 0 { first.append(seed) }
        }
        print("[ShowSeeds] player goes first on seeds \(first)")
    }

    func testFoodNoteIsPlainWords() {
        func note(_ m: Float, _ f: Float) -> String { ShowUI.foodNote(main: m, friend: f, mainTitle: "Sporty", friendTitle: "Cute") }
        XCTAssertEqual(note(0.85, 0.6), "Well Fed for the Theme")
        XCTAssertEqual(note(0.8, 0.7), "Well Fed for the Theme")     // 0.77
        XCTAssertEqual(note(0.5, 0.9), "Eat More Sporty Food")       // 0.62, main low
        XCTAssertEqual(note(0.8, 0.5), "Eat More Cute Food")         // 0.71, main fine so the friend jar
        XCTAssertEqual(note(0.2, 0.2), "Needs Sporty Food")          // 0.2
        XCTAssertEqual(note(0.8, 0.0), "Eat More Cute Food")         // 0.56
        XCTAssertEqual(note(0.9, 0.0), "Eat More Cute Food")         // 0.63
    }

    /// Quick fixes: the curtain swallows touches while it is on screen, 3rd place wins the win jingle, the lobby Score note is a score, not a head count.
    func testQuickFixes() {
        XCTAssertTrue(ShowCurtainView.swallowsTouches(curtain: 1)); XCTAssertTrue(ShowCurtainView.swallowsTouches(curtain: 0.3)); XCTAssertFalse(ShowCurtainView.swallowsTouches(curtain: 0))
        XCTAssertEqual((1...4).map { ShowFlow.jingleWins(place: $0) }, [true, true, true, false])
        XCTAssertEqual(ShowUI.scoreNote(total: 190, rivals: 177), "Ahead of Rivals")
        XCTAssertEqual(ShowUI.scoreNote(total: 180, rivals: 177), "Neck and Neck")
        XCTAssertEqual(ShowUI.scoreNote(total: 170, rivals: 177), "Neck and Neck")
        XCTAssertEqual(ShowUI.scoreNote(total: 160, rivals: 177), "Behind Rivals")
        XCTAssertFalse(ShowUI.scoreNote(total: 190, rivals: 177).contains("300"))
    }
}
