//
//  MicTrace.swift
//  Per-press timing trace of the hold-to-talk mic (what a press costs, step by step) plus the audio / frame-pacing / main-thread disturbance
//  around it. Collected ONLY when `-VoiceLog 1` is on or `-MicBench N` runs (dev builds); when off every hook is one nil / Bool test and nothing
//  is allocated, no timer or observer exists. It changes nothing the player sees, hears or feels. Read the lines with Voice/MicBench.swift.
//
//  Units: "abs" = ms from touch-down; durations are ms; "r_" fields are ms from the release (the finger lifting).
//  Marks are stamped on the thread where the event happens (session queue, audio tap, notification thread); nothing hops to main first.
//

import Foundation
import AVFoundation
import QuartzCore

nonisolated enum TraceMark: Int, CaseIterable, Sendable {
    case begin, sessionAsked, queueEntered, categoryDone, activeDone, engineUp, live
    case startEntered, engineReady, analyzerBuilt, contextBegin, contextDone, analyzerStarted, volatile
    case release, listenOff, glowGone, engineStopped, finalized, transcript, heard, reaction, putBack
    /// `setCategory` returned, before `setAllowHapticsAndSystemSoundsDuringRecording(true)` (splits the category switch from the haptics flag). Appended last.
    case catSet
}

/// One press. All state behind one lock (marks arrive from several threads).
nonisolated final class PressTrace: @unchecked Sendable {
    let number: Int
    let cold: Bool
    let t0: Double
    let variant: String
    private let lock = NSLock()
    private var at: [Double?] = Array(repeating: nil, count: TraceMark.allCases.count)
    private var _overlap = true
    var overlap: Bool { get { lock.lock(); defer { lock.unlock() }; return _overlap } set { lock.lock(); _overlap = newValue; lock.unlock() } }
    private var _quick = false, _ears = "", _cat0 = "", _putBack = "pending", _finished = false, _timedOut = false
    private var _summary: PressSummary?
    private var waiters: [@Sendable () -> Void] = []

    init(number: Int, cold: Bool, t0: Double, variant: String) { self.number = number; self.cold = cold; self.t0 = t0; self.variant = variant }

    /// First write wins; a finished trace ignores everything.
    func mark(_ m: TraceMark, at t: Double = CACurrentMediaTime()) {
        lock.lock(); defer { lock.unlock() }
        guard !_finished, at[m.rawValue] == nil else { return }
        at[m.rawValue] = t
    }
    func time(_ m: TraceMark) -> Double? { lock.lock(); defer { lock.unlock() }; return at[m.rawValue] }
    /// ms from touch-down.
    func abs(_ m: TraceMark) -> Double? { time(m).map { ($0 - t0) * 1000 } }
    /// ms from release.
    func rel(_ m: TraceMark) -> Double? { guard let r = time(.release), let t = time(m) else { return nil }; return (t - r) * 1000 }
    /// Duration between two marks, ms.
    func span(_ a: TraceMark, _ b: TraceMark) -> Double? { guard let x = time(a), let y = time(b) else { return nil }; return (y - x) * 1000 }

    var quick: Bool { get { lock.lock(); defer { lock.unlock() }; return _quick } set { lock.lock(); _quick = newValue; lock.unlock() } }
    var ears: String { get { lock.lock(); defer { lock.unlock() }; return _ears } set { lock.lock(); _ears = newValue; lock.unlock() } }
    /// The session category the queue block found before it switched (first write wins).
    func setCategoryBefore(_ c: String) { lock.lock(); if _cat0.isEmpty { _cat0 = c }; lock.unlock() }
    var categoryBefore: String { lock.lock(); defer { lock.unlock() }; return _cat0 }
    /// ran = the hub put `.ambient` back; voided = a newer press cancelled it; none-ears = Ears owns the session (no put-back); no-hub.
    var putBackOutcome: String { get { lock.lock(); defer { lock.unlock() }; return _putBack } set { lock.lock(); _putBack = newValue; lock.unlock() } }
    var isFinished: Bool { lock.lock(); defer { lock.unlock() }; return _finished }
    var timedOut: Bool { lock.lock(); defer { lock.unlock() }; return _timedOut }
    var summary: PressSummary? { lock.lock(); defer { lock.unlock() }; return _summary }

    /// Calls `f` once when the trace is finished (at once if it already is).
    func whenFinished(_ f: @escaping @Sendable () -> Void) {
        lock.lock()
        if _finished { lock.unlock(); f(); return }
        waiters.append(f); lock.unlock()
    }
    func finish(_ s: PressSummary, timedOut: Bool) {
        lock.lock(); _summary = s; _finished = true; _timedOut = timedOut
        let w = waiters; waiters = []; lock.unlock()
        for f in w { f() }
    }
}

/// The numbers of one press, in print order. `nil` = not measured ("-").
nonisolated struct PressSummary: Sendable {
    var fields: [(String, Double?)] = []
    var extras: [(String, String)] = []
    /// Text fields printed after the numeric ones (new fields go at the end of the line; `extras` print before the numbers).
    var tail: [(String, String)] = []

    static func fmt(_ v: Double?) -> String { v.map { String(Int($0.rounded())) } ?? "-" }

    func line(number: Int, cold: Bool, variant: String, note: String? = nil) -> String {
        var s = "[micbench] press \(number) variant=\(variant) cold=\(cold ? 1 : 0)"
        for (k, v) in extras { s += " \(k)=\(v)" }
        for (k, v) in fields { s += " \(k)=\(Self.fmt(v))" }
        for (k, v) in tail { s += " \(k)=\(v)" }
        if let note { s += " \(note)" }
        return s
    }
}

nonisolated enum MicTrace {
    /// Test seam: nil = decided once at launch from `-VoiceLog 1` / `-MicBench N`.
    nonisolated(unsafe) static var override: Bool?
    private static let launchEnabled: Bool = isEnabled()
    /// The trace runs only where dev arguments are on (never in an App Store build), and only with `-VoiceLog 1` or `-MicBench N`.
    static func isEnabled(devArgs: Bool = DevArgs.enabled, defaults: UserDefaults = .standard) -> Bool {
        devArgs && (defaults.bool(forKey: "VoiceLog") || MicBench.count(devArgs: devArgs, defaults: defaults) > 0)
    }
    static var enabled: Bool { override ?? (launchEnabled || DevMeasure.enabled) }
    /// Test seam: nil = the measuring phone build (DevMeasure) switched the trace on and `-VoiceLog` / `-MicBench` did not.
    nonisolated(unsafe) static var measureOverride: Bool?
    /// Measuring mode: timings only (no recognised words), a wall-clock stamp on each line, and the recorders stop again after the press.
    /// False whenever `-VoiceLog 1` / `-MicBench N` is on, so those paths behave exactly as before.
    static var measureMode: Bool { measureOverride ?? (DevMeasure.enabled && !launchEnabled) }
    /// Seconds with no open press after the last line before the measuring-mode recorders stop (a test shortens it).
    nonisolated(unsafe) static var quietSeconds = 3.0
    /// A press with no line after this long (cancelled / interrupted: it never reached release) no longer keeps the recorders on (a test shortens it).
    nonisolated(unsafe) static var openPressSeconds = 60.0
    nonisolated(unsafe) private static var lastFinishAt = 0.0
    /// True while the frame / main-thread / playback recorders run (the stage's draw hook reads it: one Bool test per frame).
    nonisolated(unsafe) static private(set) var recording = false

    private static let lock = NSLock()
    nonisolated(unsafe) private static var _latest: PressTrace?
    nonisolated(unsafe) private static var presses = 0
    nonisolated(unsafe) private static var history: [PressTrace] = []
    nonisolated(unsafe) private static var frames: [Double] = []
    nonisolated(unsafe) private static var ticks: [Double] = []
    nonisolated(unsafe) private static var playback: [(t: Double, expected: Bool, playing: Bool)] = []
    nonisolated(unsafe) private static var events: [(t: Double, kind: String, detail: String)] = []
    nonisolated(unsafe) private static var recordStart = 0.0
    nonisolated(unsafe) private static var glowWait: PressTrace?
    nonisolated(unsafe) private static var observers: [NSObjectProtocol] = []
    nonisolated(unsafe) private static var probe: Timer?
    nonisolated(unsafe) private static var probeN = 0
    nonisolated(unsafe) private static var spanLog: [(s: Double, e: Double, name: String, sub: Bool)] = []
    /// Test seam: nil = decided from `-MicProbe` and the mode (see `playerProbeOn`).
    nonisolated(unsafe) static var probeOverride: Bool?
    /// Whether the 10 ms timer also reads the music players' state (`AudioHub.traceMusicProbe()`, on main, every 50 ms: AVAudioPlayer `isPlaying` / `currentTime`).
    /// Measuring mode (the default-on phone path): OFF, because the reads are themselves main-thread audio calls that can wait on a route change. `-VoiceLog 1` / `-MicBench N`: ON as before.
    /// `-MicProbe 0` switches it off for those too; `-MicProbe 1` switches it on in measuring mode. Dev builds only.
    static func playerProbeOn(measureMode: Bool, devArgs: Bool = DevArgs.enabled, defaults: UserDefaults = .standard) -> Bool {
        guard devArgs else { return !measureMode }
        if defaults.object(forKey: "MicProbe") != nil { return defaults.integer(forKey: "MicProbe") != 0 }
        return !measureMode
    }
    /// Where lines are appended (Documents/micbench.log); a test points it elsewhere.
    nonisolated(unsafe) static var logURL: URL = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("micbench.log")
    /// Prints every finished press (the bench prints its own, with the quick flag).
    nonisolated(unsafe) static var printFinished = true
    /// The scene-music engine's identity (refreshed at each press), so a configuration-change notice can say whose engine it was.
    nonisolated(unsafe) static var sceneEngineID: ObjectIdentifier?
    static let q = DispatchQueue(label: "io.mgsllc.BobV1.micbench", qos: .utility)

    /// The newest press (the input's start / stop side stamps it; release-side code captures its own).
    static var latest: PressTrace? { lock.lock(); defer { lock.unlock() }; return _latest }

    // MARK: press

    /// A press began (touch-down). nil when the trace is off: the whole cost of a press with the trace off is this call.
    @MainActor
    static func begin(t0: Double, variant: String = MicBench.variant()) -> PressTrace? {
        guard enabled else { return nil }
        sceneEngineID = AudioHub.shared.traceSceneEngineID
        startRecording()
        if measureMode { scheduleStopIfIdle(finishedAt: 0, rearm: true) }          // a press that is cancelled never reaches finalize / discard: this check ends the recorders anyway
        lock.lock()
        let t = PressTrace(number: presses + 1, cold: presses == 0, t0: t0, variant: variant)
        presses += 1
        _latest = t
        history.append(t); if history.count > 60 { history.removeFirst(20) }
        lock.unlock()
        t.ears = "\(Ears.shared.state)"
        return t
    }

    /// The press never opened (mode refused): forget it.
    static func discard(_ t: PressTrace?) {
        guard let t else { return }
        lock.lock(); history.removeAll { $0 === t }; if _latest === t { _latest = history.last }; presses = max(0, presses - 1); lock.unlock()
        if measureMode { scheduleStopIfIdle(finishedAt: CACurrentMediaTime()) }          // a refused press started the recorders: they must not stay on
    }

    /// The finger lifted: start watching for the end (put-back + 1 s, or 8 s after the release).
    static func released(_ t: PressTrace?) {
        guard let t else { return }
        t.mark(.release)
        lock.lock(); glowWait = t; lock.unlock()
        watch(t)
    }

    private static func watch(_ t: PressTrace) {
        q.asyncAfter(deadline: .now() + 0.1) {
            guard !t.isFinished else { return }
            let now = CACurrentMediaTime()
            let pb = t.time(.putBack), r = t.time(.release) ?? now
            if let pb, now >= pb + 1.0 { finalize(t, timedOut: false) }
            else if now >= r + 8 { finalize(t, timedOut: true) }
            else { watch(t) }
        }
    }

    /// Ends a press that will never see its release (the bench calls it when `release()` did nothing).
    static func abandon(_ t: PressTrace?, reason: String) {
        guard let t, !t.isFinished else { return }
        q.async { finalize(t, timedOut: true, note: reason) }
    }

    // MARK: recorders

    @MainActor
    private static func startRecording() {
        guard !recording else { return }
        lock.lock(); recordStart = CACurrentMediaTime(); lock.unlock()
        recording = true
        let nc = NotificationCenter.default
        // queue nil: the observer runs on the posting thread and stamps there
        observers.append(nc.addObserver(forName: .AVAudioEngineConfigurationChange, object: nil, queue: nil) { n in
            let ours = (n.object as AnyObject?).map { ObjectIdentifier($0) } == sceneEngineID
            record("cfg", ours ? "scene" : "other")
        })
        observers.append(nc.addObserver(forName: AVAudioSession.routeChangeNotification, object: nil, queue: nil) { n in
            let r = (n.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt) ?? 99
            record("route", "reason\(r)")
        })
        observers.append(nc.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: nil) { n in
            let r = (n.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt) ?? 99
            record("intr", "type\(r)")
        })
        // Per fire (main thread, every 10 ms): one clock read and one timestamp appended under the lock. That is all the timer does when the player probe is off (measuring mode);
        // its only use is to show gaps in the main thread's run loop. With the probe on, every 5th fire also reads the players (AudioHub.traceMusicProbe).
        let probeOn = probeOverride ?? playerProbeOn(measureMode: measureMode)
        let p = Timer(timeInterval: 0.01, repeats: true) { _ in
            let now = CACurrentMediaTime()
            var sample: (Bool, Bool)?
            if probeOn { probeN += 1; if probeN % 5 == 0 { sample = MainActor.assumeIsolated { AudioHub.shared.traceMusicProbe() } } }
            lock.lock()
            ticks.append(now); if ticks.count > 4000 { ticks.removeFirst(1500) }
            if let s = sample { playback.append((now, s.0, s.1)); if playback.count > 1500 { playback.removeFirst(500) } }
            lock.unlock()
        }
        RunLoop.main.add(p, forMode: .common)
        probe = p
    }

    /// Real draw timestamps from the Metal view (called from `MelonStageController.draw` only while `recording`).
    static func frame(_ now: Double) {
        lock.lock()
        frames.append(now); if frames.count > 6000 { frames.removeFirst(2000) }
        let g = glowWait; glowWait = nil
        lock.unlock()
        if let g, g.time(.listenOff) != nil { g.mark(.glowGone, at: now) } else if let g { lock.lock(); glowWait = g; lock.unlock() }
    }

    /// A route change, engine configuration change, interruption or scene-music restart (stamped where it happened).
    static func record(_ kind: String, _ detail: String) {
        guard recording else { return }
        lock.lock(); events.append((CACurrentMediaTime(), kind, detail)); if events.count > 400 { events.removeFirst(100) }; lock.unlock()
    }

    /// A named main-thread span (PerfMeter.span / sub) of 1 ms or more finished: kept for naming what covered a main-thread gap. Spans of 30 ms or more also go into the events.
    static func spanDone(_ name: String, ms: Double, sub: Bool = false) {
        guard recording, ms >= 1 else { return }
        let e = CACurrentMediaTime()
        lock.lock()
        spanLog.append((e - ms / 1000, e, name, sub)); if spanLog.count > 800 { spanLog.removeFirst(200) }
        if ms >= 30 { events.append((e, "span", "\(name):\(Int(ms.rounded()))")); if events.count > 400 { events.removeFirst(100) } }
        lock.unlock()
    }

    // MARK: summary

    private struct Win { var n = 0, med = 0.0, worst = 0.0, over25 = 0 }

    /// Gaps between consecutive stamps that overlap the window `[a, b]`. A gap that opens inside the window and closes after it is counted too, clipped to `b` and flagged
    /// `open` (before this, such a gap was dropped: a press with nothing drawn for a second read as 16 ms). `end` = a stamp for "now" that closes the last gap.
    struct Gap { var start: Double, ms: Double, open: Bool }
    static func gaps(_ stamps: [Double], _ a: Double, _ b: Double, end: Double? = nil) -> [Gap] {
        var out: [Gap] = []
        var prev: Double?
        for t in stamps + (end.map { [$0] } ?? []) where t >= a - 0.5 {
            // a stamp past `b` closes a gap that crossed the window end: it counts (clipped to `b`, flagged open) only when the gap itself is longer than 50 ms
            // (a normal 10 ms / 16 ms step that happens to straddle `b` is not a gap, as before)
            if let p = prev, t >= a, p <= b, t <= b || t - p > 0.05 {
                out.append(Gap(start: p, ms: (Swift.min(t, b) - p) * 1000, open: t > b))
            }
            prev = t
            if t > b { break }
        }
        return out
    }
    private static func longest(_ g: [Gap]) -> Gap? { g.max { $0.ms < $1.ms } }

    private static func frameWindow(_ f: [Double], _ a: Double, _ b: Double, end: Double? = nil) -> (win: Win, open: Bool)? {
        let g = gaps(f, a, b, end: end)
        guard !g.isEmpty else { return nil }
        let s = g.map(\.ms).sorted()
        return (Win(n: g.count, med: s[s.count / 2], worst: s.last ?? 0, over25: s.filter { $0 > 25 }.count), g.contains { $0.open })
    }
    /// The longest gap between main-queue probe ticks (10 ms nominal) inside the window, with the open-at-end flag.
    private static func mainGap(_ k: [Double], _ a: Double, _ b: Double, end: Double? = nil) -> Gap? { longest(gaps(k, a, b, end: end)) }

    /// The name of the span that covered most of `[from, to]` (a span of the main thread, never added to its own parts), or "unattributed" (< 30 % covered).
    /// A sub-span that covered 30 % or more is appended after a slash.
    static func attribute(_ log: [(s: Double, e: Double, name: String, sub: Bool)], _ from: Double, _ to: Double) -> String {
        let len = to - from
        guard len > 0 else { return "unattributed" }
        var top: [String: Double] = [:], subs: [String: Double] = [:]
        for x in log where x.e > from && x.s < to {
            let o = Swift.min(x.e, to) - Swift.max(x.s, from)
            if x.sub { subs[x.name, default: 0] += o } else { top[x.name, default: 0] += o }
        }
        guard let t = top.max(by: { $0.value < $1.value }), t.value >= len * 0.3 else {
            if let u = subs.max(by: { $0.value < $1.value }), u.value >= len * 0.3 { return "/" + u.key }
            return "unattributed"
        }
        if let u = subs.max(by: { $0.value < $1.value }), u.value >= len * 0.3 { return t.key + "/" + u.key }
        return t.key
    }

    private static func finalize(_ t: PressTrace, timedOut: Bool, note: String? = nil) {
        lock.lock()
        let f = frames, k = ticks, pb = playback, ev = events, rs = recordStart, sl = spanLog
        let idx = history.firstIndex { $0 === t }
        let prev = idx.flatMap { $0 > 0 ? history[$0 - 1] : nil }
        lock.unlock()
        let t0 = t.t0, tr = t.time(.release), tp = t.time(.putBack)
        let end = (tp ?? (tr ?? t0)) + 1.0
        var s = PressSummary()
        func put(_ k: String, _ v: Double?) { s.fields.append((k, v)) }
        s.extras = [("overlap", t.overlap ? "1" : "0"), ("quick", t.quick ? "1" : "0"), ("ears", t.ears), ("cat0", t.categoryBefore.replacingOccurrences(of: "AVAudioSessionCategory", with: "")),
                    ("putBackOutcome", t.putBackOutcome)]
        if let note { s.extras.append(("note", note)) }
        if timedOut { s.extras.append(("timedOut", "1")) }
        put("begin", t.abs(.begin)); put("asked", t.abs(.sessionAsked))
        put("queueWait", t.span(.sessionAsked, .queueEntered)); put("setCategory", t.span(.queueEntered, .categoryDone))
        put("setActive", t.span(.categoryDone, .activeDone)); put("engine", t.span(.activeDone, .engineUp))
        put("engineUp", t.abs(.engineUp)); put("live", t.abs(.live))
        put("startAt", t.abs(.startEntered)); put("gateWait", t.span(.startEntered, .engineReady))
        put("analyzer", t.span(.engineReady, .analyzerBuilt)); put("setContext", t.span(.contextBegin, .contextDone))
        put("analyzerStart", t.span(.contextDone, .analyzerStarted)); put("analyzerUp", t.abs(.analyzerStarted)); put("volatile", t.abs(.volatile))
        put("hold", t.abs(.release))
        for (name, m) in [("r_listenOff", TraceMark.listenOff), ("r_glowGone", .glowGone), ("r_engineStop", .engineStopped), ("r_finalize", .finalized),
                          ("r_transcript", .transcript), ("r_heard", .heard), ("r_reaction", .reaction), ("r_putBack", .putBack)] { put(name, t.rel(m)) }
        // disturbance: touch-down .. put-back + 1 s
        let mine = ev.filter { $0.t >= t0 && $0.t <= end }
        func count(_ kind: String) -> Double { Double(mine.filter { $0.kind == kind }.count) }
        put("cfg", count("cfg")); put("route", count("route")); put("intr", count("intr")); put("sceneRestart", count("sceneRestart"))
        if !mine.isEmpty { s.extras.append(("events", mine.map { "\($0.kind)(\($0.detail))@+\(Int(($0.t - t0) * 1000))" }.joined(separator: ","))) }
        // playback: samples every 50 ms; a sample where the music is expected but not advancing is "down"
        let inWin = pb.filter { $0.t >= t0 && $0.t <= end }
        var down = 0.0, run = 0.0, longest = 0.0
        for i in 1..<Swift.max(inWin.count, 1) where inWin.count > 1 {
            let dt = (inWin[i].t - inWin[i - 1].t) * 1000
            if inWin[i - 1].expected && !inWin[i - 1].playing && inWin[i].expected && !inWin[i].playing { down += dt; run += dt; longest = Swift.max(longest, run) } else { run = 0 }
        }
        let expected = inWin.contains { $0.expected }
        put("playDown", expected ? down : nil); put("playGap", expected ? longest : nil)
        // frames and main thread: control (2 s before), the press window (touch-down to live + 0.5 s, at least 1 s), the second after release
        let nowT = CACurrentMediaTime()
        let quietCtl = !t.quick && rs <= t0 - 2 && (prev?.time(.putBack).map { $0 <= t0 - 2 } ?? true)
        s.extras.append(("ctlQuiet", quietCtl ? "1" : "na"))
        var newFields: [(String, Double?)] = []
        func win(_ name: String, _ a: Double, _ b: Double, valid: Bool = true, report: Bool = false) {
            let w = valid ? frameWindow(f, a, b, end: nowT) : nil
            put("\(name)_ivMed", w?.win.med); put("\(name)_ivWorst", w?.win.worst); put("\(name)_over25", w.map { Double($0.win.over25) })
            let g = valid ? mainGap(k, a, b, end: nowT) : nil
            put("\(name)_main", g?.ms)
            guard report else { return }
            newFields.append(("\(name)_mainOpen", valid ? (g?.open == true ? 1 : 0) : nil)); newFields.append(("\(name)_frameOpen", valid ? (w?.open == true ? 1 : 0) : nil))
            newFields.append(("\(name)_gapAt", g.map { ($0.start - (name == "rel" ? (tr ?? t0) : t0)) * 1000 })); newFields.append(("\(name)_gapMs", g?.ms))
            if let g { s.tail.append(("\(name)_gapSpan", attribute(sl, g.start, g.start + g.ms / 1000))) } else { s.tail.append(("\(name)_gapSpan", "-")) }
        }
        win("ctl", t0 - 2, t0, valid: quietCtl)
        win("press", t0, Swift.max(t0 + 1, (t.time(.live) ?? 0) + 0.5), report: true)
        if let tr { win("rel", tr, tr + 1, report: true) }
        for (k, v) in newFields { put(k, v) }
        put("catOnly", t.span(.queueEntered, .catSet)); put("hapticsFlag", t.span(.catSet, .categoryDone))
        t.finish(s, timedOut: timedOut)
        if printFinished && MicBench.active == false {
            var l = s.line(number: t.number, cold: t.cold, variant: t.variant)
            // measuring mode: unix seconds of the touch-down, to line presses up with the perf windows (appended last; the other fields are untouched)
            if measureMode { l += String(format: " wall=%.1f", Date().timeIntervalSince1970 - (CACurrentMediaTime() - t0)) }
            emit(l)
        }
        if measureMode { scheduleStopIfIdle(finishedAt: CACurrentMediaTime()) }
    }

    /// Measuring mode only: once the last open press has finished and its line is written, and `quietSeconds` have passed, the 10 ms timer and the
    /// three observers go away; the next press starts them again (`begin` -> `startRecording`). Runs on the main thread, as `begin` does, so a new press cannot slip in between.
    private static func scheduleStopIfIdle(finishedAt: Double, rearm: Bool = false) {
        lock.lock(); if !rearm { lastFinishAt = finishedAt }; lock.unlock()
        DispatchQueue.main.asyncAfter(deadline: .now() + quietSeconds) {
            MainActor.assumeIsolated { stopIfIdle() }
        }
    }

    @MainActor
    static func stopIfIdle() {
        guard recording, measureMode else { return }
        let now = CACurrentMediaTime()
        lock.lock()
        let open = history.contains { !$0.isFinished && now - $0.t0 < openPressSeconds }      // a press that never got its release is forgotten after a minute
        let quiet = now - lastFinishAt >= quietSeconds - 0.05
        lock.unlock()
        if !open && quiet { stopRecording() }
        else if open { scheduleStopIfIdle(finishedAt: lastFinishAt, rearm: true) }          // a press is still open (or never released): look again later
    }

    /// NSLog + append to Documents/micbench.log, off the main thread (this runs on `q`).
    static func emit(_ line: String) {
        NSLog("%@", line)
        let data = Data((line + "\n").utf8)
        if let h = try? FileHandle(forWritingTo: logURL) { defer { try? h.close() }; _ = try? h.seekToEnd(); try? h.write(contentsOf: data) }
        else { try? data.write(to: logURL) }
    }

    /// Stops the recorders (tests; the bench leaves them on).
    @MainActor
    static func stopRecording() {
        probe?.invalidate(); probe = nil
        for o in observers { NotificationCenter.default.removeObserver(o) }
        observers = []
        recording = false
        lock.lock(); frames = []; ticks = []; playback = []; events = []; spanLog = []; glowWait = nil; lock.unlock()
    }
    static func resetForTest() {
        lock.lock(); _latest = nil; presses = 0; history = []; lock.unlock()
    }
}
