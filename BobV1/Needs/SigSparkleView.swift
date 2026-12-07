//
//  SigSparkleView.swift
//  The sparkles of the species signature moves (BlobBrain+SigMoves.swift): Pearl's rising burst, Goldie's glints and "ting", Stargazer's twinkling stars, Sugar Cloud's helix of pastel sparkles.
//  Drawing only (a SwiftUI Canvas over the scene, never takes a touch), modelled on RoarBubbleView: it projects each brain's head point, reads `sigFX.style` / `sigFX.age` and only runs its 30 fps
//  timeline for a few seconds after a move began (`SigBubbleHub.stamp`), so an idle room pays nothing. The glow / gleam / swirl ON the body is the shader's (FxSweep.h).
//

import SwiftUI
import simd
import QuartzCore

/// Wakes the sparkle views: the brain bumps `stamp` when a signature move starts (any thread).
@MainActor @Observable final class SigBubbleHub {
    nonisolated deinit {}          // (not an isolated deinit: it aborts on the iOS 26.2 runtime, see RoomSwitchTeardownTests)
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
                let up = ids.contains { care.brainFor($0).map { ($0.sigFX.age >= 0 && $0.sigFX.style > 0) || ($0.sigFX.style == 16 && $0.idleState.kind == .bounce) } ?? false }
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

    static func smoothstep01(_ x: CGFloat) -> CGFloat { let u = min(1, max(0, x)); return u * u * (3 - 2 * u) }

    static func puff(_ ctx: inout GraphicsContext, at c: CGPoint, r: CGFloat, color: Color, alpha: CGFloat) {
        guard r > 0.5, alpha > 0.01 else { return }
        for (dx, dy, k) in [(CGFloat(-0.5), CGFloat(0.1), CGFloat(0.7)), (0.5, 0.1, 0.7), (0, -0.35, 0.8), (0, 0, 1)] {
            ctx.fill(Path(ellipseIn: CGRect(x: c.x + dx * r - k * r, y: c.y + dy * r - k * r, width: 2 * k * r, height: 2 * k * r)), with: .color(color.opacity(alpha * 0.55)))
        }
    }
    static func petal(_ ctx: inout GraphicsContext, at c: CGPoint, r: CGFloat, color: Color, alpha: CGFloat, rot: CGFloat) {
        guard r > 0.5, alpha > 0.01 else { return }
        var g = ctx; g.translateBy(x: c.x, y: c.y); g.rotate(by: .radians(Double(rot)))
        g.fill(Path(ellipseIn: CGRect(x: -r, y: -r * 0.55, width: 2 * r, height: 1.1 * r)), with: .color(color.opacity(alpha)))
        g.fill(Path(ellipseIn: CGRect(x: -r * 0.5, y: -r * 0.3, width: r, height: r * 0.45)), with: .color(.white.opacity(0.35 * alpha)))
    }
    static func bubble(_ ctx: inout GraphicsContext, at c: CGPoint, r: CGFloat, color: Color, alpha: CGFloat, solid: Bool = false) {
        guard r > 0.5, alpha > 0.01 else { return }
        let rect = CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r)
        if solid { ctx.fill(Path(ellipseIn: rect), with: .color(color.opacity(alpha))); ctx.stroke(Path(ellipseIn: rect), with: .color(Color(red: 0.55, green: 0.32, blue: 0.2).opacity(0.7 * alpha)), lineWidth: 1.2); return }
        ctx.fill(Path(ellipseIn: rect), with: .color(color.opacity(0.22 * alpha)))
        ctx.stroke(Path(ellipseIn: rect), with: .color(color.opacity(alpha)), lineWidth: max(1, r * 0.2))
        ctx.fill(Path(ellipseIn: CGRect(x: c.x - r * 0.55, y: c.y - r * 0.6, width: r * 0.5, height: r * 0.35)), with: .color(.white.opacity(0.8 * alpha)))
    }
    static func heart(_ ctx: inout GraphicsContext, at c: CGPoint, r: CGFloat, color: Color, alpha: CGFloat) {
        guard r > 0.5, alpha > 0.01 else { return }
        var p = Path()
        p.move(to: CGPoint(x: c.x, y: c.y + r))
        p.addCurve(to: CGPoint(x: c.x - r, y: c.y - r * 0.2), control1: CGPoint(x: c.x - r * 0.4, y: c.y + r * 0.7), control2: CGPoint(x: c.x - r, y: c.y + r * 0.3))
        p.addArc(center: CGPoint(x: c.x - r * 0.5, y: c.y - r * 0.2), radius: r * 0.5, startAngle: .radians(.pi), endAngle: .radians(0), clockwise: false)
        p.addArc(center: CGPoint(x: c.x + r * 0.5, y: c.y - r * 0.2), radius: r * 0.5, startAngle: .radians(.pi), endAngle: .radians(0), clockwise: false)
        p.addCurve(to: CGPoint(x: c.x, y: c.y + r), control1: CGPoint(x: c.x + r, y: c.y + r * 0.3), control2: CGPoint(x: c.x + r * 0.4, y: c.y + r * 0.7))
        ctx.fill(p, with: .color(color.opacity(alpha)))
    }
    static func clover(_ ctx: inout GraphicsContext, at c: CGPoint, r: CGFloat, color: Color, alpha: CGFloat, rot: CGFloat) {
        guard r > 0.5, alpha > 0.01 else { return }
        var g = ctx; g.translateBy(x: c.x, y: c.y); g.rotate(by: .radians(Double(rot)))
        for k in 0..<4 { let a = CGFloat(k) * .pi / 2 + .pi / 4; g.fill(Path(ellipseIn: CGRect(x: cos(a) * r * 0.55 - r * 0.5, y: sin(a) * r * 0.55 - r * 0.5, width: r, height: r)), with: .color(color.opacity(alpha))) }
        for k in 0..<4 { let a = CGFloat(k) * .pi / 2 + .pi / 4; g.stroke(Path(ellipseIn: CGRect(x: cos(a) * r * 0.55 - r * 0.5, y: sin(a) * r * 0.55 - r * 0.5, width: r, height: r)), with: .color(Color(red: 0.13, green: 0.50, blue: 0.27).opacity(0.85 * alpha)), lineWidth: 1.3) }          // (a dark green rim: the leaves read on any green)
        g.fill(Path(ellipseIn: CGRect(x: -r * 0.2, y: -r * 0.2, width: r * 0.4, height: r * 0.4)), with: .color(.white.opacity(0.5 * alpha)))
    }
    static func coin(_ ctx: inout GraphicsContext, at c: CGPoint, r: CGFloat, flip: CGFloat, alpha: CGFloat) {
        guard r > 0.5, alpha > 0.01 else { return }
        let w = max(0.12, flip) * r
        let rect = CGRect(x: c.x - w, y: c.y - r, width: 2 * w, height: 2 * r)
        ctx.fill(Path(ellipseIn: rect), with: .color(Color(red: 1, green: 0.82, blue: 0.40).opacity(alpha)))
        ctx.stroke(Path(ellipseIn: rect), with: .color(Color.white.opacity(0.9 * alpha)), lineWidth: 1.4)
        ctx.stroke(Path(ellipseIn: rect.insetBy(dx: w * 0.3, dy: r * 0.3)), with: .color(Color(red: 0.85, green: 0.55, blue: 0.2).opacity(0.8 * alpha)), lineWidth: 1.2)
    }

    private static func draw(_ ctx: inout GraphicsContext, id: Int, brain: BlobBrain, size: CGSize, care: GameCare) {
        guard !brain.outingPlay else { return }          // (the park's camera is not the room's: the move plays there, the overlay is skipped)
        var age = CGFloat(brain.sigFX.age); let style = brain.sigFX.style
        if style == 16 { guard brain.idleState.kind == .bounce else { return }; age = CGFloat(CACurrentMediaTime() - brain.sigFX.start) }          // (Fizzy's bounce runs on its own clock)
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
        case 5:          // cocoa steam: soft cream and warm puffs rising and growing above the head
            for i in 0..<11 {
                let b = 0.3 + CGFloat(i) * 0.24, u = (age - b) / 1.7
                guard u > 0, u < 1 else { continue }
                let x = (h(i, 1) - 0.5) * 1.2 + 0.1 * sin(u * 5 + CGFloat(i)), y = -0.15 + 0.95 * u
                puff(&ctx, at: at(x, y), r: (0.08 + 0.15 * u) * pu, color: i % 3 == 0 ? Color(red: 0.98, green: 0.84, blue: 0.70) : Color.white, alpha: 0.95 * sin(.pi * u))
            }
        case 6:          // rose petals drifting down from above the head
            for i in 0..<15 {
                let b = 0.2 + CGFloat(i) * 0.17, u = (age - b) / 2.0
                guard u > 0, u < 1 else { continue }
                let x = -0.8 + 1.6 * h(i, 2) + 0.14 * sin(u * 6 + CGFloat(i)), y = 0.95 - 1.7 * u
                petal(&ctx, at: at(x, y), r: 0.10 * pu, color: [Color(red: 0.98, green: 0.45, blue: 0.62), Color(red: 1, green: 0.62, blue: 0.74), Color(red: 0.92, green: 0.32, blue: 0.52)][i % 3], alpha: pow(sin(.pi * u), 0.5), rot: u * 5 + CGFloat(i))
            }
        case 8:          // ocean bubbles rising
            for i in 0..<13 {
                let b = 0.3 + CGFloat(i) * 0.19, u = (age - b) / 1.6
                guard u > 0, u < 1 else { continue }
                let x = (h(i, 3) - 0.5) * 1.3 + 0.06 * sin(u * 8 + CGFloat(i)), y = -0.7 + 1.7 * u
                bubble(&ctx, at: at(x, y), r: (0.05 + 0.07 * h(i, 4)) * pu, color: Color.white, alpha: min(1, 1.6 * sin(.pi * u)))
            }
        case 9:          // marble: a soft ribbon trail curling round the body
            guard age > 0.3, age < 3.0 else { return }
            let env = min(1, (age - 0.3) / 0.4) * min(1, (3.0 - age) / 0.4)
            for r in 0..<3 {
                var path = Path()
                for k in 0...40 {
                    let s = CGFloat(k) / 40
                    let ph = age * 1.6 + s * 4.6 + CGFloat(r) * 2.1
                    let p = at(sin(ph) * (0.7 + 0.05 * s), -0.8 + 1.8 * s + 0.1 * sin(ph * 0.5 + CGFloat(r)))
                    if k == 0 { path.move(to: p) } else { path.addLine(to: p) }
                }
                ctx.stroke(path, with: .color(Color(red: 0.93, green: 0.92, blue: 1).opacity(0.55 * env)), style: StrokeStyle(lineWidth: 5, lineCap: .round, lineJoin: .round))
                ctx.stroke(path, with: .color(.white.opacity(0.5 * env)), style: StrokeStyle(lineWidth: 1.5, lineCap: .round))
            }
        case 10:          // silver: glints along the flash, then a cross-flare blink
            for i in 0..<6 {
                let b = 0.95 + CGFloat(i) * 0.14, u = (age - b) / 0.35
                guard u > 0, u < 1 else { continue }
                let f = CGFloat(i) / 5, a = sin(.pi * u)
                star(&ctx, at: at(-0.6 + 1.2 * f, -0.5 + 0.12 * h(i, 5) + 0.9 * h(i, 6)), r: (0.05 + 0.04 * h(i, 7)) * pu * (0.5 + a), color: Color(red: 0.55, green: 0.72, blue: 1), alpha: a)
            }
            let tu = (age - 2.0) / 0.8
            if tu > 0, tu < 1 {
                let a = (1 - tu) * min(1, tu * 8)
                star(&ctx, at: at(0.33, 0.28), r: 0.30 * pu * (0.4 + 0.9 * min(1, tu * 3)), color: Color(red: 0.50, green: 0.68, blue: 1), alpha: a)
                star(&ctx, at: at(0.33, 0.28), r: 0.15 * pu * min(1, tu * 3), color: Color(red: 0.80, green: 0.90, blue: 1), alpha: a, spin: .pi / 4)
            }
        case 11:          // ruby: tiny hearts floating up with each beat
            for (n, bt) in [CGFloat(0.65), 1.35, 2.05].enumerated() {
                let u = (age - bt) / 1.0
                guard u > 0, u < 1 else { continue }
                for j in 0..<2 { heart(&ctx, at: at((CGFloat(j) - 0.5) * 1.0 + 0.1 * sin(u * 4 + CGFloat(n)), -0.15 + 0.8 * u + 0.1 * CGFloat(j)), r: (0.09 + 0.03 * CGFloat(j)) * pu, color: Color(red: 1, green: 0.62, blue: 0.70), alpha: sin(.pi * u)) }
                star(&ctx, at: at(0.42, 0.0 + 0.7 * u), r: 0.045 * pu, color: .white, alpha: sin(.pi * u))
            }
        case 12:          // clover leaves twirling up round the body
            for i in 0..<14 {
                let b = 0.2 + CGFloat(i) * 0.13, u = (age - b) / 1.5
                guard u > 0, u < 1 else { continue }
                let ph = age * 2.6 + CGFloat(i) * 0.9, z = cos(ph)
                clover(&ctx, at: at(sin(ph) * (0.6 + 0.08 * u), -0.8 + 1.8 * u), r: (0.085 + 0.04 * h(i, 8)) * pu * (0.7 + 0.3 * z), color: i % 2 == 0 ? Color(red: 0.84, green: 1, blue: 0.62) : Color(red: 1, green: 0.98, blue: 0.70), alpha: sin(.pi * u) * (0.6 + 0.4 * z), rot: ph)
            }
        case 13:          // sapphire: facet sparkles along the sweep and a few twinkles
            for i in 0..<9 {
                let b = 1.75 + CGFloat(i) * 0.11, u = (age - b) / 0.45
                guard u > 0, u < 1 else { continue }
                let f = CGFloat(i) / 8, a = sin(.pi * u)
                star(&ctx, at: at(-0.5 + 1.0 * f + 0.06 * h(i, 9), -0.7 + 1.2 * f), r: (0.05 + 0.05 * h(i, 10)) * pu * (0.5 + a), color: Color(red: 0.74, green: 0.86, blue: 1), alpha: a, spin: u)
            }
        case 14:          // daydream: soft cloud puffs and sparkles drifting round the head
            guard age > 0.3, age < 3.2 else { return }
            let env = min(1, (age - 0.3) / 0.5) * min(1, (3.2 - age) / 0.5)
            for i in 0..<7 {
                let ph = age * 0.5 + CGFloat(i) * 0.9, rad = 0.55 + 0.25 * h(i, 11)
                puff(&ctx, at: at(cos(ph) * rad * 1.2, 0.15 + sin(ph * 1.3) * 0.35 + 0.2 * h(i, 12)), r: (0.09 + 0.05 * h(i, 13)) * pu, color: Color(red: 0.90, green: 0.85, blue: 1), alpha: 0.55 * env)
            }
            for i in 0..<9 {
                let tw = pow(max(0, sin(.pi * ((age * 0.7 + h(i, 14) * 3).truncatingRemainder(dividingBy: 1)))), 2)
                star(&ctx, at: at(cos(CGFloat(i) * 0.7 + age * 0.3) * 0.75, 0.1 + sin(CGFloat(i) * 1.1) * 0.5), r: (0.04 + 0.04 * h(i, 15)) * pu * (0.4 + tw), color: Color(red: 0.95, green: 0.9, blue: 1), alpha: tw * env)
            }
        case 15:          // penny: copper coins flipping as they twinkle up
            for i in 0..<9 {
                let b = 0.5 + CGFloat(i) * 0.2, u = (age - b) / 1.3
                guard u > 0, u < 1 else { continue }
                coin(&ctx, at: at((h(i, 16) - 0.5) * 1.5, -0.55 + 1.0 * u), r: 0.085 * pu, flip: abs(cos(age * 7 + CGFloat(i))), alpha: sin(.pi * u))
            }
            for i in 0..<6 {          // (glints along the shine band, as Silver's, in copper)
                let b = 0.85 + CGFloat(i) * 0.14, u = (age - b) / 0.35
                guard u > 0, u < 1 else { continue }
                let f = CGFloat(i) / 5, a = sin(.pi * u)
                star(&ctx, at: at(-0.6 + 1.2 * f, -0.5 + 0.12 * h(i, 5) + 0.9 * h(i, 6)), r: (0.05 + 0.04 * h(i, 7)) * pu * (0.5 + a), color: Color(red: 1, green: 0.78, blue: 0.55), alpha: a)
            }
            let tu = (age - 1.9) / 0.8          // (the blink star, Silver's cross-flare in copper)
            if tu > 0, tu < 1 {
                let a = (1 - tu) * min(1, tu * 8)
                star(&ctx, at: at(0.33, 0.28), r: 0.30 * pu * (0.4 + 0.9 * min(1, tu * 3)), color: Color(red: 1, green: 0.66, blue: 0.40), alpha: a)
                star(&ctx, at: at(0.33, 0.28), r: 0.15 * pu * min(1, tu * 3), color: Color(red: 1, green: 0.92, blue: 0.80), alpha: a, spin: .pi / 4)
            }
        case 16:          // fizzy soda bubbles popping up
            for i in 0..<20 {
                let b = 0.1 + CGFloat(i) * 0.12, u = (age - b) / 0.9
                guard u > 0, u < 1 else { continue }
                let x = (h(i, 17) - 0.5) * 1.3, y = -0.4 + 1.3 * pow(u, 0.8)
                bubble(&ctx, at: at(x + 0.05 * sin(u * 9 + CGFloat(i)), y), r: (0.045 + 0.07 * h(i, 18)) * pu, color: i % 2 == 0 ? Color.white : Color(red: 0.62, green: 0.90, blue: 1), alpha: u < 0.85 ? 0.9 : max(0, (1 - u) * 6))
                if u > 0.88 { star(&ctx, at: at(x, y), r: 0.04 * pu * (u - 0.85) * 8, color: .white, alpha: (1 - u) * 8) }
            }
        case 17:          // lagoon: soft teal motes drifting up
            for i in 0..<12 {
                let b = 0.3 + CGFloat(i) * 0.2, u = (age - b) / 1.8
                guard u > 0, u < 1 else { continue }
                star(&ctx, at: at((h(i, 19) - 0.5) * 1.2 + 0.08 * sin(u * 5 + CGFloat(i)), -0.5 + 1.6 * u), r: (0.05 + 0.04 * h(i, 20)) * pu, color: Color.white, alpha: sin(.pi * u), spin: u * 3)
            }
        case 18:          // berry: tiny cream seeds popping off the top and arcing out
            for i in 0..<14 {
                let b = 0.25 + CGFloat(i) * 0.15, u = (age - b) / 0.9
                guard u > 0, u < 1 else { continue }
                let dir: CGFloat = i % 2 == 0 ? 1 : -1, v = 0.25 + 0.4 * h(i, 21)
                bubble(&ctx, at: at(dir * v * u * 1.6, 0.05 + 0.9 * u - 0.7 * u * u), r: 0.05 * pu, color: Color(red: 1, green: 0.96, blue: 0.72), alpha: 1 - u * u, solid: true)
            }
        case SigMoves.styleHover:          // Matcha's Hover: glowing antenna tips with radio rings, then a pale-green light cone on the floor under the floating body
            let green = Color(red: 0.62, green: 1.0, blue: 0.72), pale = Color(red: 0.86, green: 1.0, blue: 0.90)
            let tipX: CGFloat = 0.27, tipY: CGFloat = 0.34
            func blink(_ c: CGFloat) -> CGFloat { let u = (age - (c - 0.21)) / 0.42; return u > 0 && u < 1 ? pow(abs(sin(u * .pi)), 1.1) : 0 }
            let hold = smoothstep01((age - 1.1) / 0.3) * (1 - smoothstep01((age - 2.6) / 0.4))
            let glow = max(blink(0.41), blink(0.83), 0.5 * hold)
            if glow > 0.01 {
                for sd in [CGFloat(-1), 1] {
                    let c = at(sd * tipX, tipY), r = 0.075 * pu
                    for (k, a) in [(CGFloat(3.0), 0.16), (2.0, 0.26), (1.35, 0.42)] { ctx.fill(Path(ellipseIn: CGRect(x: c.x - r * k, y: c.y - r * k, width: 2 * r * k, height: 2 * r * k)), with: .color(green.opacity(a * glow))) }
                    ctx.fill(Path(ellipseIn: CGRect(x: c.x - r * 0.8, y: c.y - r * 0.8, width: r * 1.6, height: r * 1.6)), with: .color(pale.opacity(0.95 * glow)))
                }
            }
            for (n, c0) in [CGFloat(0.41), 0.83].enumerated() {          // two rings off each tip with each beep, widening and fading
                for j in 0..<2 {
                    let u = (age - c0 - 0.13 * CGFloat(j)) / 0.75
                    guard u > 0, u < 1 else { continue }
                    for sd in [CGFloat(-1), 1] {
                        let c = at(sd * tipX, tipY), r = (0.09 + 0.40 * u) * pu, al = pow(1 - u, 1.3) * (j == 0 ? 0.95 : 0.65)
                        let rect = CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r)
                        ctx.stroke(Path(ellipseIn: rect), with: .color(green.opacity(0.5 * al)), lineWidth: max(3, 0.05 * pu))
                        ctx.stroke(Path(ellipseIn: rect), with: .color(Color.white.opacity(al)), lineWidth: max(1.4, 0.02 * pu))
                    }
                    _ = n
                }
            }
            let up = CGFloat(SigMoves.hoverBase(Float(age)))
            if up > 0.02, let fl = ThoughtBubbleView.project(SIMD3(hw.x, 0, hw.z), size: size, focus: focus) {
                // the light cone: from the body's underside down to a glowing pool on the floor
                let top = at(0, -0.60 - 0.0), pw = 0.62 * pu * (0.8 + 0.2 * up), ph = 0.17 * pu * (0.8 + 0.2 * up)
                var cone = Path()
                cone.move(to: CGPoint(x: top.x - 0.30 * pu, y: top.y)); cone.addLine(to: CGPoint(x: top.x + 0.30 * pu, y: top.y))
                cone.addLine(to: CGPoint(x: fl.x + pw * 0.9, y: fl.y)); cone.addLine(to: CGPoint(x: fl.x - pw * 0.9, y: fl.y)); cone.closeSubpath()
                ctx.fill(cone, with: .linearGradient(Gradient(colors: [green.opacity(0.0), green.opacity(0.42 * up)]), startPoint: top, endPoint: fl))
                for (k, a) in [(CGFloat(1.0), 0.20), (0.74, 0.26), (0.48, 0.34)] {
                    ctx.fill(Path(ellipseIn: CGRect(x: fl.x - pw * k, y: fl.y - ph * k, width: 2 * pw * k, height: 2 * ph * k)), with: .color(green.opacity(a * up)))
                }
                ctx.fill(Path(ellipseIn: CGRect(x: fl.x - pw * 0.25, y: fl.y - ph * 0.25, width: pw * 0.5, height: ph * 0.5)), with: .color(pale.opacity(0.55 * up)))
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
