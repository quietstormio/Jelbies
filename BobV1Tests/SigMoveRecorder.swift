//
//  SigMoveRecorder.swift
//  Runs one Jelly Spring "Special Moves" row on a real preview brain (the stage's own tick order) and records what the move asked for: every `AudioHub.play` request and every
//  room haptic cue the driver accepted, each stamped with the move's own clock (`idleState.phaseT`, seconds after the turn to the camera), and the move's length.
//

import XCTest
import simd
@testable import BobV1

@MainActor
struct SigMoveRecord {
    var species = 0, title = "", kind: IdleKind?
    var requests: [(name: String, t: Float)] = []
    var haptics: [(name: String, t: Float)] = []
    var duration: Float = 0
    var started = false, finished = false
    var line: String {
        "\(species)|\(title)|dur=\(String(format: "%.3f", duration))|req=" + requests.map { "\($0.name)@\(String(format: "%.3f", $0.t))" }.joined(separator: ",")
            + "|hap=" + haptics.map { "\($0.name)@\(String(format: "%.3f", $0.t))" }.joined(separator: ",")
    }
}

@MainActor
enum SigMoveRecorder {
    static let dt: Float = 1.0 / 60
    private static var keepDriver: HapticDriver?

    static func rig(species: Int, feature override: JellyFeature? = nil) -> MotionRig {
        _ = OnePieceInvariantTests.configured
        DecorField.shared.clear(); DecorField.shared.toys = ToyBook()
        let r = MotionRig(game: true, settle: 0.5)
        r.renderSamples = false
        let info = SpeciesInfo.of(species)
        let feature = override ?? JellyRoster.feature(species)
        r.brain.feature = feature
        r.skinner.configureTail(MotionRig.renderMesh); r.skinner.tailOn = info.moves.contains { $0.move == .idle(.tailWag) }; r.brain.skinnerRef = r.skinner
        r.brain.seed = 8
        r.brain.species = species
        r.brain.wingsFolded = false
        r.brain.idleBlocked = true
        return r
    }

    private static func step(_ r: MotionRig) {
        r.brain.tick(sim: r.sim, skinner: r.skinner, dt: r.sim.stepDt, touched: false)
        r.skinner.jelly.tick(brain: r.brain, sim: r.sim, dt: r.sim.stepDt)
        r.sim.step(); r.t += r.sim.stepDt
        r.brain.refitBeans(r.sim, r.skinner)
        r.skinner.tickBlink(dt: r.sim.stepDt)
    }

    /// Taps `move` on a fresh brain of `species` and runs it to its end. `onTick` runs after every tick (before the next).
    static func run(species: Int, move: StageMove, title: String = "", feature: JellyFeature? = nil, onTick: ((MotionRig) -> Void)? = nil) -> SigMoveRecord {
        let r = rig(species: species, feature: feature)
        var rec = SigMoveRecord(); rec.species = species; rec.title = title
        let oldClock = AudioHub.clock, oldHClock = HapticDriver.clock, oldAfter = HapticDriver.after, oldJitter = HapticDriver.jitter, oldRoom = HapticDriver.room
        let oldReq = AudioHub.requestTap, oldCue = HapticDriver.cueTap, oldBusy = HapticDriver.roomBusy
        let hapticSaved = UserDefaults.standard.object(forKey: HapticSettings.key); UserDefaults.standard.removeObject(forKey: HapticSettings.key)          // (haptics on, the app's default)
        AudioHub.clock = { Double(r.t) }
        HapticDriver.clock = { Double(r.t) }; HapticDriver.after = { _, _ in }; HapticDriver.jitter = { 1 }; HapticDriver.roomBusy = nil
        keepDriver = HapticDriver(sinks: []); HapticDriver.room = keepDriver          // (HapticDriver.room is weak)
        let b = r.brain
        func moveT() -> Float { b.idleState.kind != nil && b.idleState.phase >= 1 ? b.idleState.phaseT : -1 }
        AudioHub.requestTap = { name in rec.requests.append((name, moveT())) }
        HapticDriver.cueTap = { c in rec.haptics.append((c.name, moveT())) }
        defer {
            if let v = hapticSaved { UserDefaults.standard.set(v, forKey: HapticSettings.key) }
            AudioHub.clock = oldClock; HapticDriver.clock = oldHClock; HapticDriver.after = oldAfter; HapticDriver.jitter = oldJitter; HapticDriver.room = oldRoom
            AudioHub.requestTap = oldReq; HapticDriver.cueTap = oldCue; HapticDriver.roomBusy = oldBusy
        }
        guard let route = PreviewMove.route(move, feature: b.feature, wingsFolded: b.wingsFolded) else { return rec }
        b.previewMoveReq = route
        var startT: Float?
        for _ in 0..<(25 * 60) {
            step(r)
            onTick?(r)
            if !rec.started, b.idleState.kind != nil { rec.started = true; if case .idle(let k) = route { rec.kind = b.idleState.kind; _ = k } }
            if rec.started, startT == nil, b.idleState.phase >= 1 { startT = r.t }
            if rec.started, b.idleState.kind == nil {
                rec.finished = true
                if let s = startT { rec.duration = r.t - s }
                break
            }
        }
        return rec
    }

    /// Every signature move of every species (the first row of its page) plus Matcha's Hover and Pearl's Flutter hop.
    static func catalogue() -> [(species: Int, title: String, move: StageMove)] {
        var out: [(Int, String, StageMove)] = []
        for sp in 0..<JellyRoster.knownCount {
            let info = SpeciesInfo.of(sp)
            if let m = info.moves.first { out.append((sp, m.title, m.move)) }
        }
        if let m = SpeciesInfo.of(2).moves.first(where: { $0.move == .idle(.alienHover) }) { out.append((2, m.title, m.move)) }
        if let m = SpeciesInfo.of(JellyRoster.pearlID).moves.first(where: { $0.move == .idle(.flapHop) }) { out.append((JellyRoster.pearlID, m.title, m.move)) }
        return out
    }
}
