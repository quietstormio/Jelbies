//
//  FrameLog.swift
//  Capture aid (simulator only, `-FrameLog <path>`): a CADisplayLink on the main run loop writes one line per frame ("t dt_ms") plus named marks to <path>,
//  so a transition's hitches can be measured (the opening -> picker hand-off). Compiles to nothing on a device.
//

import Foundation
import QuartzCore

#if targetEnvironment(simulator)
@MainActor final class FrameLog: NSObject {
    nonisolated deinit {}          // (not an isolated deinit: it aborts on the iOS 26.2 runtime, see RoomSwitchTeardownTests)
    static let shared = FrameLog()
    private var link: CADisplayLink?
    private var last: CFTimeInterval = 0
    private var lines: [String] = []
    private var path = ""
    private var t0: CFTimeInterval = 0

    static func startIfWanted() {
        guard let p = UserDefaults.standard.string(forKey: "FrameLog"), !p.isEmpty, shared.link == nil else { return }
        shared.path = p; shared.t0 = CACurrentMediaTime()
        let l = CADisplayLink(target: shared, selector: #selector(FrameLog.tick(_:)))
        l.add(to: .main, forMode: .common); shared.link = l
        shared.lines = ["# t_s dt_ms"]
        Task { @MainActor in while true { try? await Task.sleep(nanoseconds: 1_000_000_000); shared.flush() } }
    }
    static func mark(_ s: String) {
        guard shared.link != nil else { return }
        shared.lines.append(String(format: "MARK %.4f %@", CACurrentMediaTime() - shared.t0, s)); shared.flush()
    }
    @objc private func tick(_ l: CADisplayLink) {
        let now = l.timestamp
        if last > 0 { lines.append(String(format: "%.4f %.2f", now - t0, (now - last) * 1000)) }
        last = now
    }
    private func flush() { try? lines.joined(separator: "\n").appending("\n").write(toFile: path, atomically: true, encoding: .utf8) }
}
#else
enum FrameLog { static func startIfWanted() {}; static func mark(_ s: String) {} }
#endif
