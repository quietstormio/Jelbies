//
//  VolleyHelp.swift
//  The five Jelly Volleyball steps, in one place: the lobby's "How to Play" sheet and the first match's coach card read the same strings.
//

import Foundation

enum VolleyHelp {
    /// The "How to Play" rows of the volleyball lobby (also the five steps of the first-match card, shown on the court right before the first serve). Every sentence is checked against the code:
    /// walking = the left-half stick (VolleyChrome.courtLayer); Hit = a single TAP on the bottom-right button, which jumps and hits, the game picks the move and the label says it (Bump / Set / Spike / Dig / Block, VolleySim.hitLabel); a plain tap on a high ball at the net is already a smash;
    /// the ring = VolleyScene.timingRing, gold in the Perfect window; aim = an optional slide on Hit (VolleyChrome.hit -> VolleySim.setAim), a tap alone never needs it; serve = Toss, then Serve! at the gold arc (VolleySim.tap, serveArc); a point = VolleySim.landed; pay = VolleyFlow.settle.
    @MainActor static var rows: [(LobbyIcon.Kind, String, String)] { [
        (.tap, "Tap to Hit", "Drag on the left half of the screen to walk. Tap the big button to jump and hit. The button tells you the move."),
        (.ring, "Time It", "A ring closes on the sand. Tap as it closes. Gold means Perfect."),
        (.spike, "Spike", "On a high ball at the net the button says Spike. Tap to smash it."),
        (.ball, "Aim (Extra)", "Slide your thumb on the big button to send the ball where you want. You never have to."),
        (.trophy, "Serve and Win", "Your Jelmiko walks behind the line to serve. Tap Toss, then tap Serve! as the dot reaches the gold arc. First to \(VolleyTuning.pointsToWin) points wins JellyCoins and opens the next court."),
    ] }

    /// The card header's SF Symbol for each row's lobby icon (the lobby icons are drawn shapes, the card takes a symbol).
    static func symbol(_ k: LobbyIcon.Kind) -> String {
        switch k {
        case .three: return "3.circle.fill"
        case .ring: return "target"
        case .tap: return "hand.tap.fill"
        case .trophy: return "trophy.fill"
        case .spike: return "arrow.up.forward.circle.fill"
        case .ball: return "figure.volleyball"
        default: return "figure.volleyball"
        }
    }
}
