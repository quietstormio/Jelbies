//
//  BathChrome.swift
//  The clean-up's SwiftUI chrome: the tool bar (Jelly Soap, Rinse, Shine; the current one lit), a thin progress bar, the cancel
//  button, the "Done" card and the white fade overlay.
//

import SwiftUI

struct BathChrome: View {
    let care: GameCare

    private static let tools: [(BathPhase, String, String)] = [
        (.soap, "Jelly Soap", "bubbles.and.sparkles.fill"),
        (.rinse, "Rinse", "drop.fill"), (.shine, "Shine", "sparkles")]
    private var bath: BathFlow { care.bath }
    @Environment(\.verticalSizeClass) private var vsc
    @State private var viewSize = CGSize(width: 1, height: 2)          // measured, so iPad landscape (vsc is .regular there) gets the landscape layout
    @State private var pulse = false
    private var padS: CGFloat { HUDLayout.padCardScale(size: viewSize) }          // the iPad helper's scale (PadFit.swift): 1 on iPhone; ~1.25 (mini) to 1.5 (13-inch) on iPad. The tool row / hint / Help / Next are laid out at PHONE size and drawn at it

    /// "Next": the stage's goal is met; the player moves on when ready (nothing advances by itself).
    private var nextButton: some View {
        Button { care.nextCleanStep() } label: {
            Text("Next")
                .playFont(18, .bold)
                .foregroundStyle(.white)
                .padding(.horizontal, 30).frame(minHeight: 44)
                .background(Capsule().fill(SK.pinkStrong).shadow(color: .black.opacity(0.18), radius: 6, y: 2))
        }
        .buttonStyle(.plain)
        .scaleEffect(pulse && !A11ySettings.shared.reduceMotion ? 1.06 : 1)          // (static under Reduce Motion)
        .onAppear { guard !A11ySettings.shared.reduceMotion else { return }; withAnimation(.easeInOut(duration: 0.8).repeatForever(autoreverses: true)) { pulse = true } }
        .transition(.scale.combined(with: .opacity))
        .accessibilityIdentifier("bath-next")
    }

    var body: some View {
        ZStack {
            Color.clear.onGeometryChange(for: CGSize.self) { $0.size } action: { viewSize = $0 }.allowsHitTesting(false)
            if bath.phase == .soap { TipAnchor("clean", delay: 1.0) }          // the first-time tip: once the tub is still, before the first scrub
            if bath.showsChrome {
                Group {
                    if HUDLayout.isLandscape(vsc: vsc, size: viewSize) { landscapeChrome } else { portraitChrome }
                }
                .animation(.easeInOut(duration: 0.2), value: bath.phase)
                .animation(.easeInOut(duration: 0.2), value: bath.prompt)
                .animation(.easeInOut(duration: 0.2), value: bath.stageComplete)
                .transition(.opacity)
            }
            if care.soapPrompt != nil { SoapPickCard(care: care, landscape: HUDLayout.isLandscape(vsc: vsc, size: viewSize), width: viewSize.width, window: viewSize).transition(.opacity) }
            Color.white.opacity(Double(bath.wipe))          // the fade to white; the world swaps only while this is fully opaque
                .ignoresSafeArea()
                .allowsHitTesting(false)
        }
    }

    private var cancelButton: some View {
        Button { care.cancelClean() } label: {
            Image(systemName: "xmark")
                .font(.system(size: 15, weight: .bold))
                .foregroundStyle(CareMenu.brown)
                .frame(width: 44, height: 44)
                .background(Circle().fill(CareMenu.cream).opacity(0.92))
                .overlay(Circle().strokeBorder(Color.black.opacity(0.06), lineWidth: 0.5))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("bath-cancel")
        .accessibilityLabel("Stop cleaning")
    }

    @ViewBuilder
    private var promptPill: some View {
        if let p = bath.prompt {
            Text(p)
                .playFont(16, .semibold)
                .foregroundStyle(CareMenu.brown)
                .multilineTextAlignment(.center).lineLimit(2).minimumScaleFactor(0.8)
                .padding(.horizontal, 14).padding(.vertical, 6)
                .accessibilityIdentifier("bath-prompt")
                .background(Capsule().fill(CareMenu.cream).shadow(color: .black.opacity(0.15), radius: 5, y: 2))
                .transition(.scale.combined(with: .opacity))
        }
    }

    private var doneButton: some View {
        Button { care.finishClean() } label: {
            Text("Done")
                .playFont(18, .bold)
                .foregroundStyle(CareMenu.brown)
                .padding(.horizontal, 28).padding(.vertical, 10).frame(minHeight: 44)
                .background(Capsule().fill(CareMenu.cream).shadow(color: .black.opacity(0.18), radius: 6, y: 2))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("bath-done")
    }

    /// Portrait: everything at the bottom, as always.
    private var portraitChrome: some View {
        VStack(spacing: 0) {
            HStack { Spacer(); cancelButton }
            Spacer()
            VStack(spacing: 12 * padS) {          // (the gaps and the bottom margin grow with the iPad scale: Space tokens outside a scaled card; x1 on iPhone)
                PadScaled(scale: padS) {          // (prompt, tool row, Help: one group drawn bigger on iPad, same place and order; the progress bar below stays full width)
                    VStack(spacing: 12) {
                        promptPill
                        if bath.phase == .finish { doneButton } else { toolBar; helpButton }
                    }
                }
                if bath.phase != .finish {
                    ProgressBar(value: bath.progress)
                        .frame(height: 6)
                        .padding(.horizontal, 24)
                        .accessibilityIdentifier("bath-progress")
                    if bath.stageComplete { PadScaled(scale: padS) { nextButton } }
                }
            }
            .padding(.bottom, 14 * padS)
        }
        .padding(.horizontal, 16).padding(.vertical, 8)
    }

    /// Landscape: the step prompt / row / Help / Next / Done in a RIGHT column and the progress bar along the bottom below the tub, so the tub and the whole Jelmiko
    /// (face, arms, feet) stay free of every control.
    private var landscapeChrome: some View {
        ZStack {
            VStack { HStack { Spacer(); cancelButton }; Spacer() }
            HStack {
                Spacer()
                PadScaled(scale: padS) {          // the right column drawn bigger on iPad; it stays at the right edge, the tub stays clear
                    VStack(spacing: 8) {
                        promptPill
                        if bath.phase == .finish { doneButton } else {
                            toolBar
                            helpButton
                            if bath.stageComplete { nextButton }
                        }
                    }
                    .frame(width: 200)
                }
                .padding(.trailing, HUDLayout.isPad ? max(0, Space.gutter * padS - 12) : 0)          // iPad: the right margin is the gutter x scale (16 x 1.25 .. 1.5), not the phone's 12
            }
            if bath.phase != .finish {
                VStack {
                    Spacer()
                    ProgressBar(value: bath.progress)
                        .frame(width: max(120, viewSize.width * 0.30), height: 6)
                        .accessibilityIdentifier("bath-progress")
                        .padding(.bottom, 12)
                }
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
    }

    /// "Help me scrub": the scripted scrub for this stage, for a player who cannot rub the screen (VoiceOver, Switch Control, a motor difficulty).
    /// It never presses Next for them.
    @ViewBuilder
    private var helpButton: some View {
        if !bath.stageComplete, A11ySettings.shared.showsBathHelper {
            Button { bath.assistScrub.toggle(); AudioHub.shared.uiTap() } label: {
                HStack(spacing: 8) {
                    Image(systemName: bath.assistScrub ? "hand.raised.slash.fill" : "hand.point.up.left.fill")
                    Text(bath.assistScrub ? "Stop helping" : "Help me scrub")
                }
                .playFont(16, .bold)
                .foregroundStyle(CareMenu.brown)
                .padding(.horizontal, 22).frame(minHeight: 48)
                .background(Capsule().fill(bath.assistScrub ? Color.white : CareMenu.cream).shadow(color: .black.opacity(0.15), radius: 5, y: 2))
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("bath-help")
            .accessibilityLabel(bath.assistScrub ? "Stop helping" : "Help me scrub")
            .accessibilityValue(bath.assistScrub ? "On" : "Off")
            .accessibilityHint("Scrubs for you on this step. You still tap Next.")
        }
    }

    private var toolBar: some View {
        HStack(alignment: .top, spacing: 6) {          // three equal columns, so a long soap name ("Chamomile Soap") never runs under its neighbour
            ForEach(Array(Self.tools.enumerated()), id: \.offset) { _, t in
                let on = bath.phase == t.0
                VStack(spacing: 8) {          // (clear of the circle, which grows 10% when lit)
                    Image(systemName: UIImage(systemName: t.2) != nil ? t.2 : "circle.fill")
                        .font(.system(size: 18, weight: .semibold))
                        .frame(width: 44, height: 44)
                        .background(Circle().fill(on ? Color.white : CareMenu.cream).shadow(color: .black.opacity(on ? 0.25 : 0.1), radius: on ? 7 : 3, y: 2))
                        .overlay(Circle().strokeBorder(on ? Color(red: 0.36, green: 0.62, blue: 0.95) : Color.white.opacity(0.5), lineWidth: on ? 2.5 : 1))
                        .scaleEffect(on ? 1.1 : 1)
                        .overlay(alignment: .topTrailing) {
                            if on && bath.stageComplete {
                                Image(systemName: "checkmark.circle.fill").font(.system(size: 17)).foregroundStyle(.white, Color(red: 0.36, green: 0.78, blue: 0.5))
                                    .offset(x: 4, y: -4).transition(.scale)
                            }
                        }
                    Text(t.0 == .soap ? (HUDLayout.isLandscape(vsc: vsc, size: viewSize) ? "Soap" : "\(bath.soap == .jelly ? "Jelly" : bath.soap.scent) Soap") : t.1)          // (the picked soap's name; landscape: the right column is narrow)
                        .playFont(11, .semibold, relativeTo: .caption)
                        .lineLimit(1).minimumScaleFactor(0.7)
                        .padding(.horizontal, 8).padding(.vertical, 3)
                        .background(Capsule().fill(CareMenu.cream))
                        .frame(maxWidth: .infinity)
                }
                .frame(maxWidth: .infinity)
                .foregroundStyle(CareMenu.brown)
                .opacity(on ? 1 : 0.7)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(t.1)
                .accessibilityValue(on ? (bath.stageComplete ? "Current step, done" : "Current step") : "")
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .frame(maxWidth: 340)
        .padding(.top, 8).padding(.bottom, 4)          // (room for the lit circle's growth and its shadow)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("bath-toolbar")
    }
}

private struct ProgressBar: View {
    let value: Float
    var body: some View { bar.accessibilityElement().accessibilityLabel("Progress").accessibilityValue("\(Int(min(1, max(0, value)) * 100)) percent") }
    private var bar: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.55))
                Capsule().fill(Color(red: 0.36, green: 0.62, blue: 0.95)).frame(width: max(6, g.size.width * CGFloat(min(1, max(0, value)))))
            }
        }
        .animation(.easeOut(duration: 0.15), value: value)
    }
}
