//
//  TryOnSweep.swift
//  wardrobe-redesign-r1 capture aid (dev arguments only): `-TryOnSweep <path>` runs inside the REAL app (the real stage, the real renderer, the real caches) once the room is up and
//  writes a report to <path>. For every Jelmiko of the roster and every reachable look it draws the shop's fitting-room picture (WearFittingCache, what the item sheet shows) and the Dress up
//  action shot (HeadPortraitCache), switching Jelmiko and look quickly and wearing between draws, and checks four things:
//    stale   a cached picture differs from a fresh uncached draw of the same Jelmiko / look / outfit
//    same    two different looks of one slot (or the same Jelmiko dressed differently) give the same picture = a piece that does not show
//    nil     the stage had no picture when asked (retries up to 40 x 100 ms)
//    twin    a deterministic fresh draw differs from the second fresh draw
//  Each line is "KIND who=<slot> char=<id> look=<raw> detail"; the last line is "DONE issues=<n>".
//

import UIKit

@MainActor
enum TryOnSweep {
    private static func fnv(_ img: UIImage) -> UInt64 {
        guard let d = img.pngData() else { return 0 }
        var h: UInt64 = 0xcbf29ce484222325
        for b in d { h = (h ^ UInt64(b)) &* 0x100000001b3 }
        return h
    }

    /// Mean absolute difference of two pictures at 24 x 24 (0 identical ... 1 opposite): jitter in the framing is small, a different Jelmiko / piece / outfit is large.
    private static func diff(_ a: UIImage, _ b: UIImage) -> Double {
        func px(_ i: UIImage) -> [UInt8] {
            var d = [UInt8](repeating: 0, count: 24 * 24 * 4)
            d.withUnsafeMutableBytes { p in
                if let cg = i.cgImage, let ctx = CGContext(data: p.baseAddress, width: 24, height: 24, bitsPerComponent: 8, bytesPerRow: 96, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) {
                    ctx.interpolationQuality = .medium; ctx.draw(cg, in: CGRect(x: 0, y: 0, width: 24, height: 24))
                }
            }
            return d
        }
        let x = px(a), y = px(b)
        var t = 0.0
        for k in 0..<x.count { t += abs(Double(x[k]) - Double(y[k])) }
        return t / Double(x.count) / 255
    }
    static let tolerance = 0.012

    static func run(care: GameCare, path: String) async {
        var out: [String] = []
        var issues = 0
        var dumped = 0
        let dumpDir = path + ".d"
        try? FileManager.default.createDirectory(atPath: dumpDir, withIntermediateDirectories: true)
        func dump(_ name: String, _ imgs: [UIImage]) {
            guard dumped < 24 else { return }
            dumped += 1
            for (i, im) in imgs.enumerated() { try? im.pngData()?.write(to: URL(fileURLWithPath: "\(dumpDir)/\(name)_\(i).png")) }
        }
        var maxTwin = [Int: Double](), maxStale = [Int: Double]()
        func flag(_ kind: String, _ who: Int, _ look: String, _ detail: String = "") {
            issues += 1; out.append("\(kind) who=\(who) char=\(care.jelly(who)?.character ?? -1) look=\(look) \(detail)")
        }
        let book = care.store
        // wait for the stage's first drawable picture
        var ready = false
        for _ in 0..<600 where !ready {
            if let f = care.fittingProvider, f(.sneakerMint, 0) != nil { ready = true } else { try? await Task.sleep(nanoseconds: 100_000_000) }
        }
        guard ready, let fresh = care.fittingProvider, let headFresh = care.headProvider else {
            try? "NOSTAGE\nDONE issues=1\n".write(toFile: path, atomically: true, encoding: .utf8); return
        }
        for l in WearGenerated.rows.map(\.look) where l.isShoe || WearLook.pieces.contains(l) { book.grant(StoreCatalog.item(wearing: l)?.id ?? "") }
        let reachable = WearGenerated.rows.map(\.look).filter { $0.isShoe || WearLook.pieces.contains($0) }
        let roster = Array(care.jellies.indices)
        out.append("ROSTER " + roster.map { "\($0):\(care.jelly($0)?.character ?? -1)" }.joined(separator: ","))
        func clear(_ w: Int) { for s in WearSlot.allCases { book.takeOff(s, from: w) } }
        func cachedRender(_ look: WearLook, _ w: Int) async -> UIImage? {
            for _ in 0..<40 { if let i = WearFittingCache.shared.render(look, who: w, care: care) { return i }; try? await Task.sleep(nanoseconds: 100_000_000) }
            return nil
        }
        // phase 1: every Jelmiko x every look, bare outfit: the cached picture equals a fresh one, a fresh one repeats, and no two looks of a slot share a picture
        for w in roster {
            clear(w)
            var bySlot: [WearSlot: [UInt64: WearLook]] = [:]
            for l in reachable {
                guard let c = await cachedRender(l, w) else { flag("NIL", w, l.rawValue, "fitting"); continue }
                guard let f1 = fresh(l, w), let f2 = fresh(l, w) else { flag("NIL", w, l.rawValue, "fresh"); continue }
                let h1 = fnv(f1)
                let dS = diff(c, f1), dT = diff(f1, f2)
                maxStale[w] = max(maxStale[w] ?? 0, dS); maxTwin[w] = max(maxTwin[w] ?? 0, dT)
                if dS > tolerance { flag("STALE", w, l.rawValue, "cached vs fresh diff=\(String(format: "%.4f", dS))"); dump("stale_w\(w)_\(l.rawValue)", [c, f1, f2]) }
                if dT > tolerance { flag("TWIN", w, l.rawValue, "fresh vs fresh diff=\(String(format: "%.4f", dT))"); dump("twin_w\(w)_\(l.rawValue)", [f1, f2]) }
                if let other = bySlot[l.slot]?[h1] { flag("SAME", w, l.rawValue, "as \(other.rawValue)") }
                bySlot[l.slot, default: [:]][h1] = l
                out.append("H who=\(w) char=\(care.jelly(w)?.character ?? -1) look=\(l.rawValue) \(String(h1, radix: 16))")
            }
        }
        // phase 2: quick switching. Jelmiko and piece change on every step, the outfit changes every other step; after each draw the cache must still equal a fresh draw
        var seed: UInt64 = 0x2545F4914F6CDD1D
        func rnd(_ n: Int) -> Int { seed ^= seed << 13; seed ^= seed >> 7; seed ^= seed << 17; return Int(seed % UInt64(n)) }
        for step in 0..<120 {
            let w = roster[rnd(roster.count)], l = reachable[rnd(reachable.count)]
            if step % 2 == 0 { let o = reachable[rnd(reachable.count)]; book.grant(StoreCatalog.item(wearing: o)?.id ?? ""); _ = book.wear(o, on: w) }
            guard let c = await cachedRender(l, w), let f = fresh(l, w) else { flag("NIL", w, l.rawValue, "quick step \(step)"); continue }
            let dq = diff(c, f)
            if dq > tolerance { flag("STALE", w, l.rawValue, "quick step \(step) diff=\(String(format: "%.4f", dq))"); dump("quick_w\(w)_\(l.rawValue)_\(step)", [c, f]) }
            // the Dress up action shot of the same Jelmiko in the same outfit
            let key = HeadPortraitKey(jelly: w, colour: nil, wear: nil, pose: 0)
            var hc: UIImage?
            for _ in 0..<40 where hc == nil { hc = HeadPortraitCache.shared.render(key, care: care); if hc == nil { try? await Task.sleep(nanoseconds: 100_000_000) } }
            guard let hc, let hf = headFresh(key) else { flag("NIL", w, l.rawValue, "action step \(step)"); continue }
            let da = diff(hc, hf)
            if da > tolerance { flag("STALE", w, l.rawValue, "action step \(step) diff=\(String(format: "%.4f", da))"); dump("action_w\(w)_\(l.rawValue)_\(step)", [hc, hf]) }
        }
        // phase 3: an outfit change must change the action shot (a worn piece shows, a removed one is gone)
        for w in roster {
            clear(w)
            let key = HeadPortraitKey(jelly: w, colour: nil, wear: nil, pose: 0)
            guard var prev = HeadPortraitCache.shared.render(key, care: care) else { flag("NIL", w, "-", "action bare"); continue }
            for l in reachable {
                _ = book.wear(l, on: w)
                var img: UIImage?
                for _ in 0..<40 where img == nil { img = HeadPortraitCache.shared.render(key, care: care); if img == nil { try? await Task.sleep(nanoseconds: 100_000_000) } }
                guard let img else { flag("NIL", w, l.rawValue, "action wear"); continue }
                if diff(img, prev) < 0.0004 { flag("SAME", w, l.rawValue, "action shot did not change after wear") }
                prev = img
                book.takeOff(l.slot, from: w)
                guard let back = HeadPortraitCache.shared.render(key, care: care) else { continue }
                prev = back
            }
        }
        for w in roster { out.append("D who=\(w) maxStaleDiff=\(String(format: "%.4f", maxStale[w] ?? 0)) maxTwinDiff=\(String(format: "%.4f", maxTwin[w] ?? 0))") }
        out.append("DONE issues=\(issues)")
        try? out.joined(separator: "\n").appending("\n").write(toFile: path, atomically: true, encoding: .utf8)
    }
}
