//
//  GuestScript.swift
//  guest-rest-r1. DEV BUILDS ONLY: steps for `-MonkeyScript` that drive a visit (the soak's `act` hands every "g_..." step here) and a state log, so a whole sleepover can be walked through in the real app.
//      g_invite:<0 play date | 1 sleepover>   asks visitor 0 over (a Friend of everybody) the way the Friends page does
//      g_clock:<hour x 10>                    freezes the game clock at that hour (185 = 18:30)
//      g_state                                logs one `[guestrest]` line: hour, visit, phase, every body's floor spot / asleep, the closest pair and any pair under 0.9 u
//      g_bye                                  "Say goodbye" on the guest's card
//      g_age:<minutes>                        back-dates the SAVED visit by that long (wall clock only), as if the app had been closed that long; use it, then relaunch
//

#if DEBUG || JELBIES_DEV_ARGS || targetEnvironment(simulator)
import Foundation
import simd

@MainActor
enum GuestScript {
    static func run(_ a: String, arg: Int?, care: GameCare) -> Bool {
        switch a {
        case "g_invite":
            let kind: GuestVisit.Kind = arg == 1 ? .sleepover : .playDate
            care.parkBook.markSeen([0], at: Date().timeIntervalSince1970)
            for k in 0..<max(care.jellyCount, 1) { if let c = care.jelly(k)?.character { _ = care.parkBook.add(points: 100, visitor: 0, character: c) } }
            let ok = care.inviteFriend(0, kind: kind)
            NSLog("[guestrest] invite kind=%@ ok=%d", kind.rawValue, ok ? 1 : 0)
        case "g_clock":
            DayClock.shared.forcedHour = Double(arg ?? 120) / 10
            NSLog("[guestrest] clock hour=%.1f", DayClock.shared.hour)
        case "g_bye": care.guestSayGoodbye(); NSLog("[guestrest] bye")
        case "g_age":
            let d = UserDefaults.standard
            if let data = d.data(forKey: GuestBook.key), var v = try? JSONDecoder().decode(GuestVisit.self, from: data) {
                let m = Double(arg ?? 0) * 60
                v.endsAt -= m; v.arrivedAt -= m; v.invitedAt -= m
                if let nd = try? JSONEncoder().encode(v) { d.set(nd, forKey: GuestBook.key) }
                NSLog("[guestrest] aged the saved visit by %d min: endsAt=%.0f endsGame=%@", arg ?? 0, v.endsAt, String(describing: v.endsGame))
            }
        case "g_state": state(care)
        default: return false
        }
        return true
    }

    static func state(_ care: GameCare) {
        let g = care.guestBook
        var bodies: [(String, JellyActor)] = care.parkBook.roster.map { ("r\($0.id)", $0) }
        if let a = g.actor { bodies.append(("G", a)) }
        var line = ""
        for (n, a) in bodies { let f = a.floor; line += String(format: " %@(%.2f,%.2f)%@", n, f.x, f.y, a.brain?.isSleeping == true ? "z" : "") }
        var minD: Float = 99, close = ""
        for i in 0..<bodies.count { for j in (i + 1)..<max(bodies.count, i + 1) {
            let d = simd_distance(bodies[i].1.floor, bodies[j].1.floor); minD = min(minD, d)
            if d < 0.9 { close += String(format: " %@-%@=%.2f", bodies[i].0, bodies[j].0, d) }
        } }
        let v = g.visit
        let c = GameMessageCenter.shared
        let bar = "bar=[\(c.current?.text ?? "-")] queue=\(c.queue.map(\.text))"
        NSLog("[guestrest] \(bar)")
        NSLog("[guestrest] hour=%.1f visit=%@ arrived=%d phase=%@ present=%d tray=%d group=%d play=%d bed=%d bodies=%d min=%.2f close=[%@] pos:%@",
              DayClock.shared.hour, v?.kind.rawValue ?? "-", (v?.arrived ?? false) ? 1 : 0, String(describing: g.phase), g.present ? 1 : 0, care.trayOut ? 1 : 0, care.groupActive ? 1 : 0, care.play.active ? 1 : 0, care.isBedtimeHours ? 1 : 0, bodies.count, minD, close, line)
    }
}
#endif
