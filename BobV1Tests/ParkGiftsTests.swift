import Foundation
import Testing
@testable import BobV1

@MainActor
struct ParkGiftsTests {
    @Test func visitorCountVariesAndRespectsRoom() {
        var rng = SystemRandomNumberGenerator()
        var seen = Set<Int>()
        for _ in 0..<600 { let n = ParkVisit.visitorCount(playerCount: 1, using: &rng); #expect((0...4).contains(n)); seen.insert(n) }
        #expect(seen == [0, 1, 2, 3, 4])          // (five bodies in all: the draw is over the counts that fit; 12-18: nobody else is one of them)
        for _ in 0..<600 { seen.insert(ParkVisit.visitorCount(playerCount: 0, using: &rng)) }
        #expect(seen == [0, 1, 2, 3, 4, 5])
        for _ in 0..<200 { #expect(ParkVisit.visitorCount(playerCount: 3, using: &rng) <= 2) }
        for _ in 0..<200 { #expect(ParkVisit.visitorCount(playerCount: 5, using: &rng) == 0) }
    }
    @Test func giftNeverTwiceRunningAndSkipsOwnedUniques() {
        var rng = SystemRandomNumberGenerator()
        #expect(ParkGifts.isDue(visit: 3) && !ParkGifts.isDue(visit: 4))          // (a gift only on every 3rd visit)
        for nicer in [false, true] {
            for _ in 0..<300 {
                guard let i = ParkGifts.pick(owns: { $0.isWearable ? $0.price <= 40 : false }, count: { _ in 0 }, nicer: nicer, using: &rng) else { Issue.record("none"); continue }
                #expect(i.price > 0 && !i.awarded && i.kind != .room && i.kind != .trickPage)
                if i.kind == .decor { #expect(i.roomUnits == 1 && i.decor?.category == .toys) }
                if !nicer { #expect(!(i.isWearable && i.price <= 40)) }
            }
        }
    }

    /// parkfast-r1: over 12 visits exactly 4 gifts, on visits 3, 6, 9, 12; the counter survives a relaunch (a new ParkBook on the same defaults).
    @Test func giftOnlyEveryThirdVisitAndCounterPersists() {
        let suite = "parkfast.gifts.\(UUID().uuidString)"
        let d = UserDefaults(suiteName: suite)!
        defer { d.removePersistentDomain(forName: suite) }
        var book = ParkBook(defaults: d)
        var giftVisits: [Int] = []
        for visit in 1...12 {
            if visit == 7 { book = ParkBook(defaults: d) }          // save and load in the middle
            let n = book.countGiftVisit()
            #expect(n == visit)
            if ParkGifts.isDue(visit: n) { giftVisits.append(visit) }
        }
        #expect(giftVisits == [3, 6, 9, 12])
        #expect(ParkBook(defaults: d).giftVisits == 12)
    }
}
