//
//  RaceTipDemo.swift
//  The looping picture inside the first-race tip card: a finger pulls down, the power meter fills to the green, "Let go!", the Jelmiko hops, again. Real time, one 3.2 s loop
//  (never sped up). With Reduce Motion it is one still frame: the finger at the green with arrows for the pull and the hop.
//

import SwiftUI

/// The demo's schedule, pure so a test can read it. One loop of `length` seconds.
nonisolated enum RaceTipDemoClock {
    static let pullEnd = 1.2, holdEnd = 1.6, hopEnd = 2.6, length = 3.2
    /// The meter level of the demo's pull (inside the green zone).
    static let target = 0.8
    static let greenLo = 0.70, greenHi = 0.92
    struct Frame: Equatable { var pull: Double; var hop: Double; var letGo: Bool }
    /// What the picture shows `t` seconds into the clock (any t, it loops).
    static func frame(at t: Double) -> Frame {
        let c = t.truncatingRemainder(dividingBy: length)
        if c < pullEnd { let s = c / pullEnd; return Frame(pull: target * s * s * (3 - 2 * s), hop: 0, letGo: false) }
        if c < holdEnd { return Frame(pull: target, hop: 0, letGo: true) }
        if c < hopEnd { let h = (c - holdEnd) / (hopEnd - holdEnd); return Frame(pull: target * max(0, 1 - h * 4), hop: h, letGo: false) }
        return Frame(pull: 0, hop: 1, letGo: false)
    }
}

struct RaceTipDemo: View {
    var reduceMotion: Bool { A11ySettings.shared.reduceMotion }
    private let ink = Color(red: 0.36, green: 0.26, blue: 0.20)
    private let green = Color(red: 0.20, green: 0.76, blue: 0.60)

    var body: some View {
        Group {
            if reduceMotion { picture(RaceTipDemoClock.Frame(pull: RaceTipDemoClock.target, hop: 0.5, letGo: true), still: true) }
            else { TimelineView(.animation) { tl in picture(RaceTipDemoClock.frame(at: tl.date.timeIntervalSinceReferenceDate), still: false) } }
        }
        .frame(height: 112)
        .frame(maxWidth: .infinity)
        .background(RoundedRectangle(cornerRadius: Coach.innerRadius(), style: .continuous).fill(Color(red: 0.86, green: 0.95, blue: 0.88)))
        .clipShape(RoundedRectangle(cornerRadius: Coach.innerRadius(), style: .continuous))
        .accessibilityHidden(true)
        .accessibilityIdentifier("race-tip-demo")
    }

    private func picture(_ f: RaceTipDemoClock.Frame, still: Bool) -> some View {
        GeometryReader { g in
            let w = g.size.width, h = g.size.height
            let meterH: CGFloat = h - 24, meterX: CGFloat = 34, meterTop: CGFloat = 12
            let inGreen = f.pull >= RaceTipDemoClock.greenLo && f.pull <= RaceTipDemoClock.greenHi
            ZStack(alignment: .topLeading) {
                // the meter: a vertical bar that fills downward with the pull, the green zone near the bottom
                RoundedRectangle(cornerRadius: 8).fill(Color.white.opacity(0.9)).frame(width: 18, height: meterH).position(x: meterX, y: meterTop + meterH / 2)
                RoundedRectangle(cornerRadius: 5).fill(green.opacity(0.55))
                    .frame(width: 18, height: meterH * (RaceTipDemoClock.greenHi - RaceTipDemoClock.greenLo))
                    .position(x: meterX, y: meterTop + meterH * (RaceTipDemoClock.greenLo + RaceTipDemoClock.greenHi) / 2)
                RoundedRectangle(cornerRadius: 8).fill(inGreen ? green : Color(red: 0.98, green: 0.80, blue: 0.45))
                    .frame(width: 18, height: max(4, meterH * f.pull)).position(x: meterX, y: meterTop + max(4, meterH * f.pull) / 2)
                // the finger pulling down (a path of dots is the arrow when still)
                let fx: CGFloat = 92, top: CGFloat = meterTop + 6, travel = meterH * 0.5
                let fy = top + travel * CGFloat(f.pull / RaceTipDemoClock.target)
                if still { Image(systemName: "arrow.down").font(.system(size: 20, weight: .black)).foregroundStyle(ink.opacity(0.55)).position(x: fx, y: top + travel * 0.45) }
                Image(systemName: "hand.point.up.fill").font(.system(size: 38)).foregroundStyle(.white)
                    .shadow(color: ink.opacity(0.55), radius: 3, y: 2).position(x: fx + 4, y: fy + 24)
                Text("Let go!").font(.system(size: 14, weight: .heavy, design: .rounded)).foregroundStyle(Color(red: 0.11, green: 0.42, blue: 0.35))
                    .opacity(f.letGo ? 1 : 0).position(x: fx + 58, y: meterTop + 14)
                // the Jelmiko: sits on the ground, hops along an arc after the let-go
                let x0 = w * 0.68, x1 = w - 30, ground = h - 24
                let hx = x0 + (x1 - x0) * CGFloat(f.hop), hy = ground - 40 * CGFloat(sin(f.hop * .pi))
                Ellipse().fill(Color.black.opacity(0.12)).frame(width: 34, height: 8).position(x: hx, y: ground + 14)
                Circle().fill(Color(red: 0.42, green: 0.66, blue: 0.95)).frame(width: 34, height: 34 * (f.hop > 0 && f.hop < 1 ? 1.08 : 0.94))
                    .overlay(HStack(spacing: 8) { Circle().fill(.white).frame(width: 6, height: 6); Circle().fill(.white).frame(width: 6, height: 6) }.offset(y: -3)
                        .overlay(Circle().fill(ink).frame(width: 3, height: 3).offset(x: -7, y: -3)).overlay(Circle().fill(ink).frame(width: 3, height: 3).offset(x: 7, y: -3)))
                    .position(x: hx, y: hy)
                if still { Image(systemName: "arrow.right").font(.system(size: 20, weight: .black)).foregroundStyle(ink.opacity(0.55)).position(x: (x0 + x1) / 2, y: ground - 46) }
            }
        }
    }
}
