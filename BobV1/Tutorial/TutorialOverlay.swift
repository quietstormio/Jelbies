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
    static func place(size: CGSize, safe: UIEdgeInsets, spot: CoachSpot?, place: TutorialStep.Place, natural: CGFloat, wide: Bool, avoid: CGPoint?, pinned: Bool = false, beside: Bool = false, tight: Bool = false, railClear: Bool = false, stationary: Bool = false, cardScale: CGFloat? = nil, introDesign: Bool = false) -> Result {
        let landscape = size.width > size.height * 1.2
        let left = safe.left + (railClear ? Coach.railClear : Coach.inset), right = size.width - safe.right - Coach.inset
        let topLim = safe.top + (tight ? 8 : 58), botLim = size.height - max(safe.bottom, 8) - 12
        let fullRoom = max(botLim - topLim, 120)
        var w = wide ? min(Coach.cardWideWidth(size), right - left) : min(Coach.cardWidth(size), right - left)
        func clampX(_ x: CGFloat, _ w: CGFloat) -> CGFloat { min(max(x, left), max(right - w, left)) }
        func hits(_ r: CGRect) -> Bool { avoid.map { r.insetBy(dx: -40, dy: -50).contains($0) } ?? false }

        if stationary {          // owner 11-29: the card never follows the Jelmiko: one spot, centred just under the HUD row, no pointer
            let lo = landscape ? safe.left + Coach.railClear : left
            let sw = wide ? min(Coach.cardWideWidth(size, scale: cardScale), right - lo) : introDesign ? min(Coach.introWidth(size, scale: cardScale), right - lo) : min(Coach.cardWidth(size, scale: cardScale), right - lo)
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

// MARK: placement on a phone held sideways (pure, tested)

/// ONE rule for every tour card on an iPhone held sideways (width, not height): try the spots in this order and take the first where the card, at its natural size, is whole inside the safe area
/// (12 pt margins), clears the step's own circle by 12 pt (plus the pulse) and does not cover Jelmiko: (1) the pane right of Jelmiko, (2) the pane left of him (right of the rail), (3) top centre, (4) bottom centre.
/// None that also clears Jelmiko: the first that clears the circle (and the open menu). None at all: the least overlap.
enum SidewaysTour {
    static let gap: CGFloat = 12
    static let ringReach: CGFloat = 5          // the ring's pulse (3) + half its line
    struct Pick: Equatable { var frame: CGRect; var maxHeight: CGFloat; var index: Int; var clearsTarget: Bool; var clearsBob: Bool }

    static func isRoomy(_ size: CGSize) -> Bool { size.height >= 420 }
    static func centreWidth(size: CGSize, safe: UIEdgeInsets) -> CGFloat { min(300, size.width - safe.left - safe.right - 2 * gap) }

    /// The card's width: about 240 pt on the smallest phones, up to 300 on bigger ones, never wider than the roomier side pane (not under 180).
    static func width(size: CGSize, safe: UIEdgeInsets, bob: CGRect?, intro: Bool, bobIsTarget: Bool = true, wide: Bool = false) -> CGFloat {
        let cap: CGFloat = isRoomy(size) || wide ? (intro ? 300 : 280) : 240
        let xMin = safe.left + Coach.railClear, xMax = size.width - safe.right - gap
        var pane = xMax - xMin
        if let bob {
            let r = bobIsTarget ? Coach.ringGap + ringReach : 4, g = bobIsTarget ? gap : 4          // (not his own step: his drawn body + 8 pt)
            let b = bob.insetBy(dx: -r, dy: -r)
            pane = max(xMax - (b.maxX + g), (b.minX - g) - xMin)
        }
        return max(min(cap, pane), 180)
    }

    private static func area(_ a: CGRect, _ b: CGRect) -> CGFloat { let i = a.intersection(b); return i.isNull ? 0 : i.width * i.height }

    /// Whether the intro card must take the full safe height (the top HUD row then is not drawn): only when it cannot fit between the row and the bottom margin.
    static func introHidesTopRow(size: CGSize, safe: UIEdgeInsets, natural: CGFloat) -> Bool {
        natural > size.height - max(safe.bottom, 0) - gap - (safe.top + 60)
    }

    /// `target`: the step's circle (its hole); `bob`: Jelmiko's circle (his control rect); `obstacles`: other controls the card must not cover (the heart, the open menu). `intro`: the card may take the top row's place when it does not fit under it.
    /// The card is PINNED AT THE TOP: under the HUD row (its bottom + 8), its right edge on the safe margin.
    static func place(size: CGSize, safe: UIEdgeInsets, width w: CGFloat, natural: CGFloat, target: CGRect?, bob: CGRect?, obstacles: [CGRect], menu: [CGRect] = [], centreWidth: CGFloat? = nil, centreNatural: CGFloat? = nil, minY: CGFloat = 0, bobIsTarget: Bool = true, preferCentre: Bool = false, intro: Bool) -> Pick {
        let xMin = safe.left + Coach.railClear, xMax = size.width - safe.right - gap
        let yTop = safe.top + gap, yUnderRow = safe.top + 64.5, yMax = size.height - max(safe.bottom, 0) - gap
        let yMin = max(intro && introHidesTopRow(size: size, safe: safe, natural: natural) ? yTop : yUnderRow, minY)
        let room = max(yMax - yMin, 120)
        let h = min(natural, room)
        let reach = Coach.ringGap + ringReach
        let grow = bobIsTarget ? reach : 4, paneGap = bobIsTarget ? gap : 4          // (Jelmiko his own step's circle: its ring and 12 pt; otherwise 8 pt from his drawn body)
        let bobBox = bob.map { $0.insetBy(dx: -grow, dy: -grow) }
        let targetBox = target.map { $0.insetBy(dx: -(ringReach + gap), dy: -(ringReach + gap)) }
        var cands: [(Int, CGRect)] = []
        func ys(_ lo: CGFloat, _ hi: CGFloat) -> [CGFloat] { [lo, lo + (hi - lo - h) / 2, hi - h] }
        let right: [(Int, CGRect)], left: [(Int, CGRect)]
        if let bobBox {
            let x0 = bobBox.maxX + paneGap, x1 = bobBox.minX - paneGap
            let minW = intro ? w : min(w, 200)          // (a short card may narrow to 200 pt to stand beside him)
            let wr = min(w, xMax - x0), wl = min(w, x1 - xMin)
            right = wr >= minW ? ys(yMin, yMax).map { (0, CGRect(x: xMax - wr, y: $0, width: wr, height: h)) } : []
            left = wl >= minW ? ys(yMin, yMax).map { (1, CGRect(x: xMin + (x1 - xMin - wl) / 2, y: $0, width: wl, height: h)) } : []
        } else {
            right = ys(yMin, yMax).map { (0, CGRect(x: xMax - w, y: $0, width: w, height: h)) }; left = []
        }
        let cw = centreWidth ?? w, ch = min(centreNatural ?? natural, room)          // (top / bottom centre use the normal card width, up to 300)
        let cx = (size.width - cw) / 2
        let wideCentre: [(Int, CGRect)] = preferCentre ? [(2, CGRect(x: cx, y: max(yMin, minY), width: cw, height: ch))] : []
        var wideTop: [(Int, CGRect)] = []
        if preferCentre {          // between the top-left pills and the coins pill (about 130 pt from the left safe edge, 202 pt from the right), left of the care menu: up to 300 pt wide at the top margin
            let lo = safe.left + 128, hi = min(menu.map(\.minX).min() ?? .infinity, size.width - safe.right - 202)
            let tw = min(300, hi - lo)
            if tw >= 240 { wideTop = [(2, CGRect(x: lo + (hi - lo - tw) / 2, y: yTop, width: tw, height: min(centreNatural ?? natural, room)))] }
        }
        cands = wideCentre + wideTop + Array(right.prefix(1)) + Array(left.prefix(1)) + [(2, CGRect(x: cx, y: max(yMin, minY), width: cw, height: ch)), (3, CGRect(x: cx, y: yMax - ch, width: cw, height: ch)),
                                                                                              (2, CGRect(x: (size.width - w) / 2, y: max(yTop, minY), width: w, height: h)), (3, CGRect(x: (size.width - w) / 2, y: yMax - h, width: w, height: h))] + Array(right.dropFirst()) + Array(left.dropFirst())
        func hitsTarget(_ f: CGRect) -> Bool { targetBox.map { f.intersects($0) } ?? false }
        func hitsObstacle(_ f: CGRect) -> Bool { obstacles.contains { f.intersects($0) } || hitsMenu(f) }
        func hitsMenu(_ f: CGRect) -> Bool { menu.contains { f.intersects($0) } }
        func hitsBob(_ f: CGRect) -> Bool { bobBox.map { f.intersects($0) } ?? false }
        func pick(_ c: (Int, CGRect)) -> Pick { Pick(frame: c.1, maxHeight: room, index: c.0, clearsTarget: !hitsTarget(c.1), clearsBob: !hitsBob(c.1)) }
        if let c = cands.first(where: { !hitsTarget($0.1) && !hitsObstacle($0.1) && !hitsBob($0.1) }) { return pick(c) }
        if let c = cands.first(where: { !hitsTarget($0.1) && !hitsMenu($0.1) && !hitsBob($0.1) }) { return pick(c) }          // (a control beside the card is less bad than Jelmiko under it)
        if let c = cands.first(where: { !hitsTarget($0.1) && !hitsObstacle($0.1) }) { return pick(c) }
        if let c = cands.first(where: { !hitsTarget($0.1) }) { return pick(c) }
        let best = cands.min { a, b in
            (targetBox.map { area(a.1, $0) } ?? 0) + (bobBox.map { area(a.1, $0) } ?? 0) < (targetBox.map { area(b.1, $0) } ?? 0) + (bobBox.map { area(b.1, $0) } ?? 0)
        }!
        return pick(best)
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
    @State private var naturalCentre: CGFloat = 170          // (a card in the top / bottom centre sideways: the normal width)
    @State private var naturalSmall: CGFloat = 170          // (the upright phone intro card at the SMALL step)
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

    private func card(_ step: TutorialStep, width: CGFloat, maxHeight: CGFloat?, pointer: (up: Bool, x: CGFloat)?, columns: Int, measuring: Bool = false, scale: CGFloat? = nil, intro: CoachIntroStyle? = nil) -> CoachCard {
        let n = nameOf()
        return CoachCard(title: step.head(n), text: step.line(n), rows: step.kind == .intro ? Tutorial.introRows : [], columns: columns,
                         button: step.button, buttonID: "tutorial-button", onButton: { AudioHub.shared.uiTap(); tutorial.buttonTapped() },
                         dots: tutorial.isHint ? nil : (step.chapter, tutorial.chapterCount), onSkip: step.id == "finale" ? nil : { tutorial.skip() },
                         pointer: pointer, width: width, maxHeight: maxHeight, identifier: "tutorial-card", measuring: measuring, padScaled: true, scaleOverride: scale, intro: intro)
    }

    /// iPad: the intro card never touches the spotlight circle. `natural` is measured at the full scale; the card steps down (never below 1) until its bottom is 12 pt above the circle's top,
    /// and if scale 1 still overlaps it rides up as far as the top pills allow (the overlap left, if any, is the card staying clear of the pills).
    private func introPlacement(_ step: TutorialStep, size: CGSize, safe: UIEdgeInsets, spot: CoachSpot?, wide: Bool) -> (TutorialPlacement.Result, CGFloat) {
        let fullScale = Coach.padScale
        var cs = fullScale
        if HUDLayout.isPad, step.kind == .intro, let spot, fullScale > 1 {
            cs = min(fullScale, max(1, (spot.hole.minY - 18 - (safe.top + 84)) / max(natural / fullScale, 1)))
        }
        var r = TutorialPlacement.place(size: size, safe: safe, spot: nil, place: .top, natural: natural / fullScale * cs, wide: wide, avoid: nil, stationary: true, cardScale: cs, introDesign: step.kind == .intro)
        if HUDLayout.isPad { r.frame.origin.y = max(r.frame.minY, safe.top + 84) }          // (12 pt under the iPad's top HUD row)
        if HUDLayout.isPad, step.kind == .intro, let spot, cs <= 1.0001 {          // (iPad only: the phone's top row is full)
            let lift = r.frame.maxY - (spot.hole.minY - 18)
            if lift > 0 { r.frame.origin.y = max(safe.top + 84, r.frame.minY - lift) }
        }
        return (r, cs)
    }

    /// An iPhone held sideways: where the card stands (SidewaysTour) for this step.
    private func sidewaysResult(_ step: TutorialStep, size: CGSize, safe: UIEdgeInsets, spot: CoachSpot?, bob: CGRect?, width: CGFloat, scale: CGFloat = 1, minY0: CGFloat = 0) -> TutorialPlacement.Result {
        var obstacles: [CGRect] = [], menu: [CGRect] = []
        var floorY: CGFloat = minY0
        if step.kind != .intro {
            let own = step.target
            if let tabs = targets.spots["town-tabs"] { floorY = tabs.rect.maxY + 8 }          // (the Go out screens: the card stands under the tab row)
            let others = targets.spots.filter { $0.key != own && $0.key != "bag" && $0.key != "goout" && $0.key != "town-tabs" }
            obstacles = others.values.map { $0.rect.insetBy(dx: -12, dy: -12) }
            let rows = others.filter { $0.key.hasPrefix("row-") || $0.key == "feed" || $0.key == "come" || $0.key == "food" }.values.map(\.rect)
            if let first = rows.first { menu = [rows.dropFirst().reduce(first) { $0.union($1) }.insetBy(dx: -12, dy: -12)] }
        }
        let intro = step.kind == .intro
        let town = step.id == "out.town"          // (the Go out screen covers the room: its controls and Jelmiko are not there)
        if town { obstacles = []; menu = [] }
        let pick = SidewaysTour.place(size: size, safe: safe, width: width, natural: natural * scale, target: step.target == nil ? nil : spot?.hole, bob: town ? nil : bob, obstacles: obstacles, menu: menu,
                                      centreWidth: intro ? nil : SidewaysTour.centreWidth(size: size, safe: safe), centreNatural: intro ? nil : naturalCentre * scale, minY: floorY, bobIsTarget: step.target == "jelmiko", preferCentre: step.id == "care.menu" || step.id == "cuddle.come", intro: intro)
        return TutorialPlacement.Result(frame: pick.frame, maxHeight: pick.maxHeight, pointer: nil)
    }

    /// Where the card stands and in which intro style: sideways phone (beside the circle), upright phone (under the top HUD row; when it cannot sit there at scale 0.95+ with 16 pt to the circle, the row is not drawn and
    /// the card takes the top), iPad (as before). `hidesRow`: the top HUD row is not drawn while this card is up.
    private func placeCard(_ step: TutorialStep, size: CGSize, safe: UIEdgeInsets, spot: CoachSpot?, bob: CGRect?, sideW: CGFloat, uprightW: CGFloat, mainStyle: CoachIntroStyle?, townTabs: CGRect?) -> (r: TutorialPlacement.Result, cs: CGFloat, style: CoachIntroStyle?, hidesRow: Bool) {
        let phone = !HUDLayout.isPad
        let landscape = size.width > size.height * 1.2
        if phone && landscape {
            let hides = step.kind == .intro && SidewaysTour.introHidesTopRow(size: size, safe: safe, natural: natural)
            return (sidewaysResult(step, size: size, safe: safe, spot: spot, bob: bob, width: sideW), 1, mainStyle, hides)
        }
        if phone && step.kind == .intro {
            func fit(_ y: CGFloat) -> (CoachIntroStyle, CGFloat)? {
                let avail = spot.map { $0.hole.minY - 16 - y } ?? .infinity
                if natural <= avail { return (.regular, 1) }
                if naturalSmall <= avail { return (.small, 1) }
                let cs = avail / max(naturalSmall, 1)
                return cs >= 0.95 ? (.small, cs) : nil
            }
            var y = safe.top + 65, hide = false
            var pick = fit(y)
            if pick == nil { hide = true; y = safe.top + 12; pick = fit(y) ?? (.small, 0.95) }
            var (st, cs) = pick!
            let regular = st == .regular
            st.buttonH = 44 / cs          // (a scaled card: the buttons are drawn 44 pt tall)
            let h = regular ? natural : (naturalSmall - 44) * cs + 44
            let r = TutorialPlacement.Result(frame: CGRect(x: safe.left + 16, y: y, width: uprightW, height: h), maxHeight: size.height, pointer: nil)
            return (r, cs, st, hide)
        }
        if HUDLayout.isPad, landscape, step.kind == .intro || step.kind == .spot {          // an iPad on its side: a card with a circle has not the height to stand above it, so it stands in the pane beside the circle / Jelmiko (like the phone), 12+ pt clear, under the top row
            let full = Coach.padScale
            let designW: CGFloat = step.kind == .intro ? 380 : Coach.width(size)
            let xMin = safe.left + Coach.railClear, xMax = size.width - safe.right - SidewaysTour.gap
            let b = (bob ?? .zero).insetBy(dx: -(Coach.ringGap + SidewaysTour.ringReach), dy: 0)
            let pane = bob == nil ? xMax - xMin : max(xMax - (b.maxX + SidewaysTour.gap), (b.minX - SidewaysTour.gap) - xMin)
            let cs = min(full, max(1, pane / designW))
            let r = sidewaysResult(step, size: size, safe: safe, spot: spot, bob: bob, width: designW * cs, scale: cs / full, minY0: safe.top + 84)
            return (r, cs, mainStyle, false)
        }
        if let tabs = townTabs {
            return (TutorialPlacement.Result(frame: CGRect(x: tabs.minX, y: tabs.maxY + 8, width: tabs.width, height: natural), maxHeight: size.height, pointer: nil), 1, mainStyle, false)
        }
        var (r, cs) = introPlacement(step, size: size, safe: safe, spot: spot, wide: false)
        if phone { r.frame.origin.y = max(r.frame.minY, safe.top + 65) }          // (12 pt under the top HUD row)
        if phone, step.kind == .spot, let spot {          // a card never nearer than 12 pt to the highlight ring (the ring's pulse reaches 5 pt past the hole)
            let clear = spot.hole.maxY + SidewaysTour.ringReach + 12
            if r.frame.minY < clear, r.frame.maxY > spot.hole.minY, spot.hole.midY < r.frame.midY { r.frame.origin.y = clear }
        }
        return (r, cs, mainStyle, false)
    }

    @ViewBuilder private func content(_ step: TutorialStep, _ size: CGSize) -> some View {
        let safe = TipWindowHost.safeInsets
        let landscape = size.width > size.height * 1.2
        let spot = targets.spot(for: step, size: size)
        let phone = !HUDLayout.isPad
        let sideways = phone && landscape          // an iPhone held sideways: the card stands beside the circle (SidewaysTour)
        let upright = phone && !landscape
        let isIntro = step.kind == .intro
        let cols = 1
        let bob = targets.jelmikoSpot(size: size)?.rect
        let sideW = SidewaysTour.width(size: size, safe: safe, bob: bob, intro: isIntro, bobIsTarget: step.target == "jelmiko", wide: step.id == "finale")
        let townTabs = upright && step.id == "out.town" ? targets.spots["town-tabs"]?.rect : nil          // (the town step upright: the card has the tab row's own width, under it)
        let uprightW = size.width - safe.left - safe.right - 32
        let baseW = sideways ? sideW : townTabs?.width ?? (upright && isIntro ? uprightW : HUDLayout.isPad && isIntro ? Coach.introWidth(size) : landscape ? min(Coach.cardWidth(size), size.width - safe.left - safe.right - Coach.railClear - Coach.inset) : Coach.cardWidth(size))
        let mainStyle: CoachIntroStyle? = isIntro ? (sideways ? .tall : .regular) : nil
        let (r, cs, chosen, hidesRow) = placeCard(step, size: size, safe: safe, spot: spot, bob: bob, sideW: sideW, uprightW: uprightW, mainStyle: mainStyle, townTabs: townTabs)
        let coversHeart = sideways && isIntro && (targets.spots["care"].map { r.frame.intersects($0.rect.insetBy(dx: -8, dy: -8)) } ?? false)
        ZStack(alignment: .topLeading) {
            if step.kind == .arrival {
                Color.clear.overlay(alignment: .bottom) { CoachSkipChip { tutorial.skip() }.padding(.bottom, max(safe.bottom, 10) + 14) }
            } else {
                if (step.kind == .spot || step.kind == .intro), let spot { CoachSpotlight(spot: spot, pulse: motion) }
                if step.id == "out.town" { CoachSpotlight(spot: nil, pulse: false) }          // (the usual dim, no hole: the cream card reads as a card over the cream page)
                if DevArgs.enabled, (step.kind == .spot || step.kind == .intro), let spot {          // (UI tests only: the circle's frame as an element)
                    Color.clear.frame(width: spot.hole.width, height: spot.hole.height).allowsHitTesting(false)
                        .accessibilityElement(children: .ignore).accessibilityLabel("ring").accessibilityIdentifier("tutorial-ring")
                        .padding(.leading, spot.hole.minX).padding(.top, spot.hole.minY).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).allowsHitTesting(false)
                }
                card(step, width: r.frame.width, maxHeight: r.maxHeight, pointer: r.pointer, columns: cols, scale: cs, intro: chosen)
                    .id(tutorial.serial)
                    .transition(.opacity)
                    .padding(.leading, r.frame.minX).padding(.top, r.frame.minY)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                // the card at its natural height, unseen: its height is what the placement above uses
                card(step, width: baseW, maxHeight: nil, pointer: nil, columns: cols, measuring: true, intro: mainStyle)
                    .fixedSize(horizontal: false, vertical: true)
                    .opacity(0).allowsHitTesting(false).accessibilityHidden(true)
                    .onGeometryChange(for: CGFloat.self, of: { $0.size.height }) { h in if abs(h - natural) > 0.5 { natural = h } }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                if sideways && !isIntro {
                    card(step, width: SidewaysTour.centreWidth(size: size, safe: safe), maxHeight: nil, pointer: nil, columns: cols, measuring: true, intro: nil)
                        .fixedSize(horizontal: false, vertical: true)
                        .opacity(0).allowsHitTesting(false).accessibilityHidden(true)
                        .onGeometryChange(for: CGFloat.self, of: { $0.size.height }) { h in if abs(h - naturalCentre) > 0.5 { naturalCentre = h } }
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                }
                if upright && isIntro {
                    card(step, width: baseW, maxHeight: nil, pointer: nil, columns: cols, measuring: true, intro: .small)
                        .fixedSize(horizontal: false, vertical: true)
                        .opacity(0).allowsHitTesting(false).accessibilityHidden(true)
                        .onGeometryChange(for: CGFloat.self, of: { $0.size.height }) { h in if abs(h - naturalSmall) > 0.5 { naturalSmall = h } }
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                }
            }
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        .animation(.easeInOut(duration: 0.25), value: tutorial.serial)
        .onAppear { tutorial.cardFrame = step.kind == .arrival ? .zero : r.frame; tutorial.setIntroHides(row: hidesRow, heart: coversHeart) }
        .onChange(of: r.frame) { _, f in tutorial.cardFrame = step.kind == .arrival ? .zero : f }
        .onChange(of: hidesRow) { _, v in tutorial.setIntroHides(row: v, heart: coversHeart) }
        .onChange(of: coversHeart) { _, v in tutorial.setIntroHides(row: hidesRow, heart: v) }
        .onChange(of: tutorial.serial) { _, _ in
            if UIAccessibility.isVoiceOverRunning, let t = step.head(nameOf()) { A11yAnnounce.say(t, priority: .normal, now: Date()) }
        }
    }
}
