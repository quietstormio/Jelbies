//
//  ScrollEdgeFade.swift
//  A sideways ScrollView that has more content past an edge shows a soft fade on THAT edge only (nothing when it all fits), so a chip is never cut hard with no hint.
//  The same look as the care menu's food strip. Apply it to the ScrollView itself.
//

import SwiftUI

private struct EdgeFadeState: Equatable { var lead = false, trail = false }

private struct ScrollEdgeFade: ViewModifier {
    var width: CGFloat
    @State private var edges = EdgeFadeState()
    func body(content: Content) -> some View {
        content
            .onScrollGeometryChange(for: EdgeFadeState.self) { g in
                EdgeFadeState(lead: g.contentOffset.x + g.contentInsets.leading > 1, trail: g.contentOffset.x + g.containerSize.width < g.contentSize.width - 1)
            } action: { _, e in edges = e }
            .mask {
                HStack(spacing: 0) {
                    LinearGradient(colors: [edges.lead ? .clear : .black, .black], startPoint: .leading, endPoint: .trailing).frame(width: width)
                    Rectangle().fill(Color.black)
                    LinearGradient(colors: [.black, edges.trail ? .clear : .black], startPoint: .leading, endPoint: .trailing).frame(width: width)
                }
            }
    }
}

extension View {
    /// A soft fade (default 22 pt) on the side of a sideways ScrollView that has more content beyond it.
    func scrollEdgeFade(width: CGFloat = 22) -> some View { modifier(ScrollEdgeFade(width: width)) }
}

private struct VerticalFadeState: Equatable { var top = false, bottom = false }

private struct ScrollEdgeFadeVertical: ViewModifier {
    var height: CGFloat
    @State private var edges = VerticalFadeState()
    func body(content: Content) -> some View {
        content
            .onScrollGeometryChange(for: VerticalFadeState.self) { g in
                VerticalFadeState(top: g.contentOffset.y + g.contentInsets.top > 1, bottom: g.contentOffset.y + g.containerSize.height < g.contentSize.height - 1)
            } action: { _, e in edges = e }
            .mask {
                VStack(spacing: 0) {
                    LinearGradient(colors: [edges.top ? .clear : .black, .black], startPoint: .top, endPoint: .bottom).frame(height: height)
                    Rectangle().fill(Color.black)
                    LinearGradient(colors: [.black, edges.bottom ? .clear : .black], startPoint: .top, endPoint: .bottom).frame(height: height)
                }
            }
    }
}

extension View {
    /// The same soft fade for a vertical ScrollView: only on the side that has more content.
    func scrollEdgeFadeVertical(height: CGFloat = 22) -> some View { modifier(ScrollEdgeFadeVertical(height: height)) }
}
