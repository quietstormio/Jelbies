//
//  VolleyHelp.swift
//  The four Jelly Volleyball rules, in one place: the lobby's "How to play" sheet and the first match's coach card read the same strings.
//

import Foundation

enum VolleyHelp {
    /// The "How to play" rows of the volleyball lobby (also the four steps of the first-match card).
    @MainActor static var rows: [(LobbyIcon.Kind, String, String)] { [
        (.three, "Three touches a side", "Bump, set, then spike it over the net."),
        (.ring, "Tap on the ring", "Tap as the ring closes for a Perfect hit."),
        (.tap, "Steer a Jelmiko", "Double-tap a Jelmiko to move them yourself."),
        (.trophy, "First to \(VolleyTuning.pointsToWin) points", "Win a match to open the next court."),
    ] }

    /// The card header's SF Symbol for each row's lobby icon (the lobby icons are drawn shapes, the card takes a symbol).
    static func symbol(_ k: LobbyIcon.Kind) -> String {
        switch k {
        case .three: return "3.circle.fill"
        case .ring: return "target"
        case .tap: return "hand.tap.fill"
        case .trophy: return "trophy.fill"
        default: return "figure.volleyball"
        }
    }
}
