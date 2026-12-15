//
//  SoapPickCard.swift
//  "Pick a soap": the small card that shows when the player taps Clean and owns any bought soap (no bought soap: no card, he runs out at once). Up to six tiles, three across,
//  never scrolling: the free Jelly soap first, then the owned soaps, each with its Blender bar, name, power-up chip and count ("x2"). Tapping one starts the bath with it.
//  The last soap used is ringed. X = not now. A cancelled bath uses nothing.
//

import SwiftUI

struct SoapPickCard: View {
    let care: GameCare
    let landscape: Bool
    let width: CGFloat
    let window: CGSize          // the window (the card is laid out at its phone size and drawn bigger on iPad by `.padCard`, centred)

    var body: some View {
        let choices = care.soapChoices
        let pre = care.preselectedSoap
        let tile: CGFloat = max(88, min(landscape ? 108 : 112, (width - 32 - 28 - 16) / 3))
        ZStack {
            PopupScrim(catchesTouches: true).onTapGesture { care.dismissSoapCard() }
            VStack(spacing: landscape ? 4 : 10) {
                HStack {
                    Text("Pick a Soap").playFont(landscape ? 17 : 21, .bold).foregroundStyle(CareMenu.brown)
                    Spacer()
                    Button { care.dismissSoapCard() } label: {
                        Image(systemName: "xmark").font(.system(size: 13, weight: .bold)).foregroundStyle(CareMenu.brown).frame(width: 44, height: 44).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).accessibilityLabel("Not now").accessibilityIdentifier("soap-card-close")
                }
                .frame(height: landscape ? 26 : 30)
                let rows = stride(from: 0, to: choices.count, by: 3).map { Array(choices[$0..<min($0 + 3, choices.count)]) }
                VStack(spacing: landscape ? 4 : 10) {
                    ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                        HStack(spacing: 6) { ForEach(row, id: \.rawValue) { soapTile($0, width: tile, picked: $0 == pre) } }
                    }
                }
            }
            .padding(.horizontal, 12).padding(.top, 6).padding(.bottom, landscape ? 8 : 14)
            .background(RoundedRectangle(cornerRadius: 24, style: .continuous).fill(CareMenu.cream).shadow(color: .black.opacity(0.25), radius: 14, y: 4))
            .popupGlow(cornerRadius: 24)
            .fixedSize()
            .accessibilityElement(children: .contain).accessibilityIdentifier("soap-card")
            .padCard(window: window, centered: true)
        }
    }

    private func soapTile(_ soap: Soap, width: CGFloat, picked: Bool) -> some View {
        Button { care.chooseSoap(soap) } label: {
            VStack(spacing: landscape ? 2 : 4) {
                SoapBarArt(soap: soap, size: width * (landscape ? 0.44 : 0.5))
                Text(soap.name).playFont(12, .bold).foregroundStyle(CareMenu.brown).lineLimit(1).minimumScaleFactor(0.6).padding(.horizontal, 4)
                chip(soap)
                status(soap)
            }
            .frame(width: width).padding(.vertical, landscape ? 5 : 8)
            .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color.white.opacity(0.7)))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(picked ? Color(red: 0.36, green: 0.62, blue: 0.95) : Color.black.opacity(0.06), lineWidth: picked ? 3 : 1))
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(soap.name)
        .accessibilityValue(soap.storeID == nil ? "Free" : "You have \(care.soapCount(soap) ?? 0)")
        .accessibilityHint(soap.blurb)
        .accessibilityIdentifier("soap-\(soap.storeID ?? "jelly")")
    }

    @ViewBuilder
    private func chip(_ soap: Soap) -> some View {
        if let k = soap.chip { PerkChip(kind: k) }
        else {
            HStack(spacing: 4) { Image(systemName: "drop.fill").font(.system(size: 11, weight: .heavy)); Text("Plain Wash").font(SK.font(11, .heavy)).lineLimit(1) }
                .foregroundStyle(SK.ink).padding(.horizontal, 8).padding(.vertical, 4).background(Capsule().fill(SK.sky.opacity(0.5)))
        }
    }

    /// The bottom line of a tile: "Free" (Jelly soap) or the count of bars ("x2").
    @ViewBuilder
    private func status(_ soap: Soap) -> some View {
        if soap.storeID == nil { Text("Free").font(SK.font(12, .heavy)).foregroundStyle(SK.muted) }
        else { Text("x\(care.soapCount(soap) ?? 0)").font(SK.font(13, .black)).foregroundStyle(SK.ink) }
    }
}

/// A soap bar's picture (the Blender model, one render per soap).
struct SoapBarArt: View {
    let soap: Soap
    var size: CGFloat = 60
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.22, style: .continuous).fill(SK.sky.opacity(0.35))
            if let img = StoreThumb.soapImage(soap) { Image(uiImage: img).resizable().scaledToFit().padding(size * 0.06) }
        }
        .frame(width: size * 1.3, height: size).accessibilityHidden(true)
    }
}
