//
//  PadModesUITests.swift
//  ipadB-modes: the room's mode screens at iPad size (mic notice sheet, photo mode bars, bubble wand, Done pill). Each check pins frames: on an iPad the control is drawn bigger
//  (phone size x HUDLayout.padCardScale), on an iPhone it keeps its phone size. Env (TEST_RUNNER_ prefix): PADB_OUT = folder for pictures + frames, PADB_TAG = before | after, PADB_DEV = mini | pro | max.
//

import XCTest

class PadModesBase: XCTestCase {
    static let args = ["-SetRoster", "bob,pip,moss", "-MainMenu", "0", "-Intro", "0", "-SkipIntro", "1", "-Jelbies.started.v1", "YES", "-Jelbies.tutorial.state.v1", "done", "-Jelbies.tutorial.hungry.v1", "YES",
                       "-BlobDrops.v1", "1024", "-BlobNoWander", "1", "-ClockHour", "12", "-Mute", "1", "-TestAllSpeciesOff", "1", "-TestOpenCourseOff", "1", "-DayClock.offset.v1", "0", "-NeedsHappy", "1"]
        + ["shop", "town", "feed", "clean", "tricks", "book", "dress", "play", "spring", "park", "trophies", "race", "show", "volley", "camp", "powerup", "styles", "photo", "wand", "toys"].flatMap { ["-Jelbies.tip.\($0).v1", "YES"] }
    var isPad: Bool { UIDevice.current.userInterfaceIdiom == .pad }
    var env: [String: String] { ProcessInfo.processInfo.environment }
    func launch(_ extra: [String], landscape: Bool) -> XCUIApplication {
        XCUIDevice.shared.orientation = landscape ? .landscapeLeft : .portrait
        let app = XCUIApplication()
        app.launchArguments += Self.args + extra + ["-ForceOrientation", landscape ? "left" : "portrait"]
        app.launch()
        return app
    }
    func el(_ app: XCUIApplication, _ id: String) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }
    func win(_ app: XCUIApplication) -> CGRect { app.windows.firstMatch.frame }
    /// Picture + frame line for the before / after comparison (nothing is written when PADB_OUT is not set).
    func record(_ app: XCUIApplication, _ name: String, landscape: Bool, frames: [(String, CGRect)]) {
        guard let out = env["PADB_OUT"], !out.isEmpty else { return }
        let tag = env["PADB_TAG"] ?? "run", dev = env["PADB_DEV"] ?? (isPad ? "pad" : "phone"), o = landscape ? "l" : "p"
        try? FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)
        try? XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: "\(out)/\(tag)_\(name)_\(dev)_\(o).png"))
        let line = "\(name) \(dev) \(o) window=\(win(app)) " + frames.map { "\($0.0)=\($0.1)" }.joined(separator: " ") + "\n"
        let path = "\(out)/frames_\(tag).txt"
        if let h = FileHandle(forWritingAtPath: path) { h.seekToEndOfFile(); h.write(line.data(using: .utf8)!); try? h.close() } else { try? line.write(toFile: path, atomically: true, encoding: .utf8) }
    }
}
