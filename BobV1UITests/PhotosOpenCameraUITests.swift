//
//  PhotosOpenCameraUITests.swift
//  photos-camera-btn-r1: the empty Photos sheet (opened for a picture frame) has an "Open camera" button that closes it and opens the room camera.
//  Env: PC_OUT (folder), PC_LANDSCAPE=1. Uses -NewGame and a fresh sim (empty album).
//

import XCTest

final class PhotosOpenCameraUITests: XCTestCase {
    @MainActor
    func testEmptyAlbumOpenCameraButton() {
        let env = ProcessInfo.processInfo.environment
        let out = env["PC_OUT"] ?? "/tmp", land = env["PC_LANDSCAPE"] == "1", tag = land ? "landscape" : "portrait"
        let app = XCUIApplication()
        app.launchArguments += ["-NewGame", "bob,berry", "-MainMenu", "0", "-Mute", "1", "-ClockHour", "14", "-AutoContinue", "0.5", "-WallFlow", "album", "-ForceOrientation", land ? "left" : "portrait"]
        app.launch()
        let any = app.descendants(matching: .any)
        let open = app.buttons["photo-open-camera"]
        XCTAssertTrue(open.waitForExistence(timeout: 90), "the empty album shows Open camera")
        XCTAssertTrue(any["Take a photo to put in your frame."].exists || app.staticTexts["Take a photo to put in your frame."].exists)
        sleep(1)
        try? XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: "\(out)/photos_empty_\(tag).png"))
        open.tap()
        XCTAssertTrue(any["photo-shutter"].waitForExistence(timeout: 8) || app.buttons["Shutter"].waitForExistence(timeout: 2), "the room camera is open")
        XCTAssertFalse(open.exists, "the album is closed")
        sleep(1)
        try? XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: "\(out)/photos_camera_open_\(tag).png"))
    }
}
