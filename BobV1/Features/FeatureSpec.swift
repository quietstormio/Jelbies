//
//  FeatureSpec.swift
//  The character features' data (feature_compat.json, written by tools/convert_char_art.py from the art lab): the animation data of Pip's spines,
//  Moss's daisy and Lavender's wings, the flap-hop keyframes, and the per-wearable compatibility rules with the measured wing clearance tables.
//  `FeatureCompat.solve` turns what a Jelly WEARS right now into what his feature does: which spines hide, where the daisy sits (on the hat, with a
//  variant hat under it), how far the wings shift and how far they may flap, or whether they fold flat.
//

import Foundation
import simd

nonisolated struct FeatureSpec: Codable, Sendable {
    struct Spine: Codable, Sendable {
        var part: String, zone: String
        var base: [Float], normal: [Float], axis: [Float], pivot: [Float]
        var height: Float, maxDeg: Float, hz: Float, damping: Float, lag: Float
    }
    struct Daisy: Codable, Sendable {
        var id: String
        var anchor: [Float], stemPivot: [Float], flowerCentre: [Float], flowerNormal: [Float]
        var petals: [String]
        var closeDeg: Float, idleDeg: [Float], idleHz: Float, headLag: Float, droopDeg: Float, closeTime: Float
    }
    struct WingSide: Codable, Sendable { var hinge: [Float], flapAxis: [Float], spreadAxis: [Float], parts: [String] }
    struct Wings: Codable, Sendable { var anchor: [Float]; var sides: [String: WingSide] }
    struct HopKey: Codable, Sendable { var t: Float, lift: Float, drift: Float, sy: Float, pitchDeg: Float, flap: Float, spread: Float, dangle: Float }
    struct Osc: Codable, Sendable { var mean: Float, amp: Float, hz: Float }
    struct Hop: Codable, Sendable {
        var total: Float, maxLift: Float, drift: Float
        var keyframes: [HopKey]
        var oscFrom: Float, oscTo: Float
        var lift: Osc, hover: Osc, decay: Osc
    }
    struct MossRule: Codable, Sendable { var rule: String; var anchor: [Float]?; var tilt: Float?; var sink: Float?; var variant: String? }
    struct LavRule: Codable, Sendable { var rule: String; var dy: Float?; var flapMin: Float?; var flapMax: Float?; var spreadMax: Float? }
    struct Pair: Codable, Sendable { var slot: String; var pipHide: [String]; var moss: MossRule; var lav: LavRule }
    struct MeshInfo: Codable, Sendable { var vertices: Int, triangles: Int; var parts: [String] }

    var version: Int
    var top: Float
    var dys: [Float]
    var meshes: [String: MeshInfo]
    var spines: [Spine]
    var daisy: Daisy, daisyOnHat: Daisy
    var wings: Wings
    var hop: Hop
    var pairs: [String: Pair]
    /// Per wearable art id, per vertical wing shift ("-0.12" ...): [min flap, max flap] in degrees, or null where the wings clip at rest.
    var wingLimits: [String: [String: [Float]?]]

    nonisolated(unsafe) private static var _shared: FeatureSpec?
    private static let lock = NSLock()
    private final class Token {}
    static var shared: FeatureSpec {
        lock.lock(); defer { lock.unlock() }
        if let s = _shared { return s }
        let url = Bundle.main.url(forResource: "feature_compat", withExtension: "json") ?? Bundle(for: Token.self).url(forResource: "feature_compat", withExtension: "json")
        var s = (url.flatMap { try? Data(contentsOf: $0) }).flatMap { try? JSONDecoder().decode(FeatureSpec.self, from: $0) } ?? FeatureSpec.empty
        s.applyAliases()
        _shared = s
        return s
    }
    static let empty = FeatureSpec(version: 0, top: 1.3458, dys: [], meshes: [:], spines: [],
                                   daisy: Daisy(id: "", anchor: [0, 0, 0], stemPivot: [0, 0, 0], flowerCentre: [0, 0, 0], flowerNormal: [0, 1, 0], petals: [], closeDeg: 0, idleDeg: [0, 0], idleHz: 0, headLag: 0, droopDeg: 0, closeTime: 1),
                                   daisyOnHat: Daisy(id: "", anchor: [0, 0, 0], stemPivot: [0, 0, 0], flowerCentre: [0, 0, 0], flowerNormal: [0, 1, 0], petals: [], closeDeg: 0, idleDeg: [0, 0], idleHz: 0, headLag: 0, droopDeg: 0, closeTime: 1),
                                   wings: Wings(anchor: [0, 0, 0], sides: [:]),
                                   hop: Hop(total: 0, maxLift: 0, drift: 0, keyframes: [], oscFrom: 0, oscTo: 0, lift: Osc(mean: 0, amp: 0, hz: 0), hover: Osc(mean: 0, amp: 0, hz: 0), decay: Osc(mean: 0, amp: 0, hz: 0)),
                                   pairs: [:], wingLimits: [:])
}

extension FeatureSpec {
    /// Pieces added after the art lab's compatibility pass (the 2026-10-27 wardrobe sweep) borrow the rules + measured wing tables of the shipped piece
    /// they are closest to in shape: a helmet or beanie that encloses the head behaves like the pirate hat (the sprout sits on the crown, the spines
    /// grow through it, the wings tuck down); open and perching pieces like the sweatband; glasses, vests and bags need no change.
    static let aliases: [String: String] = [
        "headphones_studio": "headphones", "earmuffs_fluffy": "headphones", "beret_heart": "pirate_hat", "beanie_stars_bars": "pirate_hat", "beanie_stripe_navy": "pirate_hat", "beanie_stripe_ice": "pirate_hat", "beanie_stripe_forest": "pirate_hat", "beanie_stripe_gold": "pirate_hat", "beanie_heart": "pirate_hat", "headband_knit": "sweatband", "fedora_grey": "pirate_hat", "tophat_silk": "pirate_hat", "tiara_star": "sweatband", "shades_starstud": "sunglasses_star", "retro_round": "sunglasses_star", "shield_shades": "sunglasses_star", "cat_pastel": "sunglasses_star", "pixel_shades": "sunglasses_star", "heart_gloss": "sunglasses_star",
        "bucket_navy": "pirate_hat", "bucket_camo": "pirate_hat", "ski_goggles": "sweatband", "nerd_glasses": "sunglasses_star", "browline_shades": "sunglasses_star", "oval_slim": "sunglasses_star", "rimless_sunset": "sunglasses_star", "md_cap": "pirate_hat", "va_cap": "pirate_hat", "snapback_dc": "pirate_hat", "porkpie_camel": "pirate_hat", "beanie_chunky": "pirate_hat", "boater_straw": "pirate_hat", "bowler_hat": "pirate_hat", "beanie_earflap": "pirate_hat", "laurel_gold": "sweatband",
        "heart_boppers": "cat_ears", "viking_hat": "pirate_hat", "beanie_cable": "pirate_hat", "visor_tennis": "sweatband",
        "wayfarer_black": "sunglasses_star", "wayfarer_tortoise": "sunglasses_star", "cat_eye_shades": "sunglasses_star",
        "vest_puffer": "bib_sky", "cardigan_cable": "bib_sky", "bag_crossbody": "bib_sky",
        "scarf_silk": "scarf_cosy", "chain_gold": "pearls", "diamond_j": "pearls",
        // the 2026-11-04 colourways (batch 4): vertex positions byte-identical to the sibling, so identical rules and wing tables
        "bucket_hat_honey": "bucket_hat", "beanie_mint": "beanie_honey", "bandana_sun": "bandana_coral",
        "bib_honey": "bib_sky", "bib_mint": "bib_sky", "scarf_plum": "scarf_cosy",
    ]
    /// Shipped pieces whose wing table was missing (the wings clipped them at a full flap): they take the pirate hat's measured table.
    static let wingBorrow: [String: String] = ["beret": "pirate_hat"]
    mutating func applyAliases() {
        for (new, base) in Self.wingBorrow {
            if let p = pairs[base], var q = pairs[new] { q.lav = p.lav; pairs[new] = q }
            if let w = wingLimits[base] { wingLimits[new] = w }
        }
        for (new, base) in Self.aliases {
            if pairs[new] == nil, let p = pairs[base] { pairs[new] = p }
            if wingLimits[new] == nil, let w = wingLimits[base] { wingLimits[new] = w }
        }
        // the mint beanie borrowed the honey one's rule, but Moss's no-pom hat must be drawn in mint (Features/Resources/wear_beanie_mint_nopom.bin)
        if var p = pairs["beanie_mint"], p.moss.variant == "beanie_honey_nopom" { p.moss.variant = "beanie_mint_nopom"; pairs["beanie_mint"] = p }
        // the Viking helmet's dome is taller than the pirate hat's crown: the sprout sits on top of it
        if var p = pairs["viking_hat"], p.moss.rule == "adjust" { p.moss.anchor = [0.0, 1.494, 0.0]; pairs["viking_hat"] = p }
    }
}

nonisolated extension Array where Element == Float {
    var v3: SIMD3<Float> { count >= 3 ? SIMD3(self[0], self[1], self[2]) : .zero }
}

/// What a Jelly's feature does under what he wears now (FeatureCompat.solve).
nonisolated struct FeatureFit: Equatable, Sendable {
    /// Pip: the art id of the head item the spines grow through (when it encloses the head; see FeatureSet.emit).
    var spineHat: String?
    /// Pip (restyled tail variants): the lowest y of that crown-enclosing hat. The back spikes re-flow to start below it instead of hiding (PipSpikes.build); nil = bare layout.
    var spineBrimY: Float?
    /// Pip (restyled variants): the row layout for what he wears (hat brim + the neck pieces the row threads around); `.bare` = none.
    var spineLayout = RidgeLayout.bare
    /// (Spines are never hidden any more; kept empty so the tests and old callers read the same shape.)
    var hiddenParts: Set<String> = []
    /// Moss: the sprout is hidden (propeller beanie).
    var hidden = false
    /// Moss: the on-hat sprout instead of the plain one, placed by `anchor` / `tilt` / `sink` (work/daisy.py: rotate about the crown by tilt, move the
    /// crown to `anchor`, sink along the tilted stem axis).
    var onHat = false
    var anchor = SIMD3<Float>(0, 1.3458, 0), tilt: Float = 0, sink: Float = 0
    /// The hat drawn instead of the worn one while the sprout sits on it (nopom / nobutton / short variants): worn art id -> variant art id.
    var hatVariant: [String: String] = [:]
    /// Lavender: the vertical wing shift and the flap / spread clamps; `folded` = no placement fits, the wings lie flat and the flap-hop is a plain hop.
    var wingDY: Float = 0, flapMin: Float = -40, flapMax: Float = 75, spreadMax: Float = 40
    var folded = false
    /// Teddy: how far the ears slide down the side of the head under a hat, whether they / the pom tuck away (TeddyFit).
    var earSlide: Float = 0
    var earsHidden = false, pomHidden = false
    /// The green Jelmiko: how far (rest units, along the antennas' own direction) the antennas' roots are raised onto the surface of a tall hat so the whole antenna stands on it (AntennaFit); 0 = they poke up through the hat from the head.
    var antennaLift: Float = 0
}

nonisolated enum FeatureCompat {
    /// Pieces that have a Pip variant mesh (Features/Resources/wear_<id>_pip.bin): his dino tail leaves the lower back at about y 0.47.
    static let pipVariants: Set<String> = ["backpack_sky", "cape_hero", "vest_puffer", "cardigan_cable", "tutu_pink"]
    static let fullFlap: ClosedRange<Float> = -40...75
    /// Where Moss's daisy sits on the hats whose art-lab rule was "hide" (placement as the other rules: crown moved to `anchor`, tilted, sunk).
    static let hatDaisy: [String: FeatureSpec.MossRule] = [
        "cowboy_hat": .init(rule: "adjust", anchor: [0.0, 1.3758, 0.0], tilt: 0, sink: 0, variant: nil),
        "beret": .init(rule: "adjust", anchor: [0.0, 1.30, 0.42], tilt: 55, sink: 0.05, variant: nil),
        "propeller_beanie": .init(rule: "adjust", anchor: [0.0, 1.30, 0.42], tilt: 55, sink: 0.05, variant: nil),
    ]

    /// The fit of `feature` under the worn art ids (what the wardrobe SHOWS now, not the whole outfit: a hat that poofed off for the night frees the spines).
    static func solve(_ feature: JellyFeature, worn: [String], spec: FeatureSpec = .shared) -> FeatureFit {
        var fit = FeatureFit()
        switch feature {
        case .none: return fit
        case .ears:
            let t = TeddyFit.solve(worn: worn)
            fit.earSlide = t.slide; fit.earsHidden = t.earsHidden; fit.pomHidden = t.pomHidden
        case .spines:
            // Pip's spines NEVER vanish under what he wears. Under a hat that encloses his head they grow through the TOP of its crown (a mohawk through
            // the hat: FeatureSet.emit seats each base on the fitted crown); with the perch items (bows, headphones, antennae ...) they stay as they are.
            for w in worn { if spec.pairs[w]?.slot == "head" { fit.spineHat = w } }
            // his dino tail leaves the lower back right where a backpack sits: the pack he wears is the smaller one high between the shoulder blades
            // COVERED SPIKES HIDE (like under a hat): a back spike whose base falls in the vertical band a worn neck or body piece occupies at the back centre
            // line shrinks away while that piece is worn (FeatureSet eases partScale over 0.15 s). The band comes from the piece's own art, so it is data-driven.
            // (the same for the pieces that cover the lower back: the cape, the tutu, the puffer vest and the cardigan have a slot over the tail root on Pip)
            for w in worn where Self.pipVariants.contains(w) { fit.hatVariant[w] = w + "_pip" }
            let reflow = PipTailVariant.active.reflowsUnderHat
            if reflow {
                var avoid: [String] = []
                if let art = fit.spineHat, let look = WearLook.pieces.first(where: { $0.art == art }),
                   let piece = WearMeshes.prepare(look, body: WearBody.shared), piece.crownEnclosing {
                    fit.spineBrimY = piece.rest.map { $0.y }.min()
                    avoid.append(art)
                }
                for w in worn { if let look = WearLook.pieces.first(where: { $0.art == w }), look.slot == .neck { avoid.append(w) } }          // the row threads around neck pieces too
                fit.spineLayout = RidgeLayout(brim: fit.spineBrimY, avoid: avoid)
            }
            fit.hiddenParts = coveredSpikes(worn: worn, variants: fit.hatVariant, spec: spec, layout: fit.spineLayout, skipNeck: reflow)
        case .daisy:
            if worn.contains("heart_boppers") { fit.hatVariant["heart_boppers"] = "heart_boppers_wide" }          // pack-fit-r2: the hearts stand outside the antennas (a wider-spread variant, this species only)
            fit.antennaLift = AntennaFit.lift(worn: worn)          // (the antennas are body vertices, never tucked: they poke through every hat; a tall hat only raises their roots)
        case .wings:
            let relevant = worn.filter { spec.wingLimits[$0] != nil || (spec.pairs[$0]?.lav.rule ?? "ok") != "ok" }
            if relevant.isEmpty { break }
            if relevant.count == 1, let p = spec.pairs[relevant[0]] {
                // the art lab's own choice for a single item (compat_sheet.png was checked with these)
                if p.lav.rule == "hide" { fit.folded = true; fit.flapMin = 0; fit.flapMax = 0; fit.spreadMax = 0; break }
                fit.wingDY = p.lav.dy ?? 0; fit.flapMin = p.lav.flapMin ?? -40; fit.flapMax = p.lav.flapMax ?? 75; fit.spreadMax = p.lav.spreadMax ?? 40
                break
            }
            if let s = solveWings(relevant, spec: spec) {
                fit.wingDY = s.dy; fit.flapMin = s.lo; fit.flapMax = s.hi; fit.spreadMax = min(40, 0.4 * max(s.hi, 0))
            } else {
                fit.folded = true; fit.wingDY = 0; fit.flapMin = 0; fit.flapMax = 0; fit.spreadMax = 0
            }
        }
        return fit
    }

    /// The names of Pip's back spikes covered by what he wears (neck and body pieces; hats have their own crown rule): a spike is covered when the piece's
    /// vertices at the back centre line (|x| < 0.14, behind the body) span a y band that overlaps the spike's extent (base down the lean, plus a margin).
    static func coveredSpikes(worn: [String], variants: [String: String], spec: FeatureSpec, layout: RidgeLayout = .bare, skipNeck: Bool = false) -> Set<String> {
        let body = WearBody.shared
        var pts: [SIMD3<Float>] = []
        for w in worn {
            guard let look = WearLook.pieces.first(where: { $0.art == w }), look.slot != .head, look.slot != .face, look.slot != .hands, !(skipNeck && look.slot == .neck),
                  let piece = WearMeshes.prepare(look, body: body, art: variants[w]) else { continue }
            for r in piece.rest where r.z < -0.3 { pts.append(r) }
        }
        guard !pts.isEmpty, let prep = FeatureMeshes.prepare(.spines, body: body, spec: spec, ridge: layout) else { return [] }
        var out = Set<String>()
        for part in prep.parts where part.name.hasPrefix("spike") || part.name.hasPrefix("tail") {
            // the spike's footprint: its base and a point a spike-height down the lean (the spike leans toward the tail); covered when a vertex of the piece is
            // within a cord's reach of either
            let b = part.pivot
            for q in pts where simd_distance(q, b) < 0.10 || simd_distance(q, b + SIMD3(0, -0.06, -0.04)) < 0.09 { out.insert(part.name); break }
        }
        return out
    }

    /// The best wing shift and flap range over several worn items (work/wingsolve.py `solve`): the intersection of each item's measured range at that
    /// shift; an item not measured at a shift beyond [-0.08, 0.04] rules that shift out; nil = nothing fits (fold).
    static func solveWings(_ worn: [String], spec: FeatureSpec) -> (dy: Float, lo: Float, hi: Float)? {
        var best: (score: (Float, Float, Float, Float), dy: Float, lo: Float, hi: Float)?
        for dy in spec.dys {
            var lo = fullFlap.lowerBound, hi = fullFlap.upperBound, ok = true
            for w in worn {
                guard let table = spec.wingLimits[w] else { continue }
                guard let entry = table[key(dy)] else {
                    if dy < -0.08 - 1e-4 || dy > 0.04 + 1e-4 { ok = false }
                    continue
                }
                guard let r = entry, r.count == 2 else { ok = false; break }
                lo = max(lo, r[0]); hi = min(hi, r[1])
            }
            if !ok || hi < lo { continue }
            let score = (min(hi, 30), lo <= -20 ? Float(1) : 0, -abs(dy), hi)
            if best == nil || score > best!.score { best = (score, dy, lo, hi) }
        }
        return best.map { ($0.dy, $0.lo, $0.hi) }
    }
    static func key(_ dy: Float) -> String {
        let r = (dy * 100).rounded() / 100
        if r == 0 { return "0.0" }
        var s = String(format: "%.2f", r)
        while s.hasSuffix("0") { s.removeLast() }
        if s.hasSuffix(".") { s += "0" }
        return s
    }
}
