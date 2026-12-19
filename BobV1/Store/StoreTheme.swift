//
//  StoreTheme.swift
//  The look of the places-to-go UI (Town, Shop, Bag, Track): the palette, the rounded heavy fonts, the pills, and the 3D thumbnails of the goods.
//  Thumbnails are the real meshes (foods, shoes) drawn once by SceneKit offscreen and cached; scenes with no 3D object (soaps, trick pages) use a clean
//  icon card. These are UI only: everything that appears in the room is a real 3D mesh.
//

import SwiftUI
import SceneKit
import simd

extension Color {
    init(hex: UInt32) { self.init(red: Double((hex >> 16) & 255) / 255, green: Double((hex >> 8) & 255) / 255, blue: Double(hex & 255) / 255) }
}

enum SK {
    static let cream = Color(hex: 0xF7F0E0)
    static let ink = Color(hex: 0x4D331F)
    static let muted = Color(hex: 0x6B5749)
    static let sky = Color(hex: 0x6EB3D1)
    static let pink = Color(hex: 0xE98AA4)
    static let honey = Color(hex: 0xFFE07A)
    static let honeyDeep = Color(hex: 0xF9CC59)
    static let mint = Color(hex: 0x9FD9B0)
    static let card = Color.white.opacity(0.78)
    // the lobby mockups' extra colours (Volleyball, Track)
    static let tile = Color(hex: 0xFBF6EC)
    static let pepEmpty = Color(hex: 0xE6D8C6)
    static let toggleOff = Color(hex: 0xE6DCCB)
    static let sheet = Color(hex: 0xFBF7EE)
    static let coinPill = Color(hex: 0xFCF8EF)
    /// Follows Dynamic Type (capped at 2x, see A11yFont.swift); a mid-session size change applies on the next re-render.
    static func font(_ size: CGFloat, _ weight: Font.Weight = .heavy) -> Font { JFont.scaled(size, weight) }
    static let shadow = Color(red: 0.3, green: 0.2, blue: 0.12)

    /// "3h 20m", "25m", "40s".
    static func timeLeft(_ s: TimeInterval) -> String {
        let m = Int((s / 60).rounded(.up))
        if s < 60 { return "\(max(Int(s), 1))s" }
        if m < 60 { return "\(m)m" }
        let h = m / 60, r = m % 60
        return r == 0 ? "\(h)h" : "\(h)h \(r)m"
    }
    /// Condition points shown on a card: the same 0-100 points as the jars and the Show Food bar (`ShowUI.pts`); a 0.25 gain reads "+25".
    static func points(_ v: Float) -> Int { max(1, Int((v * 100).rounded())) }
    /// A food's or drink's per-serving gains (already scaled by `ConditionTuning.mealScale`), biggest first.
    static func foodGains(_ item: StoreItem) -> [(key: ConditionKey, gain: Float)] {
        guard let f = item.food, let c = Consumables.with(id: f) else { return [] }
        return c.condition.sorted { $0.value != $1.value ? $0.value > $1.value : $0.key.rawValue < $1.key.rawValue }.map { ($0.key, $0.value * ConditionTuning.mealScale) }
    }
}

/// The Drops balance: a drop icon and the count.
struct DropsPill: View {
    let wallet: DropsWallet
    var dark = false
    var glass = false          // Liquid Glass capsule (home HUD)
    var lobby = false          // the lobby mockups' pill (Volleyball, Track): #FCF8EF, hairline and soft shadow
    var tight = false          // 2026-12-18: a lobby title row on a phone under 420 pt: a smaller coin and number and tighter paddings, so the title keeps its room at any coin count
    var body: some View {
        HStack(spacing: tight ? 4 : lobby ? 7 : 6) {
            JellyCoinIcon(size: tight ? 18 : lobby ? 22 : 21)
            Text("\(wallet.count)").font(SK.font(tight ? 14 : 17, .black)).foregroundStyle(dark ? SK.cream : SK.ink).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6).contentTransition(.numericText(value: Double(wallet.count)))
        }
        .animation(.snappy, value: wallet.count)
        .padding(.leading, tight ? 8 : lobby ? 10 : 14).padding(.trailing, tight ? 10 : 14).frame(minHeight: 44)
        .modifier(DropsPillBack(dark: dark, glass: glass, lobby: lobby))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(wallet.count) JellyCoins")
        .accessibilityIdentifier("drops-pill")
    }
}

private struct DropsPillBack: ViewModifier {
    let dark: Bool, glass: Bool
    var lobby = false
    func body(content: Content) -> some View {
        if lobby {
            content
                .background(Capsule().fill(SK.coinPill).shadow(color: SK.ink.opacity(0.08), radius: 5, y: 3))
                .overlay(Capsule().strokeBorder(SK.ink.opacity(0.06), lineWidth: 1))
        } else if glass {
            content.hudFrost(in: .capsule)
        } else {
            content
                .background(Capsule().fill(dark ? SK.ink : SK.cream).shadow(color: SK.shadow.opacity(0.2), radius: 5, y: 2))
                .overlay(Capsule().strokeBorder(Color.white.opacity(0.5), lineWidth: 1))
        }
    }
}

/// A perk as a small chip: icon (+ time left).
struct PerkChip: View {
    let kind: PerkKind
    var left: TimeInterval?
    /// The lobby's footer chip: on iPad its text is never under 13 pt (iPhone and every other screen keep 11).
    var lobby = false
    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: kind.symbol).font(.system(size: 11, weight: .heavy))
            Text(left.map { "\(kind.title) \(SK.timeLeft($0))" } ?? kind.title).font(SK.font(lobby ? PadLayout.min13(11) : 11, .heavy)).lineLimit(1)
        }
        .foregroundStyle(SK.ink)
        .padding(.horizontal, 8).padding(.vertical, 4)
        .background(Capsule().fill(SK.honey))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(left.map { "\(kind.title), \(SK.timeLeft($0)) left" } ?? kind.title)
    }
}

/// The wavy lower edge of the shop header.
struct WavyBottom: SwiftUI.Shape {
    var amplitude: CGFloat = 7
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: .zero)
        p.addLine(to: CGPoint(x: r.maxX, y: 0))
        p.addLine(to: CGPoint(x: r.maxX, y: r.maxY - amplitude))
        let n = 6, w = r.width / CGFloat(n)
        for i in 0..<n {
            let x1 = r.maxX - CGFloat(i) * w
            p.addQuadCurve(to: CGPoint(x: x1 - w, y: r.maxY - amplitude),
                           control: CGPoint(x: x1 - w / 2, y: r.maxY - amplitude + (i % 2 == 0 ? amplitude * 2 : -amplitude * 2)))
        }
        p.closeSubpath()
        return p
    }
}

// MARK: - 3D thumbnails

@MainActor
enum StoreThumb {
    private static var cache: [String: UIImage] = [:]
    /// What `image(for: StoreItem)` has already returned, by item id (only non-nil results; `cache` is never cleared, so a repeat call gives the same picture).
    private static var itemPictures: [String: UIImage] = [:]
    private static var device = MTLCreateSystemDefaultDevice()

    /// The mesh a store item is drawn with (nil = an icon card).
    static func mesh(for item: StoreItem) -> RoomMesh? {
        if let f = item.food, let c = Consumables.with(id: f) {
            return c.pizzaLayout && c.piece == nil ? DiningModels.heldSlice(scale: 1.25, palette: c.palette) : foodMesh(c)
        }
        if let w = item.wear { return w.isShoe ? shoeMesh(w) : (wornMesh(w) ?? WearMeshes.restMesh(w)) }
        if let d = item.decor { return DecorModels.thumbnail(d) }
        if item.kind == .supply { return CareMeshes.roomMesh(item.id) }          // the soaps: Blender bars (tools/make_care1); the Lint-guard spray keeps its icon card
        return nil
    }

    /// A PAIR of shoes seen from the front-left, each on a body-coloured foot stub (the foot bean cut flat at the collar), foot-local: the modelled shoe
    /// (Wear/ShoeArt.swift) on the same bean the Jelbie walks on, the second one mirrored and a little behind.
    static func shoeMesh(_ look: WearLook) -> RoomMesh {
        let b = RoomMeshBuilder(); b.material = .plain
        let body = OKLab.srgbToLinear(SIMD3(0.50, 0.68, 0.95))
        for s in 0..<2 {
            let sx: Float = s == 0 ? 1 : -1
            let place: (SIMD3<Float>) -> SIMD3<Float> = { SIMD3(sx * $0.x + sx * 0.17, $0.y, $0.z - (s == 0 ? 0 : 0.06)) }
            let bean = FootBean.localF.map(place)
            let stub = bean.map { SIMD3($0.x, min($0.y, 0.178), $0.z) }
            let (n, flip) = ShoeModel.normalsAndFlip(stub)
            let base = UInt32(b.mesh.vertices.count)
            for i in stub.indices { b.vertex(stub[i], n[i], ao: 1, color: body) }
            var t = 0
            while t + 2 < ShoeModel.tris.count {
                let a = ShoeModel.tris[t], c = ShoeModel.tris[t + 1], d = ShoeModel.tris[t + 2]
                if flip { b.triangle(base + a, base + d, base + c) } else { b.triangle(base + a, base + c, base + d) }
                t += 3
            }
            ShoeModel.build(look, bean: bean, floorY: -10, time: 1.3, side: s, body: body, into: b)
        }
        return b.mesh
    }

    static func geometry(_ m: RoomMesh) -> SCNGeometry {
        func srgb(_ x: Float) -> Float { powf(max(x, 0), 1 / 2.2) }
        let pos = m.vertices.map { SCNVector3($0.pos.x, $0.pos.y, $0.pos.z) }
        let nrm = m.vertices.map { SCNVector3($0.normal.x, $0.normal.y, $0.normal.z) }
        var col: [Float] = []
        col.reserveCapacity(m.vertices.count * 4)
        for v in m.vertices { col += [srgb(v.color.x), srgb(v.color.y), srgb(v.color.z), 1] }
        let colData = col.withUnsafeBufferPointer { Data(buffer: $0) }
        let colSrc = SCNGeometrySource(data: colData, semantic: .color, vectorCount: m.vertices.count, usesFloatComponents: true, componentsPerVector: 4,
                                       bytesPerComponent: 4, dataOffset: 0, dataStride: 16)
        let idx = m.indices.withUnsafeBufferPointer { Data(buffer: $0) }
        let el = SCNGeometryElement(data: idx, primitiveType: .triangles, primitiveCount: m.indices.count / 3, bytesPerIndex: 4)
        let g = SCNGeometry(sources: [SCNGeometrySource(vertices: pos), SCNGeometrySource(normals: nrm), colSrc], elements: [el])
        let mat = SCNMaterial()
        mat.lightingModel = .lambert
        mat.diffuse.contents = UIColor.white
        mat.isDoubleSided = true
        g.materials = [mat]
        return g
    }

    /// The translucent part of a drink: per-vertex alpha, drawn after the solid parts and not written to the depth buffer.
    private static func glassNode(_ m: RoomMesh) -> SCNNode {
        func srgb(_ x: Float) -> Float { powf(max(x, 0), 1 / 2.2) }
        let pos = m.vertices.map { SCNVector3($0.pos.x, $0.pos.y, $0.pos.z) }
        let nrm = m.vertices.map { SCNVector3($0.normal.x, $0.normal.y, $0.normal.z) }
        var col: [Float] = []
        for v in m.vertices { col += [srgb(v.color.x), srgb(v.color.y), srgb(v.color.z), v.color.w * 0.6] }          // (thinner glass in a thumbnail: on a white card it would wash the colours out)
        let colSrc = SCNGeometrySource(data: col.withUnsafeBufferPointer { Data(buffer: $0) }, semantic: .color, vectorCount: m.vertices.count, usesFloatComponents: true,
                                       componentsPerVector: 4, bytesPerComponent: 4, dataOffset: 0, dataStride: 16)
        let el = SCNGeometryElement(data: m.indices.withUnsafeBufferPointer { Data(buffer: $0) }, primitiveType: .triangles, primitiveCount: m.indices.count / 3, bytesPerIndex: 4)
        let g = SCNGeometry(sources: [SCNGeometrySource(vertices: pos), SCNGeometrySource(normals: nrm), colSrc], elements: [el])
        let mat = SCNMaterial()
        mat.lightingModel = .lambert; mat.diffuse.contents = UIColor.white; mat.isDoubleSided = true
        mat.blendMode = .alpha; mat.writesToDepthBuffer = false
        g.materials = [mat]
        let n = SCNNode(geometry: g); n.renderingOrder = 10
        return n
    }

    /// A picture already drawn under this key, if any.
    static func cachedImage(_ key: String) -> UIImage? { cache[key] }
    /// The cached thumbnail of a mesh (one render per key).
    static func image(_ key: String, mesh: RoomMesh, glass: RoomMesh? = nil, size: CGFloat = 200, yaw: Float = 0.6, pitch: Float = 0.5, focus: (SIMD3<Float>, Float)? = nil, tight: Bool = false) -> UIImage? {
        if let c = cache[key] { return c }
        guard !mesh.vertices.isEmpty, let device else { return nil }
        let scene = SCNScene()
        let node = SCNNode(geometry: geometry(mesh))
        var lo = SIMD3<Float>(repeating: .infinity), hi = SIMD3<Float>(repeating: -.infinity)
        for v in mesh.vertices + (glass?.vertices ?? []) { let p = SIMD3(v.pos.x, v.pos.y, v.pos.z); lo = simd_min(lo, p); hi = simd_max(hi, p) }
        if let glass, !glass.vertices.isEmpty { node.addChildNode(glassNode(glass)) }          // a drink's glass and what is seen through it
        var c = (lo + hi) / 2, r = max(simd_length(hi - lo) / 2, 0.01)
        if tight { r = max(max(hi.x - lo.x, hi.y - lo.y), hi.z - lo.z) / 2 * 1.18 }          // a compact pile or a flat slice: frame by its longest side, not its diagonal, so it fills the card
        if let focus { c = focus.0; r = focus.1 }
        node.pivot = SCNMatrix4MakeTranslation(c.x, c.y, c.z)
        node.eulerAngles = SCNVector3(0, yaw, 0)
        scene.rootNode.addChildNode(node)
        let cam = SCNNode(); cam.camera = SCNCamera()
        cam.camera?.fieldOfView = 30
        cam.camera?.zNear = 0.01; cam.camera?.zFar = 20
        let dist = r / sinf(15 * .pi / 180) * 1.02
        cam.position = SCNVector3(0, dist * sinf(pitch), dist * cosf(pitch))
        cam.eulerAngles = SCNVector3(-pitch, 0, 0)
        scene.rootNode.addChildNode(cam)
        let amb = SCNNode(); amb.light = SCNLight(); amb.light?.type = .ambient; amb.light?.intensity = 430; amb.light?.color = UIColor(white: 1, alpha: 1)
        scene.rootNode.addChildNode(amb)
        let sun = SCNNode(); sun.light = SCNLight(); sun.light?.type = .directional; sun.light?.intensity = 660
        sun.eulerAngles = SCNVector3(-0.9, 0.7, 0)
        scene.rootNode.addChildNode(sun)
        scene.background.contents = UIColor.clear
        let renderer = SCNRenderer(device: device, options: nil)
        renderer.scene = scene
        renderer.pointOfView = cam
        let img = renderer.snapshot(atTime: 0, with: CGSize(width: size, height: size), antialiasingMode: .multisampling4X)
        cache[key] = img
        return img
    }

    /// The view of an item's thumbnail (yaw about the model, pitch above it). Most use one angle; the taco is seen from its open end so the U of the shell
    /// and the fillings in it read.
    static func angles(for item: StoreItem) -> (yaw: Float, pitch: Float) {
        if item.wear == .diamondJ { return (0.2, 0.1) }          // face-on so the J reads
        if item.wear == .skiGoggles { return (0.5, 0.7) }          // from higher up so the strap opens into one closed loop round the frame (at 7 degrees it reads as a stub)
        switch item.wear {          // packs round 3: loop pieces seen edge-on through the shared angle each get a view that shows what they are (new pieces only)
        case .tiaraStar?: return (0, 0.45)          // the star front, the whole hoop open behind it
        case .watchDress?: return (-0.5, 0.35)          // the dial faces the viewer
        case .headbandKnit?, .wristWarmers?: return (0, 0.7)          // from above the front so the band opens into one loop (the knot / the cuff opening shows)
        default: break
        }
        if let w = item.wear { return w.slot == .face || w.slot == .head ? (0.45, 0.12) : w.slot == .hands ? (0.35, 0.2) : w.slot == .feet ? (0.55, 0.36) : w.anchor == .back ? (3.5, 0.2) : (0.5, 0.18) }
        if item.decor != nil { return (0.5, 0.5) }
        if item.id == "taco" { return (0.38, 0.42) }
        if item.id == "pizza" { return (0.3, 0.8) }          // a flat slice: from higher up so it fills the card
        return (0.55, 0.42)
    }
    /// A soap bar's picture (the pick card).
    static func soapImage(_ soap: Soap) -> UIImage? {
        if let c = cache["soap-\(soap.rawValue)"] { return c }          // already drawn: skip building the model (image() would return this same picture first)
        guard let m = CareMeshes.roomMesh(soap: soap) else { return nil }
        return image("soap-\(soap.rawValue)", mesh: m, yaw: 0.55, pitch: 0.42, tight: true)
    }
    /// A free-standing food or drink's thumbnail (water, soda): the same render as a store item's.
    static func image(for c: Consumable) -> UIImage? {
        if let hit = cache[c.id] { return hit }          // already drawn: skip building the model and glass (image() would return this same picture first)
        let a = (yaw: Float(0.55), pitch: Float(0.42))
        return image(c.id, mesh: foodMesh(c), glass: glassMesh(c), yaw: a.yaw, pitch: a.pitch)
    }
    static func image(for item: StoreItem) -> UIImage? {
        if let r = item.room { return UIImage(named: "room_thumb_\(r.rawValue)") }
        if let f = item.wallFrame { return frameImage(f) }
        if let hit = itemPictures[item.id] { return hit }          // this very function already returned this picture for this id: skip building the model
        guard let m = mesh(for: item) else { return nil }
        let a = angles(for: item)
        if let w = item.wear, !w.isShoe {
            let img = image(item.id, mesh: m, yaw: a.yaw, pitch: a.pitch, focus: wornFocus(w))
            if let img { itemPictures[item.id] = img }
            return img
        }
        let glass = item.food.flatMap { Consumables.with(id: $0) }.flatMap { glassMesh($0) }
        let img = image(item.id, mesh: m, glass: glass, yaw: a.yaw, pitch: a.pitch, tight: item.id == "berries" || item.id == "pizza" || (item.kind == .supply && CareMeshes.mesh(item.id) != nil))
        if let img { itemPictures[item.id] = img }
        return img
    }
}

/// A consumable's picture (water, soda) on the same card as `ItemArt`.
struct ConsumableArt: View {
    let consumable: Consumable
    var size: CGFloat = 96
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.22, style: .continuous).fill(consumable.kind == .drink ? SK.sky.opacity(0.4) : SK.honey.opacity(0.55))
            if let img = StoreThumb.image(for: consumable) {
                Image(uiImage: img).resizable().scaledToFit().padding(size * 0.06)
            } else {
                Image(systemName: UIImage(systemName: consumable.symbol) != nil ? consumable.symbol : "drop.fill")
                    .font(.system(size: size * 0.42, weight: .heavy)).foregroundStyle(SK.ink.opacity(0.85))
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

/// A store item's picture: the 3D thumbnail, else an icon card.
struct ItemArt: View {
    let item: StoreItem
    var size: CGFloat = 96
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.22, style: .continuous).fill(tint)
            if let img = StoreThumb.image(for: item) {
                Image(uiImage: img).resizable().scaledToFit().padding(size * 0.06)
            } else {
                Image(systemName: UIImage(systemName: item.symbol) != nil ? item.symbol : "star.fill")
                    .font(.system(size: size * 0.42, weight: .heavy)).foregroundStyle(SK.ink.opacity(0.85))
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
    private var tint: Color {
        switch item.kind {
        case .food: return SK.honey.opacity(0.55); case .treat: return SK.pink.opacity(0.35); case .drink: return SK.sky.opacity(0.4); case .supply: return SK.sky.opacity(0.35)
        case .trickPage: return SK.mint.opacity(0.55); case .shoes: return SK.sky.opacity(0.28); case .wear: return SK.pink.opacity(0.25); case .decor: return SK.honey.opacity(0.4); case .room: return SK.honey.opacity(0.3); case .toy: return SK.honey.opacity(0.4); case .wallFrame: return SK.honey.opacity(0.3)
        }
    }
}


extension StoreThumb {
    /// A frame's picture: the real Blender frame (the same art the wall uses) holding a sample photo (a family portrait of three Jelmiko), seen straight on. One render per frame.
    static func frameImage(_ f: WallFrame, size: CGFloat = 260) -> UIImage? {
        let key = "wallframe-\(f.rawValue)"
        if let c = frameCache[key] { return c }
        let shape = WallShape.landscape
        let p = WallPicture(file: "", frame: f, shape: shape, x: 0, y: 0, width: shape.aspect)          // the opening is 1.0 high, as authored
        guard device != nil, let art = WallPictureGeometry.art(p) else { return nil }
        let b = RoomMeshBuilder()
        for part in art.parts { DecorMeshes.emit(part, into: b, offset: .zero) }
        let scene = SCNScene()
        let node = SCNNode(geometry: geometry(b.mesh))
        scene.rootNode.addChildNode(node)
        // the photo: a plane just behind the frame's inner lip, textured with the sample
        let plane = SCNPlane(width: CGFloat(shape.aspect), height: 1)
        let m = SCNMaterial(); m.lightingModel = .constant
        if let sample = UIImage(named: "wall_frame_sample") { m.diffuse.contents = sample } else { m.diffuse.contents = UIColor(white: 0.85, alpha: 1) }
        plane.materials = [m]
        let pn = SCNNode(geometry: plane); pn.position = SCNVector3(0, 0, 0.012)
        scene.rootNode.addChildNode(pn)
        let cam = SCNNode(); cam.camera = SCNCamera(); cam.camera?.fieldOfView = 30; cam.camera?.zNear = 0.01; cam.camera?.zFar = 20
        let r = Float(shape.aspect) / 2 + f.edge + 0.04
        cam.position = SCNVector3(0, 0, r / sinf(15 * .pi / 180) * 1.0)
        scene.rootNode.addChildNode(cam)
        let amb = SCNNode(); amb.light = SCNLight(); amb.light?.type = .ambient; amb.light?.intensity = 700
        scene.rootNode.addChildNode(amb)
        let sun = SCNNode(); sun.light = SCNLight(); sun.light?.type = .directional; sun.light?.intensity = 500; sun.eulerAngles = SCNVector3(-0.5, -0.4, 0)
        scene.rootNode.addChildNode(sun)
        scene.background.contents = UIColor.clear
        let renderer = SCNRenderer(device: device, options: nil)
        renderer.scene = scene; renderer.pointOfView = cam
        let img = renderer.snapshot(atTime: 0, with: CGSize(width: size, height: size), antialiasingMode: .multisampling4X)
        frameCache[key] = img
        return img
    }
    private static var frameCache: [String: UIImage] = [:]
}
