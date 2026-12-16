//
//  CoachTokens.swift
//  The ONE set of numbers every tutorial card, tip and hint is drawn with (spec: the tutorial3 SPEC.md). Nothing else in the app may hold a card radius, padding, font or colour for a coach card.
//  Apple basis: concentric corners (inner radius = outer radius - padding), continuous corners, 44 pt tap targets, a solid fill (no Liquid Glass) over the game view.
//

import SwiftUI

enum Coach {
    // MARK: shape
    /// The card's corner radius (continuous).
    static let cardRadius: CGFloat = 24
    /// The card's padding on every side.
    static let inset: CGFloat = 16
    /// Concentric rule: an element inside a container with `outer` radius, `inset` points in from its edge, has radius outer - inset (never below 0).
    static func innerRadius(outer: CGFloat = cardRadius, inset: CGFloat = Coach.inset) -> CGFloat { max(outer - inset, 0) }
    /// Space between the parts inside a card.
    static let spacing: CGFloat = 12
    static let minTap: CGFloat = 44
    /// Where a low card starts on a portrait phone: right of the left rail (16 margin + 62 rail + 14).
    /// A title or line never ends on a single word alone: the last space is a no-break space (the spoken / test label stays the plain text).
    static func noOrphan(_ s: String) -> String {
        guard let i = s.lastIndex(of: " ") else { return s }
        var t = s; t.replaceSubrange(i...i, with: "\u{00A0}"); return t
    }
    static let railClear: CGFloat = 92
    /// The icon disc in a header and in a row.
    static let disc: CGFloat = 40

    // MARK: colour (solid: a coach card is content-layer UI over the game, never glass)
    static let fill = SK.cream
    static let ink = SK.ink
    static let muted = SK.muted
    static let accent = SK.pinkStrong
    static let shadow = Color(hex: 0x5A3A2A).opacity(0.3)
    static let dim = Color(red: 0.16, green: 0.10, blue: 0.08).opacity(0.58)

    // MARK: type (all follow Dynamic Type through SK.font)
    static func title() -> Font { SK.font(21, .black) }          // (21: "Care, dress-up and / more are in here." takes two lines in the 240 pt sideways card of the smallest phone)
    static func body() -> Font { SK.font(15, .bold) }
    static func caption() -> Font { SK.font(14, .bold) }
    static func button() -> Font { SK.font(17, .heavy) }
    static func chip() -> Font { SK.font(15, .heavy) }

    // MARK: spotlight
    /// Space between a control and its ring (the ring is concentric with the control: its radius is the control's plus this).
    static let ringGap: CGFloat = 6
    static let ringWidth: CGFloat = 3
    /// Distance from the ring to the card (the 12 pt pointer stands in it).
    static let cardGap: CGFloat = 20

    // MARK: width
    static func width(_ size: CGSize) -> CGFloat {
        let landscape = size.width > size.height * 1.2
        return landscape ? min(size.width * 0.42, 380) : min(size.width - 2 * inset, 340)
    }
    static let wideWidth: CGFloat = 640
    /// The tip / tutorial card's width in WINDOW points: `width` on iPhone; on iPad the same design width times `padScale` (the card is laid out at the phone width and drawn bigger, see CoachCard).
    static func cardWidth(_ size: CGSize, scale: CGFloat? = nil, isPad: Bool = HUDLayout.isPad) -> CGFloat { isPad ? min(width(size) * (scale ?? padScale), size.width - 2 * inset) : width(size) * (scale ?? 1) }
    /// The intro card on an iPad: 380 pt of design width (the care lines sit in two columns on one line each), drawn `padScale` times bigger (570 pt on the 13-inch, 475 on the mini).
    static func introWidth(_ size: CGSize, scale: CGFloat? = nil, isPad: Bool = HUDLayout.isPad) -> CGFloat { isPad ? min(380 * (scale ?? padScale), size.width - 2 * inset) : width(size) * (scale ?? 1) }
    static let compactWideWidth: CGFloat = 560          // (the iPhone-sideways intro card's design width: narrow enough to stand between the top pills at its smallest scale)
    static func cardWideWidth(_ size: CGSize, scale: CGFloat? = nil, compact: Bool = false, isPad: Bool = HUDLayout.isPad) -> CGFloat { isPad ? min(wideWidth * (scale ?? padScale), size.width - 2 * inset) : (compact ? compactWideWidth : wideWidth) * (scale ?? 1) }
    /// The iPad scale of a floating card (1 on iPhone): HUDLayout.padCardScale of the measured window (UI/PadFit.swift).
    static var padScale: CGFloat { HUDLayout.padCardScale(size: HUDLayout.padWindowSize) }
}

/// A control's outline: what the ring has to be concentric with.
enum CoachShape: Equatable {
    case capsule          // radius = half the shorter side (circles are capsules)
    case rounded(CGFloat)
    func radius(for r: CGRect) -> CGFloat {
        switch self {
        case .capsule: return min(r.width, r.height) / 2
        case .rounded(let v): return min(v, min(r.width, r.height) / 2)
        }
    }
}

/// A spotlighted control: its frame in window points and its shape. The ring and the touch hole are the control grown by `Coach.ringGap` (radius grows with it, so ring and control stay concentric).
struct CoachSpot: Equatable {
    var rect: CGRect
    var shape: CoachShape = .capsule
    var controlRadius: CGFloat { shape.radius(for: rect) }
    var hole: CGRect { rect.insetBy(dx: -Coach.ringGap, dy: -Coach.ringGap) }
    var holeRadius: CGFloat { controlRadius + Coach.ringGap }
    var holePath: Path { Path(roundedRect: hole, cornerRadius: holeRadius, style: .continuous) }
    func contains(_ p: CGPoint) -> Bool { holePath.contains(p) }
    var controlPath: Path { Path(roundedRect: rect, cornerRadius: controlRadius, style: .continuous) }
    /// Pure geometry: which fixed controls are drawn dimmed again inside `hole` (those that touch it, but never the step's own target or a control that holds the target).
    static func dimmedControls(_ controls: [CoachSpot], hole: CoachSpot, target: CoachSpot?) -> [CoachSpot] {
        controls.filter { c in
            guard c.rect.intersects(hole.hole) else { return false }
            if let t = target, c.rect.insetBy(dx: -1, dy: -1).contains(t.rect) { return false }
            return true
        }
    }
}

/// The pointer: tip up or down.
struct CoachPointer: SwiftUI.Shape {
    var up: Bool
    func path(in r: CGRect) -> Path {
        var p = Path()
        if up { p.move(to: CGPoint(x: r.minX, y: r.maxY)); p.addLine(to: CGPoint(x: r.midX, y: r.minY)); p.addLine(to: CGPoint(x: r.maxX, y: r.maxY)) }
        else { p.move(to: CGPoint(x: r.minX, y: r.minY)); p.addLine(to: CGPoint(x: r.midX, y: r.maxY)); p.addLine(to: CGPoint(x: r.maxX, y: r.minY)) }
        p.closeSubpath()
        return p
    }
}

/// The primary button: ONE view for the tour's "Show me how", every tip's "Got It" and the forfeit sheet's button.
struct CoachButton: View {
    let title: String
    var label: String? = nil
    var hint: String? = nil
    let id: String
    var fill = false          // the full width of its container (the intro card's button row)
    var fontSize: CGFloat? = nil
    var hPad: CGFloat = 18
    var minHeight: CGFloat = Coach.minTap
    /// A compact card draws a shorter capsule than the 44 pt tap area (the area overflows the drawing, above and below). nil = the capsule is the tap area (every other card).
    var drawnHeight: CGFloat? = nil
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            if let drawn = drawnHeight, drawn < minHeight {
                Text(title).font(fontSize.map { SK.font($0, .heavy) } ?? Coach.button()).foregroundStyle(.white).lineLimit(1).minimumScaleFactor(0.7)
                    .padding(.horizontal, hPad).frame(maxWidth: fill ? .infinity : nil, minHeight: drawn)
                    .background(Capsule().fill(Coach.accent))
                    .frame(minHeight: minHeight)
                    .contentShape(Rectangle())
                    .padding(.vertical, -(minHeight - drawn) / 2)
            } else {
            Text(title).font(fontSize.map { SK.font($0, .heavy) } ?? Coach.button()).foregroundStyle(.white).lineLimit(1).minimumScaleFactor(0.7)
                .padding(.horizontal, hPad).frame(maxWidth: fill ? .infinity : nil, minHeight: minHeight)
                .background(Capsule().fill(Coach.accent))
                .contentShape(Capsule())
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label ?? title).accessibilityHint(hint ?? "").accessibilityIdentifier(id)
    }
}

/// Kept for the callers that already use the old name (the forfeit sheet); it IS the one primary button.
typealias TourCapsuleButton = CoachButton

/// Skip: a small capsule on every tutorial card. Visible height 32, hit area 44 x 44.
struct CoachSkipChip: View {
    var id = "tutorial-skip"
    var minWidth: CGFloat = 0
    var fontSize: CGFloat? = nil          // (the intro card and a narrow card's button row: the same label size as the primary button)
    var height: CGFloat = 32          // the intro card's row draws it as tall as the primary button (44)
    var label = "Skip"
    var icon: String? = "forward.fill"
    var hint = "Skips the tutorial"
    /// The "Disable Helpers?" No: as wide and tall as the Yes pill beside it (fills its half of the row).
    var fill = false
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Text(label).font(fontSize.map { SK.font($0, .heavy) } ?? Coach.chip()).lineLimit(1).minimumScaleFactor(0.8)
                if let icon { Image(systemName: icon).font(.system(size: 10, weight: .bold)).accessibilityHidden(true) }
            }
            .foregroundStyle(Coach.ink).padding(.horizontal, fill ? 18 : 10).frame(minWidth: minWidth, maxWidth: fill ? .infinity : nil, minHeight: height)
            .background(Capsule().fill(Color.white.opacity(0.95)))
            .overlay(Capsule().strokeBorder(Coach.muted.opacity(0.45), lineWidth: 1.2))
            .frame(minWidth: Coach.minTap, minHeight: Coach.minTap)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label).accessibilityHint(hint).accessibilityIdentifier(id)
    }
}

/// Progress dots: one per chapter, the current one filled.
struct CoachDots: View {
    let current: Int          // 1-based
    let count: Int
    var body: some View {
        HStack(spacing: 6) {
            ForEach(1...max(count, 1), id: \.self) { i in
                let on = i == current
                Circle().fill(on ? Coach.accent : Coach.fill).frame(width: 9, height: 9)
                    .overlay(Circle().strokeBorder(on ? Coach.accent : Coach.muted.opacity(0.7), lineWidth: 1.5))
            }
        }
        .accessibilityElement(children: .ignore).accessibilityLabel("Step \(current) of \(count)")
    }
}

/// The dim with the hole and the ring. The ring is concentric with the control (`CoachSpot`); the pulse grows it from the same centre.
struct CoachSpotlight: View {
    let spot: CoachSpot?
    var pulse = true
    var dimmed: [CoachSpot] = []          // (fixed controls the hole overlaps: tinted again so only the room and the Jelmiko are lit)
    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: !pulse)) { tl in
            let k = pulse ? 0.5 + 0.5 * sin(tl.date.timeIntervalSinceReferenceDate * 3.2) : 0.5
            Canvas { ctx, sz in
                guard let spot else { ctx.fill(Path(CGRect(origin: .zero, size: sz)), with: .color(Coach.dim)); return }
                var p = Path(CGRect(origin: .zero, size: sz))
                p.addPath(spot.holePath)
                ctx.fill(p, with: .color(Coach.dim), style: FillStyle(eoFill: true))
                if !dimmed.isEmpty {
                    ctx.drawLayer { l in
                        l.clip(to: spot.holePath)
                        for d in dimmed { l.fill(d.controlPath, with: .color(Coach.dim)) }
                    }
                }
                let grow = 3 * k
                let ring = spot.hole.insetBy(dx: -grow, dy: -grow)
                ctx.stroke(Path(roundedRect: ring, cornerRadius: spot.holeRadius + grow, style: .continuous), with: .color(.white.opacity(0.55 + 0.4 * k)), lineWidth: Coach.ringWidth)
            }
        }
        .allowsHitTesting(false).accessibilityHidden(true)
    }
}


/// THE pop-up look, one place for every card in the game (owner 12-12: "make them glow so it stands out", "across the board").
/// Glow = a soft honey halo OUTSIDE the card (no layout size, static; one gentle swell when the card appears, none with Reduce Motion) + a thin honey edge inside its bounds.
/// Scrim = the dim behind an ordinary pop-up. The tour keeps its own `Coach.dim` (it has the spotlight hole). Set `scrimOpacity` to 0 for glow only.
enum Popup {
    static let glow = SK.honey
    static let glowRadius: CGFloat = 12
    static let glowOpacity: Double = 0.85
    static let glowEdge: CGFloat = 1.5
    static let glowSwell: Double = 1.35          // (the halo starts this much stronger and settles in 1 s)
    static let scrimColor = Color(red: 0.16, green: 0.10, blue: 0.08)          // (the tour's dim colour family)
    static let scrimOpacity: Double = 0.32
}

private struct PopupGlowModifier: ViewModifier {
    let cornerRadius: CGFloat
    let enabled: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var boost: Double = 1
    func body(content: Content) -> some View {
        if !enabled { content } else {
            content
                .background(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous).fill(Popup.glow).opacity(Popup.glowOpacity * boost).blur(radius: Popup.glowRadius).allowsHitTesting(false))
                .overlay(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous).strokeBorder(Popup.glow.opacity(0.9), lineWidth: Popup.glowEdge).allowsHitTesting(false))
                .onAppear {
                    guard !reduceMotion else { return }
                    boost = Popup.glowSwell
                    withAnimation(.easeOut(duration: 1.0)) { boost = 1 }
                }
        }
    }
}

extension View {
    /// The shared pop-up glow. Apply AFTER the card's own background / clip shape, with the card's corner radius (continuous). Adds no layout size. `enabled: false` = nothing.
    func popupGlow(cornerRadius: CGFloat, enabled: Bool = true) -> some View { modifier(PopupGlowModifier(cornerRadius: cornerRadius, enabled: enabled)) }
}

/// The shared dim behind a pop-up. `catchesTouches: false` = never takes a touch (the tip window passes taps through on purpose); `true` = it also eats taps outside the card (custom cards that have no tap-outside of their own;
/// attach `.onTapGesture` to it yourself to keep their dismissal). Covers the whole screen incl. safe areas; fades with the card (no fade with Reduce Motion): use `.transition(PopupScrim.transition(motion:))`.
struct PopupScrim: View {
    var catchesTouches = false
    var opacity: Double = Popup.scrimOpacity
    /// True (every use but one): VoiceOver skips the dim. False: a caller that makes the scrim a "Close" button gives it its own label / traits / identifier.
    var hiddenFromAccessibility = true
    var body: some View {
        Popup.scrimColor.opacity(opacity).ignoresSafeArea().allowsHitTesting(catchesTouches).accessibilityHidden(hiddenFromAccessibility)
    }
    static func transition(motion: Bool) -> AnyTransition { motion ? .opacity : .identity }
}
