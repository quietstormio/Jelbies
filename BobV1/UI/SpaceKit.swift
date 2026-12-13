//
//  SpaceKit.swift
//  The small shared pieces that use the `Space` tokens (HUDLayout.swift): a section header, a chip row that scrolls when it does not fit, and the primary button.
//

import SwiftUI

/// A section's heading line ("Stage" ... "Thursday's theme"), `Space.headerGap` above its content. Colours follow the lobby theme.
struct SectionHeader: View {
    let title: String
    var trailing: String = ""
    @Environment(\.lobbyTheme) private var theme
    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title).font(SK.font(17, .black)).foregroundStyle(theme.heading).accessibilityAddTraits(.isHeader)
            Spacer(minLength: Space.rowTight)
            if !trailing.isEmpty { Text(trailing).font(SK.font(PadLayout.min13(12.5), .bold)).foregroundStyle(theme.subheading).lineLimit(1).minimumScaleFactor(0.8) }
        }
        .padding(.horizontal, 2).padding(.bottom, Space.headerGap)
    }
}

private struct ChipPadKey: EnvironmentKey { static let defaultValue: CGFloat = Space.chipPadH }
extension EnvironmentValues { var chipPad: CGFloat { get { self[ChipPadKey.self] } set { self[ChipPadKey.self] = newValue } } }

/// Chips in one row: equal-width when they all fit; otherwise one scrolling row whose leading inset is the gutter (`bleed`: it runs off the trailing screen edge, so the
/// next chip is seen cut off = the scroll hint) and that scrolls the `scrollTo` chip into view. Chips are `Space.chipH` tall with a 44 pt tap area (ChipRow.chip).
struct ChipRow<Content: View>: View {
    var bleed = true
    var scrollTo: String?
    @ViewBuilder var content: () -> Content
    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: Space.chipGap) { content() }
            HStack(spacing: Space.chipGap) { content() }.environment(\.chipPad, Space.chipPadH / 2)          // (a narrow phone: tighter chips beat a scroll when all fit)
            HStack(spacing: Space.chipGap) { content() }.environment(\.chipPad, Space.chipPadH / 4)          // (the smallest phone sideways: tighter still)
            ScrollViewReader { proxy in
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: Space.chipGap) { content() }
                        .padding(.horizontal, bleed ? Space.gutter : 0)
                }
                .scrollBounceBehavior(.basedOnSize)
                .modifier(FadeIf(on: !bleed))          // (no bleed: the cut edge fades, it is never sliced hard)
                .padding(.horizontal, bleed ? -Space.gutter : 0)
                .onAppear { if let id = scrollTo { proxy.scrollTo(id, anchor: .center) } }
            }
        }
        .frame(minHeight: Space.tapMin)
    }

    /// The shape of one chip: `chipH` tall, `chipPadH` inside, a `tapMin` tall hit area.
    static func chip<V: View>(fill: Color, @ViewBuilder _ label: () -> V) -> some View { Chip(fill: fill, label: label()) }

    struct Chip<V: View>: View {
        let fill: Color
        let label: V
        @Environment(\.chipPad) private var pad
        var body: some View {
            label.fixedSize(horizontal: true, vertical: false)
                .padding(.horizontal, pad)
                .frame(minHeight: Space.chipH)
                .frame(maxWidth: .infinity)
                .background(Capsule().fill(fill))
                .frame(minHeight: Space.tapMin).contentShape(Rectangle())
        }
    }
}

/// The one big button: `Space.buttonH` tall, as wide as it is offered (the screen's gutters come from its parent).
struct PrimaryButton: View {
    var title: String
    var symbol: String? = nil
    var enabled = true
    var id: String
    var action: () -> Void
    var body: some View { ShowCTA(title: title, symbol: symbol, enabled: enabled, id: id, height: Space.buttonH, action: action) }
}
