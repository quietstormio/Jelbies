//
//  WearModel.swift
//  The wardrobe's data model. The pieces themselves (cases, titles, anchors, prices, tags) are GENERATED from the Blender exports into
//  WearGenerated.swift by tools/convert_wear_art.py; this file adds what the game needs to know about them: the theme tags (for the beauty contest),
//  how each piece is carried (rigid / surface-bound / arm-frame, per part) and when it hides (asleep, eating, wash, flips).
//

import simd
import Foundation

/// Theme tags a look carries; the beauty contest scores a Jelly's outfit against the round's theme.
nonisolated enum WearTag: String, CaseIterable, Codable, Sendable { case cute, cool, sparkly, sporty, sweet }

/// The reference frame the artist authored a piece in (WearGenerated rows).
nonisolated enum WearAnchor: String, Sendable { case feet, headTop, face, neck, chest, wrist, back, waist }

nonisolated enum WearInfo {
    /// The shop blurb: no effect on anything but looks.
    static func blurb(_ r: WearGenerated.Row) -> String {
        let t = r.tags.map(\.rawValue)
        let mood = t.count > 1 ? "\(t[0].capitalized) and \(t[1])." : "\(t.first?.capitalized ?? "Fun")."
        switch r.slot {
        case .feet: return "\(mood) Just for looks."
        case .head: return "\(mood) A hat for your Jelmiko. Just for looks."
        case .face: return "\(mood) Goes on the face, off while asleep. Just for looks."
        case .neck: return "\(mood) Round the middle. Just for looks."
        case .hands: return "\(mood) Goes on the arms. Just for looks."
        case .body: return "\(mood) Just for looks."
        }
    }
}

nonisolated extension WearLook {
    private static let table: [WearLook: WearGenerated.Row] = Dictionary(uniqueKeysWithValues: WearGenerated.rows.map { ($0.look, $0) })
    var row: WearGenerated.Row { Self.table[self]! }
    var slot: WearSlot { row.slot }
    var title: String { row.title }
    var tags: [WearTag] { row.tags }
    var anchor: WearAnchor { row.anchor }
    var isShoe: Bool { row.slot == .feet }
    /// The Blender export this look is drawn from ("" for the shoes, which are painted on the shell).
    var art: String { row.art }
    /// Every look of a slot, in catalogue order.
    static func looks(_ s: WearSlot) -> [WearLook] { WearGenerated.rows.filter { $0.slot == s }.map(\.look) }
    static let shoes: [WearLook] = looks(.feet)
    /// The winner medal: awarded for a first place on the Circuit, never sold.
    static let medal: WearLook = .medalGold
    /// Looks that are drawn from art (hats, glasses, ...): everything but the shoes.
    /// Pulled from the shop for now (2026-10-25: the hoodie and raincoat read as a bucket / diaper): not sold, taken off and refunded once. The art stays.
    /// (2026-10-28: the cardigan, vest, silk scarf, gold chain and the Diamond J chain were released after their art was reworked; hoodie and raincoat stay out.)
    static let unlisted: Set<WearLook> = Set<WearLook>([.hoodie, .raincoat]).union(pack2Pilot).union(pack3)
    /// 2026-12-02 clothing pack 2 PILOT (wear-pack2-r1): the pilot pieces (Star bangle; batch 1 adds the Baker-boy cap, Gold aviators, Sport watch and Comfy clogs) drawn, fitted and capture-only until the owner approves the renders. Unlisted = not sold, not in rival wardrobes; they stay in `pieces`
    /// so the sweep, the Teddy / antenna / wing rules and `-WearForce` still see them. Move them out of this set (and set a batch) to ship them.
    /// 2026-12-02 (owner): the Star bangle and the Sport watch are worn on ONE arm, the Jelmiko's own LEFT arm (+x in body space, the viewer's right when he faces the camera = `armFrames` index 1); every other wrist piece (the Sky wristbands) stays a pair.
    static let oneArm: Set<WearLook> = [.starBangle, .watchSport, .heartBracelet, .braceletLink, .watchDress]
    static let oneArmSide = 1
    static let pack2Pilot: Set<WearLook> = [.starBangle, .capBaker, .aviatorsGold, .watchSport, .clogsComfy, .headphonesStudio,
                                                 .retroRound, .shieldShades, .catPastel, .pixelShades, .heartGloss, .heartBoppers, .heartBracelet,
                                                 .bucketNavy, .snapbackDc, .porkpieCamel, .beanieChunky, .boaterStraw, .bowlerHat, .laurelGold, .beanieEarflap, .mdCap, .vaCap, .bootsFuzzy, .bucketCamo, .skiGoggles, .nerdGlasses]
    /// 2026-12-06 clothing round 3 (packs3-shades-r1): pieces authored FOR a premium pack (Shades: browline, slim oval, sunset rimless). Same treatment as `pack2Pilot`: never sold in the coin Shop,
    /// granted only through the pack entitlement (`PackAccess`). Later packs of the round append their new pieces here.
    static let pack3: Set<WearLook> = [.browlineShades, .ovalSlim, .rimlessSunset, .beanieStarsBars, .beanieStripeNavy, .beanieStripeIce, .beanieStripeForest, .beanieStripeGold, .braceletLink, .tiaraStar, .shadesStarstud, .bowtieSatin, .bowtieDots, .fedoraGrey, .tophatSilk, .watchDress, .wristWarmers, .earmuffsFluffy, .beretHeart, .beanieHeart, .headbandKnit, .sneakerCity, .sneakerGold, .sneakerHeart]
    /// 2026-11-16 (the owner: "remove the puffer vest and cardigan"): the Puffer vest and Cable cardigan leave too, with a refund per copy (StoreBook+RetiredBodies.swift) before the silent unequip. Their art stays (the Pip variants and the fit tests read it).
    /// 2026-11-22 (the owner: "Remove the tutu it looks stupid"): the Ballet tutu leaves too, refunded per copy (StoreBook+RetiredTutu.swift, no flag). Mesh and Pip variant stay in the bundle, unused.
    /// SHIP 2026-11-06: removed from the game (not sold, not in the Bag / Wear picker, not carried by a saved outfit). The enum case, row and art stay so old saves decode; StoreBook.dropRetiredLooks unequips and unowns it silently on load.
    /// 2026-11-23 (the owner: "Remove all necklaces besides the diamond chain"): the Pearl necklace, Flower lei and Coach whistle leave too, refunded per copy like the tutu (StoreBook+RetiredTutu.swift: `refundedLooks`). Their strings could not be kept out of the walking arms. Meshes stay in the bundle, unused.
    static let retired: Set<WearLook> = [.chainGold, .vestPuffer, .cardiganCable, .tutuPink, .pearls, .lei, .whistleCoach]
    static let pieces: [WearLook] = WearGenerated.rows.filter { $0.slot != .feet && !retired.contains($0.look) }.map(\.look)
}

/// How a piece is carried and when it hides.
nonisolated struct WearHide: OptionSet, Sendable {
    let rawValue: Int
    /// Poofs off while he sleeps (the eye mask goes on), back when he wakes. Hats and face items.
    static let asleep = WearHide(rawValue: 1)
    /// UNUSED since the drink fix (2026-10-26): worn items stay on while he eats or drinks (food and bottle go to the mouth, below the eyes; the mouth keep-out is the clothes' side of that).
    static let eating = WearHide(rawValue: 2)
    /// Off in the wash scene (like the shoes). EVERYTHING.
    static let wash = WearHide(rawValue: 4)
}

nonisolated enum WearRules {
    /// How a neck piece is raised off the arms: `up` the rise at full weight, `from` the azimuth from the front (rad) where the rise starts (just past the
    /// mouth's keep-out), `full` where it is complete (the arm roots, round the back). nil = the piece stays where it was drawn (the medal's ribbon is already
    /// authored above the arm roots and pinned there by a test). `up` puts each piece's centre line at the sides near y 0.64-0.65, just over the arm roots
    /// (top ~0.605), by its own drawn height there (the art's centre is 0.46-0.51): a soft U, nothing near the eyes.
    struct NeckLift { var up: Float, from: Float, full: Float }
    static func neckLift(_ l: WearLook) -> NeckLift? {
        let up: Float
        switch l {
        case .pearls, .chainGold, .diamondJ: up = 0.20
        // (the three cosy scarves are authored all the way round already: low on the chest, over the arm roots at the sides, high at the back - no lift on top)
        case .whistleCoach, .bandanaCoral, .bandanaMint, .bandanaSun: up = 0.19
        case .lei: up = 0.23
        default: return nil
        }
        return NeckLift(up: up, from: 0.44, full: 1.48)
    }

    /// wear-audit-r1 (2026-11-22): a per-hat seat correction applied to the authored mesh before it is bound (not in WearGenerated.swift, which the converter rewrites): the whole hat
    /// is raised `dy` and tipped back `tip` rad (the front rim rises, the back dips) about the point `pivotY` below the anchor, so a rim the art drew above the brows clears them on the
    /// real head. The cowboy hat's brim came down over the brows (audit AUDIT.md); tests and captures can override the table (`hatFitOverride`).
    struct HatFit: Equatable { var dy: Float; var tip: Float; var pivotY: Float = -0.15; var stretch: Float = 1; var bandScale: Float = 1 }
    nonisolated(unsafe) static var hatFitOverride: [WearLook: HatFit] = [:]
    static func hatFit(_ l: WearLook) -> HatFit? {
        if let o = hatFitOverride[l] { return o }
        switch l {
        case .cowboyHat: return HatFit(dy: 0.05, tip: 0.12, pivotY: -0.2, stretch: 1.35)          // brim clears the brows, a taller crown (audit round 2: raised 5 cm, tipped back 7 degrees)
        case .chefHat: return HatFit(dy: -0.015, tip: 0, pivotY: -0.22, stretch: 1.15, bandScale: 0.96)          // seated lower, the band drawn a touch narrower so no ring of air shows from above, a little taller
        default: return nil
        }
    }
    /// The offset of authored vertex `v` (relative to the anchor) after the hat's seat correction.
    @inline(__always) static func seated(_ v: SIMD3<Float>, _ f: HatFit) -> SIMD3<Float> {
        var y = v.y - f.pivotY
        var x = v.x, z = v.z
        if y > 0 { y *= f.stretch } else if f.bandScale != 1 { x *= f.bandScale; z *= f.bandScale }          // (below the pivot: the band / brim ring)                                           // (stretch: the part above the pivot is made taller, a chef's pouf)
        let c = cosf(f.tip), s = sinf(f.tip)
        return SIMD3(x, y * c + z * s + f.pivotY + f.dy, -y * s + z * c)
    }

    static func hide(_ l: WearLook) -> WearHide {
        var h: WearHide = [.wash]
        switch l.slot {
        case .head, .face: h.insert(.asleep)
        default: break
        }
        return h
    }

    /// How one named part of a piece is carried. `w0` / `w1`: surface weight at the part's top / bottom (1 = bound to the skin, 0 = carried rigidly with
    /// the body); `h0` / `h1`: how much it swings (hanging pieces) at its top / bottom. A part that hangs ramps from bound at the top to loose at the bottom.
    struct PartRule { var w0: Float = 0, w1: Float = 0, h0: Float = 0, h1: Float = 0; var spin = false }

    /// RoomMaterial id of a part for the jewellery shader (RoomShaders.metal roomJewel): 6 gem, 7 polished metal, 8 pave; 0 = the plain wardrobe look.
    static func material(_ l: WearLook, part: String) -> Float {
        switch l {
        case .diamondJ: return part.hasPrefix("gem") ? 6 : part == "jbody" || part == "jbar" ? 8 : 7
        case .chainGold: return 7
        default: return 0
        }
    }

    /// Before captures / tests only: true draws the old bow tie with the thin band round the body.
    nonisolated(unsafe) static var bowKeepsBand = ProcessInfo.processInfo.environment["WEAR_BOWTIE_BAND"] == "on"
    static func isBowtie(_ l: WearLook) -> Bool { l == .bowtiePink || l == .bowtieSky || l == .bowtieSatin || l == .bowtieDots }
    /// Parts of the art that are not drawn at all: the bow tie's band.
    static func drops(_ l: WearLook, part: String) -> Bool { (isBowtie(l) && !bowKeepsBand && part == "band") || (l == .diamondJ && droppedGem(part)) }

    // MARK: the Diamond J is a FRONT-ONLY chain (necklace-r1, 2026-11-23)
    // The old chain ran in one loop round the body at the neck line, where a walking arm crosses it (up to 11 cm inside a limb; the string cannot be routed round the arms, AUDIT.md round 4).
    // Now only the stones in front of the body are drawn: the stones within `diamondArc` (degrees either side of the centre line, measured from the body axis) plus the J pendant on its bail.
    // No stone is drawn where an arm ever reaches (WearBandTests.testMeasureDiamondArc). The outermost stones are drawn smaller (`diamondTaper`) so the chain's two ends read as tucked into the neck crease.
    /// Half-width of the chain in degrees (each side of the centre line). 999 = the old closed loop (before pictures and measurements only).
    static let diamondArcDefault: Float = 31          // (measured: every stone out to 30.8 degrees clears every arm in every motion; the next, at 40.7, goes 5.9 cm into one)
    nonisolated(unsafe) static var diamondArcOverride: Float? = ProcessInfo.processInfo.environment["WEAR_J_ARC"].flatMap { $0 == "off" ? 999 : Float($0) }
    static var diamondArc: Float { diamondArcOverride ?? diamondArcDefault }
    /// How much smaller the last stone and the one before it are drawn (their own centres kept), so the ends fade into the crease.
    nonisolated(unsafe) static var diamondTaper: [Float] = [0.62, 0.82]
    /// The pendant and its bail are drawn this much larger about the middle of the J (wider and thicker, a little shorter: its tip stays where it was, clear of the feet), so the J reads from the room camera.
    nonisolated(unsafe) static var diamondPendantScale = SIMD3<Float>(1.12, 0.94, 1.12)          // (x, y, z: wider and thicker, a touch shorter so its tip stays clear of the feet)
    nonisolated(unsafe) static var diamondGemScale: Float = 1.0
    static let diamondBailTop = SIMD3<Float>(0, -0.21, 0.04)          // (the pivot of the pendant scale: the middle of the J, on its front face)
    /// Azimuth (degrees, from the front, + toward +x) of every stone of the Diamond J art, by its index in the part name "gemNN", about the body axis (z = 0).
    static let diamondGemAz: [Float] = {
        guard let a = WearMeshes.art(.diamondJ) else { return [] }
        let anchor = WearLook.diamondJ.row.anchorRest
        var out: [Float] = []
        for part in a.parts where part.name.hasPrefix("gem") {
            var c = SIMD3<Float>.zero
            for q in part.positions { c += q }
            c = c / Float(max(part.positions.count, 1)) + anchor
            out.append(atan2(c.x, c.z) * 180 / .pi)
        }
        return out
    }()
    static func gemIndex(_ part: String) -> Int? { part.hasPrefix("gem") ? Int(part.dropFirst(3)) : nil }
    static func droppedGem(_ part: String) -> Bool {
        guard let k = gemIndex(part), k < diamondGemAz.count else { return false }
        return abs(diamondGemAz[k]) > diamondArc
    }
    /// One vertex of the Diamond J's art as drawn: a stone scaled about its own centre (the end stones smaller), the pendant and bail scaled about the top of the bail.
    static func diamondShaped(_ v: SIMD3<Float>, part: String, centre: SIMD3<Float>) -> SIMD3<Float> {
        if part.hasPrefix("gem") {
            let k = gemTaper(part) * diamondGemScale
            return k == 1 ? v : centre + (v - centre) * k
        }
        return diamondPendantScale == SIMD3(repeating: 1) ? v : diamondBailTop + (v - diamondBailTop) * diamondPendantScale
    }
    /// 1 for a stone drawn full size, less for the last ones at each end of the chain.
    static func gemTaper(_ part: String) -> Float {
        guard let k = gemIndex(part), k < diamondGemAz.count, diamondArc < 900 else { return 1 }
        let mine = abs(diamondGemAz[k])
        let outer = diamondGemAz.map { abs($0) }.filter { $0 <= diamondArc }.sorted(by: >)
        guard let r = outer.firstIndex(where: { abs($0 - mine) < 0.01 }), r < diamondTaper.count else { return 1 }
        return diamondTaper[r]
    }

    static func rule(_ l: WearLook, part: String) -> PartRule {
        let surface = PartRule(w0: 1, w1: 1)
        let rigid = PartRule()
        switch l {
        case .scarfCosy, .scarfSky, .scarfPlum:
            if part.hasPrefix("tail") { return PartRule(w0: 1, w1: 0.3, h0: 0, h1: 1) }
            return part == "knot" ? rigid : surface
        case .medalGold: return part.hasPrefix("ribbon") ? surface : PartRule(w0: 0, w1: 0, h0: 1, h1: 1)
        case .whistleCoach: return part.hasPrefix("strap") ? surface : PartRule(w0: 0, w1: 0, h0: 1, h1: 1)
        case .pearls: return part == "drop" || part == "cap" ? PartRule(w0: 1, w1: 1, h0: 0.5, h1: 0.5) : surface
        case .tutuPink: return part == "waistband" || part.hasPrefix("bow") ? surface : PartRule(w0: 1, w1: 1, h0: 0, h1: 1)
        case .scarfSilk:
            if part.hasPrefix("tail") { return PartRule(w0: 1, w1: 0.3, h0: 0, h1: 1) }
            return part == "knot" ? rigid : surface
        case .diamondJ: return part == "jbody" || part == "jbar" || part == "bail" ? PartRule(w0: 1, w1: 1, h0: 0.5, h1: 0.5) : surface
        case .bowtiePink, .bowtieSky, .bowtieSatin, .bowtieDots:
            // 2026-11-06: a bow tie is ONLY the bow, sitting on the chest: every remaining part rides the skin (no band round the body). `bowKeepsBand` (before captures only) restores the old band + rigid bow.
            return bowKeepsBand ? (part == "band" ? surface : rigid) : surface
        case .chainGold: return part == "coin" || part == "coinring" || part == "star" || part == "bail" ? PartRule(w0: 1, w1: 1, h0: 0.5, h1: 0.5) : surface
        case .capeHero: return part == "panel" ? PartRule(w0: 1, w1: 0.35, h0: 0, h1: 1) : surface
        case .monocleGold: return part == "chain" || part.hasPrefix("link") ? PartRule(w0: 1, w1: 0.4, h0: 0, h1: 1) : rigid
        // (2026-11 pilot: the pack and its pockets lie 1 cm off the back and the straps loop the arm roots - everything rides the skin so the pack stays snug when the body squashes)
        case .backpackSky: return surface
        case .gogglesAviator: return part == "strap" ? surface : rigid
        // batch 3 (2026-10-24): the hoodie's and raincoat's hoods rest rigid behind the shoulders; the rest hugs the belly, cords and the slicker's hem hang a little
        case .hoodie: return part == "hood" || part == "hoodrim" ? rigid : part.hasPrefix("cord") || part.hasPrefix("aglet") ? PartRule(w0: 1, w1: 0.5, h0: 0, h1: 1) : surface
        case .raincoat: return part.hasPrefix("hood") ? rigid : part == "coat" ? PartRule(w0: 1, w1: 1, h0: 0, h1: 0.3) : surface
        // pack-fit-r2: the ear-flap beanie's strings lie on the body from the flap tip (rigid at the top, on the skin at the bottom) and its poms rest on the skin; the cap and the flaps ride the head
        case .beanieEarflap: return part.hasPrefix("tie") ? PartRule(w0: 0, w1: 1) : part.hasPrefix("tp") ? surface : rigid
        case .propellerBeanie: return part.hasPrefix("blade") || part == "hub" ? PartRule(spin: true) : rigid
        default: return isSurface(l) ? surface : rigid
        }
    }

    /// Which looks have any surface-bound part.
    static func isSurface(_ l: WearLook) -> Bool {
        switch l {
        case .bandanaCoral, .bandanaMint, .bandanaSun, .bibHoney, .bibMint, .scarfPlum, .bibPink, .bibSky, .sashPink, .sashSky, .heroPatch, .sweatband, .scarfCosy, .scarfSky, .medalGold,
             .whistleCoach, .pearls, .tutuPink, .capeHero, .backpackSky, .monocleGold, .gogglesAviator, .lei, .hoodie, .raincoat,
             .vestPuffer, .cardiganCable, .bagCrossbody, .scarfSilk, .chainGold, .diamondJ, .bowtiePink, .bowtieSky, .bowtieSatin, .bowtieDots: return true
        default: return false
        }
    }
    static func isArm(_ l: WearLook) -> Bool { l.slot == .hands }
}

/// The team colours of the Circuit jerseys and bibs (the spec's palette): the player's Jelly is sky or pink, the rivals lavender / coral / honey / mint.
nonisolated enum WearTeam: Int, CaseIterable, Sendable {
    case sky, pink, lavender, coral, honey, mint
    var srgb: SIMD3<Float> {
        switch self {
        case .sky: return SIMD3(0x6E, 0xB3, 0xD1) / 255; case .pink: return SIMD3(0xE9, 0x8A, 0xA4) / 255
        case .lavender: return SIMD3(0xB9, 0xA3, 0xE6) / 255; case .coral: return SIMD3(0xF5, 0x8B, 0x6E) / 255
        case .honey: return SIMD3(0xF9, 0xCC, 0x59) / 255; case .mint: return SIMD3(0x9F, 0xD9, 0xB0) / 255
        }
    }
    var linear: SIMD3<Float> { OKLab.srgbToLinear(srgb) }
    static let creamLinear = OKLab.srgbToLinear(SIMD3<Float>(0xF7, 0xF0, 0xE0) / 255)
    static let inkLinear = OKLab.srgbToLinear(SIMD3<Float>(0x4D, 0x33, 0x1F) / 255)
    /// The rival teams in lane order.
    static let rivals: [WearTeam] = [.lavender, .coral, .honey, .mint]
    /// The player's own colour: sky or pink by roster index.
    static func player(roster id: Int) -> WearTeam { id % 2 == 0 ? .sky : .pink }
    /// The race number on a bib: the player's is chosen by roster index; rivals take other numbers.
    static func playerNumber(roster id: Int) -> Int { [7, 12, 21][((id % 3) + 3) % 3] }
    static let rivalNumbers = [3, 9, 15, 4]
}
