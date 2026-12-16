//
//  CoachCard.swift
//  The one card. Every tutorial step, tip, the first-hungry reminder and the Show's "Pick a move" is this view; a card only differs in which parts it has:
//      header   [icon disc] + title                      (the title is always the same type; the disc is left out when there is none)
//      body     one short line (optional)
//      rows     the intro's list (optional)
//      footer   [dots] ........ [primary button] [Skip]  (ONE row, one height; each part optional; the row is left out when it has no part)
//  Same fill, radius, padding, fonts and spacing everywhere (CoachTokens.swift). The card's height hugs its content. When the card is taller than the room it was given, the top part
//  (header, body, rows) scrolls and the footer stays put: nothing is ever cropped, at any Dynamic Type size. At accessibility sizes the footer stacks (dots, button, Skip).
//

import SwiftUI

struct CoachRow: Equatable, Identifiable {
    var id: String { text }
    let symbol: String          // an SF Symbol, or "coin" for the JellyCoin icon
    let color: UInt32
    let text: String
}

/// One line of a score-parts list (the Show's "How Judges Score" card): a round icon badge in the bar's colour, the name, a points pill and one short line.
struct CoachScorePart: Equatable, Identifiable {
    var id: String { name }
    let symbol: String
    let color: Color
    let name: String
    let points: String
    let line: String
}

/// The intro card's numbers (one structure, three sizes): tall = an iPhone held sideways in a side pane (one column); regular / small = upright phone and iPad (two columns).
struct CoachIntroStyle: Equatable {
    var title: CGFloat, sub: CGFloat, label: CGFloat, disc: CGFloat, rowGap: CGFloat, pad: CGFloat, gap: CGFloat
    var cols: Int, buttonFont: CGFloat, buttonPad: CGFloat, dots: Bool
    var buttonH: CGFloat = 44          // (a scaled card draws 44 / scale so the buttons are 44 pt on the screen)
    var btnGap: CGFloat = 0          // (extra air above the button row)
    static let tall = CoachIntroStyle(title: 15, sub: 13, label: 14, disc: 26, rowGap: 6, pad: 16, gap: 12, cols: 1, buttonFont: 15, buttonPad: 10, dots: false)
    static let regular = CoachIntroStyle(title: 20, sub: 14, label: 15, disc: 30, rowGap: 8, pad: 18, gap: 14, cols: 2, buttonFont: 17, buttonPad: 18, dots: true)
    /// The intro card held sideways (phone and iPad): a wide, short rectangle, three columns x two rows of care lines.
    static let wide = CoachIntroStyle(title: 16, sub: 13, label: 13, disc: 22, rowGap: 7, pad: 13, gap: 7, cols: 3, buttonFont: 17, buttonPad: 18, dots: true, btnGap: 3)
    /// The same card for the shortest screens (the SE held sideways, 375 pt high): a little less air so the card stays above 62 % of the height.
    static let wideTight = CoachIntroStyle(title: 16, sub: 13, label: 13, disc: 22, rowGap: 4, pad: 10, gap: 4, cols: 3, buttonFont: 17, buttonPad: 18, dots: true)
    static func wide(height: CGFloat) -> CoachIntroStyle { height < 420 ? .wideTight : .wide }
    static let small = CoachIntroStyle(title: 16, sub: 13, label: 14, disc: 24, rowGap: 8, pad: 11, gap: 10, cols: 2, buttonFont: 17, buttonPad: 18, dots: true, btnGap: 5)
}

struct CoachCard: View {
    var symbol: String? = nil
    var title: String? = nil
    var text: String? = nil
    var rows: [CoachRow] = []
    var columns = 1
    /// A list of score parts (icon badge, name + points pill, one line) with a quiet total line under it; replaces the numbered-steps body.
    var parts: [CoachScorePart] = []
    var partsTotal: String? = nil
    var button: String? = nil
    var buttonID = "coach-button"
    var buttonHint: String? = nil
    var onButton: () -> Void = {}
    var dots: (current: Int, count: Int)? = nil
    var onSkip: (() -> Void)? = nil
    /// A tip / coach card: a quiet "Disable" chip next to the primary button; tapping it asks "Disable Helpers?" (Yes / No) on this same card. Yes calls this.
    var onDisable: (() -> Void)? = nil
    var skipLabel = "Skip"
    var skipIcon: String? = "forward.fill"
    var skipHint = "Skips the tutorial"
    var skipID = "tutorial-skip"
    var chipHeight: CGFloat? = nil
    /// An SF Symbol at the header's trailing end (Pick a move's arrow toward the trick cards).
    var trailing: String? = nil
    /// Pointer toward the ring: `up` = the tip points up (the card is below its ring); x = the pointer's centre inside the card.
    var pointer: (up: Bool, x: CGFloat)? = nil
    /// nil = as wide as it is offered (a card inside a layout, e.g. Pick a move).
    var width: CGFloat? = nil
    /// The room the card was given; the top part scrolls when the card would be taller.
    var maxHeight: CGFloat? = nil
    var identifier = "coach-card"
    /// iPad: a floating tip / tutorial card (it has a width in window points) is drawn `Coach.padScale` times bigger. Off for cards inside a layout (Pick a move, the lobby badge, the race card).
    var padScaled = false
    /// iPad: draw at this scale instead of `Coach.padScale` (the tutorial intro card steps down so it clears the spotlight circle).
    var scaleOverride: CGFloat? = nil
    /// The tour's intro card: its own structure (title, subtitle, a grid of care lines, one button row: Skip + Show me how).
    var intro: CoachIntroStyle? = nil
    /// A short phone (the SE, under 700 pt high): smaller title / body / button type and tighter padding. Off everywhere else: the card is then exactly as before.
    var compact = false
    /// The unseen copy the placement measures: no identifiers, hidden from VoiceOver and the UI tests.
    var measuring = false
    @AccessibilityFocusState private var textFocus: Bool
    @State private var confirming = false
    /// The "Disable Helpers?" card: its footer is two equal pills, No then Yes.
    private var yesNo: Bool { skipLabel == "No" }

    init(symbol: String? = nil, title: String? = nil, text: String? = nil, rows: [CoachRow] = [], columns: Int = 1, parts: [CoachScorePart] = [], partsTotal: String? = nil, button: String? = nil, buttonID: String = "coach-button", buttonHint: String? = nil,
         onButton: @escaping () -> Void = {}, dots: (current: Int, count: Int)? = nil, onSkip: (() -> Void)? = nil, onDisable: (() -> Void)? = nil, trailing: String? = nil, pointer: (up: Bool, x: CGFloat)? = nil,
         width: CGFloat? = nil, maxHeight: CGFloat? = nil, identifier: String = "coach-card", measuring: Bool = false, padScaled: Bool = false, scaleOverride: CGFloat? = nil, intro: CoachIntroStyle? = nil, compact: Bool = false,
         skipLabel: String = "Skip", skipIcon: String? = "forward.fill", skipHint: String = "Skips the tutorial", skipID: String = "tutorial-skip", chipHeight: CGFloat? = nil) {
        self.skipLabel = skipLabel; self.skipIcon = skipIcon; self.skipHint = skipHint; self.skipID = skipID; self.chipHeight = chipHeight
        self.symbol = symbol; self.title = title; self.text = text; self.rows = rows; self.columns = columns; self.parts = parts; self.partsTotal = partsTotal; self.button = button; self.buttonID = buttonID; self.buttonHint = buttonHint
        self.onButton = onButton; self.dots = dots; self.onSkip = onSkip; self.onDisable = onDisable; self.trailing = trailing; self.pointer = pointer; self.width = width; self.maxHeight = maxHeight; self.identifier = identifier; self.measuring = measuring; self.padScaled = padScaled; self.scaleOverride = scaleOverride; self.intro = intro; self.compact = compact
    }

    private var hasFooter: Bool { dots != nil || button != nil || onSkip != nil || onDisable != nil }

    var body: some View {
        if confirming, onDisable != nil {
            // "Disable Helpers?": the same card, same place and width, with Yes (the primary button) and No (the quiet chip). No goes back to the card; Yes turns every tip and coach card off.
            CoachCard(symbol: "lightbulb.slash", title: "Disable Helpers?", text: "This turns off all tips and how-to cards. You can turn them back on anytime in Settings \u{203A} Show Tips Again.", button: "Yes", buttonID: "disable-yes", buttonHint: "Turns off all tips",
                      onButton: { confirming = false; onDisable?() }, onSkip: { confirming = false }, pointer: pointer, width: width, maxHeight: maxHeight,
                      identifier: identifier + "-disable", padScaled: padScaled, scaleOverride: scaleOverride, compact: compact,
                      skipLabel: "No", skipIcon: nil, skipHint: "Goes back to the card", skipID: "disable-no", chipHeight: compact ? 34 : 44)
        } else {
            normalBody
        }
    }

    @ViewBuilder private var normalBody: some View {
        // iPad: a card with a width (a floating tip / tutorial card) is laid out at its phone design size and drawn `Coach.padScale` times bigger; its width, room and pointer arrive in WINDOW points,
        // so every placement function keeps working in window points (UI/PadFit.swift). iPhone, and a card with no width (inside a layout): the card as it was.
        let s = !padScaled || width == nil ? 1 : (scaleOverride ?? Coach.padScale)
        if s != 1, let w = width {
            PadScaled(scale: s) { card(width: w / s, maxHeight: maxHeight.map { $0 / s }, pointer: pointer.map { (up: $0.up, x: $0.x / s) }, scale: s) }
                .coordinateSpace(name: "coach-card-outer")
                .overlayPreferenceValue(CoachLocalButtonKey.self) { local in          // the button's frame in the card's own (unscaled) space -> window points
                    GeometryReader { g in
                        let o = g.frame(in: .global).origin
                        Color.clear.preference(key: CoachButtonFrameKey.self, value: local.map { CGRect(x: o.x + $0.minX * s, y: o.y + $0.minY * s, width: $0.width * s, height: $0.height * s) } ?? .zero)
                    }
                }
        } else {
            card(width: width, maxHeight: maxHeight, pointer: pointer, scale: 1)
        }
    }

    private func card(width: CGFloat?, maxHeight: CGFloat?, pointer: (up: Bool, x: CGFloat)?, scale: CGFloat) -> some View {
        let verticalRoom = maxHeight.map { $0 - 2 * Coach.inset }
        return VStack(alignment: .leading, spacing: gap) {
            if let st = intro {
                introContent(st)
            } else if let verticalRoom {
                ViewThatFits(in: .vertical) {
                    top
                    ScrollView(.vertical, showsIndicators: true) { top }
                        .frame(maxHeight: max(verticalRoom - footerEstimate, 80))
                }
            } else {
                top
            }
            if hasFooter, intro == nil { footer(scaled: scale != 1) }
        }
        .padding(.horizontal, intro?.pad ?? (compact ? 14 : Coach.inset)).padding(.vertical, intro?.pad ?? (compact ? 10 : Coach.inset))
        .frame(width: width, alignment: .leading)
        .frame(maxWidth: width == nil ? .infinity : nil, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: Coach.cardRadius, style: .continuous).fill(Coach.fill).shadow(color: Coach.shadow, radius: 10, y: 4))
        .popupGlow(cornerRadius: Coach.cardRadius, enabled: !measuring)
        .overlay(alignment: pointer.map { $0.up ? .topLeading : .bottomLeading } ?? .top) {
            if let pointer, let width {
                CoachPointer(up: pointer.up).fill(Coach.fill).frame(width: 22, height: 12)
                    .offset(x: min(max(pointer.x - 11, 22), width - 44), y: pointer.up ? -11 : 11)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(measuring ? "" : identifier)
        .accessibilityHidden(measuring)
        .coordinateSpace(name: "coach-card-local")
    }

    // MARK: the intro card

    private func introTitle(_ st: CoachIntroStyle) -> some View {
        let t = title ?? ""
        return ViewThatFits(in: .horizontal) {
            Text(t).font(SK.font(st.title, .black)).lineLimit(1).fixedSize(horizontal: true, vertical: false)
            Text(Coach.noOrphan(t)).font(SK.font(st.title, .black)).fixedSize(horizontal: false, vertical: true)
        }
        .foregroundStyle(Coach.ink).accessibilityAddTraits(.isHeader).accessibilityFocused($textFocus).accessibilityIdentifier(measuring ? "" : "coach-title")
    }

    private func introCell(_ r: CoachRow, _ st: CoachIntroStyle, flex: Bool = true) -> some View {
        HStack(spacing: flex ? 10 : 8) {
            if r.symbol == "coin" { JellyCoinIcon(size: st.disc).accessibilityHidden(true) }
            else {
                Image(systemName: r.symbol).font(.system(size: st.disc * 0.5, weight: .bold)).foregroundStyle(.white)
                    .frame(width: st.disc, height: st.disc).background(Circle().fill(Color(hex: r.color))).accessibilityHidden(true)
            }
            Text(r.text).font(SK.font(st.label, .bold)).foregroundStyle(Coach.ink).fixedSize(horizontal: false, vertical: true)          // (never cut: a line that does not fit its half wraps whole)
        }
        .frame(maxWidth: flex ? .infinity : nil, minHeight: st.disc, alignment: .leading)
    }

    /// The care lines: ONE column (the tall form), or two EQUAL columns across the card (the second starts on the card's centre line).
    private func introGrid(_ st: CoachIntroStyle) -> some View {
        if st.cols == 3 { return AnyView(wideGrid(st)) }
        return AnyView(columnGrid(st))
    }

    /// Three columns of two lines: each column as wide as its longest line, the left-over room split evenly between the columns (equal margins, even gaps, rows aligned).
    private func wideGrid(_ st: CoachIntroStyle) -> some View {
        HStack(alignment: .top, spacing: 0) {
            ForEach(0..<3, id: \.self) { c in
                if c > 0 { Spacer(minLength: 12) }
                VStack(alignment: .leading, spacing: st.rowGap) {
                    ForEach(0..<2, id: \.self) { r in
                        let i = c * 2 + r
                        if i < rows.count { introCell(rows[i], st, flex: false) }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func columnGrid(_ st: CoachIntroStyle) -> some View {
        let per = Int((Double(rows.count) / Double(st.cols)).rounded(.up))
        return Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: st.rowGap) {
            ForEach(0..<per, id: \.self) { rIdx in
                GridRow {
                    ForEach(0..<st.cols, id: \.self) { c in
                        let i = c * per + rIdx
                        if i < rows.count { introCell(rows[i], st) } else { Color.clear.frame(height: 1) }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func introContent(_ st: CoachIntroStyle) -> some View {
        return VStack(alignment: .leading, spacing: 0) {
            introTitle(st)
            Text(text ?? "").font(SK.font(st.sub, .medium)).foregroundStyle(Coach.muted).lineLimit(1).minimumScaleFactor(0.85)
                .padding(.top, 4).accessibilityIdentifier(measuring ? "" : "coach-text")
            introGrid(st)
            .padding(.top, st.gap)
            HStack(spacing: 12) {          // the tour family's bottom row: dots at the left, the primary button filling the middle, Skip at the right end (the narrow tall form has no room for the dots)
                if st.dots, let dots { CoachDots(current: dots.current, count: dots.count) }
                if let button { CoachButton(title: button, hint: buttonHint, id: measuring ? "" : buttonID, fill: true, fontSize: st.buttonFont, hPad: st.buttonPad, minHeight: st.buttonH, action: onButton) }
                if let onSkip { CoachSkipChip(id: measuring ? "" : "tutorial-skip", minWidth: 44, fontSize: st.buttonFont, height: st.buttonH, action: onSkip) }
            }
            .padding(.top, st.gap + st.btnGap)          // (the button row: a little more air than the grid has)
        }
    }

    /// A safe guess for the pinned footer's height, used only to size the scroll area.
    private var footerEstimate: CGFloat { hasFooter ? Coach.minTap + Coach.spacing : 0 }

    private var gap: CGFloat { intro != nil ? 0 : (compact ? 6 : Coach.spacing) }
    /// A text with line breaks is a short list: one row per line, a number badge, the words hanging beside it (a wrapped line starts under the first word, never under the badge).
    private var stepLines: [String] { (text ?? "").split(separator: "\n").map(String.init) }
    private var stepsView: some View {
        let badge: CGFloat = compact ? 20 : 24
        return VStack(alignment: .leading, spacing: compact ? 4 : 8) {
            ForEach(Array(stepLines.enumerated()), id: \.offset) { i, line in
                HStack(alignment: .top, spacing: compact ? 8 : 10) {
                    Text("\(i + 1)").font(SK.font(compact ? 12 : 14, .black)).foregroundStyle(.white)
                        .frame(width: badge, height: badge).background(Circle().fill(Coach.accent)).accessibilityHidden(true)
                    Text(line).font(compact ? SK.font(13, .bold) : Coach.body()).foregroundStyle(Coach.muted)
                        .lineSpacing(compact ? 1 : 2).fixedSize(horizontal: false, vertical: true)
                        .frame(minHeight: badge, alignment: .leading)
                }
            }
        }
        .accessibilityElement(children: .ignore).accessibilityLabel(stepLines.enumerated().map { "\($0.offset + 1). \($0.element)" }.joined(separator: " "))
        .accessibilityIdentifier(measuring ? "" : "coach-text")
    }
    @ViewBuilder private var textBlock: some View { if stepLines.count > 1 { stepsView } else { textView } }
    private var textView: some View {
        Text(Coach.noOrphan(text ?? "")).font(compact ? SK.font(13, .bold) : Coach.body()).foregroundStyle(Coach.muted)
            .lineSpacing(compact ? 1 : 2).fixedSize(horizontal: false, vertical: true).accessibilityLabel(text ?? "")
            .accessibilityIdentifier(measuring ? "" : "coach-text")
    }
    private var top: some View {
        VStack(alignment: .leading, spacing: gap) {
            if title != nil || symbol != nil { header }
            if text != nil { textBlock }
            if !rows.isEmpty { rowsView }
            if !parts.isEmpty { partsView }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// The header: [disc] + title (+ trailing symbol). One component for every card.
    private var header: some View {
        HStack(spacing: 12) {
            if let symbol {
                Image(systemName: symbol).font(.system(size: 20, weight: .heavy)).foregroundStyle(Coach.ink)
                    .frame(width: compact ? 30 : Coach.disc, height: compact ? 30 : Coach.disc).background(Circle().fill(SK.honey)).accessibilityHidden(true)
            }
            if let title {
                Text(Coach.noOrphan(title)).font(compact ? SK.font(18, .black) : Coach.title()).foregroundStyle(Coach.ink).fixedSize(horizontal: false, vertical: true)
                    .accessibilityLabel(title).accessibilityAddTraits(.isHeader).accessibilityFocused($textFocus).accessibilityIdentifier(measuring ? "" : "coach-title")
            }
            if let trailing {
                Spacer(minLength: 4)
                Image(systemName: trailing).font(.system(size: 22, weight: .black)).foregroundStyle(Coach.accent).accessibilityHidden(true)
            }
        }
    }

    private var partsView: some View {
        let badge: CGFloat = compact ? 34 : 42
        return VStack(alignment: .leading, spacing: compact ? 12 : 16) {
            ForEach(parts) { p in
                HStack(alignment: .top, spacing: 12) {
                    Image(systemName: p.symbol).font(.system(size: compact ? 16 : 19, weight: .heavy)).foregroundStyle(.white)
                        .frame(width: badge, height: badge).background(Circle().fill(p.color)).accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Text(p.name).font(SK.font(compact ? 16 : 18, .black)).foregroundStyle(Coach.ink).lineLimit(2).fixedSize(horizontal: false, vertical: true)
                            Spacer(minLength: 4)
                            Text(p.points).font(SK.font(13, .black)).foregroundStyle(Coach.ink).monospacedDigit().lineLimit(1).fixedSize()
                                .padding(.horizontal, 10).padding(.vertical, 3).background(Capsule().fill(p.color.opacity(0.28)))
                        }
                        Text(p.line).font(compact ? SK.font(13, .bold) : Coach.body()).foregroundStyle(Coach.muted)
                            .lineSpacing(compact ? 1 : 2).fixedSize(horizontal: false, vertical: true)
                    }
                }
                .accessibilityElement(children: .ignore).accessibilityLabel("\(p.name), \(p.points). \(p.line)")
            }
            if let partsTotal {
                Text(partsTotal).font(SK.font(13, .black)).foregroundStyle(Coach.muted).frame(maxWidth: .infinity, alignment: .trailing).accessibilityIdentifier(measuring ? "" : "coach-parts-total")
            }
        }
        .padding(.top, compact ? 2 : 6)          // (a little more air under the header than between the rows)
        .accessibilityIdentifier(measuring ? "" : "coach-text")
    }

    private var rowsView: some View {
        let cols = max(1, min(columns, rows.count))
        let per = Int((Double(rows.count) / Double(cols)).rounded(.up))
        return HStack(alignment: .top, spacing: 18) {
            ForEach(0..<cols, id: \.self) { c in
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(Array(rows.enumerated()).filter { $0.offset / per == c }.map(\.element)) { r in
                        HStack(spacing: 12) {
                            if r.symbol == "coin" { JellyCoinIcon(size: Coach.disc).accessibilityHidden(true) }
                            else {
                                Image(systemName: r.symbol).font(.system(size: 18, weight: .bold)).foregroundStyle(.white)
                                    .frame(width: Coach.disc, height: Coach.disc).background(Circle().fill(Color(hex: r.color))).accessibilityHidden(true)
                            }
                            Text(r.text).font(Coach.body()).foregroundStyle(Coach.ink).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    /// The footer: dots at the leading end, the primary button and Skip at the trailing end, all in one row of one height; stacked when the row does not fit.
    @ViewBuilder private func footer(scaled: Bool) -> some View {
        if yesNo, let onSkip {
            HStack(spacing: 10) {          // (Yes then No: the same width, height, font and pill; No quiet, Yes red)
                buttonView(scaled: scaled, fill: true, fontSize: compact ? 15 : 17)
                chipFrame(CoachSkipChip(id: measuring ? "" : skipID, fontSize: compact ? 15 : 17, height: compact ? 34 : Coach.minTap, label: skipLabel, icon: skipIcon, hint: skipHint, fill: true, action: onSkip), scaled: scaled)
            }
            .frame(minHeight: compact ? 34 : Coach.minTap)
        } else {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) {
                dotsView
                Spacer(minLength: 4)
                buttonView(scaled: scaled, fontSize: compact ? 15 : nil)
                disableView(scaled: scaled, height: compact ? 34 : 44)
                skipView(scaled: scaled)
            }
            .frame(minHeight: button == nil ? 32 : (compact ? 34 : Coach.minTap))          // (a Skip-only row is as tall as the chip you see: the gap above it is the same 12 pt as above a button; the chip's 44 pt hit area overflows into the padding)
            if button != nil {          // too narrow for one row: the dots on their own line, then ONE row: the primary button fills, Skip at its natural width, both 44 pt tall with the same label size
                VStack(alignment: .leading, spacing: 8) {
                    dotsView
                    HStack(spacing: 8) {
                        buttonView(scaled: scaled, fill: true, fontSize: 15)
                        disableView(scaled: scaled, fontSize: 15, height: 44)
                        if let onSkip { chipFrame(CoachSkipChip(id: measuring ? "" : skipID, minWidth: 44, fontSize: 15, height: 44, label: skipLabel, icon: skipIcon, hint: skipHint, action: onSkip), scaled: scaled) }
                    }
                }
            } else {
                VStack(alignment: .leading, spacing: 4) {
                    dotsView
                    skipView(scaled: scaled)
                }
            }
        }
        }
    }

    @ViewBuilder private var dotsView: some View { if let dots { CoachDots(current: dots.current, count: dots.count) } }
    @ViewBuilder private func buttonView(scaled: Bool, fill: Bool = false, fontSize: CGFloat? = nil) -> some View {
        if let button {
            CoachButton(title: button, hint: buttonHint, id: measuring ? "" : buttonID, fill: fill, fontSize: fontSize, drawnHeight: compact ? 34 : nil, action: onButton)
                .background(GeometryReader { g in
                    if scaled { Color.clear.preference(key: CoachLocalButtonKey.self, value: g.frame(in: .named("coach-card-local"))) }          // (a scaled card: the frame in its own unscaled space; the wrapper maps it to window points)
                    else { Color.clear.preference(key: CoachButtonFrameKey.self, value: g.frame(in: .global)) }
                })
        }
    }
    @ViewBuilder private func skipView(scaled: Bool) -> some View {
        if let onSkip {
            chipFrame(CoachSkipChip(id: measuring ? "" : skipID, height: chipHeight ?? 32, label: skipLabel, icon: skipIcon, hint: skipHint, action: onSkip), scaled: scaled).padding(.vertical, button == nil ? -6 : 0)
        }
    }
    /// The quiet "Disable" chip of a tip / coach card (asks "Disable Helpers?" on the card itself).
    @ViewBuilder private func disableView(scaled: Bool, fontSize: CGFloat? = nil, height: CGFloat) -> some View {
        if onDisable != nil {
            chipFrame(CoachSkipChip(id: measuring ? "" : "tip-disable", minWidth: 44, fontSize: fontSize, height: height, label: "Disable", icon: nil, hint: "Turns off all tips and how-to cards", action: { confirming = true }), scaled: scaled)
        }
    }
    /// A chip next to the primary button also publishes its frame with the button's (the landscape map card lets touches through everywhere but on its buttons).
    @ViewBuilder private func chipFrame<V: View>(_ chip: V, scaled: Bool) -> some View {
        if onDisable != nil || skipLabel == "No" {
            chip.background(GeometryReader { g in
                if scaled { Color.clear.preference(key: CoachLocalButtonKey.self, value: g.frame(in: .named("coach-card-local"))) }
                else { Color.clear.preference(key: CoachButtonFrameKey.self, value: g.frame(in: .global)) }
            })
        } else { chip }
    }
}

/// (iPad, scaled card only) the primary button's frame in the card's own unscaled space.
struct CoachLocalButtonKey: PreferenceKey {
    static let defaultValue: CGRect? = nil
    static func reduce(value: inout CGRect?, nextValue: () -> CGRect?) { if let n = nextValue() { value = value.map { $0.union(n) } ?? n } }
}

/// Where the card's primary button is (window points): the tip window lets a tap through everywhere else on a landscape map.
struct CoachButtonFrameKey: PreferenceKey {
    static let defaultValue: CGRect = .zero
    static func reduce(value: inout CGRect, nextValue: () -> CGRect) { let n = nextValue(); value = value == .zero ? n : (n == .zero ? value : value.union(n)) }
}
