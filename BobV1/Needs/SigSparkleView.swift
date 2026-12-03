//
//  SigSparkleView.swift
//  The sparkles of the species signature moves (BlobBrain+SigMoves.swift): Pearl's rising burst, Goldie's glints and "ting", Stargazer's twinkling stars, Sugar Cloud's helix of pastel sparkles.
//  Drawing only (a SwiftUI Canvas over the scene, never takes a touch), modelled on RoarBubbleView: it projects each brain's head point, reads `sigFX.style` / `sigFX.age` and only runs its 30 fps
//  timeline for a few seconds after a move began (`SigBubbleHub.stamp`), so an idle room pays nothing. The glow / gleam / swirl ON the body is the shader's (FxSweep.h).
//

import SwiftUI
import simd

/// Wakes the sparkle views: the brain bumps `stamp` when a signature move starts (any thread).
@MainActor @Observable final class SigBubbleHub {
    static let shared = SigBubbleHub()
    var stamp = 0
    nonisolated static func started() { DispatchQueue.main.async { MainActor.assumeIsolated { shared.stamp += 1 } } }
}

struct SigSparkleView: View {
    let care: GameCare
    var ids: [Int]
    var hub: SigBubbleHub = .shared
    @State private var live = false

    var body: some View {
        GeometryReader { _ in
            TimelineView(.animation(minimumInterval: 1.0 / 30, paused: !live)) { tl in
                Canvas { ctx, size in
                    _ = tl.date          // (captured, so the canvas is redrawn on every timeline tick: its closure would otherwise be the same value each time)
                    for id in ids { if let b = care.brainFor(id) { Self.draw(&ctx, id: id, brain: b, size: size, care: care) } }
                }
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .onChange(of: hub.stamp) { _, _ in live = true }
        .task(id: hub.stamp) {
            guard hub.stamp > 0 else { return }
            live = true
            try? await Task.sleep(nanoseconds: 7_000_000_000)
            live = false
        }
        .task {          // (belt and braces: a light 5 Hz look at the brains wakes the timeline whenever a move is up, however the stamp raced the view)
            while !Task.isCancelled {
                let up = ids.contains { care.brainFor($0).map { $0.sigFX.age >= 0 && $0.sigFX.style > 0 } ?? false }
                if up != live { live = up }
                try? await Task.sleep(nanoseconds: 200_000_000)
            }
        }
    }

    static let pastel: [Color] = [Color(red: 1, green: 0.66, blue: 0.80), Color(red: 0.66, green: 1, blue: 0.84), Color(red: 0.66, green: 0.86, blue: 1),
                                  Color(red: 0.82, green: 0.70, blue: 1), Color(red: 1, green: 0.96, blue: 0.70)]

    /// A stable 0...1 hash.
    static func h(_ i: Int, _ k: Int) -> CGFloat {
        var x = UInt32(truncatingIfNeeded: i &* 374761393 &+ k &* 668265263 &+ 12345)
        x = (x ^ (x >> 13)) &* 1274126177; x ^= x >> 16
        return CGFloat(x % 10000) / 10000
    }

    /// A four-point twinkle star of outer radius `r` at `c`, with a faint glow.
    static func star(_ ctx: inout GraphicsContext, at c: CGPoint, r: CGFloat, color: Color, alpha: CGFloat, spin: CGFloat = 0) {
        guard r > 0.5, alpha > 0.01 else { return }
        var g = ctx
        g.translateBy(x: c.x, y: c.y); g.rotate(by: .radians(Double(spin)))
        g.fill(Path(ellipseIn: CGRect(x: -r * 0.95, y: -r * 0.95, width: r * 1.9, height: r * 1.9)), with: .color(color.opacity(0.22 * alpha)))
        var p = Path()
        let k: CGFloat = 0.26
        for i in 0..<8 {
            let a = CGFloat(i) * .pi / 4 - .pi / 2
            let rr = i % 2 == 0 ? r : r * k
            let pt = CGPoint(x: cos(a) * rr, y: sin(a) * rr)
            if i == 0 { p.move(to: pt) } else { p.addLine(to: pt) }
        }
        p.closeSubpath()
        g.fill(p, with: .color(color.opacity(alpha)))
        g.fill(Path(ellipseIn: CGRect(x: -r * 0.22, y: -r * 0.22, width: r * 0.44, height: r * 0.44)), with: .color(.white.opacity(alpha)))
    }

    private static func draw(_ ctx: inout GraphicsContext, id: Int, brain: BlobBrain, size: CGSize, care: GameCare) {
        let age = CGFloat(brain.sigFX.age), style = brain.sigFX.style
        guard age >= 0, style > 0 else { return }
        let hw = care.bubbleHead(id)
        let focus = care.focus.blend
        guard let head = ThoughtBubbleView.project(hw, size: size, focus: focus),
              let side = ThoughtBubbleView.project(hw + SIMD3(0.5, 0, 0), size: size, focus: focus) else { return }
        let pu = max(abs(side.x - head.x) / 0.5, 40)          // screen points per world unit
        func at(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: head.x + x * pu, y: head.y - y * pu) }
        let white = Color.white
        switch style {
        case SigMoves.stylePearl:          // a burst rising from beside the wings: pearly white, a little pink and sky
            let cols: [Color] = [Color(red: 1, green: 0.72, blue: 0.86), Color(red: 0.70, green: 0.86, blue: 1), Color(red: 1, green: 0.92, blue: 0.62), Color(red: 0.84, green: 0.74, blue: 1)]          // (tinted: white stars would vanish on Pearl's pale body and background)
            for i in 0..<22 {
                let b = 0.2 + CGFloat(i) * 0.085, life: CGFloat = 1.6
                let u = (age - b) / life
                guard u > 0, u < 1 else { continue }
                let sd: CGFloat = i % 2 == 0 ? 1 : -1
                let x = sd * (0.62 + 0.25 * h(i, 1)) + sd * 0.14 * u + 0.05 * sin(u * 7 + CGFloat(i))
                let y = -0.55 + 0.35 * h(i, 2) + 1.45 * u
                let a = pow(sin(.pi * u), 0.6)
                star(&ctx, at: at(x, y), r: (0.045 + 0.05 * h(i, 3)) * pu * (0.6 + 0.6 * a), color: cols[i % cols.count], alpha: a, spin: u * 2)
            }
        case SigMoves.styleGleam:          // glints along the gleam's path, then the big "ting" at the end
            for i in 0..<6 {
                let b = 0.85 + CGFloat(i) * 0.17, u = (age - b) / 0.4
                guard u > 0, u < 1 else { continue }
                let f = CGFloat(i) / 5
                let a = sin(.pi * u)
                star(&ctx, at: at(-0.45 + 0.9 * f + 0.08 * h(i, 4), -0.75 + 1.1 * f), r: (0.05 + 0.04 * h(i, 5)) * pu * (0.5 + a), color: Color(red: 1, green: 0.95, blue: 0.7), alpha: a)
            }
            let tu = (age - 1.9) / 0.9
            if tu > 0, tu < 1 {
                let a = (1 - tu) * min(1, tu * 8)
                star(&ctx, at: at(0.42, -0.1), r: 0.30 * pu * (0.4 + 0.9 * min(1, tu * 3)), color: Color(red: 1, green: 0.93, blue: 0.62), alpha: a)
                star(&ctx, at: at(0.42, -0.1), r: 0.16 * pu * min(1, tu * 3), color: white, alpha: a, spin: .pi / 4)
                for j in 0..<4 { star(&ctx, at: at(0.42 + 0.34 * cos(CGFloat(j) * 1.6 + 0.4) * tu, -0.1 + 0.34 * sin(CGFloat(j) * 1.6 + 0.4) * tu), r: 0.05 * pu, color: white, alpha: a * 0.8) }
            }
        case SigMoves.styleStars:          // small stars twinkling in an arc round the head, drifting up
            let cols: [Color] = [Color(red: 1, green: 0.97, blue: 0.78), white, Color(red: 0.86, green: 0.90, blue: 1)]
            guard age > 0.4, age < 3.5 else { return }
            let env = min(1, (age - 0.4) / 0.4) * min(1, (3.5 - age) / 0.4)
            for i in 0..<12 {
                let ang = CGFloat.pi * (0.05 + 0.9 * (CGFloat(i) + 0.5 * h(i, 6)) / 12)
                let rad = 0.42 + 0.38 * h(i, 7)
                let tw = pow(max(0, sin(.pi * ((age * 0.75 + h(i, 8) * 3).truncatingRemainder(dividingBy: 1)))), 2)
                let x = cos(ang) * rad * 1.15, y = 0.05 + sin(ang) * rad + 0.04 * age
                star(&ctx, at: at(x, y), r: (0.05 + 0.055 * h(i, 9)) * pu * (0.4 + 0.8 * tw), color: cols[i % cols.count], alpha: min(1, (0.25 + tw) * env), spin: tw)
            }
        default:          // candy swirl: two turns of a helix of tiny pastel sparkles winding round the body
            guard age > 0.15, age < 3.4 else { return }
            let env = min(1, (age - 0.15) / 0.4) * min(1, (3.4 - age) / 0.4)
            let n = 30
            for i in 0..<n {
                let s = CGFloat(i) / CGFloat(n)
                let ph = age * 2.4 + s * 2 * .pi * 2.2
                let z = cos(ph)
                let y = -0.78 + 1.75 * ((s + age * 0.12).truncatingRemainder(dividingBy: 1))
                let rad = 0.66 + 0.06 * sin(ph * 2)
                let a = (0.45 + 0.55 * (z * 0.5 + 0.5)) * env
                star(&ctx, at: at(sin(ph) * rad, y), r: (0.034 + 0.03 * h(i, 3)) * pu * (0.6 + 0.5 * (z * 0.5 + 0.5)), color: pastel[i % pastel.count], alpha: a, spin: ph)
            }
        }
    }
}
