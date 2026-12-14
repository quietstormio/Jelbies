//
//  TourLayout.swift
//  Where every tour card stands. PURE: the result depends on the device, the orientation, the step and the FIXED controls (the HUD row, the rail, the care menu, the tab row, the step's own target when that
//  target is a fixed control). The Jelmiko is never an input (owner 11-29: "keep it stationary at the top there under the coins and top stuff"): his rect and his circle are accepted in `TourInputs` only so a test can
//  prove they are ignored. Keeping him and his ring away from the card is the Jelmiko's job, not the card's.
//

import UIKit

struct TourInputs {
    var step: TutorialStep
    var size: CGSize
    var safe: UIEdgeInsets
    var isPad: Bool
    var padScale: CGFloat
    /// The step's resolved target (for a Jelmiko target: his circle, IGNORED).
    var spot: CoachSpot?
    /// Every registered fixed control by id.
    var spots: [String: CoachSpot]
    /// The Jelmiko's rect. IGNORED (kept so the test can vary it).
    var jelmiko: CGRect?
    /// Measured card heights (window points, at the layout width of each variant): the card as the step draws it, the small upright intro, the sideways top-centre width.
    var natural: CGFloat
    var naturalSmall: CGFloat
    var naturalCentre: CGFloat
}

struct TourPlan: Equatable {
    var frame: CGRect
    var maxHeight: CGFloat
    var scale: CGFloat
    var style: CoachIntroStyle?
    var hidesRow: Bool
    var coversHeart: Bool
    var pointer: Bool { false }
}

enum TourLayout {
    /// A phone's top HUD row ends about 52 pt under the safe top; the card stands 12 pt under it.
    static let phoneRowClear: CGFloat = 65
    /// An iPad's top HUD row ends about 71 pt under the safe top.
    static let padRowClear: CGFloat = 84

    /// A fixed stand-in for "the room's middle" (where the Jelmiko starts): a circle in the middle of the screen. Only used to choose a side pane; the real Jelmiko is never read.
    static func home(size: CGSize) -> CGRect {
        let d = min(size.width, size.height) * 0.34
        return CGRect(x: size.width / 2 - d / 2, y: size.height * 0.5 - d / 2, width: d, height: d)
    }

    static func isLandscape(_ size: CGSize) -> Bool { size.width > size.height * 1.2 }

    /// The width the card is laid out at (the measuring copy uses it too).
    static func baseWidth(step: TutorialStep, size: CGSize, safe: UIEdgeInsets, isPad: Bool, padScale: CGFloat, townTabs: CGRect?) -> CGFloat {
        // ONE card width per device and orientation, for every step (owner: "all textboxes designed similarly, no variations, it has to be exact")
        let landscape = isLandscape(size), phone = !isPad
        if landscape && step.kind == .intro { return wideIntroWidth(size: size, safe: safe, isPad: isPad) }
        if phone && landscape { return sideWidth(step: step, size: size, safe: safe) }
        if phone { return size.width - safe.left - safe.right - 32 }
        return Coach.introWidth(size, scale: padScale, isPad: true)
    }

    /// The intro card held sideways (owner: "make it a longer rectangle width wise and center"): about 62 % of the screen on a roomy phone, 60 % on an iPad, and on the smallest phones as wide as fits
    /// between the left rail and the right edge (centred, so the margins are equal).
    static func wideIntroWidth(size: CGSize, safe: UIEdgeInsets, isPad: Bool) -> CGFloat {
        if isPad { return size.width * 0.6 }
        let fit = size.width - 2 * max(safe.left + Coach.railClear, safe.right + 16)
        return SidewaysTour.isRoomy(size) ? min(size.width * 0.62, fit) : fit
    }

    /// A phone on its side: the card's width (the intro pane is never wider than 40 % of the screen).
    static func sideWidth(step: TutorialStep, size: CGSize, safe: UIEdgeInsets) -> CGFloat {
        let w = SidewaysTour.width(size: size, safe: safe, bob: home(size: size), intro: true, bobIsTarget: false)          // (the intro's width for every step)
        return min(w, max(size.width * 0.4, 180))
    }

    /// The town step on a phone held sideways: the card stands in the right pane (the first spot `SidewaysTour.place` tries: nothing on the Go out screens is an obstacle), so the "Where to?" map takes the room to the left of it:
    /// the screen x its right edge may reach (12 pt before the card). The card itself does not move (one width, one right edge for every sideways card).
    static func townMapRight(size: CGSize, safe: UIEdgeInsets) -> CGFloat {
        let step = Tutorial.homeSteps.first { $0.id == "out.town" }!
        return size.width - safe.right - SidewaysTour.gap - sideWidth(step: step, size: size, safe: safe) - SidewaysTour.gap
    }

    /// The town step on a phone held sideways: the spacer under the map so the tile block starts 12 pt under the card's bottom edge (0 when it already does, as on the Pro Max).
    /// `tilesTop` is where the tiles start with no spacer; a spacer of height h moves them down by h + 12 (one more stack gap), so h = card bottom - tilesTop.
    static func townTileClear(cardBottom: CGFloat, tilesTop: CGFloat) -> CGFloat { max(0, cardBottom - tilesTop) }

    /// The "Where to?" map (the sky card) of an iPad held sideways, as `TownView` / `TownPadLayout` place it: the screen x span of the left 60 % of the page. The tile block stands right of it.
    static func townPadMap(size: CGSize, padScale: CGFloat) -> (minX: CGFloat, maxX: CGFloat) {
        let w = min(size.width - 2 * Space.gutter * padScale, 900 * padScale), x0 = (size.width - w) / 2
        return (x0, x0 + TownPadLayout.make(size: CGSize(width: w, height: size.height), pad: padScale, count: 10).mapW)
    }

    static func plan(_ i: TourInputs) -> TourPlan {
        let step = i.step, size = i.size, safe = i.safe
        let landscape = isLandscape(size), phone = !i.isPad, intro = step.kind == .intro
        let mainStyle: CoachIntroStyle? = intro ? (landscape ? .wide(height: size.height) : .regular) : nil
        let fixedSpot: CoachSpot? = step.target == "jelmiko" ? nil : i.spot          // (his circle never places the card)
        let full: CGFloat = i.isPad ? i.padScale : 1
        let home = home(size: size)
        let fixedSpots = i.spots.filter { $0.key != "jelmiko" }
        let tabs = fixedSpots["town-tabs"]?.rect

        func heartCovered(_ f: CGRect) -> Bool { phone && landscape && intro && (fixedSpots["care"].map { f.intersects($0.rect.insetBy(dx: -8, dy: -8)) } ?? false) }
        func result(_ r: TutorialPlacement.Result, _ cs: CGFloat, _ style: CoachIntroStyle?, _ hides: Bool) -> TourPlan {
            TourPlan(frame: r.frame, maxHeight: r.maxHeight, scale: cs, style: style, hidesRow: hides, coversHeart: heartCovered(r.frame))
        }

        // sideways pane placement (phone sideways, iPad sideways): one fixed spot per step
        func sideways(width: CGFloat, scale: CGFloat, floor: CGFloat) -> TutorialPlacement.Result {
            var obstacles: [CGRect] = [], menu: [CGRect] = []
            var floorY = floor
            if !intro {
                let own = step.target
                if let tabs { floorY = max(floorY, tabs.maxY + 8) }
                let others = fixedSpots.filter { $0.key != own && $0.key != "bag" && $0.key != "goout" && $0.key != "town-tabs" }
                obstacles = others.values.map { $0.rect.insetBy(dx: -12, dy: -12) }
                let rows = others.filter { $0.key.hasPrefix("row-") || $0.key == "feed" || $0.key == "come" || $0.key == "food" }.values.map(\.rect)
                if let first = rows.first { menu = [rows.dropFirst().reduce(first) { $0.union($1) }.insetBy(dx: -12, dy: -12)] }
            }
            let town = step.id == "out.town"          // (the Go out screen covers the room)
            if town { obstacles = []; menu = [] }
            let pick = SidewaysTour.place(size: size, safe: safe, width: width, natural: i.natural * scale, target: step.target == nil ? nil : fixedSpot?.hole, bob: town ? nil : home,
                                          obstacles: obstacles, menu: menu, centreWidth: intro ? nil : width, centreNatural: intro ? nil : i.naturalCentre * scale,
                                          minY: floorY, bobIsTarget: false, preferCentre: step.id == "care.menu" || step.id == "care.heart" || step.id == "cuddle.come", intro: intro)
            return TutorialPlacement.Result(frame: pick.frame, maxHeight: pick.maxHeight, pointer: nil)
        }

        /// An iPad on its side: the one scale every card uses (the pane beside the middle of the room, never wider than 40 % of the screen).
        func padLandscapeScale() -> CGFloat {
            let xMin = safe.left + Coach.railClear, xMax = size.width - safe.right - SidewaysTour.gap
            let b = home.insetBy(dx: -(Coach.ringGap + SidewaysTour.ringReach), dy: 0)
            let pane = min(max(xMax - (b.maxX + SidewaysTour.gap), (b.minX - SidewaysTour.gap) - xMin), size.width * 0.4)
            return min(full, max(1, pane / 380))
        }

        if landscape && intro {          // the intro held sideways: a wide, short rectangle, centred, at the same top edge as the sideways top-centre cards (phone) / under the top row (iPad)
            let w = TourLayout.wideIntroWidth(size: size, safe: safe, isPad: i.isPad)
            let y = i.isPad ? safe.top + padRowClear : safe.top + 64.5
            let r = TutorialPlacement.Result(frame: CGRect(x: (size.width - w) / 2, y: y, width: w, height: i.natural), maxHeight: size.height, pointer: nil)
            return result(r, i.isPad ? full : 1, .wide(height: size.height), false)
        }

        if phone && landscape {
            let hides = intro && SidewaysTour.introHidesTopRow(size: size, safe: safe, natural: i.natural)
            return result(sideways(width: sideWidth(step: step, size: size, safe: safe), scale: 1, floor: 0), 1, mainStyle, hides)
        }

        if phone && intro {          // upright phone: the top row is ALWAYS drawn; one style per device: the largest whose bottom edge is no lower than half the screen
            let y = safe.top + phoneRowClear, room = size.height * 0.5 - y
            let uprightW = size.width - safe.left - safe.right - 32
            var st = CoachIntroStyle.regular
            var h = i.natural
            if h > room { st = .small; h = i.naturalSmall }
            let r = TutorialPlacement.Result(frame: CGRect(x: safe.left + 16, y: y, width: uprightW, height: h), maxHeight: size.height, pointer: nil)
            return result(r, 1, st, false)
        }

        if i.isPad && landscape && (intro || step.kind == .spot) {          // an iPad on its side: the card stands in the pane beside the middle of the room, under the top row; the intro pane is never wider than 40 % of the screen
            let designW: CGFloat = 380
            let cs = padLandscapeScale()
            return result(sideways(width: designW * cs, scale: cs / full, floor: safe.top + padRowClear), cs, mainStyle, false)
        }

        if phone, !landscape, step.id == "out.town" {          // the town step upright: the same width and left edge as every other card, at the BOTTOM, over the lower place tiles, so it covers neither the map nor the Unlock Full Game bar
            let y = size.height - safe.bottom - 16 - i.natural
            return result(TutorialPlacement.Result(frame: CGRect(x: safe.left + 16, y: y, width: size.width - safe.left - safe.right - 32, height: i.natural), maxHeight: size.height, pointer: nil), 1, mainStyle, false)
        }

        // upright phone (a step card), iPad upright: stationary under the top row
        var cs = full
        if i.isPad && landscape { cs = padLandscapeScale() }          // (the same scale as the pane cards: one width per orientation)
        if i.isPad && intro && !landscape {          // the iPad intro: one scale per device; its bottom edge no lower than 45 % of the height
            let y0 = safe.top + padRowClear, unit = max(i.natural / full, 1)
            cs = min(full, max(1, (size.height * 0.45 - y0) / unit))
        }
        var r = TutorialPlacement.place(size: size, safe: safe, spot: nil, place: .top, natural: i.natural / full * cs, wide: false, avoid: nil, stationary: true, cardScale: cs, introDesign: intro || i.isPad, isPad: i.isPad)
        if i.isPad { r.frame.origin.y = max(r.frame.minY, safe.top + padRowClear) }
        if i.isPad, step.id == "out.town", let tabs { r.frame.origin.y = max(r.frame.minY, tabs.maxY + 8) }          // (the town step on an iPad, either way up: under the tab row too)
        if i.isPad, landscape, step.id == "out.town" {          // (the town step on an iPad on its side: centred over the map, so no tile of the block beside it is under the card)
            let m = townPadMap(size: size, padScale: i.padScale)
            r.frame.origin.x = max(m.minX, (m.minX + m.maxX - r.frame.width) / 2)
            if let tabs { r.frame.origin.y = max(r.frame.minY, tabs.maxY + Space.row * i.padScale + 8) }          // (and at least 8 pt inside the map's sky: the map starts one row gap under the tab row)
        }
        if phone {
            r.frame = CGRect(x: safe.left + 16, y: r.frame.minY, width: size.width - safe.left - safe.right - 32, height: r.frame.height)          // (every phone card: the screen width minus 32, the top row's outer edges)
            r.frame.origin.y = max(r.frame.minY, safe.top + phoneRowClear)
            // "Rub Bob's head." and "Tap Let Bob go." stand at the same top edge: the rub step clears the same "Let Bob go" ring
            if step.id == "cuddle.rub" || step.id == "cuddle.release" { r.frame.origin.y = max(r.frame.minY, safe.top + phoneRowClear + 10) }          // (the "Let Bob go" pill is only drawn on the second: a fixed value, not the live pill, so the two cards stand at one top edge)
            let ringSpot: CoachSpot? = step.kind == .spot ? fixedSpot : nil
            if let spot = ringSpot {          // never nearer than 12 pt to the highlight ring of a fixed control (the pulse reaches 5 pt past the hole)
                let clear = spot.hole.maxY + SidewaysTour.ringReach + 12
                if r.frame.minY < clear, r.frame.maxY > spot.hole.minY, spot.hole.midY < r.frame.midY { r.frame.origin.y = clear }
            }
        }
        return result(r, cs, mainStyle, false)
    }
}
