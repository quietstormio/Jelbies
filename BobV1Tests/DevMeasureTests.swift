import XCTest
@testable import BobV1

/// The measuring phone build's switch, PerfMeter's size cap / build line / stall accounting, and MicTrace's measuring mode.
@MainActor
final class DevMeasureTests: XCTestCase {
    private func on(dev: Bool = true, sim: Bool = false, debug: Bool = false, test: Bool = false, arg: Any? = nil) -> Bool {
        DevMeasure.defaultOn(devArgsCondition: dev, isSimulator: sim, isDebug: debug, isTestHost: test, argument: arg)
    }

    func testSwitchTruthTable() {
        XCTAssertTrue(on(), "dev device Release build")
        XCTAssertFalse(on(dev: false), "store build")
        XCTAssertFalse(on(dev: false, arg: "1"), "store build, -PerfLog 1")
        XCTAssertFalse(on(sim: true))
        XCTAssertFalse(on(debug: true))
        XCTAssertFalse(on(test: true))
        XCTAssertFalse(on(arg: "0"), "-PerfLog 0 this launch")
        XCTAssertFalse(on(arg: NSNumber(value: false)))
        XCTAssertTrue(on(arg: "1"))
        XCTAssertTrue(on(arg: nil), "nothing passed: the stored false never switches it off (it is not read at all)")
        XCTAssertFalse(DevMeasure.enabled, "tests and the simulator never measure")
    }

    func testStoredFalseDoesNotSwitchOffButConfigureStillRespectsIt() {
        let n = "DevMeasureTests.\(UUID().uuidString)"; let d = UserDefaults(suiteName: n)!; defer { d.removePersistentDomain(forName: n) }
        d.set(false, forKey: "PerfLog")
        defer { PerfMeter.on = false; PerfMeter.measuring = false }
        PerfMeter.on = false
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("perf_cfg_\(UUID().uuidString).jsonl")
        let m = PerfMeter.shared; let old = m.logURL; m.logURL = url
        defer { m.logURL = old; try? FileManager.default.removeItem(at: url) }
        PerfMeter.configure(defaults: d, devArgs: true, measure: false)
        XCTAssertFalse(PerfMeter.on)
        PerfMeter.configure(defaults: d, devArgs: true, measure: true)
        XCTAssertTrue(PerfMeter.on); XCTAssertTrue(PerfMeter.measuring)
        XCTAssertEqual(d.object(forKey: "PerfLog") as? Bool, false, "the stored value is left as it was")
        let first = (try? String(contentsOf: url, encoding: .utf8)) ?? ""
        XCTAssertTrue(first.contains("\"type\":\"build\""), first)
        PerfMeter.on = false; PerfMeter.measuring = false
        PerfMeter.configure(defaults: d, devArgs: false, measure: true)
        XCTAssertFalse(PerfMeter.on, "store build")
        d.set(true, forKey: "PerfLog")
        PerfMeter.configure(defaults: d, devArgs: true, measure: false)
        XCTAssertTrue(PerfMeter.on); XCTAssertFalse(PerfMeter.measuring, "-PerfLog 1 is the old path")
    }

    /// The phone has PerfLog = true STORED (an earlier `-PerfLog 1` launch): the measuring path must still win unless THIS launch passed `-PerfLog 1`.
    func testStoredTrueDoesNotBeatTheMeasuringPathButThisLaunchArgumentDoes() {
        let n = "DevMeasureTests.\(UUID().uuidString)"; let d = UserDefaults(suiteName: n)!; defer { d.removePersistentDomain(forName: n) }
        defer { PerfMeter.on = false; PerfMeter.measuring = false }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("perf_cfg_\(UUID().uuidString).jsonl")
        let m = PerfMeter.shared; let old = m.logURL; m.logURL = url
        defer { m.logURL = old; try? FileManager.default.removeItem(at: url) }
        d.set(true, forKey: "PerfLog")
        PerfMeter.on = false; PerfMeter.measuring = false
        PerfMeter.configure(defaults: d, devArgs: true, measure: true, argument: nil)
        XCTAssertTrue(PerfMeter.on); XCTAssertTrue(PerfMeter.measuring, "stored true + measuring build + nothing passed = the quiet measuring path")
        XCTAssertEqual(d.object(forKey: "PerfLog") as? Bool, true, "the stored value is left alone")
        PerfMeter.on = false; PerfMeter.measuring = false
        PerfMeter.configure(defaults: d, devArgs: true, measure: true, argument: "1")
        XCTAssertTrue(PerfMeter.on); XCTAssertFalse(PerfMeter.measuring, "this launch's -PerfLog 1 is the old path")
        PerfMeter.on = false; PerfMeter.measuring = false
        PerfMeter.configure(defaults: d, devArgs: true, measure: true, argument: NSNumber(value: true))
        XCTAssertFalse(PerfMeter.measuring)
        PerfMeter.on = false; PerfMeter.measuring = false
        PerfMeter.configure(defaults: d, devArgs: true, measure: false, argument: nil)
        XCTAssertTrue(PerfMeter.on); XCTAssertFalse(PerfMeter.measuring, "no measuring build (simulator / Debug): a stored true still logs, as before")
        PerfMeter.on = false
        PerfMeter.configure(defaults: d, devArgs: false, measure: true, argument: "1")
        XCTAssertFalse(PerfMeter.on, "store build")
    }

    func testRotationAt24MB() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("perfrot-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let m = PerfMeter()
        m.logURL = dir.appendingPathComponent("perf_log.jsonl")
        let old = dir.appendingPathComponent("perf_log.old.jsonl")
        try Data("older".utf8).write(to: old)
        try Data(count: 1000).write(to: m.logURL)
        XCTAssertFalse(m.rotateIfNeeded(), "small file stays")
        XCTAssertTrue(FileManager.default.fileExists(atPath: m.logURL.path))
        let h = try FileHandle(forWritingTo: m.logURL); try h.truncate(atOffset: 24 * 1024 * 1024 + 1); try h.close()   // sparse
        XCTAssertTrue(m.rotateIfNeeded())
        XCTAssertFalse(FileManager.default.fileExists(atPath: m.logURL.path))
        XCTAssertEqual(try FileManager.default.attributesOfItem(atPath: old.path)[.size] as? Int, 24 * 1024 * 1024 + 1, "replaced the earlier .old file")
        let b = m.writeBuildLine()
        XCTAssertEqual(b["type"] as? String, "build")
        XCTAssertNotNil(b["commit"]); XCTAssertNotNil(b["t"]); XCTAssertFalse((b["device"] as? String ?? "").isEmpty)
        XCTAssertTrue(FileManager.default.fileExists(atPath: m.logURL.path), "a new file started")
    }

    func testLateCountsFollowTheDrawRate() {
        let iv60 = [16.7, 16.7, 25.1, 41.8, 60, 120, 16.7]
        let a = PerfMeter.lateCounts(iv60, fps: 60)
        XCTAssertEqual(a.late1, 4); XCTAssertEqual(a.late2, 3); XCTAssertEqual(a.hitch100, 1)
        let b = PerfMeter.lateCounts([200, 200, 200, 600], fps: 5)         // a deliberate 5 Hz draw is not a stutter
        XCTAssertEqual(b.late1, 1); XCTAssertEqual(b.late2, 1); XCTAssertEqual(b.hitch100, 1)
        let c = PerfMeter.lateCounts([33.4, 33.4, 49, 90], fps: 30)
        XCTAssertEqual(c.late1, 1); XCTAssertEqual(c.late2, 1); XCTAssertEqual(c.hitch100, 0)
        XCTAssertEqual(PerfMeter.lateCounts([20, 50], fps: 0).late1, 1, "unknown rate = 60")
    }

    func testSpanAndStallAccountingAppearsInTheWindowLine() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("perf_span_\(UUID().uuidString).jsonl")
        let m = PerfMeter.shared; let oldURL = m.logURL; m.logURL = url; m.windowSeconds = 1e6
        PerfMeter.on = true
        defer { PerfMeter.on = false; PerfMeter.context = nil; m.logURL = oldURL; m.windowSeconds = 5; try? FileManager.default.removeItem(at: url) }
        PerfMeter.context = { PerfContext(scene: "room", preferredFPS: 60, maxFPS: 120) }
        _ = m.flush(at: mach_absolute_time())
        // off: a plain call
        PerfMeter.on = false
        XCTAssertEqual(PerfMeter.span("x") { 7 }, 7)
        PerfMeter.on = true
        XCTAssertEqual(try PerfMeter.span("audio.tick") { usleep(2000); return 3 }, 3)
        m.recordSpan("save.gamestore", 30); m.recordSpan("save.gamestore", 10); m.recordSpan("audio.tick", 4)
        // passes: short (ignored), busy with a draw (ignored), busy with spans, busy without any span
        m.recordPass(busyMs: 5, hadDraw: false, spans: [:])
        m.recordPass(busyMs: 40, hadDraw: true, spans: ["audio.tick": 40])
        m.recordPass(busyMs: 50, hadDraw: false, spans: ["save.gamestore": 30, "audio.tick": 4])
        m.recordPass(busyMs: 12, hadDraw: false, spans: ["audio.tick": 1])
        var t = mach_absolute_time()
        for _ in 0..<20 { t += 400_000; m.beginFrame(t); m.endFrame(t + 50_000) }
        let line = try XCTUnwrap(m.flush())
        print("MEASURE PERF WINDOW LINE: \(String(data: try JSONSerialization.data(withJSONObject: line, options: [.sortedKeys]), encoding: .utf8) ?? "")")
        let st = try XCTUnwrap(line["main_stall"] as? [String: Any])
        XCTAssertEqual(st["passes"] as? Int, 2)
        XCTAssertEqual(st["total_ms"] as? Double, 62)
        XCTAssertEqual(st["longest_ms"] as? Double, 50)
        XCTAssertEqual(st["longest_span"] as? String, "save.gamestore")
        let sp = try XCTUnwrap(line["spans"] as? [String: [String: Any]])
        XCTAssertEqual(sp["save.gamestore"]?["calls"] as? Int, 2)
        XCTAssertEqual(sp["save.gamestore"]?["total_ms"] as? Double, 40)
        XCTAssertEqual(sp["save.gamestore"]?["max_ms"] as? Double, 30)
        XCTAssertEqual(sp["audio.tick"]?["calls"] as? Int, 2)
        for k in ["late_1", "late_2", "hitch_100", "interval_ms", "pct_over_16_7ms", "gpu_ms", "thermal", "note", "drawable", "unix"] { XCTAssertNotNil(line[k], k) }
        // a pass with no big span reads unattributed; the window counters reset
        m.recordPass(busyMs: 20, hadDraw: false, spans: ["audio.tick": 2])
        for _ in 0..<5 { t += 400_000; m.beginFrame(t); m.endFrame(t + 50_000) }
        let l2 = try XCTUnwrap(m.flush())
        XCTAssertEqual((l2["main_stall"] as? [String: Any])?["longest_span"] as? String, "unattributed")
        XCTAssertEqual((l2["main_stall"] as? [String: Any])?["passes"] as? Int, 1)
        XCTAssertTrue((l2["spans"] as? [String: Any])?.isEmpty ?? false)
    }

    // MARK: MicTrace measuring mode

    func testMicRecordersStopAfterThePressAndRestartAtTheNext() async throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("micbench-measure-\(UUID().uuidString).log")
        defer { try? FileManager.default.removeItem(at: url) }
        MicTrace.override = true; MicTrace.measureOverride = true
        MicTrace.resetForTest(); MicTrace.logURL = url; MicTrace.quietSeconds = 0.4
        defer { MicTrace.override = nil; MicTrace.measureOverride = nil; MicTrace.quietSeconds = 3; MicTrace.stopRecording(); MicTrace.resetForTest() }
        let input = FakeSpeechInput()
        let v = VoiceCoordinator(training: VoiceTraining(defaults: UserDefaults(suiteName: "DevMeasureTests")!, persists: false), input: input)
        XCTAssertTrue(v.begin())
        let tr1 = try XCTUnwrap(v.trace)
        XCTAssertTrue(MicTrace.recording)
        await v._startTask?.value
        v.release()
        MicTrace.abandon(tr1, reason: "test")
        let done = expectation(description: "finished"); tr1.whenFinished { done.fulfill() }
        await fulfillment(of: [done], timeout: 3)
        try await Task.sleep(nanoseconds: 150_000_000)
        XCTAssertTrue(MicTrace.recording, "still inside the quiet period")
        try await Task.sleep(nanoseconds: 700_000_000)
        XCTAssertFalse(MicTrace.recording, "recorders are gone after the press and the quiet period")
        let text = try String(contentsOf: url, encoding: .utf8)
        print("MEASURE MIC LINE: \(text)")
        XCTAssertTrue(text.contains("[micbench] press 1 "), text)
        XCTAssertTrue(text.contains(" wall="), "unix time of the touch-down is on the line")
        XCTAssertFalse(text.contains("transcript\""), text)
        // the next press starts them again
        XCTAssertTrue(v.begin())
        let tr2 = try XCTUnwrap(v.trace)
        XCTAssertEqual(tr2.number, 2)
        XCTAssertTrue(MicTrace.recording)
        // an open press keeps them alive past the quiet period
        try await Task.sleep(nanoseconds: 900_000_000)
        MicTrace.stopIfIdle()
        XCTAssertTrue(MicTrace.recording, "a press still open is never cut off")
        v.cancel()
    }

    func testRefusedPressDoesNotLeaveTheRecordersOn() async throws {
        MicTrace.override = true; MicTrace.measureOverride = true
        MicTrace.resetForTest(); MicTrace.quietSeconds = 0.3
        defer { MicTrace.override = nil; MicTrace.measureOverride = nil; MicTrace.quietSeconds = 3; MicTrace.stopRecording(); MicTrace.resetForTest() }
        let tr = MicTrace.begin(t0: CACurrentMediaTime())
        XCTAssertTrue(MicTrace.recording)
        MicTrace.discard(tr)
        try await Task.sleep(nanoseconds: 800_000_000)
        XCTAssertFalse(MicTrace.recording)
    }

    func testPressThatIsNeverReleasedDoesNotKeepTheRecordersOn() async throws {
        MicTrace.override = true; MicTrace.measureOverride = true
        MicTrace.resetForTest(); MicTrace.quietSeconds = 0.2; MicTrace.openPressSeconds = 0.5
        defer { MicTrace.override = nil; MicTrace.measureOverride = nil; MicTrace.quietSeconds = 3; MicTrace.openPressSeconds = 60; MicTrace.stopRecording(); MicTrace.resetForTest() }
        _ = MicTrace.begin(t0: CACurrentMediaTime())          // cancelled: no release, no discard
        XCTAssertTrue(MicTrace.recording)
        try await Task.sleep(nanoseconds: 1_500_000_000)
        XCTAssertFalse(MicTrace.recording)
    }

    func testBenchAndVoiceLogPathsKeepTheirRecorders() async throws {
        MicTrace.override = true; MicTrace.measureOverride = false
        MicTrace.resetForTest(); MicTrace.quietSeconds = 0.2; MicTrace.printFinished = false
        defer { MicTrace.override = nil; MicTrace.measureOverride = nil; MicTrace.quietSeconds = 3; MicTrace.printFinished = true; MicTrace.stopRecording(); MicTrace.resetForTest() }
        let v = VoiceCoordinator(training: VoiceTraining(defaults: UserDefaults(suiteName: "DevMeasureTests")!, persists: false), input: FakeSpeechInput())
        XCTAssertTrue(v.begin())
        let tr = try XCTUnwrap(v.trace)
        await v._startTask?.value
        v.release()
        MicTrace.abandon(tr, reason: "test")
        let done = expectation(description: "finished"); tr.whenFinished { done.fulfill() }
        await fulfillment(of: [done], timeout: 3)
        try await Task.sleep(nanoseconds: 600_000_000)
        XCTAssertTrue(MicTrace.recording, "the bench / -VoiceLog 1 leave them on, as before")
        v.cancel()
    }
}
