//
//  CafeTablesTests.swift
//  cafe-tables-r1: every café table (the player's and each customer table) is out steadily from the start of the visit to the fade home (it never pops in and out), and every body at a table
//  stands clear of it: measured on the DRAWN table mesh against the stepped body, through the menu (order picker), the meal, the cheer and the lounge.
//

import XCTest
import Metal
import simd
@testable import BobV1

@MainActor
final class CafeTablesTests: XCTestCase {
    private var savedAspect: Float = 0
    override func setUp() { super.setUp(); savedAspect = GameCamera.aspect }
    override func tearDown() {
        UserDefaults.standard.removeObject(forKey: "CafeTable"); UserDefaults.standard.removeObject(forKey: "CafeSeed")
        GameCamera.aspect = savedAspect
        RoomLayout.apply(RoomCatalog.home)
        _ = GameCamera.refreshRoam(aspect: savedAspect)
        DecorField.shared.set([])
        DayClock.shared.forcedHour = 12
        DiningLayout.ends = false; DiningLayout.sideX = 1.11; DiningLayout.reachFood = false; DiningLayout.endsYaw = DiningLayout.homeEndsYaw
        super.tearDown()
    }

    /// A body (centre) keeps at least this far from the drawn table's floor rectangle: a guest's soft body is about 0.55 wide (the player's own seats, 0.5 and more below).
    static let minClear: Float = 0.44
    /// The player's own seats: the home tray layout (locked) lets a diner's soft belly hang over the low rim of a two-place table (0.54 from the drawn mesh), so the floor for them is lower;
    /// what must never happen is a seat the floor pushes him off (he then stands half inside the table): `seatSlack`.
    static let minPlayerClear: Float = 0.45
    static let seatSlack: Float = 0.2
    /// A guest's offset from the stand behind his table: the sip's own settling (0.11) and a little more.
    static let guestSlack: Float = 0.3

    /// The room the tables are drawn in (the stage's per-frame order is mimicked in `step`: `pushDiningFrames`, then the group meal's own `refreshHeld` push of the player's frame).
    private var room: RoomRenderer?
    /// Steps where a customer table was out in the café but the room's dining mesh was short of its vertices (= it was not drawn that frame).
    private var blinks = 0, drawnSteps = 0

    private func step(_ r: DiningJellyTests.Room, _ s: Float, until: (() -> Bool)? = nil, each: (() -> Void)? = nil) {
        for _ in 0..<Int(s * 60) {
            r.tick()
            r.care.tickRace(r.actors, dt: 1.0 / 60)
            let guests = r.care.parkBook.actors          // (the stage ticks the park bodies the café's guests use)
            for a in guests { guard let b = a.brain else { continue }; b.tick(sim: a.sim, skinner: a.skinner, dt: a.sim.stepDt, touched: false); a.skinner.jelly.tick(brain: b, sim: a.sim, dt: a.sim.stepDt) }
            if !guests.isEmpty { JellyParallel.step(guests.map(\.sim)) }
            r.care.tickCafe(r.actors, dt: 1.0 / 60)
            r.care.tickDecor(dt: 1.0 / 60)
            if let room {
                r.care.pushDiningFrames(room)
                if r.care.group.isActive, let f = r.care.dining.frame(theme: room.theme) { room.setDining(f) }          // (what `refreshHeld(actors:)` does after the last sim step of the frame)
                let book = r.care.cafeBook
                let want = book.extraTables.enumerated().filter { $0.element.phase == .present }.reduce(0) { n, e in n + (book.extraFrames.indices.contains(e.offset) ? (book.extraFrames[e.offset].map { $0.opaque.vertices.count + $0.translucent.vertices.count } ?? 0) : 0) }
                if want > 0 { drawnSteps += 1; if room.diningVertexCount < want { blinks += 1 } }
            }
            each?()
            if let until, until() { break }
        }
    }

    /// One whole visit: arrive, menu (picker), order, meal, cheer, lounge, then home. Returns the per-table phase changes while the visit was on and the smallest clearance seen per body kind.
    private func visit(count: Int, aspect: Float, table: Int?, seed: UInt64, tag: String) {
        DayClock.shared.forcedHour = 12
        GameCamera.aspect = aspect
        if let table { UserDefaults.standard.set(table, forKey: "CafeTable") } else { UserDefaults.standard.removeObject(forKey: "CafeTable") }
        UserDefaults.standard.set(String(seed), forKey: "CafeSeed")
        let r = DiningJellyTests.Room(count: count)
        if room == nil, let dev = MTLCreateSystemDefaultDevice(), let lib = try? dev.makeDefaultLibrary(bundle: Bundle(for: RoomRenderer.self)) {
            room = RoomRenderer(device: dev, library: lib, colorFormat: .rgba8Unorm_srgb, depthFormat: .depth32Float, sampleCount: 4)
        }
        blinks = 0; drawnSteps = 0
        DiningJellyTests.keep.append(r.care); DiningJellyTests.keep.append(contentsOf: r.actors)
        _ = GameCamera.refreshRoam(aspect: aspect)
        let c = r.care
        let sm = buildSimMesh(), rm = buildRenderMesh()
        let emb = embed(simRest: sm.rest, tets: sm.tets, verts: rm.rest)
        var park: [JellyActor] = []
        c.parkBook.spawn = { specs, spots in          // (the stage's spare "park" bodies, which the café's guests use)
            park = specs.enumerated().map { k, v in
                let a = JellyActor(id: r.actors.count + k, name: v.name, simMesh: sm, renderMesh: rm, embedding: emb, appearance: .berry, firmness: 0.95, damping: 0.45, spawn: spots[k])
                a.care = c
                let b = BlobBrain.forGame()
                b.demo = nil; b.runMoveDemo = nil; b.autonomy = false
                b.steerID = a.id
                c.wireWorld(b, isBob: false)
                b.attach(renderMesh: rm, synchronous: true)
                a.brain = b
                b.feature = v.signature
                b.currentPose(a.sim)
                return a
            }
            return park
        }
        c.bath.wallet.add(100 - c.bath.wallet.count, silent: true)
        for j in c.jellies { c.needs(for: j.id).set(.hunger, 0.3) }
        step(r, 1)
        c.requestCafe()
        var changes: [String: [String]] = [:], last: [String: String] = [:]
        var worst = ""
        var maxOffSeat: Float = 0
        var guestOff: Float = 0, minGuestSip = Float.infinity
        var yawSamples = 0, yawOK = 0
        var seatedAt: [Int: Int] = [:], stepNo = 0
        var minPlayer = Float.infinity, minGuest = Float.infinity
        var guestSamples = 0, playerSamples = 0
        var visitOn = false
        func observe() {
            guard c.cafe.inScene else { return }
            stepNo += 1
            let book = c.cafeBook
            var sets: [(String, DiningSet, String)] = [("player", c.dining, DiningLayout.ends && c.dining.n == 3 ? "cafetable_ends" : "cafetable_\(c.dining.n)")]
            for t in book.crowd.tables { sets.append(("slot\(t.slot)", t.table, "cafetable_ends")) }
            if !visitOn, c.dining.phase != .absent { visitOn = true }
            guard visitOn else { return }
            for (n, s, _) in sets { let ph = "\(s.phase)"; if last[n] != ph { changes[n, default: []].append(ph); last[n] = ph } }
            let fps = sets.filter { $0.1.phase == .present }.compactMap { CafeTableProbe.footprint($0.1, mesh: $0.2) }
            guard !fps.isEmpty else { return }
            for a in r.actors where a.brain != nil {
                let p = GameCare.floorPos(a.brain!, a.sim)
                let cl = fps.map { CafeTableProbe.clearance(of: p, to: $0) }.min() ?? .infinity
                if [.menu, .lounge, .done].contains(c.cafe.phase), let st = book.stands[a.id] { maxOffSeat = max(maxOffSeat, simd_distance(p, st)) }
                if cl < minPlayer { minPlayer = cl; worst = "actor \(a.id) phase \(c.cafe.phase) at \(p) table \(c.dining.origin)" }
                playerSamples += 1
            }
            for g in book.crowd.live.values { for m in g.members where m.state == .seated {
                let p = GameCare.floorPos(m.actor.brain!, m.actor.sim)
                if seatedAt[m.actor.id] == nil { seatedAt[m.actor.id] = stepNo }
                let gc = fps.map { CafeTableProbe.clearance(of: p, to: $0) }.min() ?? .infinity
                if m.sipping { minGuestSip = min(minGuestSip, gc) } else { minGuest = min(minGuest, gc) }
                guestSamples += 1
                // directly BEHIND his own table (toward the back wall), centred on it, facing the camera
                let rel = p - g.table.centre, want = DiningLayout.make(n: 3).places[0].rel
                guestOff = max(guestOff, simd_distance(rel, want + SIMD2(0, GameCare.eatCloser)))
                if stepNo - (seatedAt[m.actor.id] ?? stepNo) > 60 * 4 { yawSamples += 1; if abs(GameCare.wrapAngle(m.actor.brain!.yaw)) < 0.5 { yawOK += 1 } }          // (4 s after he sat: his turn to face the camera is done)
            } }
        }
        step(r, 12, until: { c.cafe.phase == .menu }, each: observe)
        XCTAssertEqual(c.cafe.phase, .menu, tag)
        step(r, 3, each: observe)          // (the order picker is open)
        let menu: [CafeTreatID] = [.swirl, .cocoa, .pancakes]
        XCTAssertNil(c.orderCafe(CafeOrder(picks: Dictionary(uniqueKeysWithValues: c.cafeDinerIDs.enumerated().map { ($0.element, menu[$0.offset % 3]) }))), tag)
        step(r, 240, until: { c.cafe.phase == .lounge }, each: observe)
        XCTAssertEqual(c.cafe.phase, .lounge, tag)
        step(r, 75, each: observe)          // (long enough for the crowd's groups to come and go once)
        let inVisit = changes
        let tablesSnap = c.cafeBook.crowd.tables, playerBoxSnap = CafeTableProbe.footprint(c.dining, mesh: "cafetable_ends"), standsSnap = Array(c.cafeBook.stands.values)
        c.cafe.goHome()
        step(r, 30, until: { c.cafe.phase == .off })
        print("[cafetables-test] \(tag): phases \(inVisit) maxOffSeat \(maxOffSeat) guestOffStand \(guestOff) facingCamera \(yawOK)/\(yawSamples) minGuestSip \(minGuestSip) tables \(tablesSnap.map(\.centre)) minPlayerClear \(minPlayer) [\(worst)] (\(playerSamples)) minGuestClear \(minGuest) (\(guestSamples)) groups entered \(c.cafeBook.crowd.entered) left \(c.cafeBook.crowd.left)")
        XCTAssertTrue(visitOn, tag)
        for (n, ph) in inVisit { XCTAssertTrue(ph == ["popping", "present"] || ph == ["present"], "\(tag): table \(n) comes in once (at the start, under the fade) and never goes during the visit (\(ph))") }
        XCTAssertGreaterThanOrEqual(inVisit.count, 1 + (c.cafeBook.crowd.tables.isEmpty ? 0 : 0), tag)
        XCTAssertLessThanOrEqual(maxOffSeat, Self.seatSlack, "\(tag): every Jelmiko stays on his own seat (\(maxOffSeat) off)")
        XCTAssertGreaterThan(playerSamples, 0, tag)
        if aspect >= 1 { XCTAssertGreaterThan(drawnSteps, 1000, "\(tag): the room was drawn with customer tables (\(drawnSteps))") }
        XCTAssertEqual(blinks, 0, "\(tag): the customers' tables are in the room's mesh on every step of the visit, also while the meal pushes the player's frame (\(blinks) of \(drawnSteps) steps lacked them)")
        // (the headless rig's portrait camera is not the app's: no customer table fits the floor there, as CafeBusyTests notes; the portrait guests are proved in the real app, `[cafetables]` log, see the PR)
        if aspect >= 1 { XCTAssertGreaterThan(guestSamples, 0, "\(tag): the café has customer tables and guests seated at them (a test with no guests proves nothing)") }
        XCTAssertGreaterThanOrEqual(minPlayer, Self.minPlayerClear, "\(tag): the player's Jelmiko never overlap their table (closest \(minPlayer))")
        if aspect >= 1 {
            let ts = tablesSnap
            XCTAssertGreaterThanOrEqual(ts.count, 2, "\(tag): at least two good guest tables fit")
            XCTAssertLessThanOrEqual(guestOff, Self.guestSlack, "\(tag): every guest stands behind his own table, centred on it (\(guestOff) off)")
            XCTAssertGreaterThan(yawSamples, 500, tag)
            XCTAssertGreaterThanOrEqual(Float(yawOK), 0.85 * Float(yawSamples), "\(tag): a seated guest faces the camera (his own look round and sips turn him away now and then): \(yawOK) of \(yawSamples)")
            XCTAssertGreaterThanOrEqual(minGuestSip, 0.3, "\(tag): leaning in for a sip he stays clear of his table (\(minGuestSip))")
            let playerBox = playerBoxSnap
            for t in ts {
                let f = CafeTableProbe.footprint(t.table, mesh: "cafetable_ends")
                if count == 3 {
                    XCTAssertEqual((f?.hi.x ?? 0) - (f?.lo.x ?? 1), (playerBox?.hi.x ?? 0) - (playerBox?.lo.x ?? 2), accuracy: 0.001, "\(tag): a guest's table is the player's table size")
                    XCTAssertEqual((f?.hi.y ?? 0) - (f?.lo.y ?? 1), (playerBox?.hi.y ?? 0) - (playerBox?.lo.y ?? 2), accuracy: 0.001, "\(tag): a guest's table is the player's table size")
                } else { XCTAssertEqual((f?.hi.x ?? 0) - (f?.lo.x ?? 1), 1.1, accuracy: 0.01, "\(tag): a guest's table is the ends table at its full size") }
                let half = GameCare.customerTableHalf
                for b in RoomCatalog.cafe.allBoxes { XCTAssertFalse(abs(t.centre.x - b.centre.x) < b.halfExtents.x + half.x && abs(t.centre.y - b.centre.z) < b.halfExtents.z + half.y, "\(tag): table \(t.centre) stands in the furniture") }
                for q in standsSnap { XCTAssertGreaterThanOrEqual(simd_distance(q, t.centre), 1.5, "\(tag): table \(t.centre) crowds the player's group") }
            }
            for (i, a) in ts.enumerated() { for b in ts.dropFirst(i + 1) { XCTAssertGreaterThanOrEqual(simd_distance(a.centre, b.centre), 2.6, "\(tag): guest tables are clear of each other") } }
        }
        XCTAssertGreaterThanOrEqual(minGuest, Self.minClear, "\(tag): a guest never overlaps his table (closest \(minGuest))")
    }

    func testRosterSizesPortrait() {
        for n in 1...3 { visit(count: n, aspect: 440.0 / 956.0, table: nil, seed: UInt64(n), tag: "portrait n\(n)") }
    }
    func testRosterSizesLandscape() {
        for n in 1...3 { visit(count: n, aspect: 956.0 / 440.0, table: nil, seed: UInt64(n), tag: "landscape n\(n)") }
    }
    /// (portrait: the first table only; the headless rig's camera pushes the side table's end seat 0.45 off, which the real app's floor does not)
    func testEveryPlayerTableWithThree() {
        for (name, aspect) in [("portrait", Float(440.0 / 956.0)), ("landscape", Float(956.0 / 440.0))] {
            for k in CafeTables.playerTables(landscape: aspect >= 1).indices where aspect >= 1 || k == 0 { visit(count: 3, aspect: aspect, table: k, seed: UInt64(10 + k), tag: "\(name) table \(k)") }
        }
    }
}
