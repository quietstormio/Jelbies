//
//  LobbyPicker.swift
//  What the competition lobbies (Track, Volleyball, the Studio) share beyond the frame: the per-event colour theme, the Jelbie picker (always three equal rounded tiles) and the
//  stats card (label, bar, value rows). The screens differ in colours and in what they put in the card, never in this layout.
//

import SwiftUI

// MARK: - Theme

/// The colours of one event's lobby. Passed down through the environment so the shared pieces never fork.
struct LobbyTheme {
    var background: Color
    /// Titles and labels sitting on the background.
    var heading: Color
    var subheading: Color
    var card: Color
    /// A selected Jelbie tile: fill and ring.
    var accent: Color
    var accentRing: Color
    var tile: Color
    var primary: Color
    var primaryText: Color
    var secondaryFill: Color
    var secondaryStroke: Color
    var secondaryText: Color

    /// Track: the cream lobby with the honey picks.
    static let cream = LobbyTheme(background: SK.cream, heading: SK.ink, subheading: SK.muted, card: SK.card, accent: SK.honey, accentRing: SK.honeyDeep, tile: Color.white.opacity(0.88),
                                  primary: SK.pinkStrong, primaryText: .white, secondaryFill: Color.white.opacity(0.92), secondaryStroke: SK.ink, secondaryText: SK.ink)
    /// Volleyball: sand and sea (the court art's colours).
    static let beach = LobbyTheme(background: Color(hex: 0xF8ECCB), heading: SK.ink, subheading: SK.muted, card: Color.white.opacity(0.78), accent: Color(hex: 0xBFE4EE), accentRing: Color(hex: 0x2F7FA3),
                                  tile: Color.white.opacity(0.88), primary: Color(hex: 0x276F94), primaryText: .white, secondaryFill: Color.white.opacity(0.92), secondaryStroke: Color(hex: 0x276F94), secondaryText: SK.ink)
    /// The Studio: the purple hall, the cream card, the gold call to action.
    static let studio = LobbyTheme(background: ShowUI.hall, heading: ShowUI.light, subheading: ShowUI.lilacPale, card: SK.cream, accent: ShowUI.gold, accentRing: ShowUI.goldDeep,
                                   tile: SK.cream, primary: ShowUI.gold, primaryText: SK.ink, secondaryFill: SK.cream, secondaryStroke: ShowUI.lilacPale, secondaryText: SK.ink)
}

private struct LobbyThemeKey: EnvironmentKey { static let defaultValue = LobbyTheme.cream }
extension EnvironmentValues {
    var lobbyTheme: LobbyTheme {
        get { self[LobbyThemeKey.self] }
        set { self[LobbyThemeKey.self] = newValue }
    }
}

/// The two-column page's tile row: three equal slots whose height comes from the WIDTH it is offered (not from a measured `@State`): at least `minH(slot width)`, at most `growth` times that, otherwise the offered height.
private struct PickerTileRow: Layout {
    var gap: CGFloat, growth: CGFloat, minH: (CGFloat) -> CGFloat
    private func base(_ w: CGFloat) -> CGFloat { minH((w - 12) / 3) }          // (the row's width less the strip's border and gaps, over three: the width the tile's picture is sized from)
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let iw = proposal.width ?? 300, b = base(iw)
        return CGSize(width: iw, height: min(max(proposal.height ?? b, b), b * growth))
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let sw = (bounds.width - 2 * gap) / 3
        for (i, v) in subviews.enumerated() { v.place(at: CGPoint(x: bounds.minX + CGFloat(i) * (sw + gap), y: bounds.minY), anchor: .topLeading, proposal: ProposedViewSize(width: sw, height: bounds.height)) }
    }
}

private struct PickerRowHeight: ViewModifier {
    var fill: Bool, cap: CGFloat, lobby: Bool
    func body(content: Content) -> some View {
        if fill { content }          // (the two-column page: PickerTileRow clamps its own height)
        else { content.padFitHeight(lobby) }
    }
}

private extension View {
    /// iPad only: take the children's own height (iPhone unchanged).
    @ViewBuilder func padFitHeight(_ lobby: Bool) -> some View {
        if PadLayout.isPad && lobby { fixedSize(horizontal: false, vertical: true) } else { self }
    }
}

// MARK: - The Jelbie picker

/// One rounded container (the stats card's radius) split into three equal segments by hairlines, full width and edge to edge: one segment per Jelbie (his whole head, large, and his
/// name). `selected` segments take the theme's accent; spare slots (fewer than three Jelbies) are a faint dashed inset that does nothing. `selectCount` is only the label
/// ("Pick 1" / "Pick 2"): the screen decides what a tap does.
struct LobbyJelbiePicker: View {
    let care: GameCare
    var title: String
    var selected: [Int]
    var selectCount = 1
    var id = "lobby-picker"
    /// The accessibility identifier of a Jelbie's tile.
    var tileID: (JellyProfile) -> String = { "who-\($0.id)" }
    /// Park friends who fill the first spare slots as selected tiles (Volleyball with one Jelbie).
    var friends: [ParkVisitor] = []
    var friendID = "volley-who-friend"
    /// A blocker (the partner rule): replaces the hint in the same fixed slot.
    var blocker: String? = nil
    /// One muted line under the row, and (optional) a small button at its right.
    var footnote: String? = nil
    var footnoteButton: (title: String, id: String, action: () -> Void)? = nil
    /// The first this many spare slots (after the friends) are locked: a lock and `lockedText`.
    var lockedCount = 0
    var lockedText = "Needs a Partner"
    /// Non-nil (the Bag): spare slots are greyed placeholder tiles with a "+" and this accessibility label. Nil (the lobbies): the faint dashed inset, unchanged.
    var emptyLabel: String? = nil
    /// The largest head, in points (the lobbies keep 140; the Bag in landscape passes a small one).
    var portraitCap: CGFloat = 140
    /// Compact height (iPhone landscape: the Bag, the Shop): each tile is the head on the left at the tile's full height with the name to its right, so the picture fills the tile instead of sitting small above the name.
    var sideBySide = false
    /// false (the Bag): no fixed footnote strip under the row. The lobbies keep it.
    var showNote = true
    /// Jelbies who already have the thing this picker is for (the Shop's per-Jelbie tricks): a check, and the tile cannot be picked.
    var checked: Set<Int> = []
    /// 1st places this Jelmiko has on the screen's current course (the Jelly Race lobby); 0 = no badge. A gold trophy sits in the tile's top-trailing corner.
    var wonCount: (JellyProfile) -> Int = { _ in 0 }
    /// The Jelly Race lobby: this Jelmiko has won every course; a "Grand Champion" pill sits low on the tile, above the name.
    var grandChampion: (JellyProfile) -> Bool = { _ in false }
    /// A tap on the crown or the trophy (never also a pick): the screen shows the explainer. Nil = the badges are plain pictures.
    var onBadge: ((LobbyBadgeTap) -> Void)? = nil
    /// The two-column page: the gap under the heading (the place picker's heading under-gap on this lobby: 8, the Jelly Show's 12), so the two cards start level.
    var padHeadingGap: CGFloat = 8
    /// The blank slot under the row when there is no footnote / blocker (28 on every lobby; the Jelly Show on a phone asks for less so its whole page fits).
    var noteGap: CGFloat = 28
    var pick: (Int) -> Void
    @Environment(\.lobbyTheme) private var theme
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var rowW: CGFloat = 0
    static let slots = 3
    static let radius: CGFloat = 24
    /// Concentric rule (inner radius = outer radius - inset): the container's border, then an even gap, then the tiles; every tile, its ring and its badges follow from the 24 pt container.
    static let border: CGFloat = 2
    static let gap: CGFloat = 4
    static let tileRadius: CGFloat = radius - border - gap          // 18
    /// The selected tile's ring sits this far inside the tile (radius 18 - 4 = 14).
    static let ringInset: CGFloat = 4
    static let ringRadius: CGFloat = tileRadius - ringInset
    /// A badge (26 pt disc) sits so that its edge is `tileRadius - 13` from both tile edges: its centre is the tile corner's arc centre.
    static let badgeSize: CGFloat = 26
    static let badgeInset: CGFloat = tileRadius - badgeSize / 2          // 5
    /// The row never gets wider than this (iPad).
    static let maxRow: CGFloat = 600

    /// iPad two-column page (LobbyKit.swift): the picker's tiles (and the pictures in them) take the column's free height, up to this many times their design height.
    @Environment(\.lobbyFillHeight) private var fillH
    static let fillGrowth: CGFloat = 2.0
    @Environment(\.verticalSizeClass) private var vscEnv
    private var vscCompact: Bool { vscEnv == .compact }
    var body: some View {
        let roster: [JellyProfile] = care.jellies.prefix(Self.slots).map { $0 }
        let segW = max((rowW - 2 * (Self.border + Self.gap) - 2 * Self.gap) / 3, 90)
        let longName = sideBySide && ((roster.map { $0.name.count } + friends.map { $0.name.count }).max() ?? 0) > 9
        let narrowName = sideBySide && segW < 125 && ((roster.map { $0.name.count } + friends.map { $0.name.count }).max() ?? 0) > 6          // (an iPhone SE-width tile: the head steps down so a name like Lavender keeps its whole word)
        let basePortrait = min(segW * (sideBySide ? (narrowName ? 0.38 : 0.5) : 0.74), portraitCap, longName ? 72 : .infinity)          // a long name gets more width: the head shrinks a little (still well over the old 58 pt)
        // fill mode: the tile may grow to `fillGrowth` times its design height; the picture grows with it (whole, never wider than its tile), the name stays under it
        // the tile may grow to `fillGrowth` times its design height; the picture grows with it as far as the tile is wide (0.92 of it), whole and centred
        let portrait = basePortrait, tileCap = height(basePortrait) * Self.fillGrowth
        let shape = RoundedRectangle(cornerRadius: Self.radius, style: .continuous)
        VStack(alignment: .leading, spacing: 0) {
            if fillH {          // the two-column page: the heading is built like the place picker's (LobbyLabelRow) so the two headings share one baseline
                HStack(alignment: .firstTextBaseline) {
                    Text(title).font(SK.font(17, .black)).foregroundStyle(theme.heading).accessibilityAddTraits(.isHeader)
                    Spacer(minLength: 8)
                    Text("Pick \(selectCount)").font(SK.font(PadLayout.min13(12.5), .bold)).foregroundStyle(theme.subheading)
                }
                .padding(.horizontal, 2).padding(.bottom, padHeadingGap)
            } else {
            HStack(alignment: .center) {          // the same height on every lobby
                Text(title).font(SK.font(17, .black)).foregroundStyle(theme.heading).accessibilityAddTraits(.isHeader)
                Spacer(minLength: 8)
                Text("Pick \(selectCount)").font(SK.font(PadLayout.min13(12.5), .bold)).foregroundStyle(theme.subheading)
            }
            .padding(.horizontal, 2).frame(height: 34)
            }
            tileRow(roster: roster, portrait: portrait)
            .padding(Self.gap)          // the tiles are cards of their own, an even gap from the border and from each other
            .modifier(PickerRowHeight(fill: fillH, cap: tileCap + 2 * Self.gap, lobby: showNote))          // iPad: the tiles take the children's height (never the whole proposal); in fill mode the column's free height up to the cap
            .background(shape.fill(theme.tile))
            .overlay(shape.strokeBorder(SK.ink.opacity(0.14), lineWidth: Self.border))
            .frame(maxWidth: (PadLayout.isPad && showNote) ? .infinity : Self.maxRow)          // iPad: the row fills the column like the stats card
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { rowW = $0 }
            // one fixed slot under the strip, on every lobby: the hint, or the blocker in its place (with the way out beside it). Nothing below it ever moves.
            if showNote {
                let noteText = Text(blocker ?? footnote ?? " ").font(SK.font(PadLayout.min13(12), .bold)).foregroundStyle(theme.subheading)
                if let b = footnoteButton {
                    // The way out: its own row in the normal flow (even 12 pt above and below), the text wrapping beside the button, or the button under the text when the width is tight.
                    let button = Button { AudioHub.shared.uiTap(); b.action() } label: {
                        Text(b.title).font(SK.font(13, .black)).foregroundStyle(.white).lineLimit(1).minimumScaleFactor(0.7).padding(.horizontal, 12).frame(minHeight: 26)
                            .background(Capsule().fill(theme.primary)).frame(minHeight: 44).contentShape(Rectangle())
                    }.buttonStyle(.plain).accessibilityIdentifier(b.id)
                    Group {
                        if rowW >= 330 {
                            HStack(spacing: 10) {
                                noteText.lineLimit(3).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading).accessibilityIdentifier("\(id)-note")
                                button.fixedSize()
                            }
                        } else {
                            VStack(alignment: .leading, spacing: 0) {
                                noteText.fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading).accessibilityIdentifier("\(id)-note")
                                button
                            }
                        }
                    }
                    .padding(.horizontal, 2).padding(.top, 12).padding(.bottom, 8)
                } else {
                    noteText.lineLimit(2).minimumScaleFactor(0.75).frame(maxWidth: .infinity, alignment: .leading).accessibilityIdentifier("\(id)-note")
                        .padding(.horizontal, 2).frame(height: (fillH && blocker == nil && footnote == nil) ? 8 : (vscCompact && blocker == nil && footnote == nil) ? 6 : (blocker == nil && footnote == nil ? noteGap : 28))          // (a phone on its side: no blank 28 pt slot when there is nothing to say)
                }
            }
        }
        .accessibilityElement(children: .contain).accessibilityIdentifier(id)
    }

    /// The three slots. The two-column page uses `PickerTileRow` (sizes from the offered width, no `@State`); everything else the plain row it always was.
    @ViewBuilder private func tileRow(roster: [JellyProfile], portrait: CGFloat) -> some View {
        if fillH {
            PickerTileRow(gap: Self.gap, growth: Self.fillGrowth, minH: { [portraitCap, typeSize] in min($0 * 0.74, portraitCap) + (typeSize.isAccessibilitySize ? 52 : 34) }) { slots(roster: roster, portrait: portrait) }
        } else {
            HStack(spacing: Self.gap) { slots(roster: roster, portrait: portrait) }
        }
    }
    @ViewBuilder private func slots(roster: [JellyProfile], portrait: CGFloat) -> some View {
        ForEach(0..<Self.slots, id: \.self) { i in
            Group {
                if i < roster.count { segment(roster[i], portrait: portrait) }
                else if i - roster.count < friends.count { friendSegment(friends[i - roster.count], index: i - roster.count, portrait: portrait) }
                else if i - roster.count - friends.count < lockedCount { lockedSegment() }
                else { emptySegment() }
            }
            .frame(maxWidth: .infinity)
        }
    }

    private func height(_ portrait: CGFloat) -> CGFloat { sideBySide ? portraitCap + 8 : portrait + (typeSize.isAccessibilitySize ? 52 : 34) }

    private func highlight(_ on: Bool) -> some View {
        ZStack {
            if on {
                RoundedRectangle(cornerRadius: Self.tileRadius, style: .continuous).fill(theme.accent)
                RoundedRectangle(cornerRadius: Self.ringRadius, style: .continuous).strokeBorder(theme.accentRing, lineWidth: 3).padding(Self.ringInset)
            }
        }
    }

    /// Picture over name (the default), or, at compact height, picture left at the tile's full height and name right.
    @ViewBuilder private func tileContent<C: View>(portrait: CGFloat, spacing: CGFloat, @ViewBuilder _ content: () -> C) -> some View {
        if sideBySide {
            HStack(spacing: 2) { content() }.padding(.vertical, 4).padding(.horizontal, 4)
        } else {
            VStack(spacing: spacing) { content() }.padding(.top, 6).padding(.bottom, 10)
        }
    }

    /// The picture of a tile. On the two-column page it is a flexible slot (at least `base` tall) and the picture grows with the tile, whole and centred, never wider than 0.92 of the tile.
    @ViewBuilder private func slot<C: View>(_ base: CGFloat, @ViewBuilder _ make: @escaping (CGFloat) -> C) -> some View {
        if fillH {
            Color.clear.frame(maxHeight: .infinity)
                .overlay { GeometryReader { g in make(min(g.size.height, g.size.width * 0.92)).frame(width: g.size.width, height: g.size.height) } }
        } else { make(base) }
    }

    /// An iPhone SE-width tile (under 125 pt): the name gets 1 pt of side padding so the whole word fits.
    private var narrowTile: Bool { sideBySide && max((rowW - 2 * (Self.border + Self.gap) - 2 * Self.gap) / 3, 90) < 125 }

    private func segment(_ j: JellyProfile, portrait: CGFloat) -> some View {
        let done = checked.contains(j.id)
        let on = selected.contains(j.id) && !done
        let won = done ? 0 : max(wonCount(j), 0)
        let crown = !done && grandChampion(j)
        let tile = Button { if !done { AudioHub.shared.uiTap(); pick(j.id) } } label: {
            tileContent(portrait: portrait, spacing: 0) {
                slot(portrait) { JelbiePortrait(care: care, who: j.id, size: $0, head: true, frameless: true, centreVisible: sideBySide).accessibilityHidden(true).opacity(done ? 0.55 : 1) }
                Text(j.name).font(SK.font(15.5, .heavy)).foregroundStyle(SK.ink).lineLimit(1).minimumScaleFactor(0.6).multilineTextAlignment(.center).padding(.horizontal, narrowTile ? 1 : 6)
            }
            .frame(maxWidth: .infinity, minHeight: fillH ? nil : height(portrait), maxHeight: fillH ? .infinity : nil)
            .background(highlight(on))
            .overlay(alignment: .topTrailing) {
                if done { Image(systemName: "checkmark.circle.fill").font(.system(size: 22, weight: .black)).foregroundStyle(SK.ink, SK.mint).padding(Self.tileRadius - 11) }          // (a 22 pt disc: centre on the corner's arc centre)
            }
            .contentShape(RoundedRectangle(cornerRadius: Self.tileRadius, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(done ? "\(j.name), already knows it" : Self.label(j.name, won: won) + (grandChampion(j) ? ", Grand Champion" : "")).accessibilityAddTraits(on ? .isSelected : [])
        .accessibilityIdentifier(tileID(j))
        // The badges are their own buttons beside the tile (not inside it): a tap on one explains it and never picks the tile. Each has a 44 pt hit area around its 26 pt disc.
        return tile
            .overlay(alignment: .topLeading) { if crown { badgeButton(.crown, j, won: won) } }          // the crown, top-left, as the trophy is top-right: nothing over the face
            .overlay(alignment: .topTrailing) { if won > 0 { badgeButton(.trophy, j, won: won) } }
    }

    /// The crown / trophy: a 26 pt disc whose centre is the tile corner's arc centre, inside an invisible 44 x 44 hit area.
    @ViewBuilder private func badgeButton(_ kind: LobbyBadgeKind, _ j: JellyProfile, won: Int) -> some View {
        let lead = kind == .crown
        let off = (Coach.minTap - Self.badgeSize) / 2 - Self.badgeInset          // the hit area reaches this far outside the tile
        LobbyBadgeButton(kind: kind, name: j.name, who: j.id, won: won, size: Self.badgeSize, enabled: onBadge != nil) { onBadge?($0) }
            .offset(x: lead ? -off : off, y: -off)
    }

    /// The tile's spoken name: the Jelmiko's, plus whether they have won the course shown.
    static func label(_ name: String, won: Int) -> String {
        won <= 0 ? name : won == 1 ? "\(name), won this course" : "\(name), won this course \(won) times"
    }

    private func friendSegment(_ f: ParkVisitor, index: Int, portrait: CGFloat) -> some View {
        tileContent(portrait: portrait, spacing: 0) {
            slot(portrait) { JelbiePortrait(care: care, who: care.jellies.first?.id ?? 0, size: $0, head: true, friend: f, frameless: true, centreVisible: sideBySide).accessibilityHidden(true) }
            Text(f.name).font(SK.font(14, .heavy)).foregroundStyle(SK.ink).lineLimit(1).minimumScaleFactor(0.6).padding(.horizontal, 6)
        }
        .frame(maxWidth: .infinity, minHeight: fillH ? nil : height(portrait), maxHeight: fillH ? .infinity : nil)
        .background(highlight(true))
        .overlay(alignment: .topTrailing) {
            Text("fills in").font(SK.font(10.5, .black)).foregroundStyle(SK.ink).lineLimit(1).padding(.horizontal, 7).padding(.vertical, 2)
                .background(Capsule().fill(Color.white.opacity(0.9))).padding(.top, 9).padding(.trailing, 9)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Park friend \(f.name), fills in as your teammate").accessibilityAddTraits(.isSelected)
        .accessibilityIdentifier(index == 0 ? friendID : "\(friendID)-\(index)")
    }

    private func lockedSegment() -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: Self.tileRadius, style: .continuous)
                .strokeBorder(theme.subheading.opacity(0.55), style: StrokeStyle(lineWidth: 2, dash: [6, 5]))
            VStack(spacing: 4) {
                Image(systemName: "lock.fill").font(.system(size: 22, weight: .heavy)).foregroundStyle(theme.subheading)
                Text(lockedText).font(SK.font(PadLayout.min13(12.5), .heavy)).foregroundStyle(theme.subheading).multilineTextAlignment(.center).lineLimit(2).minimumScaleFactor(0.7)
            }
            .padding(.horizontal, 10)
        }
        .frame(maxWidth: .infinity, minHeight: 100, maxHeight: fillH ? .infinity : nil)
        .accessibilityElement(children: .ignore).accessibilityLabel("Locked. \(lockedText)")
        .accessibilityIdentifier("\(id)-locked")
    }

    @ViewBuilder private func emptySegment() -> some View {
        if let emptyLabel {
            ZStack {
                RoundedRectangle(cornerRadius: Self.tileRadius, style: .continuous).fill(SK.muted.opacity(0.14))
                RoundedRectangle(cornerRadius: Self.tileRadius, style: .continuous)
                    .strokeBorder(theme.subheading.opacity(0.35), style: StrokeStyle(lineWidth: 2, dash: [6, 5]))
                Image(systemName: "plus").font(.system(size: 26, weight: .heavy)).foregroundStyle(SK.muted.opacity(0.55))
            }
            .frame(maxWidth: .infinity, minHeight: min(100, height(portraitCap)))
            .accessibilityElement(children: .ignore).accessibilityLabel(emptyLabel)
            .accessibilityIdentifier("\(id)-empty")
        } else {
            RoundedRectangle(cornerRadius: Self.tileRadius, style: .continuous)
                .strokeBorder(theme.subheading.opacity(0.35), style: StrokeStyle(lineWidth: 2, dash: [6, 5]))
                .frame(maxWidth: .infinity, minHeight: 100)
                .accessibilityHidden(true)
        }
    }
}

/// A small gold trophy on a cream disc with a thin brown outline ("x N" beside it from two wins): reads on the honey tile and on the white one.
struct WonBadge: View {
    let count: Int
    /// The disc's diameter (26 on a runner tile; a little smaller on a course thumbnail, whose corner is tighter).
    var size: CGFloat = 26
    static let gold = Color(red: 0.93, green: 0.69, blue: 0.10)
    var body: some View {
        Image(systemName: "trophy.fill").font(.system(size: size / 2, weight: .bold)).foregroundStyle(Self.gold)
            .frame(width: size, height: size)
            .background(Circle().fill(SK.cream))
            .overlay(Circle().strokeBorder(SK.ink, lineWidth: 1.25))
            .overlay(alignment: .bottomTrailing) {          // "x N": a small brown count bubble on the disc's lower corner, so the badge never gets wider
                if count > 1 {
                    Text("\u{00D7}\(count)").font(SK.font(10.5, .black)).foregroundStyle(SK.cream).lineLimit(1).fixedSize()
                        .padding(.horizontal, 4).frame(minHeight: 15).background(Capsule().fill(SK.ink)).offset(x: 6, y: 7)
                }
            }
            .accessibilityHidden(true)
            .accessibilityIdentifier("won-badge")
    }
}

/// The tile's Grand Champion mark: a gold crown on a cream disc with a thin brown outline, the same size and style as the trophy `WonBadge` (top-left, opposite it).
struct GrandChampionBadge: View {
    var size: CGFloat = 26
    var body: some View {
        Image(systemName: "crown.fill").font(.system(size: size / 2, weight: .bold)).foregroundStyle(WonBadge.gold)
            .frame(width: size, height: size)
            .background(Circle().fill(SK.cream))
            .overlay(Circle().strokeBorder(SK.ink, lineWidth: 1.25))
            .accessibilityHidden(true)
    }
}

// MARK: - Badge explainers

enum LobbyBadgeKind: Equatable { case crown, trophy }

/// What a tap on a runner tile's badge reports: which badge, whose, the course's win count, and where the badge is (window points) so the card can sit beside it.
struct LobbyBadgeTap: Equatable {
    var kind: LobbyBadgeKind
    var name: String
    var who: Int
    var won: Int
    var frame: CGRect
}

/// The words of the two explainers (shown on the shared CoachCard).
nonisolated enum LobbyBadgeText {
    static func title(_ kind: LobbyBadgeKind) -> String { kind == .crown ? "Grand Champion" : "Course Winner" }
    static func symbol(_ kind: LobbyBadgeKind) -> String { kind == .crown ? "crown.fill" : "trophy.fill" }
    static func body(_ kind: LobbyBadgeKind, name: String, won: Int, course: String) -> String {
        switch kind {
        case .crown: return "\(name) has won every race course!"
        case .trophy: return won == 1 ? "\(name) has won on \(course) once." : "\(name) has won on \(course) \(won) times."
        }
    }
    static func label(_ kind: LobbyBadgeKind, name: String) -> String { kind == .crown ? "\(name), Grand Champion badge" : "\(name), course winner badge" }
}

/// A runner tile's badge as a button: the 26 pt disc inside an invisible 44 x 44 hit area. A plain picture when `enabled` is false.
struct LobbyBadgeButton: View {
    let kind: LobbyBadgeKind
    let name: String
    let who: Int
    let won: Int
    var size: CGFloat = 26
    var enabled = true
    var tap: (LobbyBadgeTap) -> Void
    @State private var frame: CGRect = .zero
    var body: some View {
        let disc = Group { if kind == .crown { GrandChampionBadge(size: size) } else { WonBadge(count: won, size: size) } }
        if enabled {
            Button {
                AudioHub.shared.uiTap()
                tap(LobbyBadgeTap(kind: kind, name: name, who: who, won: won, frame: frame))
            } label: {
                disc.frame(width: Coach.minTap, height: Coach.minTap).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frame = $0 }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(LobbyBadgeText.label(kind, name: name)).accessibilityHint("Shows what it means")
            .accessibilityIdentifier(kind == .crown ? "runner-crown-badge" : "runner-trophy-badge")
        } else {
            disc.frame(width: Coach.minTap, height: Coach.minTap).allowsHitTesting(false).accessibilityHidden(true)
        }
    }
}

/// The explainer: the one CoachCard, set beside the badge that was tapped, with a tap-anywhere catcher behind it. Used as a full-screen overlay by the lobby.
/// The card is placed from its MEASURED height: under the badge when it fits above the pinned bar (over the runner's face, never over the course info or the prize chips),
/// else above it; its pointer tip stands just off the badge disc. On an iPad it stays inside the lobby's centred column.
struct LobbyBadgeExplainer: View {
    let tap: LobbyBadgeTap
    let course: String
    var dismiss: () -> Void
    @State private var cardHeight: CGFloat = 104
    /// Room kept free at the bottom for the pinned Upgrade / Go race bar.
    private static let barRoom: CGFloat = 96
    var body: some View {
        GeometryReader { geo in
            let size = geo.size
            let origin = geo.frame(in: .global).origin
            let w = Coach.width(size)
            let badge = tap.frame.offsetBy(dx: -origin.x, dy: -origin.y)
            // The lobby column: the whole screen on a phone, the centred column on an iPad.
            let colW = PadLayout.isPad ? min(size.width, PadLayout.wideColumn) : size.width
            let colMin = (size.width - colW) / 2, colMax = colMin + colW
            // The badge sits near the card's leading corner (a crown top-left of its tile, a trophy top-right); the card slides back only to stay inside the column.
            let x = min(max(badge.midX - min(40, w / 2), colMin + Coach.inset), max(colMax - w - Coach.inset, colMin + Coach.inset))
            // The badge's hit area is 44 pt around a 26 pt disc: the tip stands about 4 pt off the disc (the 12 pt pointer reaches 11 pt out of the card).
            let reach = (Coach.minTap - 26) / 2 - 4 - 11
            let below = badge.maxY - reach + cardHeight <= size.height - Self.barRoom
            let y = below ? badge.maxY - reach : max(badge.minY + reach - cardHeight, 8)
            ZStack(alignment: .topLeading) {
                PopupScrim(catchesTouches: true, hiddenFromAccessibility: false).contentShape(Rectangle()).onTapGesture { dismiss() }
                    .accessibilityLabel("Close").accessibilityAddTraits(.isButton).accessibilityIdentifier("badge-explainer-dismiss")
                CoachCard(symbol: LobbyBadgeText.symbol(tap.kind), title: LobbyBadgeText.title(tap.kind),
                          text: LobbyBadgeText.body(tap.kind, name: tap.name, won: tap.won, course: course),
                          pointer: (up: below, x: badge.midX - x), width: w, identifier: "badge-explainer")
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { cardHeight = $0 }
                    .offset(x: x, y: y)
                    .onTapGesture { dismiss() }
            }
            .frame(width: size.width, height: size.height, alignment: .topLeading)
        }
        .ignoresSafeArea()
        .accessibilityAction(.escape) { dismiss() }
    }
}

/// "Grand Champion": a small honey pill with a crown (the screen's pill style: ink text on honey, a thin cream edge).
struct GrandChampionPill: View {
    var body: some View {
        HStack(spacing: 3) {
            Image(systemName: "crown.fill").font(.system(size: 9, weight: .black))
            Text("Grand Champion").font(SK.font(10, .black)).lineLimit(1).minimumScaleFactor(0.6)
        }
        .foregroundStyle(SK.ink).padding(.horizontal, 7).frame(height: 20)
        .background(Capsule().fill(SK.honey)).overlay(Capsule().strokeBorder(SK.cream, lineWidth: 1.5))
        .accessibilityHidden(true).accessibilityIdentifier("grand-champion")
    }
}

// MARK: - The stats card

/// One row: a name, a bar, and a value (a number, or a short note such as the Show's hints).
struct LobbyStatRow: Identifiable {
    var id: String { label }
    var label: String
    var value: Float
    var color: Color
    /// nil: the number 0...100 from `value`.
    var note: String? = nil
}

struct LobbyStatGroup: Identifiable {
    var id: String
    var name: String? = nil
    var rows: [LobbyStatRow] = []
    /// Replaces the rows (the Park friend).
    var custom: AnyView? = nil
}

/// The two-column page: the width of the one-line note column of a stats card (its widest note, measured), set by `LobbyStatsCard`; nil = `LobbyStatRowView.padNoteWidth`.
private struct LobbyNoteWidthKey: EnvironmentKey { static let defaultValue: CGFloat? = nil }
extension EnvironmentValues {
    fileprivate var lobbyNoteWidth: CGFloat? { get { self[LobbyNoteWidthKey.self] } set { self[LobbyNoteWidthKey.self] = newValue } }
}

struct LobbyStatRowView: View {
    /// iPad: the width of the one-line label column (the longest label, "Neck And Neck" / "Behind Rivals" notes are short; the old two-line score note was about 232 pt at 13 pt heavy).
    static let padNoteWidth: CGFloat = 238
    let row: LobbyStatRow
    /// Name and number on one line, the bar under them: for three columns.
    var stacked = false
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.verticalSizeClass) private var vsc
    @Environment(\.lobbyFillHeight) private var fillH          // the two-column iPad page: every bar track is at least `barMin` (design points) long
    @Environment(\.lobbyNoteWidth) private var noteW
    static let barMin: CGFloat = 96
    @ScaledMetric(relativeTo: .body) private var labelW: CGFloat = 58
    var body: some View {
        if stacked { stackedBody } else { rowBody }
    }
    private var stackedBody: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 4) {
                Text(row.label).font(SK.font(13, .heavy)).foregroundStyle(SK.ink).lineLimit(1).minimumScaleFactor(0.7)
                Spacer(minLength: 2)
                Text("\(Int((row.value * 100).rounded()))").font(SK.font(13, .black)).foregroundStyle(SK.ink).monospacedDigit()
            }
            LobbyBar(value: row.value, color: row.color, height: 9).frame(minWidth: fillH ? Self.barMin : nil)
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(row.label) \(Int((row.value * 100).rounded())) out of 100")
    }
    private var rowBody: some View {
        let oneLineOK = PadLayout.isPad && !typeSize.isAccessibilitySize
        return Group {
            if fillH { ViewThatFits(in: .horizontal) { rowContent(oneLine: oneLineOK); rowContent(oneLine: false) } }          // (a bar is never shorter than barMin: the note wraps, as on the phone, before the bar shrinks)
            else { rowContent(oneLine: oneLineOK) }
        }
        .frame(minHeight: vsc == .compact ? 18 : 22)          // (a phone on its side: tighter rows so the card fits the column)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(row.label) \(row.note ?? "\(Int((row.value * 100).rounded())) out of 100")")
    }
    private func rowContent(oneLine: Bool) -> some View {
        HStack(spacing: 8) {
            Text(row.label).font(SK.font(14.5, .heavy)).foregroundStyle(SK.ink).lineLimit(1).minimumScaleFactor(0.7).frame(width: min(labelW, 120), alignment: .leading)
            LobbyBar(value: row.value, color: row.color, height: 10).frame(minWidth: fillH ? Self.barMin : 24, maxWidth: fillH && row.note != nil && !oneLine ? Self.barMin : nil)          // (wrapped note on the two-column page: the bar keeps 96 pt and the note takes the rest of the row)
            if let n = row.note, oneLine {
                // iPad: every right-hand label on ONE line at one size, in one column of the same width on every row (the phone's 126 pt column wrapped the long ones)
                Text(n.replacingOccurrences(of: "\n", with: " ")).font(SK.font(PadLayout.min13(12), .heavy)).foregroundStyle(SK.muted).lineLimit(1).fixedSize(horizontal: true, vertical: false)
                    .frame(width: fillH ? (noteW ?? Self.padNoteWidth) : Self.padNoteWidth, alignment: .leading)
            } else if let n = row.note {
                Text(n).font(SK.font(PadLayout.min13(12), .heavy)).foregroundStyle(SK.muted).lineLimit(2).minimumScaleFactor(0.8).fixedSize(horizontal: false, vertical: true)
                    .frame(width: fillH ? nil : (typeSize.isAccessibilitySize ? 120 : 126), alignment: .leading).frame(maxWidth: fillH ? .infinity : nil, alignment: .leading).padding(.vertical, fillH ? 4 : 0)          // (the two-column page: wrapped notes of neighbouring rows must not touch)
            } else {
                Text("\(Int((row.value * 100).rounded()))").font(SK.font(14.5, .black)).foregroundStyle(SK.ink).monospacedDigit().frame(minWidth: 28, alignment: .trailing)
            }
        }
    }
}

/// The card under the picker: a title (and an optional trailing button), then one or two groups of rows. Two groups sit side by side when they fit, else stacked.
struct LobbyStatsCard<Trailing: View, Footer: View>: View {
    var title: String
    var groups: [LobbyStatGroup]
    var id: String
    let trailing: Trailing
    let footer: Footer
    /// The card's inner padding (the Jelly Show passes `Space.card` all round; the default is every other lobby's).
    var pad = EdgeInsets(top: 12, leading: 14, bottom: 12, trailing: 14)
    func padded(_ all: CGFloat) -> Self { var c = self; c.pad = EdgeInsets(top: all, leading: all, bottom: all, trailing: all); return c }
    init(title: String, groups: [LobbyStatGroup], id: String, @ViewBuilder trailing: () -> Trailing = { EmptyView() }, @ViewBuilder footer: () -> Footer = { EmptyView() }) {
        self.title = title; self.groups = groups; self.id = id; self.trailing = trailing(); self.footer = footer()
    }

    private func groupView(_ g: LobbyStatGroup) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            if let n = g.name { Text(n).font(SK.font(15.5, .black)).foregroundStyle(SK.ink).lineLimit(1).accessibilityAddTraits(.isHeader) }
            if let c = g.custom { c } else { ForEach(g.rows) { LobbyStatRowView(row: $0, stacked: groups.count >= 3) } }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .accessibilityElement(children: .contain).accessibilityIdentifier(g.id)
    }

    @Environment(\.lobbyFillHeight) private var fillH
    /// The widest one-line note of the card at its font (13 pt heavy, as `LobbyStatRowView` draws it), plus 2.
    private var widestNote: CGFloat? {
        guard fillH else { return nil }
        let size = JFont.scaledSize(PadLayout.min13(12))
        let d = UIFont.systemFont(ofSize: size, weight: .heavy).fontDescriptor.withDesign(.rounded)
        let font = d.map { UIFont(descriptor: $0, size: size) } ?? UIFont.systemFont(ofSize: size, weight: .heavy)
        let w = groups.flatMap { $0.rows }.compactMap { $0.note }.map { ($0.replacingOccurrences(of: "\n", with: " ") as NSString).size(withAttributes: [.font: font]).width }.max()
        return w.map { ceil($0) + 2 }
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text(title).font(SK.font(19, .black)).foregroundStyle(SK.ink).accessibilityAddTraits(.isHeader)
                Spacer(minLength: 8)
                trailing
            }
            if groups.count > 1 {
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .top, spacing: groups.count >= 3 ? 14 : 22) { ForEach(groups) { groupView($0) } }
                    VStack(alignment: .leading, spacing: 14) { ForEach(groups) { groupView($0) } }
                }
            } else if let g = groups.first {
                groupView(g)
            }
            footer
        }
        .lobbyCard(padding: pad)
        .environment(\.lobbyNoteWidth, widestNote)
        .accessibilityElement(children: .contain).accessibilityIdentifier(id)
    }
}
