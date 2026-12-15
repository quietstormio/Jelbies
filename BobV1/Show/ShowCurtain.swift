//
//  ShowCurtain.swift
//  show-line-r1 pass 2 (the owner: "after the dance it fades to a closed curtain and then it opens ... they're in place and then it's the first Jelmiko's turn"):
//  the stage curtain between the Dance round and the Trick round, over the WHOLE screen (under the safe areas too). `ShowFlow.curtain`: 1 = shut, 0 = open.
//  Two rose halves (the stage's own curtain colours) slide in from the sides while they fade in, meet in the middle, and part again; with Reduce Motion a plain cross-fade.
//

import SwiftUI

struct ShowCurtainView: View {
    let show: ShowFlow
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private static let rose = Color(red: 194 / 255, green: 90 / 255, blue: 120 / 255), deep = Color(red: 158 / 255, green: 63 / 255, blue: 93 / 255)

    private func half(width: CGFloat, height: CGFloat, left: Bool) -> some View {
        HStack(spacing: 0) {
            ForEach(0..<8, id: \.self) { k in
                LinearGradient(colors: [k % 2 == 0 ? Self.rose : Self.deep, k % 2 == 0 ? Self.deep : Self.rose], startPoint: .leading, endPoint: .trailing)
            }
        }
        .frame(width: width, height: height)
        .overlay(alignment: left ? .trailing : .leading) { Rectangle().fill(Color.black.opacity(0.25)).frame(width: 2) }
    }

    /// True while any of the curtain is on screen (shut or moving): it then swallows touches. The timers still run, so it always opens again.
    static func swallowsTouches(curtain: Float) -> Bool { curtain > 0 }

    var body: some View {
        let c = CGFloat(show.curtain)
        GeometryReader { g in
            let w = g.size.width, h = g.size.height
            if c > 0 {
                ZStack {
                    if reduceMotion {
                        Color(red: 158 / 255, green: 63 / 255, blue: 93 / 255).overlay(HStack(spacing: 0) { half(width: w / 2, height: h, left: true); half(width: w / 2, height: h, left: false) }).opacity(Double(c))
                    } else {
                        // each half covers half the screen (+1 pt so no seam shows) when shut and slides off its side as it opens
                        half(width: w / 2 + 1, height: h, left: true).position(x: (w / 2 + 1) / 2 - (1 - c) * (w / 2 + 1), y: h / 2)
                        half(width: w / 2 + 1, height: h, left: false).position(x: w - (w / 2 + 1) / 2 + (1 - c) * (w / 2 + 1), y: h / 2)
                    }
                }
                .opacity(reduceMotion || show.curtainMode != .closing ? 1 : Double(min(1, c * 2)))          // (it fades in as it closes; once shut it is opaque, and the halves leave the screen completely)
            }
        }
        .ignoresSafeArea()
        .overlay { if Self.swallowsTouches(curtain: show.curtain) { Color.clear.contentShape(Rectangle()).ignoresSafeArea() } }          // (the chrome underneath takes no touches while the curtain is on screen)
        .allowsHitTesting(Self.swallowsTouches(curtain: show.curtain))
        .accessibilityHidden(true)
    }
}
