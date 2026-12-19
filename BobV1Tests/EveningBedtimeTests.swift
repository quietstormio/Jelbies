//
//  EveningBedtimeTests.swift
//  park-props-r1: the Bedtime button reads "Bedtime" from 17:00 but the brain only counted 20:22 on as bedtime hours, so a Bedtime pressed at 19:00 was a 240 s nap
//  (4 game hours): the household woke at about 23:00 and was put back to bed 2 hours later. An evening Bedtime lasts until the morning wake; a daytime Naptime stays a nap and the player can wake anybody.
//

import XCTest
import simd
@testable import BobV1

@MainActor
final class EveningBedtimeTests: XCTestCase {
    nonisolated(unsafe) static var keep: [AnyObject] = []
    private var room: RaceTripTests.Room!
    private var care: GameCare { room.care }
    private var brains: [BlobBrain] { room.actors.compactMap(\.brain) }

    override func setUp() {
        RoomLayout.dynamicBoxes = []; GameCamera.configureRoom(count: 3, option: .A, wide: 2); _ = GameCamera.camera(aspect: 440 / 956)
    }
    override func tearDown() {
        DayClock.shared.forcedHour = 12
        NightRestTuning.idleBedtime = 180
        DecorField.shared.clear()
        RoomLayout.dynamicBoxes = []; GameCamera.configureRoom(count: 1); _ = GameCamera.camera(aspect: 440.0 / 956.0)
    }

    private func make(hour: Double, count: Int = 3) {
        DayClock.shared.forcedHour = hour
        let r = RaceTripTests.Room()
        Self.keep.append(r)
        room = r
        for a in r.actors {
            guard let b = a.brain else { continue }
            b.sleepEnabled = true; b.autonomy = true
            b.seed = 11 &+ UInt64(a.id) &* 7919
            b.socialOthers = { [unowned r] in r.actors.compactMap(\.brain) }
        }
    }
    private func step() {
        for b in brains {
            b.idleNight = DayClock.shared.nightFactor; b.idleMorning = DayClock.shared.morningFactor; b.idleDeepNight = DayClock.shared.deepNightFactor
            b.idleEveningBed = DayClock.shared.skipOffered
        }
        room.step()
    }
    private func allNapping(limit: Int = 90 * 60) -> Bool {
        for _ in 0..<limit { step(); if brains.allSatisfy({ $0.isNapping }) { return true } }
        return false
    }

    /// The hold a Bedtime / Naptime sets, by hour: evening (17:00 on) = until the morning; morning and day = a nap.
    func testBedtimeHoldByHour() {
        for hour in [17.0, 18.5, 19.0, 20.0, 20.3, 21.0, 23.5] {
            make(hour: hour)
            care.bedtimeAll()
            XCTAssertTrue(allNapping(), "hour \(hour): all three lie down")
            for b in brains { XCTAssertGreaterThan(b.sleep.hold, 600, "hour \(hour): a Bedtime holds until the morning wake, not a nap") }
        }
        for hour in [8.0, 13.0, 16.5] {
            make(hour: hour)
            care.bedtimeAll()
            XCTAssertTrue(allNapping(), "hour \(hour): all three lie down")
            for b in brains { XCTAssertLessThanOrEqual(b.sleep.hold, 240, "hour \(hour): a Naptime stays a nap") }
        }
    }

    /// The tester's run: Bedtime at 19:00, nobody touches anything; 240 s is the old nap length (4 game hours). Everybody is still down well past it.
    func testEveningBedtimeSurvivesTheOldNapLength() {
        make(hour: 19)
        care.bedtimeAll()
        XCTAssertTrue(allNapping())
        var woke: String?
        for n in 0..<(300 * 60) {
            step()
            if woke == nil, !brains.allSatisfy({ $0.isSleeping && !$0.sleep.wakeAsked }) { woke = "left the sleep \(n / 60) s after lying down, stages \(brains.map { $0.sleep.stage })" }
        }
        XCTAssertNil(woke)
    }

    /// The player can still wake one of them in the evening Bedtime (the name / poke path) and a daytime nap is still woken the same way.
    func testThePlayerCanStillWakeAnEveningSleeper() {
        make(hour: 19)
        care.bedtimeAll()
        XCTAssertTrue(allNapping())
        let id = room.actors[1].id
        care.wakeSleeper(id)
        for _ in 0..<(12 * 60) { step() }
        XCTAssertFalse(room.actors[1].brain!.isSleeping, "woken by the player")
    }

    /// The control: with the evening switched off (the brain's old rule, bedtime hours only from 20:22) the same Bedtime at 19:00 is the 240 s nap and they wake on their own, 4 game hours later: the tester's 23:00 wake.
    func testWithoutTheEveningRuleTheSameBedtimeWakesAtTheNapLength() {
        make(hour: 19)
        for b in brains { b.idleEveningBed = false }
        for b in brains { b.idleNight = DayClock.shared.nightFactor }
        care.bedtimeAll()
        var down: Int?
        var wokeAt: Int?
        for n in 0..<(400 * 60) {
            for b in brains { b.idleNight = DayClock.shared.nightFactor; b.idleDeepNight = DayClock.shared.deepNightFactor; b.idleEveningBed = false }
            room.step()
            if down == nil, brains.allSatisfy({ $0.isNapping }) { down = n }
            if down != nil, wokeAt == nil, !brains.allSatisfy({ $0.isSleeping && !$0.sleep.wakeAsked }) { wokeAt = n - down! }
        }
        XCTAssertNotNil(down)
        let secs = wokeAt.map { Double($0) / 60 }
        XCTAssertNotNil(secs, "the old rule: they wake on their own")
        if let s = secs { XCTAssertEqual(s, 240, accuracy: 25, "... after the 240 s nap hold") }
    }
}
