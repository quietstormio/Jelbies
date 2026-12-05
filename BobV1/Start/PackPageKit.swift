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
        return of(owned: store.owns(pack: p), pending: store.isPending(pack: p), price: store.price(for: p), loaded: store.packsLoaded)
    }
    @MainActor static func isOwned(_ p: Pack, store: SpringStore) -> Bool { of(p, store: store) == .owned }
}

/// The pictures of the pieces: the very render the coin Shop's Wear cards use (`StoreThumb`), made for a store item that stands for the piece (a pack piece is not sold for coins,
/// so it has no catalogue entry). One render per piece, cached.
@MainActor enum PackArt {
    static func item(_ look: WearLook) -> StoreItem {
        StoreItem(id: look.row.storeID, name: look.title, kind: .wear, price: 0, perk: nil, description: "", symbol: look.slot.symbol, wear: look)
    }
    /// The piece on its own, filling the disc (its rest mesh, drawn by the Shop's thumbnail renderer); a shoe is a pair on stubs, and anything without a rest mesh falls back to the Shop's own picture.
    static func image(_ look: WearLook) -> UIImage? {
        let it = item(look)
        if !look.isShoe, let m = WearMeshes.restMesh(look), !m.vertices.isEmpty {
            let a = StoreThumb.angles(for: it)
            if let img = StoreThumb.image("pack-\(look.rawValue)", mesh: m, yaw: a.yaw, pitch: a.pitch, tight: true) { return img }
        }
        return StoreThumb.image(for: it)
    }
}

/// The pack page's camera: the Spring's orbit (`PickerCamera`: yaw all the way round with a little coasting, a small pitch range, no zoom) from this page's own start view.
@MainActor final class PackCamera {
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
