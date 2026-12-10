//
//  HUDPanelFit.swift
//  One shared fix for a HUD panel that is taller than the room (a phone on its side, the smallest phone, big text): the panel keeps its own
//  size when it fits; when it does not, it takes the height it is offered and scrolls INSIDE itself with a soft fade on the side that has more.
//  Without this the panel's ideal height grew past the screen and dragged the whole HUD (pills, heart) with it.
//

import SwiftUI

// (the fade is the shared `scrollEdgeFadeVertical` in UI/ScrollEdgeFade.swift: only on a side that has more content)

struct HUDPanelFit<Content: View>: View {
    @ViewBuilder var content: () -> Content

    var body: some View {
        ViewThatFits(in: .vertical) {
            content()
            ScrollView { content() }
                .scrollBounceBehavior(.basedOnSize)
                .scrollIndicators(.hidden)
                .scrollEdgeFadeVertical()
        }
    }
}
