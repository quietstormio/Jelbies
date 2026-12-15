//
//  TipCards.swift
//  The first-time tip card (model: TipBook.swift). The card is drawn in its own pass-through window above everything (the room, a Town screen, a sheet, the Jelly Spring), so one
//  view serves every screen and never needs a host inside them; only the card takes touches. A tap anywhere else dismisses it AND still reaches what it hit (a window-level recognizer
//  that never cancels touches). Look: a CoachCard (Tutorial/CoachCard.swift), the same card the tutorial steps use.
//

import SwiftUI
import UIKit

/// Where a card stands. `top`: over the room / park / bath, under the top row (`below` = points under the safe top). `bottom`: on a full-screen UI, `lift` points above the screen's bottom edge
/// (the pinned bar's top - 12; nil = above the home indicator), `pointer` = a 22 x 12 pointer down at that x.
struct TipPlace: Equatable {
    enum Kind { case top, bottom }
    var kind: Kind
    var offset: CGFloat = 62
    var faces = false
    var pointerX: CGFloat? = nil
    var lift: CGFloat? = nil          // (iPad landscape, bottom cards: the card's bottom edge this far above the screen bottom, instead of the corner spot)

    static func of(_ id: String) -> TipPlace {
        switch id {
        case "park": return TipPlace(kind: .top, offset: 114)
        case "camp": return TipPlace(kind: .top, offset: 116)
        case "clean": return TipPlace(kind: .top, offset: 62)
        case "feed", "tricks", "book", "dress", "play", "powerup": return TipPlace(kind: .top, offset: 62, faces: true)
                case "spring": return TipPlace(kind: .bottom, offset: 99)
        case "race", "volley": return TipPlace(kind: .bottom, offset: 110)
        case "show": return TipPlace(kind: .bottom, offset: 108)
        case "styles": return TipPlace(kind: .bottom, offset: 160, pointerX: 170)          // (placed from the Styles row's own frame: see TipOverlay.placed)
        case "trophies": return TipPlace(kind: .bottom, offset: 238, pointerX: 70)
        default: return TipPlace(kind: .bottom, offset: -1)          // town, shop: above the home indicator
        }
    }
}

enum TipPlacement {
    static func width(_ size: CGSize) -> CGFloat {
        let phone = size.width > size.height * 1.2 ? min(size.width * 0.34, 340) : min(size.width - 32, 340)
        return HUDLayout.isPad ? min(phone * Coach.padScale, size.width - 32) : phone          // iPad: drawn bigger by CoachCard, so the window-point width grows with it
    }

    /// The card's origin x and top y (card height `h` for the keep-off check; nil = every spot covers a face: wait). Pure, so tests can run it.
    static func origin(_ place: TipPlace, size: CGSize, safe: UIEdgeInsets, heads: [CGPoint], h: CGFloat, avoidMap: [CGRect] = []) -> CGPoint? {
        let landscape = size.width > size.height * 1.2
        let w = width(size)
        func covers(_ r: CGRect) -> Bool { heads.contains { r.insetBy(dx: -40, dy: -50).contains($0) } || avoidMap.contains { $0.intersects(r) } }
        switch (place.kind, landscape) {
        case (.top, false):
            var y = GameMessageLayout.top(safeTop: safe.top, portrait: true)          // the message bar's band: top left, under the top-left control (UI/GameMessageCenter.swift)
            if !HUDLayout.isPad { y = max(y, safe.top + 72) }          // (a phone: the same gap under the top pills as the race coach card, which stands 72 pt under the safe top)
            var xs: [CGFloat] = [GameMessageLayout.margin, (size.width - w) / 2, size.width - w - 16]
            if !HUDLayout.isPad { xs = [(size.width - w) / 2, GameMessageLayout.margin, size.width - w - 16] }          // (a phone: centred like the race / volleyball / Show coach cards, equal gaps either side; the corners only when a head is under it)
            xs = xs.map { max($0, 8) }
            if !place.faces { return CGPoint(x: xs[0], y: y) }
            return xs.first { !covers(CGRect(x: $0, y: y, width: w, height: h)) }.map { CGPoint(x: $0, y: y) }
        case (.top, true):
            let y = GameMessageLayout.top(safeTop: safe.top, portrait: false)
            let left = GameMessageLayout.left(safeLeft: safe.left), right = size.width - max(safe.right, 40) - 20 - w
            let order: [CGFloat] = [left, right]          // the message bar's corner first; the far side only when a head is under it
            if !place.faces { return CGPoint(x: order[0], y: y) }
            return order.first { !covers(CGRect(x: $0, y: y, width: w, height: h)) }.map { CGPoint(x: $0, y: y) }
        case (.bottom, false):
            let bottom = size.height - (place.offset < 0 ? safe.bottom + 12 : place.offset)
            return CGPoint(x: (size.width - w) / 2, y: bottom - h)
        case (.bottom, true):
            let bottom = size.height - (place.lift ?? (safe.bottom + 12))
            let x = size.width - max(safe.right, 40) - 20 - w
            let c = CGPoint(x: x, y: bottom - h)
            if !avoidMap.isEmpty, covers(CGRect(origin: c, size: CGSize(width: w, height: h))) {
                let left = CGPoint(x: max(safe.left, 0) + 20, y: bottom - h)
                if !covers(CGRect(origin: left, size: CGSize(width: w, height: h))) { return left }
            }
            return c
        }
    }
}

/// The card itself: a CoachCard (Tutorial/CoachCard.swift), the same view the tutorial steps are drawn with.
struct TipCardView: View {
    let card: TipCard
    let width: CGFloat
    var pointerX: CGFloat? = nil
    var maxHeight: CGFloat? = nil
    var onGotIt: () -> Void

    var body: some View {
        CoachCard(symbol: card.symbol, title: card.title, text: card.body, button: "Got It", buttonID: "tip-got-it", buttonHint: "Hides this tip",
                  onButton: { AudioHub.shared.uiTap(); onGotIt() }, onDisable: { TipBook.shared.disableHelpers() },
                  pointer: pointerX.map { (up: false, x: $0) }, width: width, maxHeight: maxHeight, identifier: "tip-\(card.id)", padScaled: true)
    }
}

// MARK: the window

/// A clear window that only the card answers to.
final class TipWindow: UIWindow {
    nonisolated deinit {}          // (not an isolated deinit: it aborts on the iOS 26.2 runtime, see RoomSwitchTeardownTests)
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        let b = TipBook.shared
        MainActor.assumeIsolated { TipWindowHost.refreshCardFrame() }
        guard b.swallows(point) else { return nil }          // only the card answers; everything else falls through to the game
        if b.shown == nil { return self }          // just dismissed: the spot eats the touch, nothing under it receives it
        return super.hitTest(point, with: event) ?? self
    }
}

/// The overlay's content: the current card, placed for the screen's size.
struct TipOverlay: View {
    private let book = TipBook.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotionEnv
    private var motion: Bool { !(reduceMotionEnv || A11ySettings.shared.reduceMotion) }

    var body: some View {
        GeometryReader { geo in
            let safe = TipWindowHost.safeInsets
            ZStack(alignment: .topLeading) {
                Color.clear
                if let id = book.shown, let card = TipBook.card(id) {
                    if Popup.scrimOpacity > 0 {          // a light scrim behind the tip card (the tour dims on its own); never takes a touch (the window answers only to the card)
                        PopupScrim().transition(PopupScrim.transition(motion: motion))
                    }
                    placed(card, size: geo.size, safe: safe)
                        .transition(motion ? .opacity.combined(with: .offset(y: 8)) : .opacity)
                }
            }
            .frame(width: geo.size.width, height: geo.size.height, alignment: .topLeading)
            .animation(.easeOut(duration: 0.25), value: book.current)
        }
        .ignoresSafeArea()
    }

    /// Where the card stands now: the "styles" and "trophies" cards sit just above the row / card they point at (its frame is published by it), the pointer on its middle.
    static func standing(_ card: TipCard, place: TipPlace, size: CGSize, w: CGFloat, landscape: Bool) -> (TipPlace, CGFloat?) {
        var place = place
        var pointer = place.pointerX
        if card.id == "styles", !landscape, TipWindowHost.stylesFrame.height > 0 {
            let r = TipWindowHost.stylesFrame
            place.offset = max(size.height - r.minY + 14, 100)
            pointer = r.midX - (size.width - w) / 2
        }
        if card.id == "trophies", !landscape, TipWindowHost.trophiesFrame.height > 0 {          // (the card stands just above the Trophies card, its pointer on that card's middle: in the gap, clear of every text)
            let r = TipWindowHost.trophiesFrame
            place.offset = max(size.height - r.minY + 14, 100)
            pointer = r.midX - (size.width - w) / 2
        }
        if card.id == "show", HUDLayout.isPad, min(size.width, size.height) >= 700 {
            let r = TipWindowHost.showBarFrame          // (published by the Enter bar: the card's bottom edge stands 16 pt above it, whatever the page scale)
            place.offset = r.height > 0 ? max(size.height - r.minY + 16, 108) : 156
            if landscape { place.lift = place.offset }
        }          // (iPad window: the lobby page fills it and its "Enter Jelly Show" bar stands up to ~145 pt above the bottom; the card sits clear above it, never over the button)
        return (place, pointer)
    }

    private func placed(_ card: TipCard, size: CGSize, safe: UIEdgeInsets) -> some View {
        let place = TipPlace.of(card.id)
        let w = TipPlacement.width(size)
        let landscape = size.width > size.height * 1.2
        let h: CGFloat = 200 * (HUDLayout.isPad ? Coach.padScale : 1)          // (the keep-off check's guess of the card's height; the card is drawn padScale times bigger on iPad)
        return TimelineView(.periodic(from: .now, by: 0.5)) { _ in
            let (place, pointer) = Self.standing(card, place: place, size: size, w: w, landscape: landscape)
            let heads = TipWindowHost.heads(size: size, wanted: place.faces)
            let baseOrigin = TipPlacement.origin(place, size: size, safe: safe, heads: heads, h: h, avoidMap: TipWindowHost.mapButtons(card.id, size: size))
                ?? TipPlacement.origin(TipPlace(kind: place.kind, offset: place.offset), size: size, safe: safe, heads: [], h: h) ?? .zero
            let origin = card.id == "spring" ? (TipWindowHost.springSlot.map { CGPoint(x: max($0.midX - w / 2, 8), y: $0.maxY - h) } ?? baseOrigin) : baseOrigin
            let room = place.kind == .bottom ? origin.y + h - safe.top - 8 : size.height - origin.y - max(safe.bottom, 8) - 12
            let view = TipCardView(card: card, width: w, pointerX: landscape ? nil : pointer, maxHeight: max(room, 160)) { TipBook.shared.dismiss() }
                .background(GeometryReader { g in Color.clear.preference(key: TipFrameKey.self, value: g.frame(in: .global)) })
                .background(TipFrameProbe())
                .onPreferenceChange(TipFrameKey.self) { if $0.width > 0, $0.height > 0 { TipBook.shared.cardFrame = $0 } }          // (never a zero frame while the card is up: the swap to "Disable Helpers?" reported one, so the tip window let the next tap, on No, through to the screen behind)
                .onPreferenceChange(CoachButtonFrameKey.self) { TipBook.shared.gotItFrame = $0 }
                .onAppear { TipBook.shared.passThrough = landscape && card.id == "town" }
            Group {
                if place.kind == .bottom {          // stands on its bar: the bottom edge is fixed, the card grows upward
                    view.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
                        .padding(.leading, origin.x).padding(.bottom, size.height - (origin.y + h))
                } else {
                    view.padding(.leading, origin.x).padding(.top, origin.y)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                }
            }
            .animation(.easeOut(duration: 0.2), value: origin.x)
        }
    }
}

/// The card's live frame in window points, read from the real view when asked. The SwiftUI preference above only reports on a CHANGE and can report a stale or zero frame (the window is made the first time a
/// screen asks for a card, and over a sheet the first report was zero): a zero card frame made the tip window pass the "Got It" touch to the sheet beneath, which then dismissed itself. Every touch decision
/// (TipWindow.hitTest, the tap-outside recognizer) calls `TipWindowHost.refreshCardFrame()` first, so it never depends on a cached value.
private struct TipFrameProbe: UIViewRepresentable {
    func makeUIView(context: Context) -> TipProbeView { let v = TipProbeView(); TipWindowHost.probe = v; return v }
    func updateUIView(_ v: TipProbeView, context: Context) { TipWindowHost.probe = v }
    static func dismantleUIView(_ v: TipProbeView, coordinator: ()) { if TipWindowHost.probe === v { TipWindowHost.probe = nil } }
}
final class TipProbeView: UIView {
    nonisolated deinit {}          // (not an isolated deinit: it aborts on the iOS 26.2 runtime, see RoomSwitchTeardownTests)
    override init(frame: CGRect) { super.init(frame: frame); isUserInteractionEnabled = false; backgroundColor = .clear }
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }
    var windowFrame: CGRect { window == nil ? .zero : convert(bounds, to: nil) }
}

private struct TipFrameKey: PreferenceKey {
    static let defaultValue: CGRect = .zero
    static func reduce(value: inout CGRect, nextValue: () -> CGRect) { value = nextValue() }
}

/// Owns the window and the tap-outside recognizer.
@MainActor
enum TipWindowHost {
    private static var window: TipWindow?
    private static var recognizer: TipTapRecognizerTarget?
    /// The game (set by GameScreen): where the Jelmiko's heads are, for the keep-off check.
    static weak var care: GameCare?
    /// The probe behind the card on screen (nil when no card is drawn).
    static weak var probe: TipProbeView?
    /// Brings `TipBook.cardFrame` up to the card's real frame (see TipFrameProbe).
    @MainActor static func refreshCardFrame() {
        guard TipBook.shared.current != nil, let f = probe?.windowFrame, f.width > 0, f.height > 0, f != TipBook.shared.cardFrame else { return }
        TipBook.shared.cardFrame = f
    }
    /// Town-screen buttons a landscape card must not cover (set by the Town screens; empty elsewhere).
    static var landscapeMapButtons: [String: [CGRect]] = [:]
    /// The Jelly Spring on iPad: the free band (window points) where the "spring" card may stand, set by the Spring page (nil elsewhere and on iPhone: the card keeps its own place). The card stands centred in it, its bottom on the band's bottom.
    static var springSlot: CGRect?
    /// The Profile's Styles row in window points (published by the row; the "styles" card stands on it).
    static var stylesFrame: CGRect = .zero
    static var showBarFrame: CGRect = .zero          // (iPad: the Jelly Show lobby's Enter bar, global frame; zero when it is not up)
    /// The Profile's Trophies card in window points (published by the card; the "trophies" card stands on it).
    static var trophiesFrame: CGRect = .zero

    static var safeInsets: UIEdgeInsets { (UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap(\.windows).first { $0.isKeyWindow && !($0 is TipWindow) })?.safeAreaInsets ?? .zero }

    static func mapButtons(_ id: String, size: CGSize) -> [CGRect] { landscapeMapButtons[id] ?? [] }

    /// Every head on the stage in window points (room only: the Park / Camp / bath use other cameras and keep the card at the top, clear of their row).
    static func heads(size: CGSize, wanted: Bool) -> [CGPoint] {
        guard wanted, let care, !care.tripActive, !care.bath.active else { return [] }
        return ([care.headWorld] + care.bubbleHub.heads.filter { $0.key > 0 }.map(\.value)).compactMap { ThoughtBubbleView.project($0, size: size, focus: care.focus.blend) }
    }

    /// Makes the window (once) and installs the tap-outside recognizer on the game's key window.
    static func install() {
        guard window == nil else { return }
        guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first(where: { $0.activationState == .foregroundActive }) ?? UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first else { return }
        let w = TipWindow(windowScene: scene)
        w.windowLevel = .normal + 5
        w.backgroundColor = .clear
        let host = UIHostingController(rootView: TipOverlay())
        host.view.backgroundColor = .clear
        w.rootViewController = host
        w.isHidden = false
        window = w
        if let key = scene.windows.first(where: { !($0 is TipWindow) && $0.isKeyWindow }) ?? scene.windows.first(where: { !($0 is TipWindow) }) {
            let t = TipTapRecognizerTarget()
            let r = UITapGestureRecognizer(target: t, action: #selector(TipTapRecognizerTarget.tapped(_:)))
            r.cancelsTouchesInView = false; r.delaysTouchesBegan = false; r.delaysTouchesEnded = false; r.delegate = t
            key.addGestureRecognizer(r)
            recognizer = t
        }
    }
}

final class TipTapRecognizerTarget: NSObject, UIGestureRecognizerDelegate {
    nonisolated deinit {}          // (not an isolated deinit: it aborts on the iOS 26.2 runtime, see RoomSwitchTeardownTests)
    @MainActor @objc func tapped(_ g: UITapGestureRecognizer) {
        guard g.state == .ended, TipBook.shared.shown != nil else { return }
        let p = g.location(in: nil)
        TipWindowHost.refreshCardFrame()
        let b = TipBook.shared
        if (b.passThrough ? b.gotItFrame : b.cardFrame).insetBy(dx: -2, dy: -2).contains(p) { return }
        TipBook.shared.dismiss()
    }
    func gestureRecognizer(_ g: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }
}

// MARK: screens register here

extension View {
    /// This view is the screen of tip `id`: it is "open" while it is up, and asks for the card `delay` seconds after it appears (when `ready`).
    func tipScreen(_ id: String, ready: Bool = true, delay: Double = 0) -> some View {
        modifier(TipScreenModifier(id: id, ready: ready, delay: delay))
    }
}

/// A zero-size view that stands for "the screen of tip `id` is up": drop it into a screen under the condition that makes it that screen (`if bath.phase == .soap { TipAnchor("clean", delay: 1) }`).
struct TipAnchor: View {
    let id: String
    var ready = true
    var delay: Double = 0
    init(_ id: String, ready: Bool = true, delay: Double = 0) { self.id = id; self.ready = ready; self.delay = delay }
    var body: some View { Color.clear.frame(width: 0, height: 0).allowsHitTesting(false).accessibilityHidden(true).tipScreen(id, ready: ready, delay: delay) }
}

private struct TipScreenModifier: ViewModifier {
    let id: String
    let ready: Bool
    let delay: Double
    func body(content: Content) -> some View {
        content
            .onAppear { TipBook.shared.screenOpened(id); TipWindowHost.install() }
            .onDisappear { TipBook.shared.screenClosed(id) }
            .task(id: ready) {
                guard ready else { return }
                if delay > 0 { try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000)) }
                if !Task.isCancelled { TipBook.shared.request(id) }
            }
    }
}
