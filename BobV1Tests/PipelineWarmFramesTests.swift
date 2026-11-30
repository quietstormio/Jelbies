//
//  PipelineWarmFramesTests.swift
//  A fixed scene tour through the real renderer (every species x plain / bath / jersey bodies, the shipped jelly look + fibre noise): writes raw frames to PIPE_OUT
//  so two builds can be compared byte for byte (perf-misc-r1: warming the look pipelines must not change a pixel). Skipped without PIPE_OUT.
//

import XCTest
import Metal
import simd
@testable import BobV1

@MainActor
final class PipelineWarmFramesTests: XCTestCase {
    nonisolated(unsafe) static var keep: [AnyObject] = []
    typealias Scene = GpuOptPerfTests.Scene

    /// Renders the tour; `onFrame(name, bytes)` gets every frame.
    func tour(_ onFrame: (String, [UInt8]) -> Void) throws {
        UserDefaults.standard.set(1, forKey: "FibreLUT")
        defer { UserDefaults.standard.removeObject(forKey: "FibreLUT") }
        JellyLook.level = 1
        let s = try XCTUnwrap(Scene(n: 2, W: 300, H: 650))
        Self.keep.append(s)
        s.ren.gfxOpt.fibreMode = 1
        var look = BathLook.dry
        look.sparkle = 0.8; look.dirt = 0.7; look.sootStyle = 1
        for id in 0..<JellyRoster.knownCount {
            var p = JellyRoster.palette(id) ?? PaletteKey.blue.palette
            p.jellySpecies = id
            s.ren.setPalette(p, body: 0)
            s.ren.setPalette(JellyRoster.palette((id + 1) % JellyRoster.knownCount) ?? PaletteKey.blue.palette, body: 1)
            for v in ["plain", "bath", "jersey"] {
                s.ren.setBathLook(v == "bath" ? look : BathLook.dry, body: 0)
                s.ren.setJersey(v == "jersey" ? .coral : nil, body: 0)
                for _ in 0..<3 { s.frame() }
                s.frame(advance: false)
                onFrame("\(v)_\(id)", s.image().bgra)
            }
        }
    }

    func testWriteTour() throws {
        guard let out = ProcessInfo.processInfo.environment["PIPE_OUT"], !out.isEmpty else { throw XCTSkip("PIPE_OUT not set") }
        try FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)
        if ProcessInfo.processInfo.environment["PIPE_WARM"] == "1" { MelonPipelines.warm() }
        try tour { name, px in try? Data(px).write(to: URL(fileURLWithPath: out + "/" + name + ".bgra")) }
    }
}
