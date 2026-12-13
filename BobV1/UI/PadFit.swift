//
//  PadFit.swift
//  iPad sizing for a FLOATING CARD / PANEL / PILL GROUP (a confirm card, the Sound panel, a tip card). One helper, built on the older iPad pieces. Everything here is a no-op on iPhone
//  (`HUDLayout.isPad` gates it), so the phone's pictures do not change.
//
//  WHICH TOOL
//    .padCard(...)            a floating card that is laid out at its PHONE design size (its own fixed width, its own fonts) and should be DRAWN bigger on iPad. Use it for a card that
//                             sits over the screen and is not a page: it grows by `HUDLayout.padCardScale(size:)` (about 1.25 on the 744 pt iPad mini, 1.5 on the 1032 pt 13-inch, 1 on a phone).
//                             It owns the outer frame: the modified view's layout bounds ARE the scaled size, so neighbours and the caller's alignment / padding see the real size (a bare
//                             `.scaleEffect` keeps the old bounds and the card ends up over its neighbours). Text stays crisp (vector, drawn at the scale), hit targets match what is drawn.
//    HUDLayout.padScale       the room HUD's own scale (rails, heart, pills; 1.1 to 1.3): numbers for things that are laid out in points on the HUD. Use it to know where the rails are
//                             (for example, to keep a panel clear of the left rail or the heart).
//    .padSheetSizing()        a real SHEET / full page on iPad (`.presentationSizing(.page)`); it is not for cards that float over the room.
//    padCardScale             the number itself, when a view has to scale its own insides (see CoachCard: the placement code works in window points, the card scales itself).
//
//  HOW TO CALL (card content must have its own fixed phone width: `.frame(width: 270)`; give `.padCard` the WINDOW size from a GeometryReader and, optionally, the free rectangle
//  the card may use; `scrolls` lets the content scroll inside the card when even scale 1 does not fit, with the shared soft edge fade)
//
//    1. Main menu "Start over?" (Start/MainMenuView.swift): `card.padCard(window: geo.size, centered: true)`; centred in the window on iPad, the phone's layout untouched.
//    2. Room Sound / Siri panels (GameScreen.swift): `panel.padCard(window: hud, free: <area right of the rail / above it>, maxShare: .init(0.5, 1), scrolls: true)`; the scale
//       drops one or two steps (1.25 -> 1.12 -> 1) before the panel scrolls; `HUDLayout.padScale` places it clear of the left rail and the heart.
//    3. Tip / tutorial card (Tutorial/CoachCard.swift): `PadScaled(scale: s) { card }`: the placement code keeps working in window points (it hands the card its WIDTH in window
//       points; the card lays itself out at width / s and draws at s).
//
//  The scale is chosen from the measured window (split view and Slide Over are fine: below 744 pt it falls toward 1), not from the device.
//

import SwiftUI

extension HUDLayout {
    /// Scale for a floating card / panel on iPad, from the window's SHORT side: 1.25 at 744 pt (iPad mini), 1.5 at 1032 pt (13-inch), 1 on an iPhone and toward 1 in a small split-view window.
    static func padCardScale(short: CGFloat) -> CGFloat {
        guard isPad, short > 0 else { return 1 }
        return min(1.5, max(1, 1.25 + (short - 744) / (1032 - 744) * 0.25))
    }
    static func padCardScale(size: CGSize) -> CGFloat { padCardScale(short: min(size.width, size.height)) }
    /// The window the card scales for when the caller has no GeometryReader (the game's measured HUD, else the screen).
    static var padWindowSize: CGSize { padSize }
}

/// One-child layout: the child is laid out in "phone points" (the proposal divided by `scale`), the layout reports the child's size times `scale`, and the child is placed at the
/// top-leading corner. The child must carry the matching `.scaleEffect(scale, anchor: .topLeading)` (use `PadScaled`).
struct PadCardLayout: Layout {
    var scale: CGFloat
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let c = subviews.first else { return .zero }
        let s = c.sizeThatFits(ProposedViewSize(width: proposal.width.map { $0 / scale }, height: proposal.height.map { $0 / scale }))
        return CGSize(width: s.width * scale, height: s.height * scale)
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: bounds.origin, anchor: .topLeading, proposal: ProposedViewSize(width: bounds.width / scale, height: bounds.height / scale))
    }
}

/// `content` laid out at its design size and drawn `scale` times bigger, with layout bounds equal to the drawn size. `scale` 1 is the content untouched.
struct PadScaled<Content: View>: View {
    let scale: CGFloat
    @ViewBuilder var content: () -> Content
    var body: some View {
        if scale == 1 { content() } else { PadCardLayout(scale: scale) { content().scaleEffect(scale, anchor: .topLeading) } }
    }
}

private struct PadCardModifier: ViewModifier {
    let window: CGSize
    let free: CGSize?
    let maxShare: CGSize
    let scrolls: Bool
    let centered: Bool
    var trailing = false

    func body(content: Content) -> some View {
        if !HUDLayout.isPad {
            content
        } else {
            let base = HUDLayout.padCardScale(size: window)
            let area = free ?? window
            let r = { (i: CGFloat) -> CGFloat in base + (1 - base) * i / 5 }          // five equal steps from the full scale down to 1: the card shrinks just enough to fit before it ever scrolls
            let fitted = ViewThatFits {
                PadScaled(scale: base) { content }
                PadScaled(scale: r(1)) { content }
                PadScaled(scale: r(2)) { content }
                PadScaled(scale: r(3)) { content }
                PadScaled(scale: r(4)) { content }
                PadScaled(scale: 1) { content }
                if scrolls {
                    ScrollView { content }
                        .scrollBounceBehavior(.basedOnSize)
                        .scrollIndicators(.hidden)
                        .scrollEdgeFadeVertical()
                        .fixedSize(horizontal: true, vertical: false)
                }
            }
            .frame(maxWidth: area.width * maxShare.width, maxHeight: area.height * maxShare.height, alignment: centered ? .center : (trailing ? .topTrailing : .topLeading))
            if centered { fitted.frame(width: area.width, height: area.height, alignment: .center) } else { fitted }
        }
    }
}

extension View {
    /// A floating card / panel at iPad size (see the notes at the top of PadFit.swift). `window`: the window size (scale source); `free`: the rectangle the card may fill (default the window);
    /// `maxShare`: the largest share of `free` it may cover (width, height) before the scale steps down; `scrolls`: scroll inside when scale 1 still does not fit;
    /// `centered`: on iPad the card sits in the middle of `free` (the phone's own placement is untouched). iPhone: returns the view unchanged.
    func padCard(window: CGSize, free: CGSize? = nil, maxShare: CGSize = CGSize(width: 1, height: 1), scrolls: Bool = false, centered: Bool = false, trailing: Bool = false) -> some View {
        modifier(PadCardModifier(window: window, free: free, maxShare: maxShare, scrolls: scrolls, centered: centered, trailing: trailing))
    }
}

/// A whole PAGE (the Settings screen, the Privacy / Help pages) on iPad: laid out in a "phone design" window that is the real window divided by `HUDLayout.padCardScale`, then drawn that much bigger,
/// so the type, the rows and the cards grow and the page fills the display (no phone-wide column with blue bands). `content` gets the design window's size (its width / height tell portrait from
/// sideways, and how wide a column may be). The page's own ScrollView lives inside, so scrolling and `scrollTo` work in design points. It runs to the bottom edge (the page keeps its own bottom margin).
/// Use it only on iPad (`HUDLayout.isPad`); on a phone the caller keeps its normal layout.
struct PadScreen<Content: View>: View {
    @ViewBuilder var content: (CGSize) -> Content
    var body: some View {
        GeometryReader { geo in
            let s = HUDLayout.padCardScale(size: geo.size)
            let v = CGSize(width: geo.size.width / s, height: geo.size.height / s)
            content(v)
                .frame(width: v.width, height: v.height)
                .scaleEffect(s, anchor: .topLeading)
                .frame(width: geo.size.width, height: geo.size.height, alignment: .topLeading)
        }
        .ignoresSafeArea(.container, edges: .bottom)
    }
}

// MARK: - A whole PAGE that fills the iPad window (additive; nothing above changes)

/// Lays ONE child out in a smaller "design window" and reports the whole window as its own size: it picks the LARGEST scale `s` from `maxScale` down to 1 for which the child, laid out at
/// width `window.width / s` (never under `minDesignWidth`), is no taller than `window.height / s`, and places it in that design window. The child must carry `PadFillScale` (it draws itself `s`
/// times bigger; `s` is read back from the width the child was given), so there is exactly ONE live copy of the page: the layout only MEASURES the same view at a few widths.
/// With a definite height proposed it is the window; with none (a `ViewThatFits` asking) it reports the child's natural height at scale 1, so `ViewThatFits` can fall back to a scrolling page when
/// even scale 1 does not fit.
struct PadFillLayout: Layout {
    var window: CGSize
    var maxScale: CGFloat = 1.8
    var minDesignWidth: CGFloat = 440
    /// A page that is only wanted at this scale or larger (the grid arrangement of the two-column lobbies): asked for its height with none proposed, it reports the height it needs AT this scale
    /// (and an impossible height when the design window at this scale would be narrower than `minDesignWidth`), so a `ViewThatFits` falls through to the next arrangement. 1 = any scale.
    var minScale: CGFloat = 1
    /// The sideways two-column lobbies: the scale is the continuous largest one that fits (`largestScale`), not a multiple of 0.05. false = the old 0.05 scan (the upright pages stay as they were).
    var continuous = false
    private static let step: CGFloat = 0.05

    /// The largest scale in [`minScale`, `maxScale`] for which `fits` is true: a plain scan down from `maxScale` in 0.05 steps to the first that fits (fit is not strictly monotone), then 12 bisections between
    /// that step and the one above it (or `maxScale`), rounded DOWN to 0.001. Nothing fits: `minScale`.
    static func largestScale(maxScale: CGFloat, minScale: CGFloat, fits: (CGFloat) -> Bool) -> CGFloat {
        var s0: CGFloat?
        var i = 0
        while true {
            let s = maxScale - CGFloat(i) * step
            if s < minScale - 1e-6 { break }
            if fits(s) { s0 = s; break }
            i += 1
        }
        guard let base = s0 else { return minScale }
        var lo = base
        if base < maxScale - 1e-6 {
            var hi = min(base + step, maxScale)
            for _ in 0..<12 { let mid = (lo + hi) / 2; if fits(mid) { lo = mid } else { hi = mid } }
        }
        return max(floor(lo * 1000 + 1e-6) / 1000, minScale)
    }

    /// The scale chosen for `child` in `window` (1 when nothing fits). Scanned from `maxScale` down in 0.05 steps; `continuous`: then refined (see `largestScale`), never under `minScale`.
    static func scale(for child: LayoutSubview, window: CGSize, maxScale: CGFloat, minDesignWidth: CGFloat, minScale: CGFloat = 1, continuous: Bool = false) -> CGFloat {
        guard window.width > 0, window.height > 0 else { return 1 }
        func fits(_ s: CGFloat) -> Bool {
            let dw = window.width / s
            if s > 1, dw < minDesignWidth { return false }
            return child.sizeThatFits(ProposedViewSize(width: dw, height: nil)).height <= window.height / s + 0.5
        }
        if continuous { return largestScale(maxScale: maxScale, minScale: max(minScale, 1), fits: fits) }
        // the largest scale that fits, scanning down from `maxScale` (a plain scan: fit is not strictly monotone, a narrower design window can make a page taller)
        let n = Int(((maxScale - 1) / step).rounded())
        for i in stride(from: n, to: 0, by: -1) where fits(1 + CGFloat(i) * step) { return 1 + CGFloat(i) * step }
        return 1
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let w = proposal.width ?? window.width
        guard let c = subviews.first else { return CGSize(width: w, height: proposal.height ?? 0) }
        if let h = proposal.height { return CGSize(width: w, height: h) }
        if minScale > 1 {
            if w / minScale < minDesignWidth - 0.5 { return CGSize(width: w, height: 100_000) }
            return CGSize(width: w, height: c.sizeThatFits(ProposedViewSize(width: w / minScale, height: nil)).height * minScale)
        }
        return CGSize(width: w, height: c.sizeThatFits(ProposedViewSize(width: w, height: nil)).height)
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard let c = subviews.first else { return }
        let size = CGSize(width: bounds.width, height: bounds.height)
        let s = Self.scale(for: c, window: size, maxScale: maxScale, minDesignWidth: minDesignWidth, minScale: minScale, continuous: continuous)
        if continuous { PadPlanLog.log(String(format: "PADPLAN s=%.3f W/s=%.1f H/s=%.1f", s, size.width / s, size.height / s)) }
        c.place(at: bounds.origin, anchor: .topLeading, proposal: ProposedViewSize(width: size.width / s, height: size.height / s))
    }
}

/// Draws its view `target / its own laid-out width` times bigger from the top-leading corner (the width `PadFillLayout` gave it is `target / s`). Hit targets match what is drawn.
struct PadFillScale: GeometryEffect {
    var target: CGFloat
    func effectValue(size: CGSize) -> ProjectionTransform {
        guard size.width > 0, target > 0 else { return ProjectionTransform(.identity) }
        let s = target / size.width
        return ProjectionTransform(CGAffineTransform(scaleX: s, y: s))
    }
}

/// A page that fills `window` on iPad at the largest scale (up to 1.8) where it fits without scrolling. Put it first in a `ViewThatFits(in: .vertical)` with the scrolling page as the last child.
/// The content is shown once the page has settled (a couple of frames: pickers inside measure their own width), so it never jumps while the lobby opens. iPhone: not used.
struct PadPageFill<Content: View>: View {
    let window: CGSize
    /// The page is never laid out narrower than this at a scale above 1 (the two-column sideways lobbies: two columns of at least 340 pt, so 736).
    var minDesignWidth: CGFloat = 440
    var minScale: CGFloat = 1
    /// The sideways two-column lobbies: the continuous scale (see `PadFillLayout.continuous`).
    var continuous = false
    @ViewBuilder var content: () -> Content
    @State private var ready = false
    var body: some View {
        PadFillLayout(window: window, minDesignWidth: minDesignWidth, minScale: minScale, continuous: continuous) {
            content().frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top).modifier(PadFillScale(target: window.width))
        }
        .opacity(ready ? 1 : 0)
        .allowsHitTesting(ready)
        .task { try? await Task.sleep(nanoseconds: 250_000_000); ready = true }
    }
}


/// `-PadPlanLog <path or 1>` (dev arguments only): one line per placement of the sideways lobby page (scale, columns, bands) printed, and appended to the file when a path is given. Read once.
enum PadPlanLog {
    static func target(devArgs: Bool, defaults: UserDefaults) -> String? {
        guard devArgs, let v = defaults.string(forKey: "PadPlanLog"), !v.isEmpty, v != "0" else { return nil }
        return v
    }
    static let path: String? = target(devArgs: DevArgs.enabled, defaults: .standard)
    static func log(_ line: @autoclosure () -> String) {
        guard let p = path else { return }
        let l = line()
        print(l)
        if p.hasPrefix("/"), let d = (l + "\n").data(using: .utf8) {
            if let h = FileHandle(forWritingAtPath: p) { h.seekToEndOfFile(); h.write(d); try? h.close() } else { try? d.write(to: URL(fileURLWithPath: p)) }
        }
    }
}

/// The sideways iPad lobby page: header on top, two equal columns under it, the bar across the full width at the bottom. FIVE children in this order: header, left, right, buttons, why line.
/// The columns are both given the same height: from their natural height (the larger of the two) up to the smaller of what the two can grow to (their flexible pictures have caps).
/// What is left over is split into two EQUAL visible bands: from the header's back button down to the columns, and from the columns down to the buttons (the why line, always reserved, sits inside the
/// lower band and counts in it). The header and the bar are inset by their own padding; only the columns are inset by `gutter`.
struct PadTwoColumnLayout: Layout {
    var gutter: CGFloat, section: CGFloat
    /// The header block ends this far under the back button's bottom edge.
    var headerInset: CGFloat = 4
    /// Width the left column takes from the right one, given the equal column width (a carousel on the left that would show only a sliver of its next card asks for a little more room); 0 = equal columns.
    var biasFn: (CGFloat) -> CGFloat = { _ in 0 }
    init(gutter: CGFloat, section: CGFloat, headerInset: CGFloat = 4) {
        self.gutter = gutter; self.section = section; self.headerInset = headerInset
    }
    /// (A separate step, so a trailing view closure never binds to the bias.)
    func leftBias(_ f: @escaping (CGFloat) -> CGFloat) -> Self { var c = self; c.biasFn = f; return c }
    private func colW(_ w: CGFloat) -> CGFloat { max((w - 2 * gutter - section) / 2, 1) }
    private func bias(_ w: CGFloat) -> CGFloat { min(max(biasFn(colW(w)), 0), colW(w) / 4) }

    /// The column height and the band: `H` the page height, `hdr` / `btn` / `why` the measured blocks, `l*` / `r*` the columns' least and largest heights. `colsH` = the columns' height, `V` = the visible band above and
    /// below them (back button bottom -> column top, column bottom -> button top), `y1` = the columns' top from the page top. The lower band holds the why line: `V` is never under `why + 4` while the columns are at their least.
    static func split(H: CGFloat, hdr: CGFloat, btn: CGFloat, why: CGFloat, headerInset: CGFloat, lmin: CGFloat, lmax: CGFloat, rmin: CGFloat, rmax: CGFloat) -> (colsH: CGFloat, V: CGFloat, y1: CGFloat) {
        let minC = max(lmin, rmin), maxC = max(minC, min(lmax, rmax)), vMin = why + 4
        let free = H - hdr - btn
        let colsH = min(max(free - (2 * vMin - headerInset), minC), maxC)
        let V = (free - colsH + headerInset) / 2
        return (colsH, V, hdr + V - headerInset)
    }

    private struct M { var hdr: CGFloat, btn: CGFloat, why: CGFloat, lmin: CGFloat, lmax: CGFloat, rmin: CGFloat, rmax: CGFloat }
    private func measure(_ w: CGFloat, _ s: Subviews) -> M {
        let cw = colW(w), lw = cw + bias(w), rw = cw - bias(w)
        let one = ProposedViewSize(width: w, height: nil)
        return M(hdr: s[0].sizeThatFits(one).height, btn: s[3].sizeThatFits(one).height, why: s[4].sizeThatFits(one).height,
                 lmin: s[1].sizeThatFits(ProposedViewSize(width: lw, height: nil)).height, lmax: s[1].sizeThatFits(ProposedViewSize(width: lw, height: 4000)).height,
                 rmin: s[2].sizeThatFits(ProposedViewSize(width: rw, height: nil)).height, rmax: s[2].sizeThatFits(ProposedViewSize(width: rw, height: 4000)).height)
    }
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        assert(subviews.count == 5, "PadTwoColumnLayout takes exactly five children: header, left, right, buttons, why line")
        guard subviews.count == 5 else { return .zero }
        let w = proposal.width ?? 800
        if let h = proposal.height { return CGSize(width: w, height: h) }
        let m = measure(w, subviews), vMin = m.why + 4
        return CGSize(width: w, height: m.hdr + (vMin - headerInset) + max(m.lmin, m.rmin) + vMin + m.btn)
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard subviews.count == 5 else { return }
        let w = bounds.width, cw = colW(w), b = bias(w), m = measure(w, subviews)
        let p = Self.split(H: bounds.height, hdr: m.hdr, btn: m.btn, why: m.why, headerInset: headerInset, lmin: m.lmin, lmax: m.lmax, rmin: m.rmin, rmax: m.rmax)
        PadPlanLog.log(String(format: "PADPLAN cw=%.1f lmin/lmax/rmin/rmax=%.1f/%.1f/%.1f/%.1f colsH=%.1f V=%.1f", cw, m.lmin, m.lmax, m.rmin, m.rmax, p.colsH, p.V))
        let y1 = bounds.minY + p.y1
        subviews[0].place(at: CGPoint(x: bounds.minX, y: bounds.minY), anchor: .topLeading, proposal: ProposedViewSize(width: w, height: m.hdr))
        subviews[1].place(at: CGPoint(x: bounds.minX + gutter, y: y1), anchor: .topLeading, proposal: ProposedViewSize(width: cw + b, height: p.colsH))
        subviews[2].place(at: CGPoint(x: bounds.minX + gutter + cw + b + section, y: y1), anchor: .topLeading, proposal: ProposedViewSize(width: cw - b, height: p.colsH))
        subviews[3].place(at: CGPoint(x: bounds.minX, y: bounds.maxY - m.btn), anchor: .topLeading, proposal: ProposedViewSize(width: w, height: m.btn))
        subviews[4].place(at: CGPoint(x: bounds.minX, y: bounds.maxY - m.btn - m.why), anchor: .topLeading, proposal: ProposedViewSize(width: w, height: m.why))
    }
}
