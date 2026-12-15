//
//  VolleyHelp.swift
//  The five Jelly Volleyball steps, in one place: the lobby's "How to play" sheet and the first match's coach card read the same strings.
//

import Foundation

enum VolleyHelp {
    /// The "How to play" rows of the volleyball lobby (also the five steps of the first-match card, shown on the court right before the first serve). Every sentence is checked against the code:
    /// walking = the left-half stick (VolleyChrome.courtLayer); Hit = the bottom-right button, whose label is Bump / Set / Spike (VolleySim.hitLabel); the ring = VolleyScene.timingRing, gold in the Perfect window;
    /// aim = a slide on Hit (VolleyChrome.hit -> VolleySim.setAim); serve = Toss, then Serve! at the gold arc (VolleySim.tap, serveArc); a point = VolleySim.landed (the fourth-touch fault is left to the in-game "4 touches" call-out); pay = VolleyFlow.settle.
    @MainActor static var rows: [(LobbyIcon.Kind, String, String)] { [
        (.tap, "Move and Hit", "Drag on the left half of the screen to walk your Jelmiko. Press Hit at the bottom right to bump, set and spike."),
        (.ring, "Time Your Hit", "A ring shrinks onto the sand where the ball will land. Press Hit as it closes: gold means Perfect."),
        (.spike, "Aim Your Hit", "Press Hit and slide your thumb toward where you want the ball to go."),
        (.ball, "Serve", "On your serve, press Toss, then press Serve! as the dot reaches the gold arc."),
        (.trophy, "Win the Match", "First to \(VolleyTuning.pointsToWin) points wins. You lose the point if the ball lands on your side or your hit goes out. Win to earn JellyCoins and open the next court."),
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
