//
//  LobbyKit.swift
//  The shared pieces of the Volleyball and Track lobbies, built to the lobby mockups (lobby.html): the header, the carousel card, the info pills, the stat bars,
//  the option rows, the chips, the pinned Train / Play bar, the pep dots and the sheet (Training, How to play). Sizes, weights and radii are the mockup's
//  px = pt on a 440 x 956 phone; text is SK.font so it follows Dynamic Type.
//

import SwiftUI
import UIKit

// MARK: - iPad readable width

/// iPad only: a readable column width for lobby content, cards and sheets (the phone layouts were drawn for 440 pt). On iPhone it is no limit at all.
enum PadLayout {
    static let isPad = UIDevice.current.userInterfaceIdiom == .pad
    static let column: CGFloat = 700
    static var maxColumn: CGFloat { isPad ? column : .infinity }
    /// iPad lobbies: wide enough for five course cards in one row.
    static let wideColumn: CGFloat = 860
    /// iPad only: a lobby text is never drawn under 13 pt (the page is drawn at a scale of 1 or more); iPhone keeps `size`.
    static func min13(_ size: CGFloat) -> CGFloat { isPad ? max(size, 13) : size }
}

extension View {
    /// iPad only: hides the status bar (its clock would sit over the score pill / a Jelbie in landscape play). A no-op on iPhone.
    @ViewBuilder func padStatusBarHidden(_ hidden: Bool) -> some View {
        if PadLayout.isPad { statusBarHidden(hidden) } else { self }
    }

    /// Caps the width to `PadLayout.column` (iPad) and centres it; a no-op on iPhone.
    @ViewBuilder func padColumn(_ width: CGFloat = PadLayout.column) -> some View {
        if PadLayout.isPad { frame(maxWidth: width).frame(maxWidth: .infinity) } else { self }
    }
}

/// iPad: the width a carousel card is stretched to when all of a lobby's cards fit the row (nil = the card's own width).
private struct LobbyCardWidthKey: EnvironmentKey { static let defaultValue: CGFloat? = nil }
extension EnvironmentValues {
    var lobbyCardWidth: CGFloat? { get { self[LobbyCardWidthKey.self] } set { self[LobbyCardWidthKey.self] = newValue } }
}

/// iPad two-column page (sideways): the flexible pictures (a course / court card's art, the Jelmiko picker's tiles and pictures, the Show's stage) take the columns' free height, each up to 1.5 times its design height.
private struct LobbyGridKey: EnvironmentKey { static let defaultValue = false }
extension EnvironmentValues {
    /// The two-column page's grid arrangement: every card of the place picker visible at once (LobbyCarousel draws a grid, not a scrolling row).
    var lobbyGrid: Bool { get { self[LobbyGridKey.self] } set { self[LobbyGridKey.self] = newValue } }
}

/// The two-column page's carousel column: the extra width the left column asks for so the row's next card shows at least `peek` design pt (see `PadTwoColumnLayout.leftBias`).
enum LobbyColumnBias {
    static func carousel(_ cw: CGFloat, base: CGFloat = 150, gap: CGFloat = 10, peek: CGFloat = 38) -> CGFloat {
        let k = ((cw + gap) / (base + gap)).rounded(.down)
        let next = cw - k * (base + gap)
        return next >= peek ? 0 : min(peek - next, 24)
    }
}
private struct LobbyColumnBiasKey: EnvironmentKey { static let defaultValue: (CGFloat) -> CGFloat = { _ in 0 } }
extension EnvironmentValues {
    var lobbyColumnBias: (CGFloat) -> CGFloat { get { self[LobbyColumnBiasKey.self] } set { self[LobbyColumnBiasKey.self] = newValue } }
}

private struct LobbyFillHeightKey: EnvironmentKey { static let defaultValue = false }
extension EnvironmentValues {
    var lobbyFillHeight: Bool { get { self[LobbyFillHeightKey.self] } set { self[LobbyFillHeightKey.self] = newValue } }
}

// MARK: - Screen frame

/// Header on top, a scrolling body (one column in portrait; two in landscape), the muted reason line and the pinned bottom bar.
struct LobbyScreen<Left: View, Right: View, Bar: View>: View {
    let header: AnyView
    var why: String?
    var whyID: String
    let left: Left
    let right: Right
    let bar: Bar
    /// Spacing a screen may ask for (defaults = every other lobby's values): extra scroll-content bottom padding (so the last card clears the fade over the pinned bar), the gap
    /// between the left and right content blocks, and a side inset for the landscape layout.
    var contentBottom: CGFloat = 0
    var sectionGap: CGFloat = 0
    var landscapeInset: CGFloat = 0
    /// iPad sideways: the place picker's cards in this many columns (a grid showing all of them) when that fits at a scale of 1.3 or more with cards at least 130 pt wide; nil = a row only.
    var gridColumns: Int? = nil
    func grid(_ columns: Int) -> Self { var c = self; c.gridColumns = columns; return c }
    func spaced(bottom: CGFloat, gap: CGFloat, landscapeInset: CGFloat) -> Self { var c = self; c.contentBottom = bottom; c.sectionGap = gap; c.landscapeInset = landscapeInset; return c }
    @Environment(\.verticalSizeClass) private var vsc
    @Environment(\.lobbyTheme) private var theme
    /// The portrait height of the place picker (a carousel with its info line, or the Studio's stage).
    static var placeHeight: CGFloat { 254 }

    init(header: AnyView, why: String?, whyID: String, @ViewBuilder left: () -> Left, @ViewBuilder right: () -> Right, @ViewBuilder bar: () -> Bar) {
        self.header = header; self.why = why; self.whyID = whyID; self.left = left(); self.right = right(); self.bar = bar()
    }

    /// One line, always reserved (empty when there is no blocker), so the bar and everything above it never move between states.
    private var whyLine: some View {
        Group {
            if let why { Text(why).font(SK.font(PadLayout.min13(12), .bold)).foregroundStyle(theme.subheading).lineLimit(1).minimumScaleFactor(0.7).accessibilityIdentifier(whyID) }
            else { Text(" ").font(SK.font(PadLayout.min13(12), .bold)).accessibilityHidden(true) }
        }
        .frame(maxWidth: .infinity, alignment: .leading).padding(.bottom, 8)
    }

    /// The iPad page at its design size, upright (sideways is `padTwoColumnPage`):
    /// header at the top, the bar at the bottom, the gaps between the blocks take the free height (Spacer minimums are the `Space` tokens).
    private func padPage() -> some View {
        VStack(spacing: 0) {
            header.padding(.top, Space.rowTight).padding(.horizontal, Space.gutter)
            Spacer(minLength: Space.headerGap)
            left.frame(maxWidth: .infinity, minHeight: Self.placeHeight, alignment: .topLeading).padding(.horizontal, Space.gutter)
            Spacer(minLength: max(sectionGap, Space.groupTight))
            right.padding(.horizontal, Space.gutter)
            Spacer(minLength: Space.groupTight)
            VStack(spacing: 0) { whyLine; bar }.padding(.horizontal, Space.gutter).padding(.bottom, Space.gutter)
        }
    }

    /// Sideways on iPad: header, two columns (place picker left, Jelmiko picker and stats right), the bar across the full width at the bottom (PadTwoColumnLayout). (was: both columns reach the bottom margin (the picker takes the right column's free height).
    private func padTwoColumnPage(carousel: Bool = false) -> some View {
        let bias: (CGFloat) -> CGFloat = carousel ? { LobbyColumnBias.carousel($0) } : { _ in 0 }
        // PadTwoColumnLayout takes EXACTLY five children, in this order: header, left column, right column, buttons, why line
        let layout = PadTwoColumnLayout(gutter: Space.gutter, section: Space.section).leftBias(bias)
        return layout {
            header.padding(.top, Space.rowTight).padding(.horizontal, Space.gutter)
            left.frame(maxWidth: .infinity, minHeight: Self.placeHeight, alignment: .topLeading)
            right.padding(.top, -Space.row).frame(maxWidth: .infinity, alignment: .top)          // (-12: the callers pad the right block 12 pt from the top, the left column has no such padding: the two headings share one baseline)
            VStack(spacing: 0) { bar }.padding(.horizontal, Space.gutter).padding(.bottom, Space.gutter)
            whyLine.padding(.horizontal, Space.gutter)
        }
        .environment(\.lobbyFillHeight, true)
        .environment(\.lobbyColumnBias, bias)
    }

    /// The iPad fall-back (even scale 1 does not fit: big text): the body scrolls, the bar stays pinned.
    private var padScrollingPage: some View {
        VStack(spacing: 0) {
            header.padding(.top, 8).padding(.horizontal, 16)
            VStack(spacing: 0) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        left.frame(maxWidth: .infinity, minHeight: Self.placeHeight, alignment: .topLeading)
                        if sectionGap > 0 { Color.clear.frame(height: sectionGap) }
                        right
                    }
                    .padding(.horizontal, 16).padding(.top, 6).padding(.bottom, 8 + contentBottom)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .scrollBounceBehavior(.basedOnSize)
                VStack(spacing: 0) { whyLine; bar }.padding(.horizontal, 16).padding(.top, 4).padding(.bottom, 6).modifier(BarBand())
            }
        }
        .padColumn(PadLayout.wideColumn)
    }

    var body: some View {
        Group {
            if vsc == .compact {
                VStack(spacing: 0) {
                    header.padding(.top, 8).padding(.bottom, 4)
                    HStack(alignment: .top, spacing: 16) {
                        VStack(spacing: 0) {
                            ScrollView { VStack(alignment: .leading, spacing: 0) { left }.padding(.bottom, min(contentBottom, 8)).frame(maxWidth: .infinity, alignment: .leading) }.scrollBounceBehavior(.basedOnSize).scrollEdgeFadeVertical(height: 14)
                            VStack(spacing: 0) { if why != nil { whyLine } else { Color.clear.frame(height: 4) }; bar }.padding(.top, 6).modifier(BarBand())
                        }
                        ScrollView { VStack(spacing: 10) { right }.padding(.bottom, min(contentBottom, 4)).frame(maxWidth: .infinity) }.scrollBounceBehavior(.basedOnSize).scrollEdgeFadeVertical(height: 14)
                    }
                    .padding(.bottom, 0)
                }
                .padding(.horizontal, max(landscapeInset, Space.gutter))          // (a phone on its side: never flush against the screen edge; the safe area is already outside this)
            } else if PadLayout.isPad {
                GeometryReader { g in
                    // iPad: the page is laid out in a smaller design window and drawn bigger by the largest scale at which all of it fits without scrolling (PadFit.swift, PadPageFill);
                    // the old scrolling page is the fall-back for big text sizes
                    if g.size.width > g.size.height {
                        ViewThatFits(in: .vertical) {          // sideways: two columns (place picker and bar left, Jelmiko picker and stats right), the old scrolling page as the last fall-back
                            if let c = gridColumns {          // the grid: every card visible, only if the page still lands at 1.3 or more with cards of at least 130 pt
                                PadPageFill(window: g.size, minDesignWidth: max(736, 2 * (CGFloat(c) * 140 - 10) + 56), minScale: 1.3, continuous: true) { padTwoColumnPage().environment(\.lobbyGrid, true) }
                            }
                            PadPageFill(window: g.size, minDesignWidth: 736, continuous: true) { padTwoColumnPage(carousel: gridColumns != nil) }
                            padScrollingPage
                        }
                        .frame(maxHeight: .infinity)
                    } else {
                        ViewThatFits(in: .vertical) {
                            PadPageFill(window: g.size) { padPage() }
                            padScrollingPage
                        }
                        .frame(maxHeight: .infinity)
                    }
                }
            } else {
                VStack(spacing: 0) {
                    header.padding(.top, 8).padding(.horizontal, 16)
                    ScrollView {
                        VStack(alignment: .leading, spacing: 0) {
                            left.frame(maxWidth: .infinity, minHeight: Self.placeHeight, alignment: .topLeading)          // the place picker has the same height on every lobby, so the Jelbie picker below sits at the same y
                            if sectionGap > 0 { Color.clear.frame(height: sectionGap) }
                            right
                        }
                        .padding(.horizontal, 16).padding(.top, 6).padding(.bottom, 8 + contentBottom)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .scrollBounceBehavior(.basedOnSize)
                    VStack(spacing: 0) { whyLine; bar }.padding(.horizontal, 16).padding(.top, 4).padding(.bottom, 6).modifier(BarBand())
                }
                .padColumn()
            }
        }
        .background(theme.background.ignoresSafeArea())
        .onAppear { GameMessageCenter.shared.pageShows[whyID] = why }          // the "why" line says it already: a refusal with the same words is not drawn again on the message bar
        .onChange(of: why) { _, w in GameMessageCenter.shared.pageShows[whyID] = w }
        .onDisappear { GameMessageCenter.shared.pageShows[whyID] = nil }
    }
}

/// The pinned bar's own cream band (it reaches the bottom edge) with a soft fade above it, so scrolled content never pokes out over the buttons.
private struct BarBand: ViewModifier {
    @Environment(\.lobbyTheme) private var theme
    func body(content: Content) -> some View {
        content
            .background(alignment: .bottom) { theme.background.ignoresSafeArea(edges: .bottom) }
            .overlay(alignment: .top) {
                LinearGradient(colors: [theme.background.opacity(0), theme.background], startPoint: .top, endPoint: .bottom).frame(height: 18).offset(y: -18).allowsHitTesting(false)
            }
    }
}

// MARK: - Header

struct LobbyHeader: View {
    let title: String
    let wallet: DropsWallet
    let backID: String, helpID: String
    var back: () -> Void
    var help: () -> Void
    /// The gear next to the ?: a screen with options (the Volleyball's) opens them here, and nowhere else.
    var optionsID: String? = nil
    var options: (() -> Void)? = nil
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.lobbyTheme) private var theme
    private var backButton: some View {
        Button { AudioHub.shared.uiTap(); back() } label: {
            LobbyIcon(kind: .back).frame(width: 44, height: 44).background(Circle().fill(Color.white.opacity(0.85)))
        }.buttonStyle(.plain).accessibilityLabel("Back").accessibilityIdentifier(backID)
    }
    private var helpButton: some View {
        Button { AudioHub.shared.uiTap(); help() } label: {
            Text("?").font(SK.font(16, .black)).foregroundStyle(theme.subheading).frame(width: 30, height: 30).background(Circle().fill(theme.heading.opacity(0.12)))
                .frame(width: 44, height: 44).contentShape(Circle())
        }.buttonStyle(.plain).padding(-7).accessibilityLabel("How to play").accessibilityIdentifier(helpID)
    }
    @ViewBuilder private var optionsButton: some View {
        if let options, let optionsID {
            Button { AudioHub.shared.uiTap(); options() } label: {
                Image(systemName: "gearshape.fill").font(.system(size: 14, weight: .black)).foregroundStyle(theme.subheading).frame(width: 30, height: 30).background(Circle().fill(theme.heading.opacity(0.12)))
                    .frame(width: 44, height: 44).contentShape(Circle())
            }.buttonStyle(.plain).padding(-7).accessibilityLabel("Options").accessibilityIdentifier(optionsID)
        }
    }
    private var titleText: some View { Text(title).font(SK.font(30, .black)).foregroundStyle(theme.heading).accessibilityAddTraits(.isHeader) }
    var body: some View {
        if typeSize.isAccessibilitySize {
            // big text: the title gets a line of its own
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 10) { backButton; helpButton; optionsButton; Spacer(minLength: 0); DropsPill(wallet: wallet, lobby: true) }
                titleText.lineLimit(2).minimumScaleFactor(0.6)
            }
        } else {
            // a header with the gear (the Volleyball's) on a phone under 420 pt wide (iPhone SE 375, iPhone 17 393): the title gets the whole row between Back and the coins; the ? and the gear sit side by side under the coins, so "Jelly Volleyball" keeps its whole name
            let gearUnder = options != nil && !HUDLayout.isPad && UIScreen.main.bounds.width < 420
            if gearUnder {
                VStack(spacing: 0) {
                    HStack(spacing: 10) {
                        backButton
                        titleText.lineLimit(1).minimumScaleFactor(0.6)
                        Spacer(minLength: 0)
                        DropsPill(wallet: wallet, lobby: true)
                    }
                    .frame(minHeight: 52)
                    HStack(spacing: 14) { Spacer(minLength: 0); helpButton; optionsButton }          // (14 = two 44 pt hit areas that each overflow their 30 pt drawing by 7: they no longer overlap).frame(height: 30).padding(.trailing, 6).padding(.top, -2)
                }
            } else {
            HStack(spacing: 10) {
                backButton
                titleText.lineLimit(1).minimumScaleFactor(0.6)
                helpButton.offset(y: 2)
                optionsButton.offset(y: 2)
                Spacer(minLength: 0)
                DropsPill(wallet: wallet, lobby: true)
            }
            .frame(minHeight: 52)
            }
        }
    }
}

private struct LobbyCardStyle: ViewModifier {
    let padding: EdgeInsets
    @Environment(\.lobbyTheme) private var theme
    func body(content: Content) -> some View {
        content.padding(padding).frame(maxWidth: .infinity, alignment: .leading).background(RoundedRectangle(cornerRadius: 24, style: .continuous).fill(theme.card))
    }
}

// MARK: - Labels, cards, pills

/// "Court" ... "1 of 4 open".
struct LobbyLabelRow: View {
    let title: String, trailing: String
    @Environment(\.lobbyTheme) private var theme
    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title).font(SK.font(17, .black)).foregroundStyle(theme.heading).accessibilityAddTraits(.isHeader)
            Spacer()
            Text(trailing).font(SK.font(PadLayout.min13(12.5), .bold)).foregroundStyle(theme.subheading)
        }
        .padding(.horizontal, 2).padding(.bottom, 8)
    }
}

extension View {
    /// The mockups' white card: radius 24.
    func lobbyCard(padding: EdgeInsets = EdgeInsets(top: 12, leading: 14, bottom: 12, trailing: 14)) -> some View {
        modifier(LobbyCardStyle(padding: padding))
    }
}

/// A carousel card (a court, a course): 150 wide, art 94 tall, name and subtitle; selected = honey with a check, locked = faded art and a lock.
enum LobbyCardMetrics {
    /// Concentric: the card is 20, the art sits 8 in (radius 12), and a badge disc in the art's corner has radius 10 and sits 2 in (12 - 10): its centre is the corner's arc centre.
    static let radius: CGFloat = 20
    static let pad: CGFloat = 8
    static let artRadius: CGFloat = radius - pad
    static let badge: CGFloat = 20
    static let badgeInset: CGFloat = artRadius - badge / 2
}

/// A card's picture keeps its shape everywhere: its design height, or in the grid (the card's width is the grid's) the same shape at that width.
/// One child drawn in its design shape (`134 : artH`), scaled to FILL the frame it is given (centred, the overflow cropped by the caller's clip, never stretched). With no height proposed it is exactly the shape at that width.
private struct ArtFillLayout: Layout {
    var artH: CGFloat
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let w = (proposal.width ?? 134).isFinite ? (proposal.width ?? 134) : 134
        let natural = w * artH / 134
        return CGSize(width: w, height: (proposal.height ?? natural).isFinite ? (proposal.height ?? natural) : natural)
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard let c = subviews.first else { return }
        let k = max(bounds.width / 134, bounds.height / artH), w = 134 * k, h = artH * k
        c.place(at: CGPoint(x: bounds.midX, y: bounds.midY), anchor: .center, proposal: ProposedViewSize(width: w, height: h))
    }
}

private struct CardArtFrame: ViewModifier {
    let height: CGFloat, grid: Bool, artH: CGFloat
    /// The grid: the picture itself is wrapped in `ArtFillLayout` (see the card), the frame only takes the width.
    var cropFill = false
    func body(content: Content) -> some View {
        if cropFill { content.frame(maxWidth: .infinity) }
        else if grid { content.aspectRatio(134 / artH, contentMode: .fit).frame(maxWidth: .infinity) } else { content.frame(height: height) }
    }
}

struct LobbyCarouselCard<Art: View>: View {
    typealias M = LobbyCardMetrics
    let name: String, sub: String
    var selected = false, locked = false
    var artH: CGFloat = 94
    /// 1st places on this card (the Jelly Race courses): a gold trophy on the thumbnail's top-trailing corner and a trophy glyph + number after `sub`. 0 = neither.
    var wins = 0
    let art: Art
    @ScaledMetric(relativeTo: .body) private var scaledW: CGFloat = 150
    @Environment(\.verticalSizeClass) private var vsc
    @Environment(\.lobbyCardWidth) private var stretchW
    @Environment(\.lobbyFillHeight) private var fillH
    @Environment(\.lobbyGrid) private var grid
    init(name: String, sub: String, selected: Bool = false, locked: Bool = false, artH: CGFloat = 94, wins: Int = 0, @ViewBuilder art: () -> Art) {
        self.name = name; self.sub = sub; self.selected = selected; self.locked = locked; self.artH = artH; self.wins = wins; self.art = art()
    }
    /// The two-column page (grid or fill-height carousel): the card takes the width it is given and its picture keeps its shape at that width.
    private var flexW: Bool { grid || fillH }
    var body: some View {
        let w = min(scaledW, 230)
        VStack(alignment: .leading, spacing: 0) {
            ZStack {
                if grid { ArtFillLayout(artH: artH) { art.saturation(locked ? 0.15 : 1).opacity(locked ? 0.5 : 1) }.clipped() }
                else { art.saturation(locked ? 0.15 : 1).opacity(locked ? 0.5 : 1) }
                if selected {          // (the check moves to the top-leading corner when a win badge takes the trailing one)
                    LobbyIcon(kind: .check, size: M.badge).frame(width: M.badge, height: M.badge).background(Circle().fill(SK.ink)).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: wins > 0 ? .topLeading : .topTrailing).padding(M.badgeInset)
                }
                if wins > 0 { WonBadge(count: 1, size: M.badge).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing).padding(M.badgeInset) }
                if locked { LobbyIcon(kind: .lock, color: SK.ink.opacity(0.5), size: 32).frame(width: 32, height: 32).background(Circle().fill(Color.white.opacity(0.92))) }
            }
            .modifier(CardArtFrame(height: (w - 16) * artH / 134 * (vsc == .compact && HUDLayout.isShortPhone ? 0.82 : 1), grid: flexW, artH: artH, cropFill: grid))          // (the smallest phone on its side: a shorter picture so the prize row under it shows whole)
            .clipShape(RoundedRectangle(cornerRadius: M.artRadius, style: .continuous))
            Text(name).font(SK.font(15.5, .black)).foregroundStyle(locked ? SK.muted : SK.ink).lineLimit(1).minimumScaleFactor(0.6).padding(.top, 7).padding(.horizontal, 2)
            Group {
                if wins > 0 { Text("\(sub) \u{00B7} ") + Text(Image(systemName: "trophy.fill")).foregroundColor(WonBadge.gold) + Text(" \(wins)") }
                else { Text(sub) }
            }
            .font(SK.font(PadLayout.min13(12), .bold)).foregroundStyle(SK.muted).lineLimit(fillH ? 1 : 2).minimumScaleFactor(fillH ? 0.8 : 1).fixedSize(horizontal: false, vertical: true).padding(.top, 1).padding(.horizontal, 2)
            Spacer(minLength: 0)
        }
        .padding(EdgeInsets(top: M.pad, leading: M.pad, bottom: 10, trailing: M.pad))
        .frame(width: flexW ? nil : stretchW.map { fillH ? $0 : max($0, w) } ?? w, alignment: .topLeading)          // (two-column page: the shared width may be under the card's own 150, down to 130, so a whole number of cards shows)          // (iPad: the row's cards share the free width; the picture keeps its height)
        .frame(maxWidth: flexW ? .infinity : nil, maxHeight: .infinity, alignment: .top)
        .background(RoundedRectangle(cornerRadius: M.radius, style: .continuous).fill(selected ? SK.honey : Color.white.opacity(locked ? 0.5 : 0.88)))
        .overlay(RoundedRectangle(cornerRadius: M.radius, style: .continuous).strokeBorder(selected ? SK.honeyDeep : .clear, lineWidth: 2))
    }
}

/// `columns` cards across, as many rows as it takes: every card the same width, each row as tall as its tallest card (the cards stretch to it). The cards' width is the lever for HEIGHT: a card's picture keeps its
/// shape, so a narrower grid is a shorter one. The grid is the full width offered when it has the height (or none is proposed... then it reports its least height), and otherwise narrows (never under
/// `minCard` per card and never by more than `maxSlack` in all) until it is as tall as it is given; the cards sit at the LEADING edge, the leftover width stays empty on the right.
struct CardGridLayout: Layout {
    var columns: Int, spacing: CGFloat
    var minCard: CGFloat = 130, maxSlack: CGFloat = 24
    private func cardW(_ gw: CGFloat) -> CGFloat { max((gw - spacing * CGFloat(columns - 1)) / CGFloat(columns), 1) }
    private func rowHeights(_ gw: CGFloat, _ s: Subviews) -> [CGFloat] {
        var rows: [CGFloat] = []
        for (i, v) in s.enumerated() {
            let h = v.sizeThatFits(ProposedViewSize(width: cardW(gw), height: nil)).height
            if i % columns == 0 { rows.append(h) } else { rows[rows.count - 1] = max(rows[rows.count - 1], h) }
        }
        return rows
    }
    private func height(_ gw: CGFloat, _ s: Subviews) -> CGFloat {
        let rows = rowHeights(gw, s)
        return rows.reduce(0, +) + spacing * CGFloat(max(rows.count - 1, 0))
    }
    /// The narrowest the grid may be at width `w`: every card at least `minCard`, at most `maxSlack` narrower in all.
    static func lowestWidth(_ w: CGFloat, columns: Int, spacing: CGFloat, minCard: CGFloat, maxSlack: CGFloat) -> CGFloat {
        min(w, max(CGFloat(columns) * minCard + spacing * CGFloat(columns - 1), w - maxSlack))
    }
    /// The grid width at which `heightAt` is `target` or the largest width under it (`heightAt` grows with the width): 14 bisections in [lo, w]; the full width when it already fits.
    static func solveWidth(lo: CGFloat, w: CGFloat, target: CGFloat, heightAt: (CGFloat) -> CGFloat) -> CGFloat {
        if target >= heightAt(w) { return w }
        var a = lo, b = w
        for _ in 0..<14 { let m = (a + b) / 2; if heightAt(m) <= target { a = m } else { b = m } }
        return a
    }
    private func lo(_ w: CGFloat) -> CGFloat { Self.lowestWidth(w, columns: columns, spacing: spacing, minCard: minCard, maxSlack: maxSlack) }
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let w = proposal.width ?? 400
        let hMin = height(lo(w), subviews), hMax = height(w, subviews)
        guard let h = proposal.height else { return CGSize(width: w, height: hMin) }
        return CGSize(width: w, height: min(max(h, hMin), hMax))
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let w = bounds.width
        let gw = Self.solveWidth(lo: lo(w), w: w, target: bounds.height) { height($0, subviews) }
        let cw = cardW(w), rows = rowHeights(gw, subviews)          // (the cards keep the FULL width; a grid that had to be shorter gets shorter cards whose pictures lose a sliver at top and bottom)
        var y = bounds.minY
        for (r, h) in rows.enumerated() {
            for c in 0..<columns {
                let i = r * columns + c
                guard i < subviews.count else { break }
                subviews[i].place(at: CGPoint(x: bounds.minX + CGFloat(c) * (cw + spacing), y: y), anchor: .topLeading, proposal: ProposedViewSize(width: cw, height: h))
            }
            y += h + spacing
        }
    }
}

/// The carousel of the two-column iPad page. Children: a probe (`containerRelativeFrame`: its width is the visible row width), then the cards. Every card has the same width `cw`, the card's picture keeps its
/// phone shape at that width, so the row's height grows with `cw`: `cw` is solved so the row is as tall as it is offered, between `base` (150, the phone's card) and the widest that still leaves
/// `peekMin` of the next card showing (`visible - peekMin - gap`; when every card fits at `base` or wider they share the row instead).
struct CarouselFillLayout: Layout {
    var gap: CGFloat
    static let base: CGFloat = 150, peekMin: CGFloat = 50

    /// The widest card: all cards share the row when each can be `base` or wider, else the visible width less `peekMin` and the gap.
    static func widest(visible: CGFloat, count: Int, gap: CGFloat, base: CGFloat = base, peekMin: CGFloat = peekMin) -> CGFloat {
        let n = CGFloat(max(count, 1))
        let all = (visible - gap * (n - 1)) / n
        if all >= base { return all }
        return max(base, visible - peekMin - gap)
    }
    /// The card width for a row offered `target` tall, given the heights at the narrowest (`hLo`) and widest (`hHi`) card (the height grows linearly with the width): clamped to [lo, hi].
    static func cardWidth(target: CGFloat, lo: CGFloat, hi: CGFloat, hLo: CGFloat, hHi: CGFloat) -> CGFloat {
        guard hHi > hLo + 0.001, hi > lo else { return lo }
        return min(max(lo + (target - hLo) * (hi - lo) / (hHi - hLo), lo), hi)
    }
    private struct Probe { var visible: CGFloat, hLo: CGFloat, hHi: CGFloat, hi: CGFloat }
    private func probe(_ s: Subviews) -> Probe {
        let cards = s.dropFirst()
        let visible = s[0].sizeThatFits(.unspecified).width
        let hi = Self.widest(visible: visible, count: cards.count, gap: gap)
        func h(_ w: CGFloat) -> CGFloat { cards.map { $0.sizeThatFits(ProposedViewSize(width: w, height: nil)).height }.max() ?? 0 }
        return Probe(visible: visible, hLo: h(Self.base), hHi: h(hi), hi: hi)
    }
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard subviews.count > 1 else { return .zero }
        let p = probe(subviews)
        let h = min(max(proposal.height ?? p.hLo, p.hLo), max(p.hHi, p.hLo))
        let cw = Self.cardWidth(target: h, lo: Self.base, hi: p.hi, hLo: p.hLo, hHi: p.hHi)
        let n = CGFloat(subviews.count - 1)
        return CGSize(width: n * cw + (n - 1) * gap, height: h)
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard subviews.count > 1 else { return }
        let p = probe(subviews)
        let cw = Self.cardWidth(target: bounds.height, lo: Self.base, hi: p.hi, hLo: p.hLo, hHi: p.hHi)
        PadPlanLog.log(String(format: "PADPLAN carousel visible=%.1f cw=%.1f h=%.1f hLo=%.1f hHi=%.1f", p.visible, cw, bounds.height, p.hLo, p.hHi))
        subviews[0].place(at: bounds.origin, anchor: .topLeading, proposal: .zero)
        for (i, v) in subviews.dropFirst().enumerated() {
            v.place(at: CGPoint(x: bounds.minX + CGFloat(i) * (cw + gap), y: bounds.minY), anchor: .topLeading, proposal: ProposedViewSize(width: cw, height: bounds.height))
        }
    }
}

/// The horizontally scrolling row of cards. `bleed`: runs off the right edge of the screen (portrait, inside a 16 pt page margin).
struct LobbyCarousel<Content: View>: View {
    var bleed = true
    var scrollTo: String?
    /// iPad: how many cards the row has. When all of them fit the row at their own width or wider, they share the width equally (up to 260 pt each); otherwise the row scrolls.
    var padCount: Int? = nil
    let content: Content
    @State private var rowW: CGFloat = 0
    @State private var moreToRight = false
    @Environment(\.lobbyGrid) private var grid
    @Environment(\.lobbyFillHeight) private var fillH
    init(bleed: Bool = true, scrollTo: String? = nil, padCount: Int? = nil, @ViewBuilder content: () -> Content) { self.bleed = bleed; self.scrollTo = scrollTo; self.padCount = padCount; self.content = content() }
    private var stretch: CGFloat? {
        guard PadLayout.isPad, !bleed, let n = padCount, n > 0, rowW > 0 else { return nil }
        let base: CGFloat = 150, gap: CGFloat = 10, peek: CGFloat = 56
        let all = (rowW - gap * CGFloat(n - 1)) / CGFloat(n)
        if all >= base { return min(all, 260) }          // every card fits: they share the row
        // the row scrolls: a whole number of cards (none narrower than 130 pt), then a deliberate peek (56 pt) of the next one, so it reads as a scrolling row and no card is left as a hairline sliver
        let partial = rowW - CGFloat(Int(((rowW + gap) / (base + gap)).rounded(.down))) * (base + gap)
        if partial <= gap { return nil }          // the next card starts at or past the edge: nothing is cut
        let k = max(1, Int(((rowW - peek) / (base + gap)).rounded(.down)))          // (cards of at least 150: the card view never draws narrower than its own 150 in this row, so a narrower share would not give the peek)
        return min((rowW - peek - gap * CGFloat(k)) / CGFloat(k), 260)
    }
    /// iPad: the row scrolls and shows a deliberate peek of the next card (see `stretch`): that peek fades out (its picture softly, its text band fully) so no sliced word shows.
    private var peeks: Bool {
        guard PadLayout.isPad, !bleed, let n = padCount, n > 0, rowW > 0 else { return false }
        let base: CGFloat = 150, gap: CGFloat = 10
        if (rowW - gap * CGFloat(n - 1)) / CGFloat(n) >= base { return false }
        let partial = rowW - CGFloat(Int(((rowW + gap) / (base + gap)).rounded(.down))) * (base + gap)
        return partial > gap
    }
    private var peekMask: some View {
        let peek: CGFloat = 56, w = max(rowW, 1)
        let edge = (w - peek - 6) / w          // (the last whole card ends at w - peek - 10: full strength up to just past it)
        return ZStack(alignment: .bottom) {
            LinearGradient(stops: [.init(color: .black, location: edge), .init(color: .black.opacity(0.4), location: 1)], startPoint: .leading, endPoint: .trailing)          // (the picture fades softly)
            LinearGradient(stops: [.init(color: .clear, location: edge), .init(color: .black, location: min(edge + 0.02, 1))], startPoint: .leading, endPoint: .trailing)          // (the title / subtitle band is taken out of the peek, its top edge feathered)
                .mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.2)], startPoint: .top, endPoint: .bottom))
                .frame(height: 80)
                .blendMode(.destinationOut)
        }
        .compositingGroup()
    }
    /// The grid arrangement (two-column iPad page only): 6 cards = 3 across, 4 cards = 2 across; every card visible, nothing scrolls.
    private var gridColumns: Int? { guard grid, PadLayout.isPad, !bleed else { return nil }; return padCount == 6 ? 3 : padCount == 4 ? 2 : nil }
    var body: some View {
        if let cols = gridColumns {
            CardGridLayout(columns: cols, spacing: 10) { content }.padding(.vertical, 2)
        } else if fillH, PadLayout.isPad, !bleed { fillRow }
        else { row }
    }
    /// The two-column page's carousel: the cards' WIDTH is the lever for height (their pictures keep their shape), so the row is as tall as the column offers (`CarouselFillLayout`).
    private var fillRow: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                CarouselFillLayout(gap: 10) {
                    Color.clear.containerRelativeFrame(.horizontal)          // (the probe: its width is the row's visible width)
                    content
                }
                .padding(.vertical, 2)
            }
            .scrollBounceBehavior(.basedOnSize)
            .modifier(FadeIf(on: true))
            .onAppear { if let id = scrollTo { proxy.scrollTo(id, anchor: .center) } }
        }
    }
    private var row: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: 10) { content }
                    .environment(\.lobbyCardWidth, stretch)
                    .padding(.horizontal, bleed ? 16 : 0).padding(.vertical, 2).fixedSize(horizontal: false, vertical: true)
            }
            .scrollBounceBehavior(.basedOnSize)
            .modifier(FadeIf(on: !bleed))          // (a phone on its side: the next card fades instead of being cut hard)
            .onScrollGeometryChange(for: Bool.self) { $0.contentOffset.x + $0.containerSize.width < $0.contentSize.width - 1 } action: { _, more in moreToRight = more }
            .mask { if peeks && moreToRight { peekMask } else { Rectangle() } }
            .padding(.horizontal, bleed ? -16 : 0)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { rowW = $0 }
            .onAppear { if let id = scrollTo { proxy.scrollTo(id, anchor: .center) } }
        }
    }
}

/// "Win (coin) 16": a small label, the coin and the amount.
struct LobbyPill: View {
    let label: String, amount: Int
    var gold = false
    @Environment(\.lobbyTheme) private var theme
    var body: some View {
        HStack(spacing: 5) {
            Text(label).font(SK.font(PadLayout.min13(12), .heavy)).foregroundStyle(SK.muted)
            JellyCoinIcon(size: 16)
            Text(amount.coinText).font(SK.font(14, .black)).foregroundStyle(SK.ink).monospacedDigit().lineLimit(1).minimumScaleFactor(0.8).fixedSize()
        }
        .padding(.horizontal, 10).frame(minHeight: 30)
        .background(Capsule().fill(gold ? theme.accent : theme.tile))
        .fixedSize()
        .accessibilityElement(children: .ignore).accessibilityLabel("\(label), \(amount) JellyCoins")
    }
}

/// The line under a carousel: the blurb (or an unlock rule for a few seconds) and, to its right (or below at big text sizes), the pills.
/// The blurb's line rules. `steady` (the pills-below lobbies, default text size): always two lines of space, longer text scales to 0.8,
/// so the prizes under it never move when the pick changes. Otherwise: one line when it fits, else wrap.
private struct BlurbLines: ViewModifier {
    let steady: Bool, oneLine: Bool, squeeze: Bool
    func body(content: Content) -> some View {
        if steady { content.lineLimit(2, reservesSpace: true).minimumScaleFactor(0.8).fixedSize(horizontal: false, vertical: true) }
        else { content.lineSpacing(2).lineLimit(oneLine || squeeze ? 1 : nil).minimumScaleFactor(squeeze ? 0.7 : (oneLine ? 0.9 : 1)).fixedSize(horizontal: false, vertical: true) }
    }
}

struct LobbyInfoLine<Pills: View>: View {
    let text: String
    var textID: String?
    var pillsBelow = false
    /// One line, shrinking down to 0.7 (landscape's short blurb beside the pills).
    var squeeze = false
    let pills: Pills
    init(text: String, textID: String? = nil, pillsBelow: Bool = false, squeeze: Bool = false, @ViewBuilder pills: () -> Pills) { self.text = text; self.textID = textID; self.pillsBelow = pillsBelow; self.squeeze = squeeze; self.pills = pills() }
    @State private var availW: CGFloat = 0
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.lobbyTheme) private var theme
    @Environment(\.verticalSizeClass) private var vsc
    /// One line when the text fits at 90% size or better (never scaled at accessibility sizes); otherwise it wraps at full size.
    private var oneLine: Bool {
        guard !typeSize.isAccessibilitySize, availW > 0 else { return false }
        let d = UIFont.systemFont(ofSize: JFont.scaledSize(13), weight: .bold).fontDescriptor.withDesign(.rounded)
        let font = d.map { UIFont(descriptor: $0, size: JFont.scaledSize(13)) } ?? UIFont.systemFont(ofSize: JFont.scaledSize(13), weight: .bold)
        return (text as NSString).size(withAttributes: [.font: font]).width * 0.9 <= availW
    }
    private var blurb: some View {
        Text(text).font(SK.font(13, .bold)).foregroundStyle(theme.subheading)
            .modifier(BlurbLines(steady: pillsBelow && !squeeze && !typeSize.isAccessibilitySize && vsc != .compact, oneLine: oneLine, squeeze: squeeze))
            .frame(maxWidth: .infinity, alignment: .leading).accessibilityIdentifier(textID ?? "lobby-info")
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { availW = $0 }
    }
    var body: some View {
        Group {
            if pillsBelow {
                VStack(alignment: .leading, spacing: vsc == .compact ? 6 : 10) { blurb; FlowLayout(spacing: 6) { pills } }
            } else {
                HStack(spacing: 10) { blurb; HStack(spacing: 6) { pills } }
            }
        }
        .padding(.horizontal, 2).padding(.top, 10)
    }
}

/// One prize: "1st" and its JellyCoins; the first is gold.
struct LobbyPrize: Identifiable {
    var id: String { label }
    var label: String
    var amount: Int
    var gold = false
    /// 1st / 2nd / 3rd from three amounts.
    static func places(_ a: [Int]) -> [LobbyPrize] { zip(["1st", "2nd", "3rd"], a).enumerated().map { LobbyPrize(label: $0.element.0, amount: $0.element.1, gold: $0.offset == 0) } }
}

/// The line under the place picker (Course, Court, Stage): one short description on the left and, directly under it, the row of prize pills. The same place on every lobby.
struct LobbyPlaceInfo: View {
    let text: String
    var textID: String? = nil
    var prizes: [LobbyPrize]
    var prizeID = "lobby-prizes"
    var body: some View {
        LobbyInfoLine(text: text, textID: textID, pillsBelow: true) {
            ForEach(prizes) { LobbyPill(label: $0.label, amount: $0.amount, gold: $0.gold) }
        }
        .accessibilityIdentifier(prizeID)
    }
}

// MARK: - Bars

struct LobbyBar: View {
    let value: Float
    let color: Color
    var height: CGFloat
    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(SK.ink.opacity(0.1))
                Capsule().fill(color).frame(width: g.size.width * CGFloat(min(max(value, 0), 1)))
            }
        }
        .frame(height: height).clipShape(Capsule())
    }
}

/// Label, value and a 12 tall bar (the Runner card, the Training stats).
struct LobbyBigStat: View {
    let name: String, value: Float, color: Color
    var sub: String?
    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack { Text(name).font(SK.font(15, .heavy)).foregroundStyle(SK.ink); Spacer(); Text("\(Int((value * 100).rounded()))").font(SK.font(15, .black)).foregroundStyle(SK.ink).monospacedDigit() }
            LobbyBar(value: value, color: color, height: 12)
            if let sub { Text(sub).font(SK.font(PadLayout.min13(12), .bold)).foregroundStyle(SK.muted).padding(.top, -1) }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(name) \(Int((value * 100).rounded())) out of 100").accessibilityHint(sub ?? "")
    }
}

// MARK: - Chips

struct LobbyChip: View {
    let care: GameCare
    let jelly: JellyProfile
    let selected: Bool
    var id: String?
    var action: () -> Void
    var body: some View {
        Button { AudioHub.shared.uiTap(); action() } label: {
            HStack(spacing: 8) {
                JelbiePortrait(care: care, who: jelly.id, size: 36, border: .white, outerRing: 2, head: true).accessibilityHidden(true)
                Text(jelly.name).font(SK.font(15.5, .heavy)).foregroundStyle(SK.ink).lineLimit(1)
            }
            .padding(.leading, 6).padding(.trailing, 14).frame(minHeight: 48)
            .background(Capsule().fill(selected ? SK.honey : Color.white.opacity(0.85)))
            .overlay(Capsule().strokeBorder(selected ? SK.honeyDeep : .clear, lineWidth: 2))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(jelly.name).accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier(id ?? "who-\(jelly.id)")
    }
}

/// The Jelbies as chips, wrapping when they do not fit.
struct LobbyChips: View {
    let care: GameCare
    let selected: Int
    var pick: (Int) -> Void
    var body: some View {
        FlowLayout(spacing: 8) {
            ForEach(care.jellies, id: \.id) { j in LobbyChip(care: care, jelly: j, selected: selected == j.id) { pick(j.id) } }
        }
    }
}

// MARK: - Bottom bar

/// Children laid out in a row with widths in the ratio of `weights`.
struct WeightedRow: Layout {
    var weights: [CGFloat]
    var spacing: CGFloat = 12
    /// The two-column page: two buttons sit exactly under the two columns (the column width, the gap between them `Space.section`, the left one `bias(equal column width)` wider).
    var columns = false
    var bias: (CGFloat) -> CGFloat = { _ in 0 }
    private func widths(_ total: CGFloat, _ n: Int) -> [CGFloat] {
        if columns, n == 2 {
            let cw = (total - Space.section) / 2, b = min(max(bias(cw), 0), cw / 4)
            return [cw + b, cw - b]
        }
        let avail = total - spacing * CGFloat(max(n - 1, 0)), sum = weights.prefix(n).reduce(0, +)
        return (0..<n).map { avail * weights[$0] / sum }
    }
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let w = proposal.width ?? 300
        let ws = widths(w, subviews.count)
        let h = subviews.enumerated().map { $0.element.sizeThatFits(ProposedViewSize(width: ws[$0.offset], height: nil)).height }.max() ?? 0
        return CGSize(width: w, height: h)
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let ws = widths(bounds.width, subviews.count)
        var x = bounds.minX
        for (i, s) in subviews.enumerated() {
            s.place(at: CGPoint(x: x, y: bounds.minY), anchor: .topLeading, proposal: ProposedViewSize(width: ws[i], height: bounds.height))
            x += ws[i] + (columns ? Space.section : spacing)
        }
    }
}

/// The lobbies' one big main button (Go race / Enter Jelly Show / Play); a blocker mutes and disables it. With `upgrade` set, the secondary Upgrade button sits to its left
/// (white, ink outline, a star badge with the runner's unspent points); it is never blocked.
struct LobbyBottomBar: View {
    let playID: String
    let playTitle: String, playIcon: LobbyIcon.Kind
    let blocked: Bool
    /// The reason while `blocked`: a tap on the muted button says it on the message bar (never a dead button).
    var why: String? = nil
    var upgradeID: String = "lobby-upgrade"
    var upgradePoints = 0
    var upgrade: (() -> Void)? = nil
    var play: () -> Void
    /// The main button's height (the Jelly Show passes `Space.buttonH`; every other lobby keeps 58).
    var height: CGFloat = 58
    @Environment(\.lobbyTheme) private var theme
    @Environment(\.lobbyFillHeight) private var fillH
    @Environment(\.lobbyColumnBias) private var columnBias

    /// The main button's tap: a blocked start says why (and nothing starts); an open one goes.
    @MainActor static func tap(blocked: Bool, why: String?, play: () -> Void) {
        if blocked { UIImpactFeedbackGenerator(style: .soft).impactOccurred(); AudioHub.shared.play(.notEnough); GameMessageCenter.shared.refuse(why); return }
        UIImpactFeedbackGenerator(style: .soft).impactOccurred(); AudioHub.shared.uiConfirm(); play()
    }

    private var playButton: some View {
        Button { Self.tap(blocked: blocked, why: why, play: play) } label: {
            HStack(spacing: 9) {
                LobbyIcon(kind: playIcon, color: theme.primaryText)
                Text(playTitle).font(SK.font(19, .black)).lineLimit(1).minimumScaleFactor(0.6)
            }
            .padding(.horizontal, 12)
            .foregroundStyle(theme.primaryText).frame(maxWidth: .infinity, minHeight: height)
            .background(Capsule().fill(blocked ? SK.muted.opacity(0.5) : theme.primary))
        }
        .buttonStyle(.plain).accessibilityAddTraits(blocked ? .isButton : []).accessibilityHint(blocked ? (why ?? "") : "").accessibilityIdentifier(playID)
    }

    private func upgradeContent(icon: Bool) -> some View {
        HStack(spacing: 8) {
            if icon { Image(systemName: "arrow.up.circle.fill").font(.system(size: 20, weight: .heavy)) }
            Text("Upgrade").font(SK.font(19, .black)).lineLimit(1).minimumScaleFactor(0.6)
            if upgradePoints > 0 {
                HStack(spacing: 2) {
                    Image(systemName: "star.fill").font(.system(size: 10, weight: .black))
                    Text("\(upgradePoints)").font(SK.font(13, .black)).monospacedDigit()
                }
                .foregroundStyle(theme.primaryText).padding(.horizontal, 7).frame(minHeight: 22).background(Capsule().fill(theme.primary))
            }
        }
        .padding(.horizontal, 8)
    }

    var body: some View {
        if let upgrade {
            WeightedRow(weights: [1, 1.25], spacing: 12, columns: fillH, bias: columnBias) {
                Button { UIImpactFeedbackGenerator(style: .soft).impactOccurred(); AudioHub.shared.uiTap(); upgrade() } label: {
                    ViewThatFits(in: .horizontal) { upgradeContent(icon: true); upgradeContent(icon: false) }
                        .foregroundStyle(theme.secondaryText)
                        .frame(maxWidth: .infinity, minHeight: height)
                        .background(Capsule().fill(theme.secondaryFill))
                        .overlay(Capsule().strokeBorder(theme.secondaryStroke, lineWidth: 3))
                }
                .buttonStyle(.plain).accessibilityLabel("Upgrade").accessibilityValue(upgradePoints > 0 ? "\(upgradePoints) points to spend" : "").accessibilityIdentifier(upgradeID)
                playButton
            }
        } else { playButton }
    }
}

// MARK: - Option rows

struct LobbySwitchStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        Button { UIImpactFeedbackGenerator(style: .light).impactOccurred(); AudioHub.shared.uiTap(); configuration.isOn.toggle() } label: {
            ZStack(alignment: configuration.isOn ? .trailing : .leading) {
                Capsule().fill(configuration.isOn ? SK.pink : SK.toggleOff)
                Circle().fill(.white).frame(width: 27, height: 27).shadow(color: .black.opacity(0.18), radius: 2, y: 2).padding(2)
            }
            .frame(width: 51, height: 31)
            .frame(minWidth: 51, minHeight: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityValue(configuration.isOn ? "On" : "Off").accessibilityAddTraits(.isToggle)
    }
}

struct LobbyOptionRow: View {
    let icon: LobbyIcon.Kind, title: String
    @Binding var isOn: Bool
    let id: String
    var compact = false
    var body: some View {
        HStack(spacing: 12) {
            LobbyIcon(kind: icon).frame(width: compact ? 30 : 34, height: compact ? 30 : 34).background(RoundedRectangle(cornerRadius: compact ? 10 : 11, style: .continuous).fill(SK.sky.opacity(0.22)))
            Text(title).font(SK.font(compact ? 14.5 : 15.5, .heavy)).foregroundStyle(SK.ink).lineLimit(compact ? 1 : 2).minimumScaleFactor(compact ? 0.6 : 0.8).frame(maxWidth: .infinity, alignment: .leading)
            Toggle("", isOn: $isOn).labelsHidden().toggleStyle(LobbySwitchStyle()).accessibilityLabel(title).accessibilityIdentifier(id)
        }
        .frame(minHeight: compact ? 44 : 50)
    }
}

// MARK: - Sheet

/// A bottom sheet in the mockup's chrome: dim, #FBF7EE, 34 top radius, grab handle, title 26 black and a close button. `full`: reaches up to the top.
struct LobbySheet<Content: View>: View {
    let title: String
    var full = false
    var close: () -> Void
    let content: Content
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var contentH: CGFloat = 0
    /// iPad only: the widest the centred card gets (default 680).
    var padMaxWidth: CGFloat = 680
    func padWidth(_ w: CGFloat) -> Self { var c = self; c.padMaxWidth = w; return c }
    /// A phone: a bar that stays under the scrolling body (the sheet's main button), so it is never below the fold. Not used on iPad (the card is as tall as its content).
    var footer: AnyView?
    func pinnedFooter<V: View>(_ v: V?, height: CGFloat) -> Self { var c = self; c.footer = v.map { AnyView($0) }; c.footerHeight = height; return c }
    var footerHeight: CGFloat = 0
    init(title: String, full: Bool = false, close: @escaping () -> Void, @ViewBuilder content: () -> Content) { self.title = title; self.full = full; self.close = close; self.content = content() }

    var body: some View {
        GeometryReader { g in
            // iPad: ONE presentation in every orientation: a centred card that is exactly as tall as its content (up to 90% of the window), never touching an edge.
            let pad = PadLayout.isPad
            let padCap = min(g.size.height * 0.9, 900)
            ZStack(alignment: pad ? .center : .bottom) {
                PopupScrim(catchesTouches: true).onTapGesture { close() }
                VStack(spacing: 0) {
                    VStack(spacing: 0) {
                        Capsule().fill(SK.ink.opacity(0.22)).frame(width: 38, height: 5).padding(.bottom, 12).accessibilityHidden(true)
                        HStack {
                            Text(title).font(SK.font(26, .black)).foregroundStyle(SK.ink).lineLimit(1).minimumScaleFactor(0.6).accessibilityAddTraits(.isHeader)
                            Spacer()
                            Button { AudioHub.shared.uiTap(); close() } label: {
                                LobbyIcon(kind: .x, color: SK.muted).frame(width: 34, height: 34).background(Circle().fill(SK.ink.opacity(0.08)))
                                    .frame(width: 44, height: 44).contentShape(Circle())
                            }.buttonStyle(.plain).padding(-5).accessibilityLabel("Close").accessibilityIdentifier("lobby-sheet-close")
                        }
                        .padding(.bottom, 12)
                    }
                    .contentShape(Rectangle())
                    .gesture(DragGesture(minimumDistance: 12).onEnded { if $0.translation.height > 60 { close() } })
                    ScrollView { content.padding(.bottom, full || pad ? 0 : 94).background(GeometryReader { Color.clear.preference(key: SheetContentHeight.self, value: $0.size.height) }) }
                        .scrollBounceBehavior(.basedOnSize)
                        .scrollEdgeFadeVertical()
                        .onPreferenceChange(SheetContentHeight.self) { contentH = $0 }
                        .modifier(SheetScrollHeight(full: full && !pad, height: contentH, cap: (pad ? padCap : g.size.height - 2) - 118 - (pad || footer == nil ? 0 : footerHeight + 8)))
                    if let footer, !pad { footer.padding(.top, 8) }
                }
                .padding(.horizontal, 16).padding(.top, 10).padding(.bottom, 12)
                .frame(maxWidth: pad ? padMaxWidth : .infinity)
                .modifier(SheetHeight(full: full && !pad, cap: g.size.height - 2))
                .background(pad ? AnyView(RoundedRectangle(cornerRadius: 34, style: .continuous).fill(SK.sheet).popupGlow(cornerRadius: 34))
                                : AnyView(RoundedRectangle(cornerRadius: 34, style: .continuous).fill(SK.sheet).popupGlow(cornerRadius: 34).padding(.bottom, -40).ignoresSafeArea(edges: .bottom)))
                .padding(pad ? 16 : 0)
                .transition(reduceMotion ? .opacity : (pad ? .scale(scale: 0.94).combined(with: .opacity) : .move(edge: .bottom)))
            }
            .frame(width: g.size.width, height: g.size.height, alignment: pad ? .center : .bottom)
        }
        .accessibilityAddTraits(.isModal)
        .accessibilityAction(.escape) { close() }
    }
}

struct LobbyHowRow: View {
    let icon: LobbyIcon.Kind, title: String, text: String
    var first = false
    var body: some View {
        VStack(spacing: 0) {
            if !first { Rectangle().fill(SK.ink.opacity(0.08)).frame(height: 1) }
            HStack(alignment: .top, spacing: 14) {
                LobbyIcon(kind: icon).frame(width: Coach.disc, height: Coach.disc).background(Circle().fill(SK.honey))          // (the tutorial card's disc, title and body type: Tutorial/CoachTokens.swift)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(Coach.title()).foregroundStyle(Coach.ink)
                    Text(text).font(Coach.body()).foregroundStyle(Coach.muted).lineSpacing(2.5)
                }
                .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
            .padding(.vertical, 12).padding(.horizontal, 2)
        }
        .accessibilityElement(children: .combine)
    }
}

/// The How to play rows in one sheet.
struct LobbyHowSheet: View {
    let rows: [(LobbyIcon.Kind, String, String)]
    var close: () -> Void
    var body: some View {
        LobbySheet(title: "How to play", close: close) {
            VStack(spacing: 0) {
                ForEach(rows.indices, id: \.self) { i in LobbyHowRow(icon: rows[i].0, title: rows[i].1, text: rows[i].2, first: i == 0) }
            }
        }
        .accessibilityIdentifier("lobby-how")
        .tipHold("lobby-how")
    }
}

// MARK: - Locked-card hint

/// Shows `text` in place of the info line for about 3 seconds.
@MainActor
@Observable
final class LobbyHint {
    nonisolated deinit {}          // (not an isolated deinit: it aborts on the iOS 26.2 runtime, see RoomSwitchTeardownTests)
    var text: String?
    @ObservationIgnored private var task: Task<Void, Never>?
    func show(_ t: String, seconds: Double = 3) {
        UIImpactFeedbackGenerator(style: .soft).impactOccurred()
        text = t
        UIAccessibility.post(notification: .announcement, argument: t)
        task?.cancel()
        task = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
            if !Task.isCancelled { self?.text = nil }
        }
    }
}

private struct SheetHeight: ViewModifier {
    let full: Bool, cap: CGFloat
    func body(content: Content) -> some View { if full { content.frame(height: cap) } else { content } }
}

private struct SheetContentHeight: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}
/// A sheet's scrolling body: all the room it can have when `full`, else exactly its content (up to what the screen allows).
private struct SheetScrollHeight: ViewModifier {
    let full: Bool, height: CGFloat, cap: CGFloat
    func body(content: Content) -> some View {
        if full { content.frame(maxHeight: .infinity) } else { content.frame(height: min(max(height, 1), cap)) }
    }
}

/// `scrollEdgeFade()` only when `on`.
struct FadeIf: ViewModifier {
    var on: Bool
    @ViewBuilder func body(content: Content) -> some View { if on { content.scrollEdgeFade() } else { content } }
}
