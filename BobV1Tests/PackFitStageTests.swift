//
//  PackFitStageTests.swift
//  Capture aid (pack-fit-r1), skipped unless PACKFIT_STAGE_DIR is set (TEST_RUNNER_PACKFIT_STAGE_DIR). Hosts the REAL pack-page stage (ShowcaseStage with the page's own arguments and frame,
//  dressed through PremiumDress exactly as PremiumStoreView.refreshDress does) in a window of the test host, and then waits for numbered commands in <dir>/ctl.txt:
//      <n> dress species=<id> looks=a,b,c       (re-hosts the stage for that species and dresses it)
//      <n> turn yaw=<radians>                    (the Jelmiko steps round to face that heading: 0 = the camera, pi/2 = side, pi = away)
//      <n> quit
//  A script takes the pictures with `xcrun simctl io <udid> screenshot`; <dir>/ack.txt holds the last number done.
//

import XCTest
import SwiftUI
import Combine
@testable import BobV1

@MainActor final class PackFitBox: ObservableObject { @Published var species = 0; @Published var gen = 0; var model: MelonModel?; var looks: [WearLook] = [] }

struct PackFitHost: View {
    @ObservedObject var box: PackFitBox
    var body: some View {
        let h: CGFloat = 273
        ZStack(alignment: .bottom) {
            RoundedRectangle(cornerRadius: 20, style: .continuous).fill(LinearGradient(colors: [Color(red: 0.17, green: 0.07, blue: 0.3), Color(red: 0.07, green: 0.03, blue: 0.14)], startPoint: .top, endPoint: .bottom))
            ShowcaseStage(roster: [box.species], focusFirst: true, fullScreen: false, cutout: true, onReady: { m in
                box.model = m; m.shoesInCutout = true; m.care.previewFaceCamera()
                PremiumDress.apply(m, base: [:], looks: box.looks)
            }).id("\(box.species)-\(box.gen)").frame(width: h * 1.05, height: h)
        }
        .frame(width: UIScreen.main.bounds.width - 32, height: h)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
        .background(Color.black)
    }
}

@MainActor
final class PackFitStageTests: XCTestCase {
    func testHostStage() async throws {
        let env = ProcessInfo.processInfo.environment
        guard let dir = env["PACKFIT_STAGE_DIR"] ?? env["TEST_RUNNER_PACKFIT_STAGE_DIR"], !dir.isEmpty else { throw XCTSkip("capture runs only") }
        try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        var hosted: UIWindow?
        let box = PackFitBox()
        if let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first {
            let w = UIWindow(windowScene: scene)
            w.windowLevel = .alert + 10
            w.rootViewController = UIHostingController(rootView: PackFitHost(box: box))
            w.makeKeyAndVisible()
            hosted = w
        }
        XCTAssertNotNil(hosted)
        var last = 0
        let deadline = Date().addingTimeInterval(40 * 60)
        while Date() < deadline {
            try await Task.sleep(nanoseconds: 300_000_000)
            guard let text = try? String(contentsOfFile: dir + "/ctl.txt", encoding: .utf8), let line = text.split(separator: "\n").last else { continue }
            let parts = line.split(separator: " ").map(String.init)
            guard parts.count >= 2, let n = Int(parts[0]), n > last else { continue }
            last = n
            var kv: [String: String] = [:]
            for p in parts.dropFirst(2) { let b = p.split(separator: "=", maxSplits: 1).map(String.init); if b.count == 2 { kv[b[0]] = b[1] } }
            switch parts[1] {
            case "quit": try? "\(n)".write(toFile: dir + "/ack.txt", atomically: true, encoding: .utf8); hosted?.isHidden = true; return
            case "dress":
                box.looks = (kv["looks"] ?? "").split(separator: ",").compactMap { WearLook(rawValue: String($0)) }
                box.species = Int(kv["species"] ?? "0") ?? 0
                box.model = nil; box.gen += 1
                for _ in 0..<80 where box.model == nil { try await Task.sleep(nanoseconds: 100_000_000) }
                try await Task.sleep(nanoseconds: 1_500_000_000)
            case "turn":
                if let m = box.model, let b = m.care.brainFor(0), let sim = m.care.lastSim { b.startTurn(to: Float(kv["yaw"] ?? "0") ?? 0, sim: sim) }
                try await Task.sleep(nanoseconds: 3_000_000_000)
            default: break
            }
            try? "\(n)".write(toFile: dir + "/ack.txt", atomically: true, encoding: .utf8)
        }
    }
}
