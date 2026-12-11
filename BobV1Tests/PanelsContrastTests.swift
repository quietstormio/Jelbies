import XCTest
import SwiftUI
@testable import BobV1

/// Pins the contrast of the colours the panels-and-contrast fixes chose (fix3-panels-r1): white on the volleyball / race "Back home" pink, the pink "unlocked" line on the card cream,
/// white on the Settings "Skip" pill, and its disabled text on its pale fill. Each at least 4.5 : 1.
final class PanelsContrastTests: XCTestCase {
    private func lum(_ c: Color) -> Double {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        UIColor(c).getRed(&r, green: &g, blue: &b, alpha: &a)
        func f(_ v: CGFloat) -> Double { let x = Double(v); return x <= 0.03928 ? x / 12.92 : pow((x + 0.055) / 1.055, 2.4) }
        return 0.2126 * f(r) + 0.7152 * f(g) + 0.0722 * f(b)
    }
    private func ratio(_ a: Color, _ b: Color) -> Double { let x = lum(a), y = lum(b); return (max(x, y) + 0.05) / (min(x, y) + 0.05) }

    func testResultCardPinks() {
        XCTAssertGreaterThanOrEqual(ratio(.white, SK.pinkStrong), 4.5)
        XCTAssertGreaterThanOrEqual(ratio(SK.pinkStrong, CareMenu.cream), 4.5)
    }
    func testSettingsSkipPill() {
        XCTAssertGreaterThanOrEqual(ratio(.white, CloudTheme.buttonBottom), 4.5)
        XCTAssertGreaterThanOrEqual(ratio(CloudTheme.caption, CloudTheme.mist), 4.5)
    }
}
