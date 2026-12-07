//
//  RoarBubbleView.swift
//  The bears' roar thought bubble: while Teddy or Panda roars (IdleKind.roar, BlobBrain+Roar.swift) the same pastel thought cloud as the needs / music bubbles (same projection, same trailing
//  circles, same pop and puff) floats over his head with a cute bear picture in it (the Blender render Assets.xcassets/bear_roar_teddy / bear_roar_panda, one per bear: tools/make_bear_roar/bear.py). No text.
//  Drawing only; it never takes a touch. It reads each brain's `roarBubbleAge` (so the home room and the Jelly Spring's Tricks tab share it) and only runs its 30 fps timeline for a few
//  seconds after a roar began (`RoarBubbleHub.stamp`), so an idle room pays nothing.
//

import SwiftUI
import simd

/// Wakes the bubble views: the brain bumps `stamp` when a roar starts (any thread).
@MainActor @Observable final class RoarBubbleHub {
    nonisolated deinit {}          // (not an isolated deinit: it aborts on the iOS 26.2 runtime, see RoomSwitchTeardownTests)
    static let shared = RoarBubbleHub()
    var stamp = 0
    nonisolated static func roarStarted() { DispatchQueue.main.async { MainActor.assumeIsolated { shared.stamp += 1 } } }
}

struct RoarBubbleView: View {
    let care: GameCare
    /// The jellies whose roar this view shows (slot ids): the room's, or [0] on the Jelly Spring's stage.
    var ids: [Int]
    /// The Jelly Spring's stage has no room above his head (the title and the page dots): the cloud floats beside it instead.
    var beside = false
    var hub: RoarBubbleHub = .shared

    @State private var live = false

    static let fill = Color(red: 1.0, green: 0.92, blue: 0.82)
    static let radius: CGFloat = 38
    static let popTime = 0.5
    static let pic: CGFloat = 54
    /// The picture of each bear: Teddy's brown bear face, Panda's panda face (Blender renders, tools/make_bear_roar/bear.py; Assets.xcassets/bear_roar_teddy / bear_roar_panda).
    static func imageName(species: Int) -> String { species == JellyRoster.pandaID ? "bear_roar_panda" : (species == JellyRoster.tigerID ? "bear_roar_tiger" : "bear_roar_teddy") }

    var body: some View {
        GeometryReader { geo in
            TimelineView(.animation(minimumInterval: 1.0 / 30, paused: !live)) { tl in
                Canvas { ctx, size in
                    for id in ids { if let b = care.brainFor(id) { draw(&ctx, id: id, brain: b, size: size, now: tl.date) } }
                } symbols: {
                    Image(Self.imageName(species: JellyRoster.teddyID)).resizable().interpolation(.high).frame(width: Self.pic, height: Self.pic).tag(1)
                    Image(Self.imageName(species: JellyRoster.pandaID)).resizable().interpolation(.high).frame(width: Self.pic, height: Self.pic).tag(2)
                    Image(Self.imageName(species: JellyRoster.tigerID)).resizable().interpolation(.high).frame(width: Self.pic, height: Self.pic).tag(3)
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
            try? await Task.sleep(nanoseconds: 5_000_000_000)
            live = false
        }
    }

    private func draw(_ ctx: inout GraphicsContext, id: Int, brain: BlobBrain, size: CGSize, now: Date) {
        let age = Double(brain.roarBubbleAge)
        guard age >= 0, !brain.outingPlay else { return }          // (no bubble in the park: its camera is not the room's; the roar itself plays)
        guard let head = ThoughtBubbleView.project(care.bubbleHead(id) + SIMD3(0, 0.1, 0), size: size, focus: care.focus.blend) else { return }
        let R = Self.radius
        let bob = CGFloat(sin(now.timeIntervalSinceReferenceDate * 2 * .pi / 0.8 + Double(id))) * 3          // (a quick little bob: he is roaring)
        let c = beside ? CGPoint(x: head.x + 138, y: head.y + 10 + bob) : CGPoint(x: head.x + 8, y: head.y - R - 34 + bob)
        let leave = Double(RoarTuning.bubbleEnd - RoarTuning.bubbleStart)
        let pop = CGFloat(max(0, 1 - exp(-7 * age) * cos(14 * age)))          // springy pop in
        let out = CGFloat(max(0, 1 - pow(max(0, (age - (leave - 0.2)) / 0.2), 2)))          // quick shrink at the end
        cloud(&ctx, c: c, head: head, R: R, scale: pop * out, panda: brain.pandaInk, tiger: JellyRoster.species(brain.species) == JellyRoster.tigerID)
        if age < Self.popTime { ThoughtBubbleView.puff(&ctx, at: c, u: age / Self.popTime) }
        else if age > leave - 0.2 { ThoughtBubbleView.puff(&ctx, at: c, u: (age - (leave - 0.2)) / 0.5) }
    }

    private func cloud(_ ctx: inout GraphicsContext, c: CGPoint, head: CGPoint, R: CGFloat, scale s: CGFloat, panda: Bool, tiger: Bool = false) {
        guard s > 0.01 else { return }
        var g = ctx
        let pivot = CGPoint(x: c.x, y: c.y + R * 0.8)
        g.translateBy(x: pivot.x, y: pivot.y); g.scaleBy(x: s, y: s); g.translateBy(x: -pivot.x, y: -pivot.y)
        var layer = g
        layer.addFilter(.shadow(color: Color(red: 0.3, green: 0.2, blue: 0.12).opacity(0.25), radius: 6, x: 0, y: 3))
        let blobs: [(CGFloat, CGFloat, CGFloat)] = [(0, 0, 0.78), (-0.62, 0.14, 0.58), (0.62, 0.14, 0.58), (-0.32, -0.42, 0.56), (0.30, -0.46, 0.62), (0, 0.32, 0.62)]
        let tx = head.x - c.x, ty = (head.y - 8) - (c.y + R * 0.8)
        let trail: [(CGFloat, CGFloat)] = [(0.30, 10), (0.66, 6)]
        layer.drawLayer { l in
            for (dx, dy, r) in blobs { l.fill(Path(ellipseIn: CGRect(x: c.x + dx * R - r * R, y: c.y + dy * R - r * R, width: 2 * r * R, height: 2 * r * R)), with: .color(Self.fill)) }
            for (k, r) in trail { l.fill(Path(ellipseIn: CGRect(x: c.x + tx * k - r, y: c.y + R * 0.8 + ty * k - r, width: 2 * r, height: 2 * r)), with: .color(Self.fill)) }
        }
        g.fill(Path(ellipseIn: CGRect(x: c.x - R * 0.62, y: c.y - R * 0.66, width: R * 0.46, height: R * 0.24)), with: .color(.white.opacity(0.45)))
        if let pic = ctx.resolveSymbol(id: tiger ? 3 : (panda ? 2 : 1)) { g.draw(pic, at: CGPoint(x: c.x, y: c.y + 1)) }
    }
}
