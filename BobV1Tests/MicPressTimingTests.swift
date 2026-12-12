import XCTest
@testable import BobV1

/// Two timing bugs in the voice press path, proven with a fake input that has the same contract as `DictationSpeechInput`
/// (`willStop` settle with a 3 s guard, a `start` that waits for it, a post-roll in `stop`).
/// 1. A finger that lifts before `start()` is entered must not make the press wait 3 s on its own release.
/// 2. The post-roll counts from the RELEASE, not from when `stop()` is entered (which waits for a slow `start`).
@MainActor
final class MicPressTimingTests: XCTestCase {
    private final class Clock { var t = 100.0 }

    @MainActor
    private final class GateInput: SpeechInput {
        var availability: VoiceAvailability = .ready
        var onLevel: ((Float) -> Void)?
        var postRoll = 0.4
        var startDelay = 0.0                       // how long the engine takes to come up (after the settle wait)
        var transcripts: [String] = []
        private(set) var running = false
        private(set) var events: [String] = []
        private(set) var stampedEvents: [(String, Double)] = []
        let t0 = CACurrentMediaTime()
        private var settling = false
        private var guardTask: Task<Void, Never>?
        private var waiters: [CheckedContinuation<Void, Never>] = []
        private func log(_ e: String) { events.append(e); stampedEvents.append((e, CACurrentMediaTime() - t0)) }
        func at(_ e: String, _ n: Int = 0) -> Double? { stampedEvents.filter { $0.0 == e }.dropFirst(n).first?.1 }

        func prepare(contextualWords: [String]) async {}
        func willStop() {
            settling = true
            guardTask?.cancel()
            guardTask = Task { [weak self] in
                try? await Task.sleep(nanoseconds: 3_000_000_000)
                guard !Task.isCancelled else { return }
                self?.endSettle()
            }
        }
        private func endSettle() {
            settling = false; guardTask?.cancel(); guardTask = nil
            let w = waiters; waiters = []; for c in w { c.resume() }
        }
        func start(contextualWords: [String]) async throws { try await start(contextualWords: contextualWords, press: nil) }
        func start(contextualWords: [String], press: MicPress?) async throws {
            while MicPress.startMustWait(settling: settling, ownPressReleased: press?.isReleased ?? false, engineBusy: running) { await withCheckedContinuation { waiters.append($0) } }
            guard !running else { log("start-REFUSED"); throw SpeechInputError.alreadyRunning }
            running = true
            if startDelay > 0 { try? await Task.sleep(nanoseconds: UInt64(startDelay * 1e9)) }
            log("start")
        }
        func stop() async -> String { await stop(press: nil) }
        func stop(press: MicPress?) async -> String {
            guard running else { endSettle(); return "" }
            let left = press?.postRollLeft(postRoll) ?? postRoll
            if left > 0 { try? await Task.sleep(nanoseconds: UInt64(left * 1e9)) }
            running = false; log("engineStopped"); endSettle()
            return transcripts.isEmpty ? "" : transcripts.removeFirst()
        }
        func abort() async {
            guard running else { endSettle(); return }
            running = false; log("engineStopped"); endSettle()
        }
    }

    private var keep: [AnyObject] = []
    private func make() -> (VoiceCoordinator, GateInput, Clock) {
        MicTuning.overlapOverride = true                    // not whatever an earlier dev launch stored in the defaults
        let c = Clock(); let input = GateInput()
        let training = VoiceTraining(defaults: UserDefaults(suiteName: "MicPressTimingTests")!, persists: false)
        training.debugLearn(.sit, word: "sit"); training.debugLearn(.spin, word: "spin")
        let care = GameCare(voice: VoiceCoordinator(training: training, input: input, now: { c.t }))
        keep.append(care)
        return (care.voice, input, c)
    }
    override func tearDown() async throws { MicTuning.overlapOverride = nil; keep = [] }

    private func wait(_ s: Double, until: () -> Bool) async throws {
        let end = CACurrentMediaTime() + s
        while !until(), CACurrentMediaTime() < end { try await Task.sleep(nanoseconds: 10_000_000) }
    }

    // MARK: fix 1

    func testQuickTapReleasedBeforeStartDoesNotHangAndNextPressGoesLive() async throws {
        let (v, input, c) = make()
        XCTAssertTrue(v.begin())
        c.t += 0.1; v.release()                              // lifted before the start task has even run (a cancel: under 0.25 s)
        try await Task.sleep(nanoseconds: 500_000_000)
        XCTAssertTrue(v.begin(), "a second press 0.5 s later opens")
        try await wait(1.5) { input.events.filter { $0 == "start" }.count >= 2 }
        XCTAssertFalse(input.events.contains("start-REFUSED"), "nothing refused: \(input.events)")
        XCTAssertEqual(input.events, ["start", "engineStopped", "start"], "the first press ended promptly, the second is live: \(input.stampedEvents)")
        XCTAssertLessThan(input.at("engineStopped") ?? 99, 1.0, "the first press did not wait for the 3 s guard")
        XCTAssertTrue(v.isListening)
        v.cancel()
        try await wait(1.0) { !input.running }
        XCTAssertFalse(input.running, "nothing left running")
    }

    func testLongHoldReleasedBeforeStartStillDeliversItsWords() async throws {
        let (v, input, c) = make()
        input.transcripts = ["sit"]
        XCTAssertTrue(v.begin())
        c.t += 0.5; v.release()                              // a 0.5 s hold whose finger lifted before start() was entered
        try await wait(2.0) { v.heard != nil }
        XCTAssertEqual(v.heard?.text, "\u{201C}sit\u{201D}", "words arrive without the 3 s hang: \(input.stampedEvents)")
        XCTAssertLessThan(input.at("engineStopped") ?? 99, 1.5)
        XCTAssertFalse(input.running)
    }

    // MARK: fix 2

    func testShortHoldPostRollCountsFromTheRelease() async throws {
        let (v, input, c) = make()
        input.startDelay = 1.0                                // the engine comes up 1.0 s after the press
        XCTAssertTrue(v.begin())
        try await Task.sleep(nanoseconds: 300_000_000)
        c.t += 0.3; v.release()                               // released at 0.3 s, long enough to be a command
        try await wait(3.0) { input.events.contains("engineStopped") }
        let stop = input.at("engineStopped") ?? 99
        XCTAssertEqual(stop, 1.0, accuracy: 0.15, "stopped at max(release + 0.4, start end) = 1.0 s, not 1.4 s: \(input.stampedEvents)")
    }

    func testNormalHoldStillStopsExactlyOnePostRollAfterTheRelease() async throws {
        let (v, input, c) = make()
        input.startDelay = 0.1
        XCTAssertTrue(v.begin())
        try await Task.sleep(nanoseconds: 1_500_000_000)
        c.t += 1.5; v.release()
        try await wait(3.0) { input.events.contains("engineStopped") }
        XCTAssertEqual(input.at("engineStopped") ?? 99, 1.9, accuracy: 0.1, "unchanged: release + 0.4 s: \(input.stampedEvents)")
    }
}
