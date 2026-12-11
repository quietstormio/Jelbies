//
//  WallEditorOverlay.swift
//  The wall picture editor's screen (GameCare+WallEdit.swift has the logic): a transparent layer over the live room takes the touches (a drag moves the picture, a pinch or the corner handle
//  sizes it, or, in Photo mode, a drag slides the photo inside the frame and a pinch zooms it), and a calm panel offers the shape, the frames (owned ones select, the others show their
//  price and lead to the Shop), Change photo, Take down, Cancel and Done. Same buttons and capsules as the album and the Bag.
//

import SwiftUI

struct WallEditorOverlay: View {
    let care: GameCare
    let session: WallEditSession
    @Environment(\.verticalSizeClass) private var vsc
    @Environment(\.dynamicTypeSize) private var dts
    @State private var drag: DragKind?
    @State private var grab = SIMD2<Float>(0, 0)
    @State private var lastTranslation = CGSize.zero
    @State private var pinchBase: Float?
    @State private var confirmTakeDown = false
    @State private var controlsHeight: CGFloat = 0
    @State private var bannerHeight: CGFloat = 0          // the "Hang your picture" banner's measured height

    private enum DragKind { case move, resize, pan }
    private var compact: Bool { vsc == .compact }

    /// The picture as it hangs now (the spot clamp applied).
    private var shown: WallPicture { WallZone.clamp(session.draft, in: care.roomID) ?? session.draft }

    // MARK: touches

    /// The framed picture's outline on the screen of `size`.
    private func outline(_ size: CGSize) -> CGRect? {
        let p = shown
        guard let a = GameCamera.screenPoint(wall: SIMD2(p.x - p.outerWidth / 2, p.y + p.outerHeight / 2), size: size),
              let b = GameCamera.screenPoint(wall: SIMD2(p.x + p.outerWidth / 2, p.y - p.outerHeight / 2), size: size) else { return nil }
        return CGRect(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(b.x - a.x), height: abs(b.y - a.y))
    }

    private func touch(_ v: DragGesture.Value, size: CGSize) {
        if drag == nil {
            lastTranslation = .zero
            if session.photoMode { drag = .pan }
            else if let r = outline(size), hypot(v.startLocation.x - r.maxX, v.startLocation.y - r.maxY) < 40 { drag = .resize }
            else {
                drag = .move
                let p = shown
                grab = GameCamera.wallPoint(screen: v.startLocation, size: size).map { $0 - SIMD2(p.x, p.y) } ?? .zero
            }
        }
        switch drag {
        case .move:
            if let w = GameCamera.wallPoint(screen: v.location, size: size) { care.wallEditMove(to: w - grab) }
        case .resize:
            if let w = GameCamera.wallPoint(screen: v.location, size: size) {
                let p = shown
                care.wallEditSetWidth(abs(w.x - p.x) * 2 / (1 + 2 * p.frame.edge / p.shape.aspect))
            }
        case .pan:
            if let r = outline(size), r.width > 1, r.height > 1 {
                let dx = v.translation.width - lastTranslation.width, dy = v.translation.height - lastTranslation.height
                care.wallEditPan(shareX: Float(dx / r.width), shareY: Float(dy / r.height))
                lastTranslation = v.translation
            }
        case nil: break
        }
    }

    private func endTouch() {
        if drag == .move || drag == .resize, let c = WallZone.clamp(session.draft, in: care.roomID) { session.draft.x = c.x; session.draft.y = c.y; session.draft.width = c.width }
        drag = nil
    }

    private func pinch(_ m: CGFloat) {
        if session.photoMode {
            if pinchBase == nil { pinchBase = session.draft.crop.zoom }
            care.wallEditSetZoom((pinchBase ?? 1) * Float(m))
        } else {
            if pinchBase == nil { pinchBase = shown.width }
            care.wallEditSetWidth((pinchBase ?? 1) * Float(m))
        }
    }

    /// What VoiceOver says about the picture: its frame, shape, size and where it hangs.
    private var spoken: String {
        let p = shown
        let spot = WallZone.spot(for: p, in: care.roomID)?.name ?? "on the wall"
        return "\(p.frame.title) frame, \(p.shape == .portrait ? "upright" : p.shape == .square ? "square" : "wide"), \(String(format: "%.1f", p.width)) wide, \(spot)"
    }
    /// The accessibility way to move the picture (the same clamp as a finger).
    private func nudge(_ dx: Float, _ dy: Float) {
        session.move(to: SIMD2(session.draft.x + dx, session.draft.y + dy)); session.settle(care.roomID)
        UIAccessibility.post(notification: .announcement, argument: spoken)
    }

    // MARK: body

    var body: some View {
        GeometryReader { outer in
        let inset = outer.safeAreaInsets
        GeometryReader { g in
            ZStack {
                Color.clear.contentShape(Rectangle())
                    .gesture(DragGesture(minimumDistance: 0).onChanged { touch($0, size: g.size) }.onEnded { _ in endTouch() })
                    .simultaneousGesture(MagnifyGesture().onChanged { pinch($0.magnification) }.onEnded { _ in
                        if !session.photoMode, let c = WallZone.clamp(session.draft, in: care.roomID) { session.draft.x = c.x; session.draft.y = c.y; session.draft.width = c.width }
                        pinchBase = nil
                    })
                    .accessibilityIdentifier("wall-edit-surface")
                    .accessibilityLabel("Picture on the wall").accessibilityValue(spoken)
                    .accessibilityHint("Drag to move it, pinch to make it bigger or smaller. Or use the actions: move, bigger, smaller.")
                    .accessibilityAction(named: "Move left") { nudge(-0.3, 0) }
                    .accessibilityAction(named: "Move right") { nudge(0.3, 0) }
                    .accessibilityAction(named: "Move up") { nudge(0, 0.3) }
                    .accessibilityAction(named: "Move down") { nudge(0, -0.3) }
                    .accessibilityAction(named: "Bigger") { care.wallEditSetWidth(session.draft.width * 1.12); session.settle(care.roomID) }
                    .accessibilityAction(named: "Smaller") { care.wallEditSetWidth(session.draft.width / 1.12); session.settle(care.roomID) }
                outlineView(size: g.size)
                VStack(spacing: 8) {
                    if !compact && !bannerLow(size: g.size, topInset: max(inset.top, 0)) { header }          // (a phone on its side: the hint is the panel's first line, so the band above the windows stays clear)
                    Spacer(minLength: 0)
                    if !compact && bannerLow(size: g.size, topInset: max(inset.top, 0)) { header }          // the picture hangs high on the wall (iPad: up under the status bar): the banner sits just above the tool panel, never over the picture
                    panel(height: panelLimit(size: g.size, bottomInset: max(inset.bottom, 0), topInset: max(inset.top, 0)))
                }
                .padding(.leading, inset.leading + 16).padding(.trailing, inset.trailing + 16)
                .padding(.top, max(inset.top, 0) + 8).padding(.bottom, max(inset.bottom, 0) + 10)
            }
        }
        .ignoresSafeArea()
        }
        .transition(.opacity)
        .alert("Take the picture down?", isPresented: $confirmTakeDown) {
            Button("Take down", role: .destructive) { care.takeDownWallPicture() }
            Button("Keep", role: .cancel) {}
        }
        .accessibilityIdentifier("wall-edit-overlay")
    }

    /// A dashed outline round the picture and, in picture mode, the corner handle (the resize grip).
    private func outlineView(size: CGSize) -> some View {
        // redrawn every frame while the editor is up: the camera rises (and later falls) under it, so the picture moves on the screen without its own state changing
        TimelineView(.animation) { _ in outlineCanvas(size: size) }
    }

    private func outlineCanvas(size: CGSize) -> some View {
        _ = session.draft; _ = session.photoMode          // (read here, in the body, so the outline follows the picture)
        return Canvas { ctx, _ in
            guard let r = outline(size) else { return }
            let box = Path(roundedRect: r.insetBy(dx: -4, dy: -4), cornerRadius: 8)
            ctx.stroke(box, with: .color(.white.opacity(0.9)), style: StrokeStyle(lineWidth: 5, dash: session.photoMode ? [] : [10, 7]))
            ctx.stroke(box, with: .color(SK.honey), style: StrokeStyle(lineWidth: 2.5, dash: session.photoMode ? [] : [10, 7]))
            if !session.photoMode {
                let h = CGRect(x: r.maxX - 15, y: r.maxY - 15, width: 30, height: 30)
                ctx.fill(Path(ellipseIn: h), with: .color(.white))
                ctx.stroke(Path(ellipseIn: h), with: .color(SK.honey), lineWidth: 4)
                var arrow = Path()
                arrow.move(to: CGPoint(x: h.minX + 9, y: h.minY + 9)); arrow.addLine(to: CGPoint(x: h.maxX - 9, y: h.maxY - 9))
                ctx.stroke(arrow, with: .color(SK.ink), style: StrokeStyle(lineWidth: 3, lineCap: .round))
            }
        }
        .allowsHitTesting(false)
    }

    /// The banner moves from the top to just above the tool panel when the picture (measured with the camera risen, where it ends up) reaches up into the band the banner would fill; where the picture hangs lower (a phone upright) it stays on top as ever.
    private func bannerLow(size: CGSize, topInset: CGFloat) -> Bool {
        let keep = GameCamera.wallEditBlend
        GameCamera.wallEditBlend = 1; defer { GameCamera.wallEditBlend = keep }
        guard bannerHeight > 0, let r = outline(size) else { return false }
        return r.minY < topInset + 8 + bannerHeight - 14          // (more than a hair of the picture under it: a phone upright just touches it and keeps the banner on top)
    }
    private var header: some View {
        VStack(spacing: 2) {
            Text("Hang your picture").font(SK.font(18, .black)).foregroundStyle(SK.ink)
            Text(hint).font(SK.font(12, .bold)).foregroundStyle(SK.muted).multilineTextAlignment(.center)
            if uprightOnly { Text(WallZone.uprightOnlyHint).font(SK.font(12, .bold)).foregroundStyle(SK.muted).multilineTextAlignment(.center).accessibilityIdentifier("wall-edit-upright-hint") }
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(.horizontal, 16).padding(.vertical, 8)
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { bannerHeight = $0 }
        .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(SK.cream.opacity(0.94)).shadow(color: SK.shadow.opacity(0.2), radius: 6, y: 2))
        .frame(maxWidth: 520)
        .accessibilityElement(children: .combine)
    }

    /// The picture hangs where a phone on its side does not show it (WallZone.showsUprightOnlyHint).
    private var uprightOnly: Bool { WallZone.showsUprightOnlyHint(session.draft, in: care.roomID) }
    private var hint: String { session.photoMode ? "Drag to slide the photo, pinch to zoom it" : "Drag to move it, pinch or drag the corner to size it" }
    private var ax: Bool { dts.isAccessibilitySize }

    // MARK: the panel

    /// The controls scroll when they do not fit (large text, a small phone, a phone on its side); Cancel and Done stay pinned under them, always on screen.
    private func panel(height: CGFloat) -> some View {
        let controls = VStack(spacing: 8) {
            if compact {
                Text(hint).font(SK.font(12, .bold)).foregroundStyle(SK.muted).multilineTextAlignment(.center)
                if uprightOnly { Text(WallZone.uprightOnlyHint).font(SK.font(12, .bold)).foregroundStyle(SK.muted).multilineTextAlignment(.center).accessibilityIdentifier("wall-edit-upright-hint") }
            }
            if ax {
                modeToggle; shapeButtons; frameStrip; photoActions
            } else if compact {
                ViewThatFits(in: .horizontal) {          // (a small phone on its side: the rows wrap rather than squeeze)
                    HStack(spacing: 8) { modeToggle; shapeButtons; Spacer(minLength: 0); frameStrip }
                    VStack(spacing: 8) { HStack(spacing: 8) { modeToggle; Spacer(minLength: 0); shapeButtons }; frameStrip }
                }
            } else {
                ViewThatFits(in: .horizontal) {          // (a small phone: the mode buttons and the shapes go on two lines when one line is too narrow)
                    HStack(spacing: 8) { modeToggle; Spacer(minLength: 0); shapeButtons }
                    VStack(spacing: 8) { modeToggle; shapeButtons }
                }
                frameStrip
                HStack(spacing: 8) { photoActions; Spacer(minLength: 0) }
            }
        }
        // the scrolling part is exactly as tall as its controls, up to `height`; Cancel and Done stay pinned under it
        let limit = max(height, 120)
        return VStack(spacing: 8) {
            ScrollView(showsIndicators: true) {
                controls.onGeometryChange(for: CGFloat.self) { $0.size.height } action: { controlsHeight = $0 }
            }
            .scrollBounceBehavior(.basedOnSize)
            .frame(height: controlsHeight > 0 ? min(controlsHeight, limit) : nil)
            if compact && !ax { HStack(spacing: 8) { photoActions; Spacer(minLength: 0); finishActions } } else { finishActions }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 26, style: .continuous).fill(SK.cream.opacity(0.96)).shadow(color: SK.shadow.opacity(0.22), radius: 8, y: 2))
        .frame(maxWidth: compact ? 820 : 640)
    }

    /// How tall the scrolling controls may be: the usual share of the screen, but never so tall that the panel reaches the picture (a phone on its side with the picture low, in the gap).
    private func panelLimit(size: CGSize, bottomInset: CGFloat, topInset: CGFloat) -> CGFloat {
        let usual = size.height * (compact ? (ax ? 0.52 : 0.40) : (ax ? 0.55 : 0.42))
        let keep = GameCamera.wallEditBlend          // (measured with the camera risen all the way, where it ends up, not where the ease happens to be)
        GameCamera.wallEditBlend = 1; defer { GameCamera.wallEditBlend = keep }
        guard let r = outline(size) else { return usual }
        let pinned: CGFloat = 52 + 8 + 24 + bottomInset + 10 + (!compact && bannerLow(size: size, topInset: topInset) ? bannerHeight + 8 : 0)          // the Cancel / Done row, the gaps, the padding and the bottom margin under the panel
        return max(60, min(usual, size.height - r.maxY - 14 - pinned))
    }

    @ViewBuilder private func stack<C: View>(@ViewBuilder _ c: () -> C) -> some View {
        if ax { VStack(alignment: .leading, spacing: 6) { c() } } else { HStack(spacing: 6) { c() } }
    }

    private var modeToggle: some View {
        stack {
            chip("Move", symbol: "arrow.up.left.and.arrow.down.right", selected: !session.photoMode,
                 hint: "Drag the picture to move it. Pinch to make it bigger or smaller.") { session.photoMode = false }
                .accessibilityIdentifier("wall-edit-mode-size")
            chip("Photo", symbol: "photo", selected: session.photoMode, enabled: session.canCrop,
                 hint: session.canCrop ? "Drag to slide the photo inside the frame. Pinch to zoom it." : "Not available: the album photo is gone.") { session.photoMode = true }
                .accessibilityIdentifier("wall-edit-mode-photo")
        }
    }

    private var shapeButtons: some View {
        HStack(spacing: 6) {
            ForEach(WallShape.allCases, id: \.self) { s in
                let sym = s == .portrait ? "rectangle.portrait" : s == .square ? "square" : "rectangle"
                let name = s == .portrait ? "Upright" : s == .square ? "Square" : "Wide"
                Button { AudioHub.shared.uiTap(); care.wallEditSetShape(s) } label: {
                    Image(systemName: sym).font(.system(size: 18, weight: .heavy)).foregroundStyle(SK.ink)
                        .frame(width: 48, height: 48).background(Circle().fill(session.draft.shape == s ? SK.honey : Color.white.opacity(0.92)))
                }
                .buttonStyle(.plain).disabled(!session.canReshape).opacity(session.canReshape ? 1 : 0.4)
                .accessibilityLabel("\(name) picture")
                .accessibilityHint(session.canReshape ? "Makes the picture \(name.lowercased()). A spot that does not take this shape moves it to one that does." : "Not available: the album photo is gone.")
                .accessibilityAddTraits(session.draft.shape == s ? .isSelected : [])
                .accessibilityIdentifier("wall-edit-shape-\(s.rawValue)")
            }
        }
    }

    private var frameStrip: some View {
        let chips = ForEach(WallFrame.allCases, id: \.self) { f in
            let item = StoreCatalog.item("frame-\(f.rawValue)")
            let owned = care.store.ownsFrame(f)
            Button {
                AudioHub.shared.uiTap()
                if owned { care.wallEditSetFrame(f) } else { care.wallShopRequest = true }          // an unowned frame leads to the Shop
            } label: {
                HStack(spacing: 6) {
                    if let item { ItemArt(item: item, size: 40) }
                    VStack(alignment: .leading, spacing: 1) {
                        Text(f.title).font(SK.font(13, .heavy)).foregroundStyle(SK.ink).lineLimit(ax ? 3 : 1)
                        if owned { Text(session.draft.frame == f ? "Hanging" : "Owned").font(SK.font(11, .bold)).foregroundStyle(SK.muted) }
                        else if let item { HStack(spacing: 3) { JellyCoinIcon(size: 13); Text("\(item.price)").font(SK.font(11, .black)).foregroundStyle(SK.ink) } }
                    }
                    if ax { Spacer(minLength: 0) }
                }
                .padding(.horizontal, 8).frame(minHeight: 52).frame(maxWidth: ax ? .infinity : nil, alignment: .leading)
                .background(Capsule().fill(session.draft.frame == f ? SK.honey : Color.white.opacity(0.92)))
            }
            .buttonStyle(.plain)
            .accessibilityLabel(owned ? "\(f.title) frame" : "\(f.title) frame, \(item?.price ?? 0) JellyCoins")
            .accessibilityHint(owned ? "Puts this frame on your picture." : "You do not own it yet. Opens the Shop on the picture frames.")
            .accessibilityValue(session.draft.frame == f ? "Hanging" : owned ? "Owned" : "Not owned")
            .accessibilityAddTraits(session.draft.frame == f ? .isSelected : [])
            .accessibilityIdentifier("wall-edit-frame-\(f.rawValue)")
        }
        return Group {
            if ax { VStack(spacing: 6) { chips } }
            else { ScrollView(.horizontal, showsIndicators: false) { HStack(spacing: 8) { chips } }.frame(maxWidth: .infinity) }
        }
    }

    private var photoActions: some View {
        stack {
            PhotoActionButton(title: "Change photo", symbol: "photo.on.rectangle", prominent: false) { care.wallAlbumOpen = true }
                .accessibilityHint("Opens your album to pick another photo for this picture.")
                .accessibilityIdentifier("wall-edit-change-photo")
            if session.original != nil {
                PhotoActionButton(title: "Take down", symbol: "trash", prominent: false) { confirmTakeDown = true }
                    .accessibilityHint("Takes the picture off the wall. You will be asked to confirm.")
                    .accessibilityIdentifier("wall-edit-take-down")
            }
        }
    }

    private var finishActions: some View {
        Group {
            if ax {
                VStack(spacing: 6) {
                    PhotoActionButton(title: "Done", symbol: "checkmark", prominent: true) { care.finishWallEdit(save: true) }
                        .accessibilityHint("Hangs the picture on the wall as it is now.").accessibilityIdentifier("wall-edit-done")
                    PhotoActionButton(title: "Cancel", symbol: "xmark", prominent: false) { care.finishWallEdit(save: false) }
                        .accessibilityHint("Closes without changing the wall.").accessibilityIdentifier("wall-edit-cancel")
                }
            } else {
                HStack(spacing: 8) {
                    PhotoActionButton(title: "Cancel", symbol: "xmark", prominent: false) { care.finishWallEdit(save: false) }
                        .accessibilityHint("Closes without changing the wall.").accessibilityIdentifier("wall-edit-cancel")
                    PhotoActionButton(title: "Done", symbol: "checkmark", prominent: true) { care.finishWallEdit(save: true) }
                        .accessibilityHint("Hangs the picture on the wall as it is now.").accessibilityIdentifier("wall-edit-done")
                }
            }
        }
    }

    private func chip(_ title: String, symbol: String, selected: Bool, enabled: Bool = true, hint: String, _ action: @escaping () -> Void) -> some View {
        Button { AudioHub.shared.uiTap(); action() } label: {
            HStack(spacing: 5) {
                Image(systemName: symbol).font(.system(size: 13, weight: .heavy))
                Text(title).font(SK.font(14, .heavy)).lineLimit(ax ? 2 : 1).minimumScaleFactor(ax ? 1 : 0.8)
            }
            .foregroundStyle(SK.ink.opacity(enabled ? 1 : 0.4)).padding(.horizontal, 12).frame(minHeight: 44)
            .background(Capsule().fill(selected ? SK.honey : Color.white.opacity(0.92)))
        }
        .buttonStyle(.plain).disabled(!enabled)
        .accessibilityLabel(title == "Move" ? "Move and size" : "Photo inside the frame")
        .accessibilityHint(hint)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// Capture aids for the wall picture's flow (dev arguments only, never in an App Store archive): `-WallSeedPhotos <dir>` copies those pictures into the album, `-GrantFrames wood,gold|all`
/// owns frames without paying, `-WallFlow album` opens the album as the Bag does, `-AlbumViewFirst 1` opens the first photo's viewer, `-WallEdit 1 [-WallEditPhoto <path>] [-WallEditMode photo]`
/// opens the editor, `-StoreScroll frames` opens the Shop scrolled to the frames.
enum WallDemo {
    @MainActor static func prepare(store: StoreBook, defaults d: UserDefaults = .standard) {
        guard DevArgs.enabled else { return }
        if let g = d.string(forKey: "GrantFrames") {
            for f in WallFrame.allCases where g == "all" || g.split(separator: ",").contains(Substring(f.rawValue)) { store.grant("frame-\(f.rawValue)") }
        }
        if let dir = d.string(forKey: "WallSeedPhotos") {
            let fm = FileManager.default
            try? fm.createDirectory(at: PhotoAlbum.folder, withIntermediateDirectories: true)
            for u in ((try? fm.contentsOfDirectory(at: URL(fileURLWithPath: dir), includingPropertiesForKeys: nil)) ?? []).sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) where ["jpg", "jpeg"].contains(u.pathExtension.lowercased()) {
                let to = PhotoAlbum.folder.appending(path: u.lastPathComponent)
                if !fm.fileExists(atPath: to.path) { try? fm.copyItem(at: u, to: to) }
            }
            PhotoAlbum.shared.reload()
        }
        if d.string(forKey: "StoreScroll") == "frames" { ShopTab.scrollToFrames = true }
    }

    @MainActor static func run(model: MelonModel, defaults d: UserDefaults = .standard) async {
        guard DevArgs.enabled else { return }
        let care = model.care
        switch d.string(forKey: "WallFlow") {
        case "album": try? await Task.sleep(nanoseconds: 2_500_000_000); care.wallAlbumOpen = true          // as the Bag's "Hang a picture" does
        case "shoprequest": try? await Task.sleep(nanoseconds: 2_500_000_000); care.wallShopRequest = true          // as the album's "Get a frame" does
        case "hangfirst": try? await Task.sleep(nanoseconds: 2_500_000_000); if let u = PhotoAlbum.shared.items.first { care.hangFromAlbum(u) }          // as the album's "Hang on wall" does
        default: break
        }
        if d.integer(forKey: "WallEdit") != 0 {
            try? await Task.sleep(nanoseconds: 2_500_000_000)
            let photo = d.string(forKey: "WallEditPhoto").map { URL(fileURLWithPath: $0) }
            if let why = care.beginWallEdit(photo: photo) { NSLog("[wall] editor refused: %@", why) }
            if d.string(forKey: "WallEditMode") == "photo" { care.wallEdit?.photoMode = true }
            if let z = d.object(forKey: "WallEditZoom") as? Double { care.wallEditSetZoom(Float(z)) }
            if let c = d.string(forKey: "WallEditPan")?.split(separator: ",").compactMap({ Float($0) }), c.count == 2 { care.wallEditPan(shareX: c[0], shareY: c[1]) }
        }
    }
}
