//
//  HUDPanelFit.swift
//  One shared fix for a HUD panel that is taller than the room (a phone on its side, the smallest phone, big text): the panel keeps its own
//  size when it fits; when it does not, it takes the height it is offered and scrolls INSIDE itself with a soft fade on the side that has more.
//  Without this the panel's ideal height grew past the screen and dragged the whole HUD (pills, heart) with it.
//

import SwiftUI

private struct PanelEdges: Equatable { var top = false, bottom = false }

/// A soft 22 pt fade on the edge of a vertical ScrollView that has more content beyond it (none on an edge with nothing more): a row is never cut hard.
struct ScrollEdgeFade: ViewModifier {
    @State private var edges = PanelEdges()
    func body(content: Content) -> some View {
        content
            .onScrollGeometryChange(for: PanelEdges.self) { g in
                PanelEdges(top: g.contentOffset.y + g.contentInsets.top > 1, bottom: g.contentOffset.y + g.containerSize.height < g.contentSize.height - 1)
            } action: { _, e in edges = e }
            .mask {
                VStack(spacing: 0) {
                    LinearGradient(colors: [edges.top ? .clear : .black, .black], startPoint: .top, endPoint: .bottom).frame(height: 22)
                    Rectangle().fill(Color.black)
                    LinearGradient(colors: [.black, edges.bottom ? .clear : .black], startPoint: .top, endPoint: .bottom).frame(height: 22)
                }
            }
    }
}
extension View { func scrollEdgeFade() -> some View { modifier(ScrollEdgeFade()) } }

struct HUDPanelFit<Content: View>: View {
    @ViewBuilder var content: () -> Content

    var body: some View {
        ViewThatFits(in: .vertical) {
            content()
            ScrollView { content() }
                .scrollBounceBehavior(.basedOnSize)
                .scrollIndicators(.hidden)
                .scrollEdgeFade()
        }
    }
}
