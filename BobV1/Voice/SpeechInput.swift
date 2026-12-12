import Foundation
import AVFoundation
import Speech

/// Whether the mic + on-device dictation can be used right now.
enum VoiceAvailability: Equatable {
    case unknown
    case needsDownload(progress: Double)
    case ready
    case unavailable(reason: String)
    case denied
}

enum SpeechInputError: Error {
    case notReady
    case noFormat
    case alreadyRunning
}

/// Push-to-talk speech source. One start()/stop() pair per press.
@MainActor
protocol SpeechInput: AnyObject {
    var availability: VoiceAvailability { get }
    /// 0...1 smoothed RMS, called on main while started.
    var onLevel: ((Float) -> Void)? { get set }
    /// Permission + asset install + optional prepareToAnalyze. Never throws.
    func prepare(contextualWords: [String]) async
    /// Make a failed `prepare` (offline first run, permission changed in Settings) retryable: back to `.unknown`.
    func resetForRetry()
    func start(contextualWords: [String]) async throws
    /// The same, for a press that can tell the input it has been released already (see `MicPress`). Inputs that ignore it behave as before.
    func start(contextualWords: [String], press: MicPress?) async throws
    /// Final transcript ("" if nothing). Keeps recording for a short post-roll first (the tail of the last word).
    func stop() async -> String
    /// The same, with the press it ends: the post-roll counts from that press's release (see `MicPress.postRollLeft`).
    func stop(press: MicPress?) async -> String
    /// Speculatively brings the mic up (first tap of a double-tap, mic-button touch-down) so the first word is not lost. Silent no-op if unavailable.
    func warmUp()
    /// Tears a speculative warm-up down if no `start` follows. Safe any time.
    func coolDown()
    /// Stops at once with no post-roll; the transcript is discarded.
    func abort() async
    /// Calls `handler` (main actor, once) when the next real input buffer arrives from the mic tap. Inputs with no tap signal never call it
    /// (the coordinator's 1.2 s watchdog then goes live once `start` has returned).
    func armLive(_ handler: @escaping @MainActor () -> Void)
    /// The finger lifted and `stop()` / `abort()` follows: a `start` that comes in before the tail has torn the engine down waits for that
    /// (it never fails with "already running"), and a `armLive` made meanwhile is kept for it. Always followed by `stop()` or `abort()`.
    func willStop()
    /// A new press arrived while the post-roll still records: end the post-roll now (the previous command still finishes and returns its transcript).
    func cutPostRoll()
}

extension SpeechInput {
    func start(contextualWords: [String], press: MicPress?) async throws { try await start(contextualWords: contextualWords) }
    func stop(press: MicPress?) async -> String { await stop() }
    func willStop() {}
    func cutPostRoll() {}
    func warmUp() {}
    func coolDown() {}
    func abort() async { _ = await stop() }
    func armLive(_ handler: @escaping @MainActor () -> Void) {}
}

// MARK: - Fake

@MainActor
final class FakeSpeechInput: SpeechInput {
    private(set) var availability: VoiceAvailability = .ready
    var onLevel: ((Float) -> Void)?
    /// Overrides `-VoiceFakeText` when set.
    var nextTranscript: String?
    /// `-VoiceFakeSeq "sit|sit|banana"`: one transcript per listen, in order (the last one repeats). Empty items are silence.
    var sequence: [String] = (UserDefaults.standard.string(forKey: "VoiceFakeSeq") ?? "").split(separator: "|", omittingEmptySubsequences: false).map(String.init)
    private var seqIndex = 0
    private(set) var isStarted = false
    private(set) var lastContextualWords: [String] = []
    private var timer: Timer?
    private var phase: Double = 0
    /// Simulated failing warm-ups left (`-VoiceFakeWarmFail n`); exercises the same gate as the real input.
    var warmFailures = UserDefaults.standard.integer(forKey: "VoiceFakeWarmFail")
    private(set) var warmUps = 0
    let gate = MicWarmGate()
    /// The first-buffer signal: fires when `start` returns (the fake's engine is up) unless a test turns `autoLive` off and calls `fireLive()` itself.
    var autoLive = true
    private(set) var liveHandler: (@MainActor () -> Void)?
    func armLive(_ handler: @escaping @MainActor () -> Void) { liveHandler = handler }
    /// Test seam: "the first input buffer arrived".
    func fireLive() { let h = liveHandler; liveHandler = nil; h?() }

    init() {}
    nonisolated deinit {}

    func prepare(contextualWords: [String]) async { availability = .ready }

    /// Times the (fake) session was deactivated by a failed warm-up; mirrors the real input's decision at failure time.
    private(set) var sessionDeactivations = 0
    private var isStarting = false

    private func fakeEngine(isWarm: Bool) async -> Bool {
        warmUps += 1
        try? await Task.sleep(nanoseconds: 5_000_000)     // engine bring-up is async (the real one awaits a detached start)
        if warmFailures > 0 {
            warmFailures -= 1
            if isWarm, DictationSpeechInput.shouldDeactivateAfterFailedWarm(deactivateOnFail: true, starting: isStarting) {
                Task { [weak self] in          // same settle re-check as the real input
                    try? await Task.sleep(nanoseconds: UInt64(VoiceAudioTuning.warmFailSettle * 1e9))
                                        guard let self, !self.isStarting, !self.isStarted, self.gate.isSettledFailed else { return }
                    self.gate.invalidate(); self.sessionDeactivations += 1
                }
            }
            return false
        }
        return true
    }

    func warmUp() { gate.warm { [weak self] in await self?.fakeEngine(isWarm: true) ?? false } }

    func start(contextualWords: [String]) async throws {
        isStarting = true
        let ok = await gate.ready(stillRunning: { true }, { [weak self] in await self?.fakeEngine(isWarm: false) ?? false }, beforeRetry: {})
        isStarting = false
        gate.invalidate()
        guard ok else { throw SpeechInputError.noFormat }
        lastContextualWords = contextualWords
        isStarted = true
        phase = 0
        if autoLive { fireLive() }
        timer?.invalidate()
        let t = Timer(timeInterval: 1.0 / 30.0, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
        tick()
    }

    private func tick() {
        guard isStarted else { return }
        phase += 1.0 / 30.0
        let v = 0.5 + 0.4 * sin(phase * 2 * .pi * 2.5)
        onLevel?(Float(max(0.05, min(1, v))))
    }

    func stop() async -> String {
        timer?.invalidate()
        timer = nil
        let was = isStarted
        isStarted = false
        guard was else { return "" }
        if let t = nextTranscript { nextTranscript = nil; return t }
        if !sequence.isEmpty, !(sequence.count == 1 && sequence[0].isEmpty) { let t = sequence[min(seqIndex, sequence.count - 1)]; seqIndex += 1; return t }
        return UserDefaults.standard.string(forKey: "VoiceFakeText") ?? ""
    }
}

// MARK: - Factory

extension SpeechInput {
    func resetForRetry() {}
}

enum SpeechInputFactory {
    @MainActor
    static func make(defaults: UserDefaults = .standard) -> SpeechInput {
        defaults.bool(forKey: "VoiceFakeMic") ? FakeSpeechInput() : DictationSpeechInput()
    }
}

// MARK: - Real

nonisolated enum VoiceAudioTuning {
    /// The mic keeps recording this long after release before it stops and finalises (the glow still hides at once).
    static let postRoll: TimeInterval = 0.4
    /// Audio kept from engine start until the analyzer stream is attached.
    static let preRollSeconds: Double = 1.5
    /// A warm-up with no hold after it is torn down after this long.
    static let warmTimeout: TimeInterval = 2.5
    /// A warm engine that failed (or died) is brought up again this many times inside `start` before the press gives up.
    static let warmRetries = 1
    /// A failed warm-up deactivates the session only if no press has taken over after this long.
    static let warmFailSettle: Double = 0.3
}

nonisolated enum VoiceTranscriptLog {
    static var on: Bool { UserDefaults.standard.bool(forKey: "VoiceLog") }
    static func log(_ s: @autoclosure () -> String) { if on { NSLog("[voice] %@", s()) } }
}

/// Collects dictation results: finals are committed, the latest volatile text is a fallback (and the tail after the last final).
nonisolated struct TranscriptAccumulator {
    private(set) var finals: [String] = []
    private(set) var volatile = ""
    mutating func add(text: String, isFinal: Bool) {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if isFinal { if !t.isEmpty { finals.append(t) }; volatile = "" } else { volatile = t }
    }
    var result: String {
        (finals + (volatile.isEmpty ? [] : [volatile])).joined(separator: " ").trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

/// Audio-thread side of the pipe: converts tap buffers and feeds the analyzer stream. Until a stream is attached the converted buffers
/// are kept in a ring (the last `preRollSeconds`); `attach` flushes them first, so nothing recorded before the analyzer started is lost.
final class AudioPipe: @unchecked Sendable {
    nonisolated deinit {}          // (not an isolated deinit: it aborts on the iOS 26.2 runtime, see RoomSwitchTeardownTests)
    let format: AVAudioFormat
    private let onLevel: @Sendable (Float) -> Void
    private let lock = NSLock()
    private var continuation: AsyncStream<AnalyzerInput>.Continuation?
    private var pending: [AVAudioPCMBuffer] = []
    private var pendingFrames = 0
    private var converter: AVAudioConverter?
    private var smoothed: Float = 0
    private(set) var buffersBefore = 0
    private(set) var buffersAfter = 0
    private(set) var convertFailures = 0
    private let onFirstBuffer: @Sendable () -> Void
    private var armed = false

    init(format: AVAudioFormat, onLevel: @escaping @Sendable (Float) -> Void = { _ in }, onFirstBuffer: @escaping @Sendable () -> Void = {}) {
        self.format = format
        self.onLevel = onLevel
        self.onFirstBuffer = onFirstBuffer
    }

    /// The next buffer from the tap calls `onFirstBuffer` once (a press is waiting for proof that the mic is live). Idempotent.
    func arm() { lock.lock(); armed = true; lock.unlock() }

    func handle(_ buffer: AVAudioPCMBuffer) {
        lock.lock(); let fire = armed; armed = false; lock.unlock()
        if fire { onFirstBuffer() }
        guard let out = convert(buffer) else {
            lock.lock(); convertFailures += 1; let n = convertFailures; lock.unlock()
            if n <= 3 { VoiceTranscriptLog.log("converter failed (\(buffer.format) -> \(format)) #\(n)") }
            return
        }
        lock.lock()
        if let c = continuation {
            buffersAfter += 1
            lock.unlock()
            reportLevel(buffer)
            c.yield(AnalyzerInput(buffer: out))
        } else {
            buffersBefore += 1
            pending.append(out); pendingFrames += Int(out.frameLength)
            let cap = Int(format.sampleRate * VoiceAudioTuning.preRollSeconds)
            while pendingFrames > cap, pending.count > 1 { pendingFrames -= Int(pending.removeFirst().frameLength) }
            lock.unlock()
        }
    }

    /// Flushes the buffered audio into the stream, then forwards live.
    @discardableResult
    func attach(_ c: AsyncStream<AnalyzerInput>.Continuation) -> Int {
        lock.lock(); defer { lock.unlock() }
        let n = pending.count
        for b in pending { c.yield(AnalyzerInput(buffer: b)) }
        pending = []; pendingFrames = 0
        continuation = c
        return n
    }

    func finish() {
        lock.lock(); let c = continuation; continuation = nil; pending = []; pendingFrames = 0; lock.unlock()
        c?.finish()
    }

    private func reportLevel(_ buffer: AVAudioPCMBuffer) {
        guard let ch = buffer.floatChannelData?[0], buffer.frameLength > 0 else { return }
        let n = Int(buffer.frameLength)
        var sum: Float = 0
        for i in 0..<n { sum += ch[i] * ch[i] }
        let rms = (sum / Float(n)).squareRoot()
        // Map roughly -50 dB...-10 dB to 0...1.
        let db = 20 * log10(max(rms, 1e-6))
        let norm = max(0, min(1, (db + 50) / 40))
        smoothed += (norm - smoothed) * (norm > smoothed ? 0.6 : 0.25)
        onLevel(smoothed)
    }

    private func convert(_ buffer: AVAudioPCMBuffer) -> AVAudioPCMBuffer? {
        if buffer.format == format { return buffer }
        if converter == nil || converter?.outputFormat != format {
            converter = AVAudioConverter(from: buffer.format, to: format)
            converter?.primeMethod = .none
        }
        guard let converter else { return nil }
        let ratio = converter.outputFormat.sampleRate / converter.inputFormat.sampleRate
        let cap = AVAudioFrameCount((Double(buffer.frameLength) * ratio).rounded(.up))
        guard cap > 0, let out = AVAudioPCMBuffer(pcmFormat: converter.outputFormat, frameCapacity: cap) else { return nil }
        var err: NSError?
        var done = false
        let status = converter.convert(to: out, error: &err) { _, ptr in
            defer { done = true }
            ptr.pointee = done ? .noDataNow : .haveData
            return done ? nil : buffer
        }
        if status == .error { VoiceTranscriptLog.log("AVAudioConverter error: \(String(describing: err))"); return nil }
        return out
    }
}

/// Hands the freshly started engine back to the main actor (it is not used from two threads at once).
private struct EngineBox: @unchecked Sendable {
    let engine: AVAudioEngine
    init(_ e: AVAudioEngine) { engine = e }
}

@MainActor
final class DictationSpeechInput: SpeechInput {
    private(set) var availability: VoiceAvailability = .unknown
    var onLevel: ((Float) -> Void)?
    var postRoll: TimeInterval = VoiceAudioTuning.postRoll

    private var locale: Locale?
    private var analyzerFormat: AVAudioFormat?
    private var engine: AVAudioEngine?
    private var analyzer: SpeechAnalyzer?
    private var pipe: AudioPipe?
    private var collector: Task<String, Never>?
    private let gate = MicWarmGate()
    private var coolTask: Task<Void, Never>?
    private var isRunning = false
    private var starting = false
    private var sessionActive = false
    private var t0 = CACurrentMediaTime()

    init() {}
    nonisolated deinit {}

    private static func makeTranscriber(_ locale: Locale) -> DictationTranscriber {
        // Same as the .phrase preset (short form) but with volatile results, so a short phrase is still heard if no final arrives.
        DictationTranscriber(locale: locale, contentHints: [.shortForm], transcriptionOptions: [.punctuation],
                             reportingOptions: [.volatileResults], attributeOptions: [])
    }

    /// The `.unavailable` reason for a failed first-run speech download (the player needs the internet once).
    static let needsInternetReason = "needs-internet"

    func resetForRetry() {
        guard !isRunning, !starting else { return }
        switch availability {
        case .unavailable: availability = .unknown
        case .denied: if AVAudioApplication.shared.recordPermission != .denied { availability = .unknown }
        default: break
        }
    }

    func prepare(contextualWords: [String]) async {
        // Permission.
        let granted = await AVAudioApplication.requestRecordPermission()
        guard granted else { availability = .denied; return }
        // Locale.
        guard let loc = await DictationTranscriber.supportedLocale(equivalentTo: Locale.current) else {
            availability = .unavailable(reason: "Language not supported"); return
        }
        locale = loc
        let module = Self.makeTranscriber(loc)
        // Assets.
        do {
            if let req = try await AssetInventory.assetInstallationRequest(supporting: [module]) {
                availability = .needsDownload(progress: 0)
                let progress = req.progress
                let watcher = Task { @MainActor [weak self] in
                    while !Task.isCancelled {
                        self?.availability = .needsDownload(progress: progress.fractionCompleted)
                        try? await Task.sleep(nanoseconds: 200_000_000)
                    }
                }
                defer { watcher.cancel() }
                do { try await req.downloadAndInstall() } catch {
                    availability = .unavailable(reason: Self.needsInternetReason)          // retried on the next mic tap and on returning to the app
                    return
                }
            }
            _ = try? await AssetInventory.reserve(locale: loc)
            guard let fmt = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [module]) else {
                availability = .unavailable(reason: "No audio format"); return
            }
            analyzerFormat = fmt
            let analyzer = SpeechAnalyzer(modules: [module])
            try? await analyzer.prepareToAnalyze(in: fmt)
            await analyzer.cancelAndFinishNow()
            availability = .ready
        } catch {
            availability = .unavailable(reason: "\(error.localizedDescription)")
        }
    }

    // MARK: warm-up

    /// Record permission as the system reports it (a seam: tests set it). The warm path only ever READS it, it never prompts.
    nonisolated(unsafe) static var recordPermissionGranted: () -> Bool = { AVAudioApplication.shared.recordPermission == .granted }

    /// What the last press's warm-up did to the queued `.ambient` put-back (the "mic live after" log line).
    private(set) var lastPutBackSkipped = false
    private var liveHandler: (@MainActor () -> Void)?
    private var prepareTask: Task<Void, Never>?

    func armLive(_ handler: @escaping @MainActor () -> Void) {
        if settling { pendingLive = handler; return }          // the previous listen's teardown would clear it: kept for after
        liveHandler = handler
        pipe?.arm()                  // the engine is already up (pre-warm): the next buffer is the proof
        if MicSessionTuning.armLaunched { launchedPipe?.arm() }          // `-MicVariant armLaunched`: the pipe of the launch in flight, so "live" follows the first buffer, not the main-actor resume
    }
    /// `-MicVariant armLaunched` only: the pipe `launchEngine` made, until the engine is torn down.
    private var launchedPipe: AudioPipe?

    private func liveFired() { let h = liveHandler; liveHandler = nil; h?() }

    /// Ready: warm. Unknown: warm only when permission is ALREADY granted (never prompt from the warm path; undetermined / denied keep the press flow).
    nonisolated static func shouldWarm(availability: VoiceAvailability, permissionGranted: () -> Bool) -> Bool {
        switch availability {
        case .ready: return true
        case .unknown: return permissionGranted()
        default: return false
        }
    }
    /// Warm-ups started (tests).
    var warmMakes: Int { gate.makes }

    // MARK: the tail of the previous command (a press can open during it)

    /// Between `willStop()` and the engine teardown of the previous listen (the post-roll). A press's `start` waits here.
    private var settling = false
    private var settleWaiters: [CheckedContinuation<Void, Never>] = []
    private var settleGuard: Task<Void, Never>?
    private var pendingLive: (@MainActor () -> Void)?
    private var rollTask: Task<Void, Never>?

    func willStop() {
        settling = true
        settleGuard?.cancel()
        settleGuard = Task { [weak self] in          // never hang a press if no stop / abort follows
            try? await Task.sleep(nanoseconds: 3_000_000_000)
            guard !Task.isCancelled else { return }
            self?.endSettle()
        }
    }
    /// Sticky: a press can arrive before `stop()` has even started its post-roll.
    func cutPostRoll() { if settling { cutRequested = true }; rollTask?.cancel() }
    private var cutRequested = false
    private func endSettle() {
        settling = false; cutRequested = false
        settleGuard?.cancel(); settleGuard = nil
        if let h = pendingLive { liveHandler = h; pendingLive = nil }
        let w = settleWaiters; settleWaiters = []
        for c in w { c.resume() }
    }

    func warmUp() {
        guard !isRunning, !starting, !settling else { return }
        guard Self.shouldWarm(availability: availability, permissionGranted: { Self.recordPermissionGranted() }), gate.wouldWarm else { return }
        t0 = CACurrentMediaTime()
        if availability == .ready, let fmt = analyzerFormat {
            // The session + engine work goes to the session queue from THIS call (touch-down), not after a main-actor hop.
            let launch = launchEngine(fmt: fmt)
            gate.warm { [weak self] in await self?.bringUpEngine(deactivateOnFail: true, launched: launch) ?? false }
        } else {
            gate.warm { [weak self] in
                guard let self else { return false }
                await self.prepareOnce()
                guard self.availability == .ready else { return false }
                return await self.bringUpEngine(deactivateOnFail: true)
            }
        }
        scheduleCool()
    }

    /// One permission + asset + analyzer preparation at a time (the warm path and `start` share it).
    private func prepareOnce() async {
        if let t = prepareTask { await t.value; return }
        let t = Task<Void, Never> { [weak self] in _ = await self?.prepare(contextualWords: []) }
        prepareTask = t
        await t.value
        prepareTask = nil
    }

    func coolDown() {
        guard !isRunning, !starting else { return }
        coolTask?.cancel(); coolTask = nil
        Task { [weak self] in
            _ = await self?.gate.value()
            guard let self, !self.isRunning, !self.starting else { return }
            self.teardownEngine()
        }
    }

    private func scheduleCool() {
        coolTask?.cancel()
        coolTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(VoiceAudioTuning.warmTimeout * 1e9))
            guard !Task.isCancelled else { return }
            VoiceTranscriptLog.log("warm-up timed out with no hold; stopping the mic")
            self?.coolDown()
        }
    }

    private struct Launch {
        let pipe: AudioPipe
        let task: Task<EngineBox, Error>
    }

    /// Starts the session activation + engine on a detached task right now (synchronous spawn, no main-actor hop first).
    private func launchEngine(fmt: AVAudioFormat) -> Launch {
        // Ears must let go of the input BEFORE the session switches (idempotent; resumed by micSessionEnded on teardown).
        PerfMeter.span("mic.launch.voicePause") { Ears.shared.voicePause() }
        lastPutBackSkipped = PutBackGate.shared.voidQueued() > 0          // a put-back still queued from the last release must not run in front of this
        let pipe = AudioPipe(format: fmt, onLevel: { [weak self] level in
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.onLevel?(level) } }
        }, onFirstBuffer: { [weak self] in
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.liveFired() } }
        })
        if liveHandler != nil { pipe.arm() }
        if MicSessionTuning.armLaunched { launchedPipe = pipe }
        sessionActive = true
        let tr = MicTrace.recording ? MicTrace.latest : nil
        tr?.mark(.sessionAsked)
        // `-MicVariant inFlight`: main-thread audio calls stand still from here (before the queue hop) until the switch and engine start have returned
        let flight: Int? = MicSessionTuning.inFlight ? SessionFlight.shared.begin() : nil
        let task = Task.detached { () -> EngineBox in
            defer { if let flight { SessionFlight.shared.end(flight) } }
            try Self.activateSessionOffMain(trace: tr)
            let engine = AVAudioEngine()
            try Self.installTap(engine: engine, pipe: pipe)
            engine.prepare()
            try engine.start()
            tr?.mark(.engineUp)
            return EngineBox(engine)
        }
        return Launch(pipe: pipe, task: task)
    }

    /// Session + engine + tap, off the main thread; audio flows into the pipe's ring from the first buffer.
    private func bringUpEngine(deactivateOnFail: Bool, launched: Launch? = nil) async -> Bool {
        let launch: Launch
        if let launched { launch = launched } else {
            var fmt = analyzerFormat
            if fmt == nil, let loc = locale { fmt = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [Self.makeTranscriber(loc)]) }
            guard let fmt else { return false }
            launch = launchEngine(fmt: fmt)
        }
        let pipe = launch.pipe
        do {
            let box = try await launch.task.value
            engine = box.engine
            self.pipe = pipe
            if liveHandler != nil { pipe.arm() }
            VoiceTranscriptLog.log("warm ok: engine running \(Int((CACurrentMediaTime() - t0) * 1000)) ms after warm-up/start; analyzer format \(pipe.format); input format \(box.engine.inputNode.outputFormat(forBus: 0))")
            return true
        } catch {
            VoiceTranscriptLog.log("warm-up failed: engine start failed: \(error)")
            // A failed warm task must leave the session alone while a press may be about to retry (the press's start() only runs ~16 ms
            // after begin()): the decision is made at failure time AND re-checked after a settle delay, never at task creation.
            if deactivateOnFail { deactivateWarmFailureWhenSettled() }
            return false
        }
    }

    private func teardownEngine(keepSession: Bool = false) {
        // (the span covers the engine part only; the session put-back that follows has its own span, `mic.sessionEnded`, so the two never double count)
        PerfMeter.span("mic.teardownEngine") {
            coolTask?.cancel(); coolTask = nil
            launchedPipe = nil
            if MicSessionTuning.releaseOffMain, let e = engine {
                // `-MicVariant releaseOffMain`: the tap removal + engine stop (+ the end of the stream) on the session queue, in front of the put-back, as Ears does
                let box = EngineBox(e), p = pipe
                AudioSessionQueue.shared.async { box.engine.inputNode.removeTap(onBus: 0); box.engine.stop(); p?.finish() }
                if MicTrace.recording { MicTrace.latest?.mark(.engineStopped) }
                engine = nil
                pipe = nil
            } else {
            engine?.inputNode.removeTap(onBus: 0)
            engine?.stop()
            if MicTrace.recording { MicTrace.latest?.mark(.engineStopped) }
            engine = nil
            pipe?.finish()
            pipe = nil
            }
            gate.invalidate()
        }
        if !keepSession { liveHandler = nil; deactivateSession() }
    }

    // MARK: start / stop

    func start(contextualWords: [String]) async throws { try await start(contextualWords: contextualWords, press: nil) }

    func start(contextualWords: [String], press: MicPress?) async throws {
        // the previous command's post-roll / teardown (not the settle this press's own early release raised: see `MicPress.startMustWait`)
        while MicPress.startMustWait(settling: settling, ownPressReleased: press?.isReleased ?? false, engineBusy: isRunning || starting) {
            await withCheckedContinuation { settleWaiters.append($0) }
        }
        guard !isRunning, !starting else { throw SpeechInputError.alreadyRunning }
        let tr = MicTrace.recording ? MicTrace.latest : nil
        tr?.mark(.startEntered)
        starting = true
        defer { starting = false }
        coolTask?.cancel(); coolTask = nil
        if availability == .unknown { await prepareOnce() }
        guard availability == .ready, let locale else { throw SpeechInputError.notReady }
        if !gate.isWarming { t0 = CACurrentMediaTime() }
        let ok = await gate.ready(stillRunning: { [weak self] in self?.engine?.isRunning == true }, { [weak self] in
            await self?.bringUpEngine(deactivateOnFail: false) ?? false
        }, beforeRetry: { [weak self] in self?.teardownEngine(keepSession: true) })
        guard ok, let pipe, engine != nil else {
            teardownEngine()
            throw SpeechInputError.noFormat
        }

        tr?.mark(.engineReady)
        let transcriber = Self.makeTranscriber(locale)
        let analyzer = SpeechAnalyzer(modules: [transcriber])
        tr?.mark(.analyzerBuilt)
        let (stream, continuation) = AsyncStream<AnalyzerInput>.makeStream()
        let started = CACurrentMediaTime()
        collector = Task {
            var acc = TranscriptAccumulator()
            do {
                for try await r in transcriber.results {
                    let text = String(r.text.characters)
                    tr?.mark(.volatile)          // (the time of the first result only; the text is never traced)
                    acc.add(text: text, isFinal: r.isFinal)
                    #if DEBUG
                    VoiceTranscriptLog.log("result \(r.isFinal ? "FINAL" : "volatile") at +\(Int((CACurrentMediaTime() - started) * 1000)) ms: \"\(text)\"")
                    #endif
                }
            } catch { VoiceTranscriptLog.log("results stream error: \(error)") }
            let out = acc.result
            #if DEBUG
            VoiceTranscriptLog.log("final transcript: \"\(out)\" (finals \(acc.finals.count), volatile fallback \"\(acc.volatile)\")")
            #endif
            return out
        }
        // Attach BEFORE the analyzer starts: buffered pre-roll is flushed into the stream and the stream holds it until the analyzer reads.
        let flushed = pipe.attach(continuation)
        VoiceTranscriptLog.log("attached stream; \(flushed) buffers fed before analyzer start (\(pipe.buffersBefore) recorded before attach)")
        do {
            tr?.mark(.contextBegin)
            let ctx = AnalysisContext()
            ctx.contextualStrings[.general] = Array(contextualWords.filter { !$0.isEmpty }.prefix(100))
            try? await analyzer.setContext(ctx)
            tr?.mark(.contextDone)
            try await analyzer.start(inputSequence: stream)
            tr?.mark(.analyzerStarted)
            VoiceTranscriptLog.log("analyzer started; \(pipe.buffersAfter) buffers fed since attach")
            self.analyzer = analyzer
            isRunning = true
            if liveHandler != nil { pipe.arm() }
        } catch {
            VoiceTranscriptLog.log("analyzer start failed: \(error)")
            continuation.finish()
            for await _ in stream {}              // never drop a stream that still holds buffers (that frees them badly)
            await analyzer.cancelAndFinishNow()
            collector?.cancel(); collector = nil
            teardownEngine()
            throw error
        }
    }

    nonisolated private static func installTap(engine: AVAudioEngine, pipe: AudioPipe) throws {
        let input = engine.inputNode
        input.removeTap(onBus: 0)
        let fmt = input.outputFormat(forBus: 0)
        // A 0 Hz / 0 channel format (no input route yet, mic busy) would raise an NSException in installTap: fail as an error instead.
        guard fmt.sampleRate > 0, fmt.channelCount > 0 else { throw SpeechInputError.noFormat }
        input.installTap(onBus: 0, bufferSize: 2048, format: fmt) { buffer, when in
            pipe.handle(buffer)
            // Music Ears shares this tap while the button is held (Audio/EarsListener.swift EarsHoldTap): no second engine, no session change
            EarsHoldTap.shared.feed(buffer, hostTime: when.isHostTimeValid ? when.hostTime : 0)
        }
    }

    func stop() async -> String { await finish(postRoll: postRoll) }

    /// The post-roll is what is left of it after the release (a slow `start` that ran past the release has used it up already).
    func stop(press: MicPress?) async -> String { await finish(postRoll: press?.postRollLeft(postRoll) ?? postRoll) }

    func abort() async { _ = await finish(postRoll: 0) }

    private func finish(postRoll: TimeInterval) async -> String {
        guard isRunning else { endSettle(); return "" }
        if postRoll > 0, !cutRequested {       // the tail of the last word is still being recorded (a new press cuts this short)
            let t = Task<Void, Never> { _ = try? await Task.sleep(nanoseconds: UInt64(postRoll * 1e9)) }
            rollTask = t
            await t.value
            rollTask = nil
        }
        isRunning = false
        let a = analyzer
        analyzer = nil
        let col = collector                    // this listen's own collector: a press that opens during the finalize replaces `collector`
        collector = nil
        let p = pipe
        teardownEngine()                       // removes the tap, stops the engine, ends the stream
        endSettle()                            // a press waiting in `start` may bring its engine up now
        VoiceTranscriptLog.log("stopped; buffers fed after attach \(p?.buffersAfter ?? -1), converter failures \(p?.convertFailures ?? -1)")
        if let a { try? await a.finalizeAndFinishThroughEndOfInput() }
        if MicTrace.recording { MicTrace.latest?.mark(.finalized) }
        let text = await col?.value ?? ""
        return text
    }

    nonisolated private static func activateSessionOffMain(trace: PressTrace? = nil) throws {
        try AudioSessionQueue.shared.sync {          // ordered after any hub put-back / Ears engine stop still queued from the last release
            trace?.mark(.queueEntered)
            let s = AVAudioSession.sharedInstance()
            if trace != nil { trace?.setCategoryBefore(s.category.rawValue) }
            let plan = SessionPolicy.plan(musicOn: true, otherAudioPlaying: false, micActive: true)
            // dev bench only (`-MicBenchNoSwitch 1`): the switch to recording mode was made once before the first press; later presses skip it while the category still is the recording one (both flags are false otherwise)
            if MicBench.holdSession && MicBench.sessionHeld && s.category == plan.category { trace?.mark(.catSet); trace?.mark(.categoryDone); trace?.mark(.activeDone); return }
            try s.setCategory(plan.category, mode: .default, options: plan.options)
            trace?.mark(.catSet)                // (split: `catOnly` = queueEntered..catSet, `hapticsFlag` = catSet..categoryDone)
            try s.setAllowHapticsAndSystemSoundsDuringRecording(true)
            trace?.mark(.categoryDone)          // (setCategory + the haptics flag)
            try s.setActive(true)
            trace?.mark(.activeDone)
            if MicBench.holdSession { MicBench.sessionHeld = true }
        }
        Task { @MainActor in AudioHub.shared.micSessionBegan() }       // the audio hub owns the session; it keeps its hands off while the mic is up
    }

    /// Dev bench only (`-MicBenchNoSwitch 1`): the one switch to recording mode before the first press.
    nonisolated static func benchSwitchOnce() throws { try activateSessionOffMain(trace: nil) }

    nonisolated static func shouldDeactivateAfterFailedWarm(deactivateOnFail: Bool, starting: Bool) -> Bool { deactivateOnFail && !starting }

    private func deactivateWarmFailureWhenSettled() {
        guard Self.shouldDeactivateAfterFailedWarm(deactivateOnFail: true, starting: starting) else { return }
        Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(VoiceAudioTuning.warmFailSettle * 1e9))
            guard let self, Self.shouldDeactivateAfterFailedWarm(deactivateOnFail: true, starting: self.starting || self.isRunning),
                  self.engine == nil, self.gate.isSettledFailed else { return }
            self.gate.invalidate()
            self.deactivateSession()
        }
    }

    private func deactivateSession() {
        guard sessionActive else { return }
        sessionActive = false
        // the hub puts the shared `.ambient` session back (music and effects keep playing); without a running hub the session is just deactivated
        if !AudioHub.shared.micSessionEnded() { try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation) }
    }
}
