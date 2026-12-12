//
//  SkinPackPage.swift
//  The premium store's page for the "All 8 specials" skin pack (the bundle card opens it instead of the cream sheet). It works like a Jelly Spring species page: one special on a pedestal, live 3D
//  with nothing worn (drag to spin), arrows / swipe / eight colour dots to step through SpringProducts.bundleSpecies, the name, the tagline and the Spring's About card (SpeciesInfo), and the pinned
//  gold "Buy all 8" bar with the sheet's states, the always-on grown-up gate and Restore purchases. Only one live stage runs: the store's own hero stage is not on screen under it.
//

import SwiftUI

struct SkinPackPage: View {
    static let route = "skins"
    let size: CGSize
    let inset: UIEdgeInsets
    let home: [Int]
    var back: () -> Void
    private let store = SpringStore.shared
    @State private var index = 0
    @State private var ready = false
    @State private var camera = PickerCamera()
    @State private var lastDrag: CGSize = .zero
    @State private var gate = false
    @State private var restoring = false
    @Environment(\.accessibilityReduceMotion) private var reduce

    private var bundleState: SpringStates.Bundle { SpringStates.bundle(price: store.bundlePrice, ownedCount: store.ownedCount, total: SpringProducts.bundleSpecies.count, pending: store.isBundlePending, home: home.count, camp: JellyCamp.load(home: home).count) }
    private var costsH: CGFloat { if case .buy = bundleState { return 24 }; return 0 }
    private var species: Int { SpringProducts.bundleSpecies[index] }
    private var info: SpeciesInfo { SpeciesInfo.of(species) }
    private var look: SpeciesLook { info.look }

    var body: some View {
        let u = min(size.width / 440, 1.2)
        let barH: CGFloat = 12 + 60 + 6 + costsH + 44 + max(inset.bottom, 12)
        let stageU = max(0.5, min(1.3, (size.height - inset.top - 4 - 71 - 52 - 4 - 12 - 160 - 12 - barH) / 340))
        VStack(spacing: 0) {
            ScrollView {
                VStack(spacing: 0) {
                    header(u: u)
                    dots.padding(.top, 8)
                    stageBlock(u: stageU).padding(.top, 4)
                    card(u: u).padding(.top, 12).padding(.horizontal, 16)
                }
                .padding(.top, inset.top + 4).padding(.bottom, 12)
                .frame(maxWidth: 560).frame(maxWidth: .infinity)
            }
            .scrollBounceBehavior(.basedOnSize)
            .simultaneousGesture(DragGesture(minimumDistance: 30).onEnded { v in
                if abs(v.translation.width) > abs(v.translation.height) * 1.5, abs(v.translation.width) > 50 { step(v.translation.width < 0 ? 1 : -1) }
            })
            bar(barBottom: max(inset.bottom, 12))
        }
        .frame(width: size.width, height: size.height)
        .onAppear { JellyVariants.clearPreviews(); camera.setSpecies(species); camera.engage() }
        .onDisappear { JellyVariants.clearPreviews() }          // (the store's own camera is taken back by its route change)
        .parentGate(isPresented: $gate, always: true) { Task { if await store.buyBundle() == .success { AudioHub.shared.play(.sparkle, volume: 0.7) } } }
        .accessibilityIdentifier("skin-pack-page")
    }

    // MARK: header

    private func header(u: CGFloat) -> some View {
        VStack(spacing: 2) {
            ZStack {
                Text(info.name).font(Lux.font(34, .black)).foregroundStyle(Lux.cream).lineLimit(1).minimumScaleFactor(0.7).padding(.horizontal, 60).accessibilityAddTraits(.isHeader)
                HStack {
                    Button { AudioHub.shared.uiTap(); back() } label: {
                        Image(systemName: "chevron.left").font(.system(size: 17, weight: .heavy)).foregroundStyle(Lux.cream)
                            .frame(width: 44, height: 44).background(Circle().fill(Color.white.opacity(0.1))).overlay(Circle().strokeBorder(Lux.gold.opacity(0.5), lineWidth: 1))
                    }
                    .buttonStyle(.plain).accessibilityLabel("Back to all packs").accessibilityIdentifier("premium-close")
                    Spacer()
                }
                .padding(.leading, 16)
            }
            .frame(height: 48)
            Text(info.epithet).font(Lux.font(17, .bold)).foregroundStyle(Lux.gold).lineLimit(1)
        }
    }

    private var dots: some View {
        HStack(spacing: 10) {
            ForEach(Array(SpringProducts.bundleSpecies.enumerated()), id: \.offset) { i, s in
                let on = i == index
                Button { go(i) } label: {
                    Circle().fill(SpeciesInfo.of(s).look.dot).frame(width: on ? 24 : 18, height: on ? 24 : 18)
                        .overlay(Circle().strokeBorder(on ? Lux.cream : Lux.cream.opacity(0.35), lineWidth: on ? 2.5 : 1))
                        .frame(width: 30, height: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain).accessibilityLabel(SpeciesInfo.of(s).name).accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .frame(height: 44)
    }

    // MARK: stage (the Spring's 440-wide stage block, 410 high from y 30)

    private var orbit: some Gesture {
        DragGesture(minimumDistance: 3).onChanged { v in
            let dx = v.translation.width - lastDrag.width, dy = v.translation.height - lastDrag.height
            lastDrag = v.translation
            camera.drag(dx: Float(dx), dy: Float(dy))
        }.onEnded { _ in lastDrag = .zero; camera.endDrag() }
    }

    private func arrow(_ symbol: String, label: String, _ d: Int) -> some View {
        Button { step(d) } label: {
            Image(systemName: symbol).font(.system(size: 18, weight: .heavy)).foregroundStyle(Lux.cream)
                .frame(width: 44, height: 44).background(Circle().fill(Color.white.opacity(0.12))).overlay(Circle().strokeBorder(Lux.gold.opacity(0.5), lineWidth: 1))
        }
        .buttonStyle(.plain).accessibilityLabel(label)
    }

    private func stageBlock(u: CGFloat) -> some View {
        ZStack(alignment: .topLeading) {
            PickerPedestal(look: look).offset(x: PickerPedestal.stageCentreX - PickerPedestal.width / 2, y: PickerPedestal.stageTop)
            ShowcaseStage(roster: [JellyRoster.previewID(species)], focusFirst: true, fullScreen: false, cutout: true, onReady: { m in m.care.previewFaceCamera(); ready = true }, plantedWave: AdoptionCenter.springPlantedWave)
                .id(species).frame(width: 420, height: 420).offset(x: 10, y: 46)
                .opacity(ready ? 1 : 0).animation(.easeInOut(duration: 0.3), value: ready)
                .allowsHitTesting(false)
            Rectangle().fill(Color.clear).contentShape(Rectangle()).frame(width: 300, height: 260).gesture(orbit).offset(x: 70, y: 215)
        }
        .frame(width: 440, height: 470, alignment: .topLeading)
        .scaleEffect(u, anchor: .top)
        .offset(y: -100 * u)
        .frame(width: size.width, height: 340 * u, alignment: .top)
        .overlay(alignment: .topLeading) {
            HStack { arrow("chevron.left", label: "Previous Jelmiko", -1); Spacer(); arrow("chevron.right", label: "Next Jelmiko", 1) }
                .padding(.horizontal, 14).offset(y: (247 - 100) * u)
        }
    }

    private func step(_ d: Int) { go((index + d + SpringProducts.bundleSpecies.count) % SpringProducts.bundleSpecies.count) }
    private func go(_ i: Int) {
        guard i != index else { return }
        AudioHub.shared.uiTap()
        ready = false
        JellyVariants.clearPreviews()
        index = i
        camera.setSpecies(species); camera.engage()
    }

    // MARK: the About card (the Spring's sentence and its three tiles, on the store's dark glass)

    private func card(u: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(info.about).font(Lux.font(15, .medium)).foregroundStyle(Lux.cream).lineSpacing(3).fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                tile("Best at", dot: SpeciesInfo.jarNames.firstIndex(of: info.bestAt).map { AdoptionCenter.jarColor($0) }, value: info.bestAt)
                tile("Signature", dot: nil, value: info.signature)
                tile("Loves", dot: nil, value: info.loves)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(Color.white.opacity(0.08)))
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(Lux.gold.opacity(0.35), lineWidth: 1))
        .id(species)
    }

    private func tile(_ title: String, dot: Color?, value: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(Lux.font(12.5, .bold)).foregroundStyle(Lux.cream.opacity(0.78)).lineLimit(1)
            HStack(alignment: .top, spacing: 6) {
                if let dot { Circle().fill(dot).frame(width: 13, height: 13).padding(.top, 4) }
                Text(value).font(Lux.font(16, .black)).foregroundStyle(Lux.cream).lineLimit(2).minimumScaleFactor(0.8).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 10).padding(.vertical, 9)
        .frame(maxWidth: .infinity, minHeight: 78, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.white.opacity(0.07)))
        .accessibilityElement(children: .combine)
    }

    // MARK: the pinned bar (the bundle sheet's states and words, on the store's gold button)

    private func bar(barBottom: CGFloat) -> some View {
        let state = bundleState
        return VStack(spacing: 6) {
            switch state {
            case .hidden:
                Label(store.ownsAll ? "All 8 are yours" : "Not available right now", systemImage: store.ownsAll ? "checkmark.seal.fill" : "wifi.slash")
                    .font(Lux.font(18, .black)).foregroundStyle(Lux.cream).frame(maxWidth: .infinity, minHeight: 56)
                    .background(Capsule().fill(Color.white.opacity(0.1))).overlay(Capsule().strokeBorder(Color.white.opacity(0.18), lineWidth: 1))
            case .buy(let price, let owned):
                buyButton(caption: SpringStates.bundleNote(total: SpringProducts.bundleSpecies.count, alreadyOwned: owned).uppercased(), price: price, enabled: true)
                costsLine
            case .pending(let price):
                buyButton(caption: "WAITING FOR APPROVAL", price: price, enabled: false)
            case .full(let price):
                buyButton(caption: "HOME AND CAMP ARE FULL", price: price, enabled: false)
            }
            ForEach(store.notice.map { [$0] } ?? [], id: \.self) { n in Text(n).font(Lux.font(14, .semibold)).foregroundStyle(Lux.cream.opacity(0.85)).multilineTextAlignment(.center) }          // (the store's inline status line, as the bundle sheet has it)
            Button {
                restoring = true
                Task { _ = await store.restore(); restoring = false }
            } label: {
                Text(restoring ? "Restoring\u{2026}" : "Restore purchases").font(Lux.font(15, .bold)).foregroundStyle(Lux.cream.opacity(0.85)).underline().frame(minWidth: 44, minHeight: 44)
            }
            .buttonStyle(.plain).disabled(restoring).accessibilityIdentifier("spring-restore")
        }
        .padding(.top, 12).padding(.horizontal, 16).padding(.bottom, barBottom)
        .frame(maxWidth: .infinity)
        .background(Lux.midnight.overlay(alignment: .top) { Rectangle().fill(Lux.gold.opacity(0.3)).frame(height: 1) })
    }

    private var costsLine: some View {
        HStack(spacing: 6) {
            Image(systemName: "creditcard").font(.system(size: 13, weight: .bold)).foregroundStyle(Lux.gold)
            Text("Costs real money").font(Lux.font(13, .bold)).foregroundStyle(Lux.cream)
        }
        .frame(minHeight: 18)
    }

    private func buyButton(caption: String, price: String, enabled: Bool) -> some View {
        Button { AudioHub.shared.uiTap(); gate = true } label: {
            VStack(spacing: 0) {
                Text(caption).font(Lux.font(10.5, .heavy)).tracking(0.8).foregroundStyle(Lux.ink).lineLimit(1).minimumScaleFactor(0.6)
                HStack(spacing: 6) {
                    if !enabled, store.isBundlePending { Image(systemName: "hourglass").font(.system(size: 17, weight: .black)) }
                    Text("Buy all 8 \u{00B7} \(price)")
                }
                .font(Lux.font(22, .black)).foregroundStyle(Lux.ink).lineLimit(1).minimumScaleFactor(0.6)
            }
            .padding(.horizontal, 14).frame(maxWidth: .infinity, minHeight: 60)
            .background(Capsule().fill(Lux.goldGradient))
            .opacity(enabled ? 1 : 0.55)
        }
        .buttonStyle(.plain).disabled(!enabled || store.isBusy(SpringProducts.bundleID)).accessibilityIdentifier("spring-bundle-buy")
    }
}
