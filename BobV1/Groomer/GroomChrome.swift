//
//  GroomChrome.swift
//  The Groomer's screen furniture: the picker card (who goes, three tiers), the tap-to-skip layer, the tier label and the white fade over the 3D street
//  (Groomer/GroomRoom.swift draws the shop), the "So fresh!" banner and the blocked-entry toast. Views only; GameCare+Groom.swift owns the rules.
//  Reduce Motion: no spring on the banner; the street itself is still and the swaps are plain fades.
//

import SwiftUI

struct GroomChrome: View {
    let care: GameCare
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.verticalSizeClass) private var vsc
    @Environment(\.accessibilityReduceMotion) private var reduceEnv
    private var groom: GroomTrip { care.groom }
    private var reduce: Bool { reduceEnv || A11ySettings.shared.reduceMotion }

    private func tint(_ id: Int) -> Color {
        let t = JellyRoster.tint(care.jelly(id)?.character ?? id)
        return Color(red: Double(t.x), green: Double(t.y), blue: Double(t.z))
    }

    var body: some View {
        ZStack {
            if groom.picking { picker }
            if groom.inScene {          // the street itself is 3D (GroomRoom.swift); this layer is the tap-to-skip, the tier label and the white fade
                Color.clear.ignoresSafeArea().contentShape(Rectangle()).onTapGesture { groom.skip() }
                    .accessibilityElement(children: .ignore).accessibilityLabel("The Jelly Spa. \(groom.tier.name).")
                    .accessibilityHint("Double tap to skip").accessibilityAddTraits(.isButton).accessibilityIdentifier("groom-shop")
                if groom.phase == .arriveIn || groom.phase == .shop {
                    VStack {
                        Text(groom.tier.name).font(SK.font(15, .heavy)).foregroundStyle(SK.ink)
                            .padding(.horizontal, 14).padding(.vertical, 6).background(Capsule().fill(Color.white.opacity(0.9)))
                            .accessibilityIdentifier("groom-tier-name")
                        Spacer()
                        Text("Tap to Skip").font(SK.font(12, .heavy)).foregroundStyle(SK.mutedStrong).padding(.bottom, 26)
                    }
                    .padding(.top, vsc == .compact ? 10 : 64).allowsHitTesting(false).transition(.opacity)
                }
            }
            if groom.celebrating { leaveSkipButton }
            if groom.wipe > 0.001 {
                Color.white.opacity(Double(groom.wipe)).ignoresSafeArea().allowsHitTesting(false).accessibilityHidden(true)
            }
            if groom.celebrating {
                let late = groom.cheerT > GroomTuning.cheerSeconds - 0.8
                VStack {
                    Text(groom.slogan.isEmpty ? groom.tier.banner : groom.slogan).font(SK.font(26, .black)).foregroundStyle(SK.ink)
                        .padding(.horizontal, 22).padding(.vertical, 10)
                        .background(Capsule().fill(SK.cream).shadow(color: SK.shadow.opacity(0.25), radius: 6, y: 3))
                        .scaleEffect(reduce || groom.cheerT > 0.35 ? 1 : 0.8)
                        .accessibilityIdentifier("groom-banner")
                    Spacer()
                }
                .padding(.top, vsc == .compact ? 14 : 70)
                .opacity(late ? 0 : 1).animation(.easeOut(duration: 0.4), value: late)
                .animation(reduce ? nil : .spring(response: 0.35, dampingFraction: 0.6), value: groom.cheerT > 0.35)
                .allowsHitTesting(false).transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.2), value: groom.picking)
        .allowsHitTesting(groom.picking || groom.inScene)
    }

    /// "Skip" while they cheer at the door (bath-skip-r1): the small pill at the bottom, the same look as the other Skip pills; the fade home follows at once.
    private var leaveSkipButton: some View {
        VStack {
            Spacer()
            PadScaled(scale: HUDLayout.padCardScale(size: HUDLayout.padWindowSize)) {
            Button { UIImpactFeedbackGenerator(style: .soft).impactOccurred(); AudioHub.shared.uiTap(); groom.skipLeave() } label: {
                HStack(spacing: 5) {
                    Text("Skip").font(SK.font(17, .heavy))
                    Image(systemName: "forward.fill").font(.system(size: 12, weight: .bold))
                }
                .foregroundStyle(SK.ink)
                .padding(.horizontal, 16).frame(minWidth: 72, minHeight: 44)
                .background(Capsule().fill(Color.white.opacity(0.8)).shadow(color: SK.shadow.opacity(0.25), radius: 6, y: 2))
                .overlay(Capsule().strokeBorder(Color.white.opacity(0.9), lineWidth: 1.2))
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Skip").accessibilityHint("Goes straight home").accessibilityIdentifier("groom-leave-skip")
            }          // (iPad: the pill drawn at the card scale, bottom padding kept)
        }
        .padding(.bottom, (vsc == .compact ? 12 : 28) * HUDLayout.padCardScale(size: HUDLayout.padWindowSize))
        .transition(.opacity)
    }

    // MARK: the picker

    @State private var padContentH: CGFloat = 0

    private var picker: some View {
        ZStack {
            PopupScrim(catchesTouches: true).onTapGesture { groom.cancelPicker() }
            if PadLayout.isPad {
                GeometryReader { geo in
                    // iPad: the card is exactly as tall as its content (a flexible maxHeight frame takes the whole proposal and left empty bands above and below),
                    // capped at the window height / the 1.25 scale; taller than that (big Dynamic Type, short window) it scrolls.
                    let ps = HUDLayout.padCardScale(size: geo.size)          // 1.25 on the iPad mini, 1.5 on the 13-inch
                    let avail = max(200, geo.size.height / ps - 40)
                    ZStack {
                        PadScaled(scale: ps) {
                        ScrollView(.vertical, showsIndicators: false) {
                            pickerContent
                                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { padContentH = $0 }
                        }
                        .scrollBounceBehavior(.basedOnSize)
                        .frame(maxWidth: 580)
                        .frame(height: min(padContentH > 0 ? padContentH : avail, avail))
                        .background(RoundedRectangle(cornerRadius: 26, style: .continuous).fill(SK.cream).shadow(color: SK.shadow.opacity(0.25), radius: 6, y: 3))
                        .popupGlow(cornerRadius: 26)
                        .padding(.horizontal, 16)
                        }          // iPad: larger type and targets (PadScaled: the layout bounds are the drawn size)
                        .accessibilityElement(children: .contain).accessibilityIdentifier("groom-picker")
                    }
                    .frame(width: geo.size.width, height: geo.size.height)
                }
            } else {
                // iPhone: the card hugs its content (a flexible maxHeight frame took the whole proposal and left a cream band above and below);
                // same width cap and height cap as before, and it scrolls when the content is taller than the cap.
                GeometryReader { geo in
                let cap: CGFloat = vsc == .compact ? max(200, geo.size.height - 24) : 620          // sideways: the card may use the screen's height
                let btnH: CGFloat = 64          // "Not now" is pinned under the scrolling tiers, always whole and on screen
                VStack(spacing: 0) {
                    ScrollView(.vertical, showsIndicators: false) {
                        pickerContent(withCancel: false)
                            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { padContentH = $0 }
                    }
                    .scrollBounceBehavior(.basedOnSize)
                    .scrollEdgeFadeVertical()          // a soft fade on the side with more
                    .frame(height: padContentH > 0 ? min(padContentH, cap - btnH) : cap - btnH)
                    cancelButton.padding(.bottom, 12).frame(height: btnH - 12 + 12, alignment: .top)
                }
                .frame(maxWidth: 460)
                .background(RoundedRectangle(cornerRadius: 26, style: .continuous).fill(SK.cream).shadow(color: SK.shadow.opacity(0.25), radius: 6, y: 3))
                .popupGlow(cornerRadius: 26)
                .padding(.horizontal, 16)
                .opacity(padContentH > 0 ? 1 : 0)
                .accessibilityElement(children: .contain).accessibilityIdentifier("groom-picker")
                .frame(width: geo.size.width, height: geo.size.height)
                }
            }
        }
        .transition(.opacity)
    }

    private var cancelButton: some View {
        Button { AudioHub.shared.uiTap(); groom.cancelPicker() } label: {
            Text("Not Now").font(SK.font(16, .heavy)).foregroundStyle(SK.mutedStrong).padding(.horizontal, 22).frame(minHeight: 44)
                .background(Capsule().fill(Color.white.opacity(0.8)))
        }
        .buttonStyle(.plain).accessibilityIdentifier("groom-cancel")
    }

    private var pickerContent: some View { pickerContent(withCancel: true) }
    private func pickerContent(withCancel: Bool) -> some View {
                VStack(spacing: 12) {
                    HStack {
                        Image(systemName: "bubbles.and.sparkles.fill").font(.system(size: 20, weight: .heavy)).foregroundStyle(SK.ink)
                        Text("Jelly Spa").font(SK.font(22, .black)).foregroundStyle(SK.ink)
                        Spacer(minLength: 0)
                        DropsPill(wallet: care.bath.wallet)
                    }
                    Text("A fresh, shiny clean-up without the scrubbing. Price is per Jelmiko.").font(SK.font(13, .bold)).foregroundStyle(SK.mutedStrong)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    HStack(spacing: 8) {
                        ForEach(care.jellies, id: \.id) { j in
                            let on = groom.picked.contains(j.id)
                            Button { AudioHub.shared.uiTap(); groom.toggle(j.id) } label: {
                                HStack(spacing: 5) {
                                    Circle().fill(tint(j.id)).frame(width: 22, height: 22).overlay(Circle().strokeBorder(Color.white.opacity(0.7), lineWidth: 1.5))
                                    Text(j.name).font(SK.font(typeSize.isAccessibilitySize ? 9 : 14, .heavy)).foregroundStyle(SK.ink).lineLimit(1).minimumScaleFactor(0.6)          // (three chips in a row: a smaller design size at the accessibility sizes keeps each name whole)
                                    Image(systemName: on ? "checkmark.circle.fill" : "circle").font(.system(size: 15, weight: .bold)).foregroundStyle(SK.ink)
                                }
                                .padding(.horizontal, 9).frame(minHeight: 44)
                                .background(Capsule().fill(on ? SK.honey : Color.white.opacity(0.8)))
                            }
                            .buttonStyle(.plain).accessibilityLabel(j.name).accessibilityAddTraits(on ? .isSelected : []).accessibilityIdentifier("groom-pick-\(j.id)")
                        }
                        Spacer(minLength: 0)
                    }
                    ForEach(GroomTier.allCases) { tier in
                        let total = tier.total(count: groom.picked.count)
                        Button { UIImpactFeedbackGenerator(style: .soft).impactOccurred(); AudioHub.shared.uiTap(); care.startGroom(tier) } label: {
                            HStack(spacing: 12) {
                                Image(systemName: tier.symbol).font(.system(size: 22, weight: .heavy)).foregroundStyle(SK.ink)
                                    .frame(width: 50, height: 50).background(RoundedRectangle(cornerRadius: 15, style: .continuous).fill(tier == .royal ? SK.honey : tier == .spa ? SK.pink : SK.sky))
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(tier.name).font(SK.font(18, .black)).foregroundStyle(SK.ink)
                                    Text(tier.blurb).font(SK.font(12, .bold)).foregroundStyle(SK.mutedStrong).fixedSize(horizontal: false, vertical: true)
                                }
                                Spacer(minLength: 4)
                                VStack(spacing: 0) {
                                    Text("\(total)").font(SK.font(20, .black)).foregroundStyle(SK.ink)
                                    Text("JellyCoins").font(SK.font(11, .heavy)).foregroundStyle(SK.mutedStrong)
                                }
                            }
                            .padding(10).frame(maxWidth: .infinity, minHeight: 66)
                            .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(Color.white.opacity(0.85)))
                            .opacity(total <= care.bath.wallet.count ? 1 : 0.65)
                        }
                        .buttonStyle(.plain).accessibilityLabel("\(tier.name), \(total) JellyCoins. \(tier.blurb)").accessibilityIdentifier("groom-tier-\(tier.rawValue)")
                    }
                    if let r = groom.refusal {
                        Text(r).font(SK.font(14, .heavy)).foregroundStyle(SK.pinkStrong).frame(maxWidth: .infinity, alignment: .leading).accessibilityIdentifier("groom-refusal")
                    }
                    if withCancel { cancelButton }
                }
                .padding(withCancel ? EdgeInsets(top: 16, leading: 16, bottom: 16, trailing: 16) : EdgeInsets(top: 16, leading: 16, bottom: 4, trailing: 16))
    }
}

