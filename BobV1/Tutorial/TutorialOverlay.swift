//
//  TutorialOverlay.swift
//  The tutorial's own top window (level .normal + 6: above the tip cards at + 5, the message bar at + 4, every sheet) and what is drawn in it: the dim with the ring, and the one CoachCard.
//  Touches: the window answers only where the step wants them blocked (`TutorialPolicy`). On a spotlight step everything outside the ring's hole is blocked and the hole passes through to the real control;
//  on a card-only step only the card takes touches; an idle tutorial (no step) answers nothing at all. The window is never the key window and is hidden whenever no step is up.
//

import SwiftUI
import UIKit

// MARK: touches (pure, tested)

enum TutorialPolicy {
    /// True when the tutorial window must take a touch at `p` (the card and the chips inside it then get it); false = it falls through to the game.
    static func swallows(_ step: TutorialStep?, spot: CoachSpot?, cardFrame: CGRect, at p: CGPoint) -> Bool {
        guard let step else { return false }
        switch step.kind {
        case .arrival, .intro: return true
        case .spot:
            guard let spot else { return cardFrame.insetBy(dx: -4, dy: -4).contains(p) }          // the control is not there: only the card
            if step.wait == .button { return true }
            return !spot.contains(p)
        case .card:
            if step.wait == .button { return true }
            return cardFrame.insetBy(dx: -4, dy: -4).contains(p)
        }
    }
}

// MARK: placement (pure, tested)

enum TutorialPlacement {
    struct Result: Equatable {
        var frame: CGRect
        var maxHeight: CGFloat
        var pointer: (up: Bool, x: CGFloat)?
        static func == (a: Result, b: Result) -> Bool { a.frame == b.frame && a.maxHeight == b.maxHeight && a.pointer?.up == b.pointer?.up && a.pointer?.x == b.pointer?.x }
    }

    /// Where the card stands. `natural` is the card's MEASURED height at `width`; it is never taller than the room (the card scrolls inside then).
    static func place(size: CGSize, safe: UIEdgeInsets, spot: CoachSpot?, place: TutorialStep.Place, natural: CGFloat, wide: Bool, avoid: CGPoint?, pinned: Bool = false, beside: Bool = false, tight: Bool = false, railClear: Bool = false, stationary: Bool = false, cardScale: CGFloat? = nil, compactWide: Bool = false) -> Result {
        let landscape = size.width > size.height * 1.2
        let left = safe.left + (railClear ? Coach.railClear : Coach.inset), right = size.width - safe.right - Coach.inset
        let topLim = safe.top + (tight ? 8 : 58), botLim = size.height - max(safe.bottom, 8) - 12
        let fullRoom = max(botLim - topLim, 120)
        var w = wide ? min(Coach.cardWideWidth(size), right - left) : min(Coach.cardWidth(size), right - left)
        func clampX(_ x: CGFloat, _ w: CGFloat) -> CGFloat { min(max(x, left), max(right - w, left)) }
        func hits(_ r: CGRect) -> Bool { avoid.map { r.insetBy(dx: -40, dy: -50).contains($0) } ?? false }

        if stationary {          // owner 11-29: the card never follows the Jelmiko: one spot, centred just under the HUD row, no pointer
            let lo = landscape ? safe.left + Coach.railClear : left
            let sw = wide ? min(Coach.cardWideWidth(size, scale: cardScale, compact: compactWide), right - lo) : min(Coach.cardWidth(size, scale: cardScale), right - lo)
            let h = min(natural, fullRoom)
            let x = min(max((size.width - sw) / 2, lo), max(right - sw, lo))
            return Result(frame: CGRect(x: x, y: topLim + 4, width: sw, height: h), maxHeight: fullRoom, pointer: nil)
        }
        if let spot, !pinned {
            let hole = spot.hole
            let roomAbove = hole.minY - Coach.cardGap - topLim, roomBelow = botLim - hole.maxY - Coach.cardGap
            let preferAbove = hole.midY > size.height / 2
            if beside {          // a control in the rail with empty floor beside it: the card stands beside it
                let leftSide0 = hole.midX < size.width / 2
                let room0 = leftSide0 ? right - hole.maxX - Coach.inset : hole.minX - Coach.inset - left
                if room0 >= 240 {
                    let bw = min(w, room0), h = min(natural, fullRoom)
                    let low = size.height - max(safe.bottom, 8) - 100          // (the heart and the name chip live below this line)
                    let y = min(max(hole.midY - h / 2, topLim), max(low - h, topLim))
                    let x = leftSide0 ? hole.maxX + Coach.inset : hole.minX - Coach.inset - bw
                    return Result(frame: CGRect(x: x, y: y, width: bw, height: h), maxHeight: h, pointer: nil)
                }
            }
            // a band above or below the control that is tall enough and has a spot along it that is clear of the Jelmiko (he wanders: never under the card)
            var firstFit: Result?
            for sd in (preferAbove ? [0, 1] : [1, 0]) where natural <= (sd == 0 ? roomAbove : roomBelow) {
                let h = natural
                let y = sd == 0 ? hole.minY - Coach.cardGap - h : hole.maxY + Coach.cardGap
                for x in [clampX(hole.midX - w / 2, w), clampX(left, w), clampX(right - w, w)] {
                    let r = Result(frame: CGRect(x: x, y: y, width: w, height: h), maxHeight: h, pointer: (up: sd == 1, x: hole.midX - x))
                    if firstFit == nil { firstFit = r }
                    if !hits(r.frame) { return r }
                }
            }
            let sideRoom0 = hole.midX < size.width / 2 ? right - hole.maxX - Coach.inset : hole.minX - Coach.inset - left
            if let ff = firstFit, !(sideRoom0 >= 220) || avoid == nil { return ff }
            // no clear band (or the Jelmiko is in it): beside the control when there is room (a short landscape screen, a control at an edge), else the roomier band, scrolling
            let leftSide = hole.midX < size.width / 2
            let sideRoom = leftSide ? right - hole.maxX - Coach.inset : hole.minX - Coach.inset - left
            if sideRoom >= 220 {
                w = min(w, sideRoom)
                let h = min(natural, fullRoom)
                let y = min(max(hole.midY - h / 2, topLim), botLim - h)
                let x = leftSide ? hole.maxX + Coach.inset : hole.minX - Coach.inset - w
                return Result(frame: CGRect(x: x, y: y, width: w, height: h), maxHeight: h, pointer: nil)
            }
            let above = roomAbove >= roomBelow
            let room = max(above ? roomAbove : roomBelow, 120)
            let h = min(natural, room)
            let y = above ? hole.minY - Coach.cardGap - h : hole.maxY + Coach.cardGap
            let x = clampX(hole.midX - w / 2, w)
            return Result(frame: CGRect(x: x, y: y, width: w, height: h), maxHeight: room, pointer: (up: !above, x: hole.midX - x))
        }
        // no ring: the card stands by itself
        let h = min(natural, fullRoom)
        switch place {
        case .top:
            if landscape {
                let onRight = (avoid?.x ?? 0) < size.width / 2
                let x = onRight ? right - w - 80 : left + 90
                return Result(frame: CGRect(x: clampX(x, w), y: topLim + 4, width: w, height: h), maxHeight: fullRoom, pointer: nil)
            }
            return Result(frame: CGRect(x: clampX((size.width - w) / 2, w), y: topLim + 4, width: w, height: h), maxHeight: fullRoom, pointer: nil)
        case .low:
            if landscape { return Result(frame: CGRect(x: right - w - 8, y: topLim + (fullRoom - h) / 2, width: w, height: h), maxHeight: fullRoom, pointer: nil) }
            return Result(frame: CGRect(x: clampX((size.width - w) / 2, w), y: botLim - h - 12, width: w, height: h), maxHeight: fullRoom, pointer: nil)
        }
    }
}

// MARK: the window

final class TutorialWindow: UIWindow {
    nonisolated deinit {}          // (not an isolated deinit: it aborts on the iOS 26.2 runtime, see RoomSwitchTeardownTests)
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        let t = Tutorial.shared
        guard !isHidden, let step = t.shownStep else { return nil }
        let spot = TutorialTargets.shared.spot(for: step, size: bounds.size)
        guard TutorialPolicy.swallows(step, spot: spot, cardFrame: t.cardFrame, at: point) else { return nil }
        return super.hitTest(point, with: event) ?? self
    }
}

@MainActor
enum TutorialWindowHost {
    private(set) static var window: TutorialWindow?
    static func setVisible(_ on: Bool) {
        if on { install() }
        window?.isHidden = !on
    }
    static func install() {
        guard window == nil else { return }
        guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first(where: { $0.activationState == .foregroundActive }) ?? UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first else { return }
        let w = TutorialWindow(windowScene: scene)
        w.windowLevel = .normal + 6
        w.backgroundColor = .clear
        let host = UIHostingController(rootView: TutorialOverlay())
        host.view.backgroundColor = .clear
        w.rootViewController = host
        w.isHidden = true
        window = w
    }
}

// MARK: the overlay

struct TutorialOverlay: View {
    private let tutorial = Tutorial.shared
    private let targets = TutorialTargets.shared
    @State private var natural: CGFloat = 170
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotionEnv
    private var motion: Bool { !(reduceMotionEnv || A11ySettings.shared.reduceMotion) }

    var body: some View {
        GeometryReader { geo in
            if let step = tutorial.shownStep {
                // the Jelmiko roams: his ring and the card beside it are re-read ten times a second
                TimelineView(.periodic(from: .now, by: 0.1)) { _ in content(step, geo.size) }
            }
        }
        .ignoresSafeArea()
        .animation(tutorial.paused ? nil : .easeInOut(duration: 0.3), value: tutorial.shownStep?.id)          // a cover going away: the card fades back in; a cover coming up hides it at once (no ghost of the card left fading over it)
    }

    private func nameOf() -> String { tutorial.name }

    private func card(_ step: TutorialStep, width: CGFloat, maxHeight: CGFloat?, pointer: (up: Bool, x: CGFloat)?, columns: Int, measuring: Bool = false, scale: CGFloat? = nil, compact: Bool = false) -> CoachCard {
        let n = nameOf()
        return CoachCard(title: step.head(n), text: step.line(n), rows: step.kind == .intro ? Tutorial.introRows : [], columns: columns,
                         button: step.button, buttonID: "tutorial-button", onButton: { AudioHub.shared.uiTap(); tutorial.buttonTapped() },
                         dots: tutorial.isHint ? nil : (step.chapter, tutorial.chapterCount), onSkip: step.id == "finale" ? nil : { tutorial.skip() },
                         pointer: pointer, width: width, maxHeight: maxHeight, identifier: "tutorial-card", measuring: measuring, padScaled: true, scaleOverride: scale, compact: compact)
    }

    /// iPad: the intro card never touches the spotlight circle. `natural` is measured at the full scale; the card steps down (never below 1) until its bottom is 12 pt above the circle's top,
    /// and if scale 1 still overlaps it rides up as far as the top pills allow (the overlap left, if any, is the card staying clear of the pills).
    private func introPlacement(_ step: TutorialStep, size: CGSize, safe: UIEdgeInsets, spot: CoachSpot?, wide: Bool) -> (TutorialPlacement.Result, CGFloat) {
        let fullScale = Coach.padScale
        var cs = fullScale
        if HUDLayout.isPad, step.kind == .intro, let spot, fullScale > 1 {
            cs = min(fullScale, max(1, (spot.hole.minY - 12 - (safe.top + 62)) / max(natural / fullScale, 1)))
        }
        if !HUDLayout.isPad, step.kind == .intro, let spot, size.width <= size.height * 1.2 {          // iPhone upright (the smallest one): the card shrinks, to 0.75 at most, until it clears the circle; a phone that already clears keeps scale 1
            cs = min(1, max(0.75, (spot.hole.minY - 12 - (safe.top + 62)) / max(natural, 1)))
        }
        let landscapePhone = !HUDLayout.isPad && step.kind == .intro && size.width > size.height * 1.2
        if landscapePhone, let spot {          // iPhone sideways: the compact card steps down (text stays >= 13 pt: 15 x 0.87) and rides up (top no higher than the safe top + 8) until it clears the circle
            cs = min(1, max(0.87, (spot.hole.minY - 12 - (safe.top + 8)) / max(natural, 1)))
        }
        var r = TutorialPlacement.place(size: size, safe: safe, spot: nil, place: .top, natural: natural / fullScale * cs, wide: wide, avoid: nil, stationary: true, cardScale: cs, compactWide: landscapePhone)
        if HUDLayout.isPad, step.kind == .intro, let spot, cs <= 1.0001 {          // (iPad only: the phone's top row is full)
            let lift = r.frame.maxY - (spot.hole.minY - 12)
            if lift > 0 { r.frame.origin.y = max(8, r.frame.minY - lift) }
        }
        if landscapePhone, let spot {
            r.frame.origin.y = max(safe.top + 8, min(r.frame.minY, spot.hole.minY - 12 - r.frame.height))
        }
        return (r, cs)
    }

    @ViewBuilder private func content(_ step: TutorialStep, _ size: CGSize) -> some View {
        let safe = TipWindowHost.safeInsets
        let landscape = size.width > size.height * 1.2
        let spot = targets.spot(for: step, size: size)
        let wide = step.kind == .intro && landscape
        let cols = step.kind != .intro ? 1 : (dynamicTypeSize.isAccessibilitySize ? 1 : (wide ? 3 : 2))
        let baseW = landscape ? min(wide ? Coach.cardWideWidth(size, compact: !HUDLayout.isPad && step.kind == .intro) : Coach.cardWidth(size), size.width - safe.left - safe.right - Coach.railClear - Coach.inset) : wide ? min(Coach.cardWideWidth(size), size.width - safe.left - safe.right - 2 * Coach.inset) : Coach.cardWidth(size)
        let compactIntro = !HUDLayout.isPad && step.kind == .intro && landscape
        let (r, cs) = introPlacement(step, size: size, safe: safe, spot: spot, wide: wide)
        ZStack(alignment: .topLeading) {
            if step.kind == .arrival {
                Color.clear.overlay(alignment: .bottom) { CoachSkipChip { tutorial.skip() }.padding(.bottom, max(safe.bottom, 10) + 14) }
            } else {
                if (step.kind == .spot || step.kind == .intro), let spot { CoachSpotlight(spot: spot, pulse: motion) }
                card(step, width: r.frame.width, maxHeight: r.maxHeight, pointer: r.pointer, columns: cols, scale: cs, compact: compactIntro)
                    .id(tutorial.serial)
                    .transition(.opacity)
                    .padding(.leading, r.frame.minX).padding(.top, r.frame.minY)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                // the card at its natural height, unseen: its height is what the placement above uses
                card(step, width: baseW, maxHeight: nil, pointer: nil, columns: cols, measuring: true, compact: compactIntro)
                    .fixedSize(horizontal: false, vertical: true)
                    .opacity(0).allowsHitTesting(false).accessibilityHidden(true)
                    .onGeometryChange(for: CGFloat.self, of: { $0.size.height }) { h in if abs(h - natural) > 0.5 { natural = h } }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        .animation(.easeInOut(duration: 0.25), value: tutorial.serial)
        .onAppear { tutorial.cardFrame = step.kind == .arrival ? .zero : r.frame }
        .onChange(of: r.frame) { _, f in tutorial.cardFrame = step.kind == .arrival ? .zero : f }
        .onChange(of: tutorial.serial) { _, _ in
            if UIAccessibility.isVoiceOverRunning, let t = step.head(nameOf()) { A11yAnnounce.say(t, priority: .normal, now: Date()) }
        }
    }
}
