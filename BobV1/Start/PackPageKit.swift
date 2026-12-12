//
//  PackPageKit.swift
//  The pieces behind the premium pack page (PremiumStoreView.swift) that are not views: the count line, the tile order, the bottom bar's state, the item pictures,
//  the pack page's own camera (the Spring's orbit, a different start view) and the soft loader that stands on the pedestal while the 3D Jelmiko builds.
//

import SwiftUI
import UIKit

/// The words on the pack page that depend on the pack.
enum PackText {
    /// "5 clothes · 2 tricks"; singular forms "1 piece of clothing" / "1 trick"; a part that is zero is left out.
    static func count(clothes: Int, tricks: Int) -> String {
        var parts: [String] = []
        if clothes > 0 { parts.append(clothes == 1 ? "1 piece of clothing" : "\(clothes) clothes") }
        if tricks > 0 { parts.append(tricks == 1 ? "1 trick" : "\(tricks) tricks") }
        return parts.joined(separator: " \u{00B7} ")
    }
    static func count(_ p: Pack) -> String { count(clothes: p.clothing.count, tricks: p.tricks.count) }
}

extension Pack {
    /// A pack with no tricks has no Clothes / Tricks switch: the tile row moves up and shows the clothes.
    var hasTricks: Bool { !tricks.isEmpty }
}

/// The order of the clothes tiles: the pieces tried on by default first (one per slot, in pack order), then the rest in pack order.
enum PackTiles {
    static func clothingOrder(_ p: Pack) -> [WearLook] {
        let first = p.defaultTryOn
        return p.clothing.filter { first.contains($0) } + p.clothing.filter { !first.contains($0) }
    }

    /// Trying on: one piece per slot; tapping the one that is on takes it off.
    static func toggledTryOn(_ shown: Set<WearLook>, _ look: WearLook) -> Set<WearLook> {
        if shown.contains(look) { return shown.subtracting([look]) }
        return shown.filter { $0.slot != look.slot }.union([look])
    }
}

/// What the stage Jelmiko wears. A pack that is NOT owned starts bare (none of his own clothes in any slot, shoes included) and shows only the pieces tried on; an owned pack shows
/// his real, complete outfit (the live book's), because that is what he will look like in the room; the store front's cover shows the pack's default look on a bare Jelmiko.
/// Nothing here ever reaches the save: the stage's book is the preview model's own, which never persists.
enum PackOutfit {
    static func base(owned: Bool, live: [String: String]) -> [String: String] { owned ? live : [:] }
    static func looks(pack: Pack?, owned: Bool, shown: Set<WearLook>) -> [WearLook] {
        guard let pack else { return Array(Packs.featured.defaultTryOn) }
        return owned ? [] : pack.clothing.filter { shown.contains($0) }
    }
}

/// What the pinned bottom bar shows.
enum PackBarState: Equatable {
    case buy(price: String), loading, unavailable, pending, owned

    static func of(owned: Bool, pending: Bool, price: String?, loaded: Bool) -> PackBarState {
        if owned { return .owned }
        if pending { return .pending }
        if let price { return .buy(price: price) }
        return loaded ? .unavailable : .loading
    }
    @MainActor static func of(_ p: Pack, store: SpringStore) -> PackBarState {
        #if targetEnvironment(simulator)
        if let c = UserDefaults.standard.string(forKey: "PackCaptureBar") {          // capture aid (simulator only): -PackCaptureBar buy|loading|unavailable|pending|owned
            switch c { case "buy": return .buy(price: UserDefaults.standard.string(forKey: "PackCapturePrice") ?? ""); case "loading": return .loading; case "pending": return .pending; case "owned": return .owned; default: return .unavailable }
        }
        #endif
        return of(owned: store.owns(pack: p), pending: store.isPending(pack: p), price: store.price(for: p), loaded: store.productsSettled)
    }
    @MainActor static func isOwned(_ p: Pack, store: SpringStore) -> Bool { of(p, store: store) == .owned }
}

/// The pictures of the pieces: the very render the coin Shop's Wear cards use (`StoreThumb`), made for a store item that stands for the piece (a pack piece is not sold for coins,
/// so it has no catalogue entry). One render per piece, cached.
@MainActor enum PackArt {
    static func item(_ look: WearLook) -> StoreItem {
        StoreItem(id: look.row.storeID, name: look.title, kind: .wear, price: 0, perk: nil, description: "", symbol: look.slot.symbol, wear: look)
    }
    private static var cropped: [WearLook: UIImage] = [:]
    /// Packs round 3: the Shop's thumbnail render lifts dark colours (a black hat shows mid grey), so these two black pieces get their darkest colours deepened in the TILE only (the piece on the Jelmiko is unchanged;
    /// every shipped piece's tile is untouched). Colours above luminance 0.2 (the gold stripes, the band) are left exactly as they are, the rest slide continuously down.
    static let darkTileLooks: Set<WearLook> = [.tophatSilk, .beanieStripeGold, .bowtieSatin]
    /// Yellow vertices (red well above blue, not the blue foot stub, not white sole / laces) go back to the shoe's base gold (0.95, 0.62, 0.05) at their own brightness.
    static func goldTile(_ c: SIMD4<Float>) -> SIMD4<Float> {
        guard c.x > 0.05, c.x - c.z > 0.2 * c.x, c.y > 0.35 * c.x, c.z < 0.8 * c.x else { return c }
        let k = min(max(c.x / 0.95, 0.7), 1.05)
        return SIMD4(0.95 * k, 0.62 * k, 0.05 * k, c.w)
    }
    static func deepened(_ c: SIMD4<Float>) -> SIMD4<Float> {
        let l = 0.2126 * c.x + 0.7152 * c.y + 0.0722 * c.z
        let k = min(1, l / 0.2)
        return SIMD4(c.x * k, c.y * k, c.z * k, c.w)
    }
    /// The piece on its own (its rest mesh, drawn by the Shop's thumbnail renderer; a shoe is a pair on stubs, and anything without a rest mesh falls back to the Shop's own picture),
    /// cut to the piece's own bounds: the disc then fits the piece, so a small pair of glasses and a tall hat both fill it the same way (`PackDiscArt`).
    static func image(_ look: WearLook) -> UIImage? {
        if let c = cropped[look] { return c }
        let it = item(look)
        var raw: UIImage?
        if !look.isShoe, var m = WearMeshes.restMesh(look), !m.vertices.isEmpty {
            if darkTileLooks.contains(look) { m.vertices = m.vertices.map { var v = $0; v.color = deepened(v.color); return v } }
            let a = StoreThumb.angles(for: it)
            raw = StoreThumb.image("pack-hi-\(look.rawValue)", mesh: m, size: 360, yaw: a.yaw, pitch: a.pitch, tight: true)
        }
        if look == .sneakerGold {          // round 3: the gold shoe's champagne highlights read pale cream on the tile; saturate the yellow vertices back to gold (tile only: the worn shoe and its art are untouched)
            var m = StoreThumb.shoeMesh(look)
            m.vertices = m.vertices.map { var v = $0; v.color = goldTile(v.color); return v }
            let a = StoreThumb.angles(for: it)
            raw = StoreThumb.image("pack-tile-\(look.rawValue)", mesh: m, yaw: a.yaw, pitch: a.pitch)
        }
        guard let img = raw ?? StoreThumb.image(for: it) else { return nil }
        let out = PackArtFill.cut(img) ?? img
        cropped[look] = out
        return out
    }
}

/// How wide a tile must be so its label wraps only between words, at the one label size every tile uses: the widest single word of the pack's titles, measured at the real (scaled) font.
enum PackTileMetrics {
    static func labelSize(scale sc: CGFloat) -> CGFloat { JFont.scaledSize(13 * sc) }
    static func width(for p: Pack, scale sc: CGFloat) -> CGFloat {
        let base = 104 * sc
        let size = labelSize(scale: sc)
        var f = UIFont.systemFont(ofSize: size, weight: .heavy)
        if let d = f.fontDescriptor.withDesign(.rounded) { f = UIFont(descriptor: d, size: size) }
        let titles = p.clothing.map(\.title) + p.tricks.map(\.title)
        let widest = titles.flatMap { $0.split(separator: " ").map(String.init) }.map { ($0 as NSString).size(withAttributes: [.font: f]).width }.max() ?? 0
        return max(base, ceil(widest) + 16 * sc + 6)          // (8 pt of padding each side, and a little room)
    }
}

/// A piece's picture in its round cream disc (the tile's and the store card's): one place, so the picture's size in the disc is one number.
struct PackDiscArt: View {
    let picture: UIImage?
    var symbol: String?
    var size: CGFloat
    /// The longest side of a picture (cut to its own bounds) as a fraction of the disc's diameter, and the most its diagonal may take (a squarish piece must stay inside the round edge).
    static let longest: CGFloat = 0.76, diagonal: CGFloat = 0.92
    /// How big a picture of this shape is drawn, as fractions of the disc's diameter.
    static func drawn(_ aspect: CGSize) -> CGSize {
        let long = max(aspect.width, aspect.height), short = min(aspect.width, aspect.height)
        guard long > 0 else { return .zero }
        let k = min(longest, diagonal / hypot(1, short / long)) / long
        return CGSize(width: aspect.width * k, height: aspect.height * k)
    }
    var body: some View {
        ZStack {
            Circle().fill(RadialGradient(colors: [Lux.cream, Color(hex: 0xEEDDBC)], center: UnitPoint(x: 0.5, y: 0.38), startRadius: 0, endRadius: size * 0.6))
            if let picture {
                let d = Self.drawn(picture.size)
                Image(uiImage: picture).resizable().frame(width: d.width * size, height: d.height * size)
            }
            else if let symbol { Image(systemName: symbol).font(.system(size: size * 0.42, weight: .bold)).foregroundStyle(Lux.ink) }
        }
        .frame(width: size, height: size)
    }
}

/// Measures a picture's own bounds (its non-clear pixels) and how much of a disc it fills.
enum PackArtFill {
    /// The box of the pixels that are not clear, as fractions of the picture (top left origin), or nil when the picture is empty.
    static func bounds(of img: UIImage) -> CGRect? {
        guard let cg = img.cgImage else { return nil }
        let w = cg.width, h = cg.height
        var px = [UInt8](repeating: 0, count: w * h * 4)
        guard let ctx = CGContext(data: &px, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
        var x0 = w, x1 = -1, y0 = h, y1 = -1
        for y in 0..<h { for x in 0..<w where px[(y * w + x) * 4 + 3] > 12 { x0 = min(x0, x); x1 = max(x1, x); y0 = min(y0, y); y1 = max(y1, y) } }
        guard x1 >= x0, y1 >= y0 else { return nil }
        return CGRect(x: CGFloat(x0) / CGFloat(w), y: CGFloat(y0) / CGFloat(h), width: CGFloat(x1 - x0 + 1) / CGFloat(w), height: CGFloat(y1 - y0 + 1) / CGFloat(h))
    }
    /// The picture cut to its own bounds (a pixel of margin kept), or nil when it is empty.
    static func cut(_ img: UIImage) -> UIImage? {
        guard let cg = img.cgImage, let b = bounds(of: img) else { return nil }
        let w = CGFloat(cg.width), h = CGFloat(cg.height)
        let r = CGRect(x: b.minX * w - 1, y: b.minY * h - 1, width: b.width * w + 2, height: b.height * h + 2).intersection(CGRect(x: 0, y: 0, width: w, height: h)).integral
        guard let c = cg.cropping(to: r) else { return nil }
        return UIImage(cgImage: c, scale: img.scale, orientation: .up)
    }
    /// What the picture covers of the disc once drawn in a `PackDiscArt`: its own bounds' width and height as fractions of the disc's diameter, and its centre's offset from the disc's centre (same unit).
    static func fill(of img: UIImage) -> (w: CGFloat, h: CGFloat, dx: CGFloat, dy: CGFloat)? {
        guard let b = bounds(of: img) else { return nil }
        let d = PackDiscArt.drawn(img.size)
        return (b.width * d.width, b.height * d.height, (b.midX - 0.5) * d.width, (b.midY - 0.5) * d.height)
    }
    static func describe(_ img: UIImage) -> String {
        guard let f = fill(of: img) else { return "empty" }
        return String(format: "w %.2f h %.2f of the disc, off-centre %+.3f %+.3f", f.w, f.h, f.dx, f.dy)
    }
}

/// The pack page's camera: the Spring's orbit (`PickerCamera`: yaw all the way round with a little coasting, a small pitch range, no zoom) from this page's own start view.
@MainActor final class PackCamera {
    nonisolated deinit {}          // (not an isolated deinit: it aborts on the iOS 26.2 runtime, see RoomSwitchTeardownTests)
    static let startYaw: Float = 0.25, startPitch: Float = 0.08
    static var startZoom: Float = 1.65
    private let orbit = PickerCamera()
    private var task: Task<Void, Never>?
    var reduceMotion = false { didSet { orbit.reduceMotion = reduceMotion } }

    /// Camera on, at the start view.
    func engage() {
        task?.cancel()
        PhotoCam.reset(); PhotoCam.zoom = Self.startZoom; PhotoCam.yaw = Self.startYaw; PhotoCam.pitch = Self.startPitch; PhotoCam.active = true
    }
    /// Hands the game camera back exactly (inactive and reset).
    func release() { task?.cancel(); orbit.release() }
    func drag(dx: Float, dy: Float) { task?.cancel(); orbit.drag(dx: dx, dy: dy) }
    func endDrag() { orbit.endDrag() }

    /// Double tap: back to the start view by the short way round.
    func returnToStart() {
        task?.cancel(); orbit.endDrag()
        guard PhotoCam.active else { return }
        if reduceMotion { PhotoCam.yaw = Self.startYaw; PhotoCam.pitch = Self.startPitch; return }
        let y0 = PhotoCam.yaw, p0 = PhotoCam.pitch
        var d = Self.startYaw - y0
        while d > .pi { d -= 2 * .pi }
        while d < -.pi { d += 2 * .pi }
        task = Task { @MainActor in
            for i in 1...14 {
                try? await Task.sleep(nanoseconds: 16_000_000)
                if Task.isCancelled { return }
                let t = Float(i) / 14, e = t * t * (3 - 2 * t)
                PhotoCam.yaw = y0 + d * e; PhotoCam.pitch = p0 + (Self.startPitch - p0) * e
            }
        }
    }
    /// A VoiceOver step to the side.
    func nudge(_ radians: Float) { task?.cancel(); PhotoCam.yaw += radians }
}

/// The soft, pulsing jelly silhouette that stands on the pedestal while the 3D Jelmiko builds (the Spring's loader, in the store's colors).
struct PackStagePlaceholder: View {
    let calm: Bool
    @State private var pulse = false
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 54, style: .continuous).fill(Lux.gold.opacity(pulse ? 0.34 : 0.2))
                .overlay(RoundedRectangle(cornerRadius: 54, style: .continuous).strokeBorder(Lux.gold.opacity(0.5), lineWidth: 1.5))
                .frame(width: 104, height: 100).scaleEffect(pulse ? 1.04 : 0.98, anchor: .bottom)
            ProgressView().tint(Lux.cream.opacity(0.7)).offset(y: -4)
        }
        .frame(width: 120, height: 128)
        .onAppear { if !calm { withAnimation(.easeInOut(duration: 0.9).repeatForever(autoreverses: true)) { pulse = true } } }
        .accessibilityHidden(true)
    }
}
