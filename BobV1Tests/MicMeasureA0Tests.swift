import XCTest
@testable import BobV1

/// Job A0 (measuring tools for the mic freeze): the window / gap rule, the player probe switch, the new line fields, sub-spans, the drawable stage and the bench arguments.
@MainActor
final class MicMeasureA0Tests: XCTestCase {
    private func suite() -> (UserDefaults, () -> Void) {
        let n = "MicMeasureA0Tests.\(UUID().uuidString)"
        let d = UserDefaults(suiteName: n)!
        return (d, { d.removePersistentDomain(forName: n) })
    }

    // MARK: gaps

    /// 10 ms stamps from t0 to t0+0.9, then nothing until t0+1.9 (a freeze that opens inside the press window and closes after it), then 10 ms stamps again.
    private func frozenStamps(_ t0: Double) -> [Double] {
        var k: [Double] = []
        var t = t0 - 0.05
        while t <= t0 + 0.9 { k.append(t); t += 0.01 }
        t = t0 + 1.9
        while t <= t0 + 2.2 { k.append(t); t += 0.01 }
        return k
    }

    func testGapThatOpensInsideAndClosesAfterTheWindowIsReported() {
        let t0 = 1000.0
        let k = frozenStamps(t0)
        let g = MicTrace.gaps(k, t0, t0 + 1.0)
        let worst = g.max { $0.ms < $1.ms }
        let w = try? XCTUnwrap(worst)
        XCTAssertEqual(w?.open, true, "flagged open at the window end")
        XCTAssertEqual(w?.ms ?? 0, 100, accuracy: 15, "clipped to the window end: 0.9 .. 1.0")
        XCTAssertEqual((w?.start ?? 0) - t0, 0.9, accuracy: 0.011)
        // the press window now runs to live + 0.5 s: with live at 1.0 s it holds 0.9 .. 1.5
        let g2 = MicTrace.gaps(k, t0, t0 + 1.5).max { $0.ms < $1.ms }
        XCTAssertEqual(g2?.ms ?? 0, 600, accuracy: 15); XCTAssertEqual(g2?.open, true)
        // a window that holds the whole freeze: closed, full length, not open
        let g3 = MicTrace.gaps(k, t0, t0 + 2.1).max { $0.ms < $1.ms }
        XCTAssertEqual(g3?.ms ?? 0, 1000, accuracy: 15); XCTAssertEqual(g3?.open, false)
    }

    func testAnOrdinaryStampThatStraddlesTheWindowEndIsNotAGap() {
        var k: [Double] = []; var t = 0.0
        while t < 3 { k.append(t); t += 0.01 }
        let g = MicTrace.gaps(k, 1.0, 1.995)
        XCTAssertLessThan(g.map(\.ms).max() ?? 0, 15)
        XCTAssertFalse(g.contains { $0.open })
    }

    func testFreezeThatClosesJustAfterTheWindowEndIsStillReported() {
        var k: [Double] = []; var t = 0.0
        while t <= 1.0 { k.append(t); t += 0.01 }          // ticks to 1.0, then 1.0 -> 2.03 is one gap: opens at the window end
        var k2 = k.filter { $0 <= 0.8 }; k2.append(2.03)    // frozen from 0.8, closing 30 ms after a window that ends at 2.0
        let g = MicTrace.gaps(k2, 0.0, 2.0).max { $0.ms < $1.ms }
        XCTAssertEqual(g?.ms ?? 0, 1200, accuracy: 15); XCTAssertEqual(g?.open, true)
    }

    func testTrailingOpenGapIsClosedByTheFinalizeTime() {
        let t0 = 50.0
        var k: [Double] = []; var t = t0 - 0.05
        while t <= t0 + 0.3 { k.append(t); t += 0.01 }          // then nothing, as when main never ran again before the line was written
        let g = MicTrace.gaps(k, t0, t0 + 1.0, end: t0 + 1.4).max { $0.ms < $1.ms }
        XCTAssertEqual(g?.ms ?? 0, 700, accuracy: 15); XCTAssertEqual(g?.open, true)
    }

    func testGapIsNamedAfterTheSpanThatCoveredMostOfIt() {
        let log: [(s: Double, e: Double, name: String, sub: Bool)] = [
            (10.0, 10.9, "audio.tick", false), (10.1, 10.8, "audio.tick.read", true), (10.0, 10.05, "route.observer", false)]
        XCTAssertEqual(MicTrace.attribute(log, 10.0, 11.0), "audio.tick/audio.tick.read")
        XCTAssertEqual(MicTrace.attribute(log, 20.0, 21.0), "unattributed")
        XCTAssertEqual(MicTrace.attribute(log, 10.8, 12.0), "unattributed", "under 30 % covered")
    }

    // MARK: the player probe

    func testPlayerProbeSwitch() {
        let (d, done) = suite(); defer { done() }
        XCTAssertFalse(MicTrace.playerProbeOn(measureMode: true, devArgs: true, defaults: d), "measuring mode: off")
        XCTAssertTrue(MicTrace.playerProbeOn(measureMode: false, devArgs: true, defaults: d), "-MicBench / -VoiceLog: as before")
        d.set("0", forKey: "MicProbe")
        XCTAssertFalse(MicTrace.playerProbeOn(measureMode: false, devArgs: true, defaults: d), "-MicProbe 0 for the bench")
        d.set("1", forKey: "MicProbe")
        XCTAssertTrue(MicTrace.playerProbeOn(measureMode: true, devArgs: true, defaults: d), "-MicProbe 1 turns it on in measuring mode")
    }

    // MARK: bench arguments

    func testBenchArguments() {
        let (d, done) = suite(); defer { done() }
        XCTAssertEqual(MicBench.holdSeconds(devArgs: true, defaults: d), 1.5)
        d.set("0.4", forKey: "MicBenchHold")
        XCTAssertEqual(MicBench.holdSeconds(devArgs: true, defaults: d), 0.4)
        XCTAssertEqual(MicBench.holdSeconds(devArgs: false, defaults: d), 1.5, "store build")
        d.set("-2", forKey: "MicBenchHold")
        XCTAssertEqual(MicBench.holdSeconds(devArgs: true, defaults: d), 1.5)
        XCTAssertFalse(MicBench.noSwitch(devArgs: true, defaults: d))
        d.set("1", forKey: "MicBenchNoSwitch")
        XCTAssertTrue(MicBench.noSwitch(devArgs: true, defaults: d))
        XCTAssertFalse(MicBench.noSwitch(devArgs: false, defaults: d), "store build")
        XCTAssertFalse(MicBench.holdSession); XCTAssertFalse(MicBench.sessionHeld)
    }

    // MARK: the press line

    func testPressLineEndsWithTheNewFieldsInOrder() async throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("micbench-a0-\(UUID().uuidString).log")
        defer { try? FileManager.default.removeItem(at: url) }
        MicTrace.override = true; MicTrace.measureOverride = true
        MicTrace.resetForTest(); MicTrace.logURL = url; MicTrace.quietSeconds = 0.3
        defer { MicTrace.override = nil; MicTrace.measureOverride = nil; MicTrace.quietSeconds = 3; MicTrace.stopRecording(); MicTrace.resetForTest() }
        let v = VoiceCoordinator(training: VoiceTraining(defaults: UserDefaults(suiteName: "MicMeasureA0Tests")!, persists: false), input: FakeSpeechInput())
        XCTAssertTrue(v.begin())
        let tr = try XCTUnwrap(v.trace)
        await v._startTask?.value
        tr.mark(.queueEntered); tr.mark(.catSet); tr.mark(.categoryDone)
        v.release()
        MicTrace.abandon(tr, reason: "test")
        let done = expectation(description: "finished"); tr.whenFinished { done.fulfill() }
        await fulfillment(of: [done], timeout: 3)
        try await Task.sleep(nanoseconds: 300_000_000)
        let text = try String(contentsOf: url, encoding: .utf8)
        print("A0 MIC LINE: \(text)")
        let order = ["ctl_main=", "press_main=", "rel_main=", "press_mainOpen=", "press_frameOpen=", "press_gapAt=", "press_gapMs=", "rel_mainOpen=", "rel_gapMs=", "catOnly=", "hapticsFlag=", "press_gapSpan=", "rel_gapSpan=", " wall="]
        var from = text.startIndex
        for k in order {
            let r = try XCTUnwrap(text.range(of: k, range: from..<text.endIndex), "\(k) missing or out of order in: \(text)")
            from = r.upperBound
        }
    }

    // MARK: PerfMeter: sub-spans, drawable stage

    func testSubSpansAreCountedButNeverAddedToTheirParentInTheStallAttribution() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("perf_sub_\(UUID().uuidString).jsonl")
        let m = PerfMeter.shared; let oldURL = m.logURL; m.logURL = url; m.windowSeconds = 1e6
        PerfMeter.on = true
        defer { PerfMeter.on = false; PerfMeter.context = nil; m.logURL = oldURL; m.windowSeconds = 5; try? FileManager.default.removeItem(at: url) }
        PerfMeter.context = { PerfContext() }
        _ = m.flush(at: mach_absolute_time())
        PerfMeter.on = false
        XCTAssertEqual(PerfMeter.sub("x") { 5 }, 5, "off: a plain call")
        PerfMeter.on = true
        m.recordSpan("audio.tick", 40); m.addSub("audio.tick.read", 30)
        m.recordPass(busyMs: 45, hadDraw: false, spans: ["audio.tick": 40], subs: ["audio.tick.read": 30])
        var t = mach_absolute_time()
        for _ in 0..<10 { t += 400_000; m.beginFrame(t); PerfMeter.add(.drawable, ms: 3); m.endFrame(t + 50_000) }
        let line = try XCTUnwrap(m.flush())
        let st = try XCTUnwrap(line["main_stall"] as? [String: Any])
        XCTAssertEqual(st["longest_span"] as? String, "audio.tick")
        XCTAssertEqual(st["longest_sub"] as? String, "audio.tick.read")
        XCTAssertEqual(st["total_ms"] as? Double, 45, "the pass is counted once")
        let sp = try XCTUnwrap(line["spans"] as? [String: [String: Any]])
        XCTAssertEqual(sp["audio.tick.read"]?["calls"] as? Int, 1)
        let stages = try XCTUnwrap(line["stages_cpu_ms"] as? [String: [String: Double]])
        XCTAssertEqual(stages["drawable"]?["mean"] ?? 0, 3, accuracy: 0.01, "the drawable stage is reported like the others")
        XCTAssertEqual(PerfStage.allCases.last?.name, "drawable")
    }
}
