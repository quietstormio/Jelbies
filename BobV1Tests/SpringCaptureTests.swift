//
//  SpringCaptureTests.swift
//  Capture harness for the Jelly Spring's money screens (skipped unless SPRING_CAPTURE_DIR is set, which only a capture run does). It runs INSIDE the app (the test host), so the
//  StoreKit test session it starts is the one the app's SpringStore talks to. A script writes numbered commands to <dir>/ctl.txt and reads the number back from <dir>/ack.txt:
//    state coins=N home=H camp=C species=ID step=species|pick store=on|off owned=teddy,pearl|bundle|none pending=slug orient=portrait|left|right rare=0|1
//    buy species=ID dialogs=0|1     tap what=money|coin|owned|bring|pick|bundle     quit
//

import XCTest
import StoreKit
import StoreKitTest
@testable import BobV1

@MainActor
final class SpringCaptureTests: XCTestCase {
    func testHold() async throws {
        let env = ProcessInfo.processInfo.environment
        guard let dir = env["SPRING_CAPTURE_DIR"] ?? env["TEST_RUNNER_SPRING_CAPTURE_DIR"], !dir.isEmpty else { throw XCTSkip("capture runs only") }
        let cfg = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("BobV1/Store/JellySpring.storekit")
        let session = try SKTestSession(contentsOf: cfg)
        session.resetToDefaultState(); session.clearTransactions(); session.disableDialogs = true
        let store = SpringStore.shared
        for id in TipBook.ids { TipBook.shared.markSeen(id) }          // no first-time tip cards over the captures
        var last = 0
        let deadline = Date().addingTimeInterval(45 * 60)          // never hang a test run for good
        let d = UserDefaults.standard
        while Date().timeIntervalSinceReferenceDate < deadline.timeIntervalSinceReferenceDate {
            try await Task.sleep(nanoseconds: 300_000_000)
            guard let text = try? String(contentsOfFile: dir + "/ctl.txt", encoding: .utf8), let line = text.split(separator: "\n").last else { continue }
            let parts = line.split(separator: " ").map(String.init)
            guard parts.count >= 2, let n = Int(parts[0]), n > last else { continue }
            last = n
            var kv: [String: String] = [:]
            for p in parts.dropFirst(2) { let b = p.split(separator: "=", maxSplits: 1).map(String.init); if b.count == 2 { kv[b[0]] = b[1] } }
            switch parts[1] {
            case "quit": try? "\(n)".write(toFile: dir + "/ack.txt", atomically: true, encoding: .utf8); return
            case "buy":
                session.disableDialogs = kv["dialogs"] != "1"
                if kv["phase"] == "room" {          // the room opens with exactly this balance (no one-time starter on top)
                    var store = StoreBook.Saved(); store.starterGiven = true; store.unlistedRefunded = true; store.gardenRefunded = true; store.headbandsRefunded = true
                    if let data = try? JSONEncoder().encode(store) { d.set(data, forKey: StoreBook.key) }
                }
                let sp = Int(kv["species"] ?? "4") ?? 4
                Task { @MainActor in _ = await store.buy(species: sp) }
            case "tap":
                if let w = kv["what"], w.hasPrefix("pack:") { NotificationCenter.default.post(name: Notification.Name("PackCaptureTap"), object: nil, userInfo: ["what": String(w.dropFirst(5))]) }
                else { NotificationCenter.default.post(name: Notification.Name("SpringCaptureTap"), object: nil, userInfo: ["what": kv["what"] ?? ""]) }
            case "freeze":          // premium transition: a fixed progress for the next frames (0...1), or none
                if let v = kv["p"].flatMap(Double.init) { d.set(v, forKey: "PackTransitionFreeze") } else { d.removeObject(forKey: "PackTransitionFreeze") }
            case "state":
                session.disableDialogs = true; session.askToBuyEnabled = false
                if kv["phase"] == "room" || kv["save"] == "1" { StartFlow.applyNewGame(text: "bob", coins: (Int(kv["coins"] ?? "5000") ?? 5000) + n); for id in TipBook.ids { TipBook.shared.markSeen(id) } }          // a clean save with exactly this balance (wipes the old room's copies)
                session.clearTransactions(); store.pendingIDs = []
                let owned = kv["owned"] ?? "none"
                if owned == "bundle" { try await session.buyProduct(identifier: SpringProducts.bundleID) }
                else if owned != "none" { for slug in owned.split(separator: ",") { try await session.buyProduct(identifier: SpringProducts.prefix + slug) } }
                if let packs = kv["packs"] { for slug in packs.split(separator: ",") { try await session.buyProduct(identifier: Packs.prefix + slug) } }
                session.askToBuyEnabled = kv["asktobuy"] == "1"
                await store.refreshEntitlements()
                d.set(kv["store"] == "off", forKey: "PackCaptureNoRetry")
                if kv["store"] == "off" { store.products = [:]; store.packProducts = [:]; store.availability = .unavailable } else { await store.loadProducts() }
                if let p = kv["packpending"] { store.pendingIDs = [Packs.prefix + p] }
                if let p = kv["pending"] { store.pendingIDs = [SpringProducts.prefix + p] }
                d.set((Int(kv["coins"] ?? "5000") ?? 5000) + (kv["phase"] == "room" || kv["save"] == "1" ? n : 0), forKey: DropsWallet.key)
                // roster: `home` creatures at home, `camp` at Camp
                d.removeObject(forKey: JellyCamp.key)
                FullGame.devGrant = true; store.syncFullGame()          // (the capture roster is built with the real purchase path: the Full Game lifts the free cap)
                JellyRoster.save([0], to: d); JellyRoster.reloadSpecies()
                let home = Int(kv["home"] ?? "1") ?? 1, camp = Int(kv["camp"] ?? "0") ?? 0
                for _ in 1..<max(home, 1) { _ = StartFlow.placeNew(species: 1, name: "Pip", variant: nil, traits: nil, first: false, d) }
                if home >= 3 { for _ in 0..<camp { _ = StartFlow.placeNew(species: 2, name: "Moss", variant: nil, traits: nil, first: false, d) } }
                // a rare colour on offer, 19 h into its 24 h (5 h left), or none
                d.removeObject(forKey: RareOffers.key); d.removeObject(forKey: RareOffers.notifiedKey)
                if kv["rare"] == "1" {
                    var recs: [String: RareOffers.Record] = [:]
                    for s in 0...3 { recs[String(s)] = RareOffers.Record(day: JellyVariantBook.dayKey(), start: Date().addingTimeInterval(-19 * 3600).timeIntervalSinceReferenceDate) }
                    d.set(try JSONEncoder().encode(recs), forKey: RareOffers.key)
                }
                if kv["phase"] == "room" { d.set(5000, forKey: "CaptureRareNoticeCoins") } else { d.removeObject(forKey: "CaptureRareNoticeCoins") }
                let sp = Int(kv["species"] ?? "4") ?? 4
                d.set(SpeciesInfo.pages(includingSpecial: true).firstIndex(of: sp) ?? 0, forKey: "PickerPage")
                d.set(kv["step"] ?? "species", forKey: "PickerStep"); d.set(Int(kv["cand"] ?? "1") ?? 1, forKey: "PickerCandidate")
                if kv["open"] == "skins" { d.set("shop", forKey: "StoreOpen"); d.set("skins", forKey: "PackOpen"); d.set(Int(kv["index"] ?? "0") ?? 0, forKey: "SkinIndex") }          // the premium store's cash Spring page opens with the room
                else { d.removeObject(forKey: "StoreOpen"); d.removeObject(forKey: "PackOpen"); d.removeObject(forKey: "SkinIndex") }
                let o = kv["orient"] ?? "portrait"
                d.set(o, forKey: "ForceOrientation"); OrientationForce.apply()
                StartFlow.shared.phase = .menu
                try await Task.sleep(nanoseconds: 500_000_000)
                if kv["phase"] == "room" { StartFlow.shared.continueGame() } else { StartFlow.shared.phase = .adopt(.more) }
            default: break
            }
            try? "\(n)".write(toFile: dir + "/ack.txt", atomically: true, encoding: .utf8)
        }
    }
}
