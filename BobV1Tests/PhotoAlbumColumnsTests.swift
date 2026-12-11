//
//  PhotoAlbumColumnsTests.swift
//  The Photos grid: a 3:4 thumbnail is never taller than the visible grid, whatever the number of photos; an iPhone upright keeps 2 columns.
//

import XCTest
@testable import BobV1

@MainActor
final class PhotoAlbumColumnsTests: XCTestCase {
    /// Screen sizes (w x h) and the header above the grid (title row, about 64 pt).
    private static let screens: [(w: CGFloat, h: CGFloat)] = [(667, 375), (956, 440), (375, 667), (440, 956), (1133, 744), (1376, 1032)]
    private static let header: CGFloat = 64

    func testThumbnailIsWholeForEveryScreenAndPhotoCount() {
        for s in Self.screens {
            let h = s.h - Self.header
            for photos in [1, 2, 3, 5, 9, 30] {
                let n = PhotoAlbumView.columns(width: s.w, height: h, photos: photos)
                let cellW = (s.w - 2 * PhotoAlbumView.pad - CGFloat(n - 1) * PhotoAlbumView.gap) / CGFloat(n)
                XCTAssertLessThanOrEqual(cellW / 0.75, h - 2 * PhotoAlbumView.pad, "\(s.w)x\(s.h), \(photos) photos, \(n) columns: thumbnail taller than the grid")
            }
        }
    }

    func testPhoneUprightKeepsTwoColumns() {
        for photos in [1, 2, 3, 9, 40] {
            XCTAssertEqual(PhotoAlbumView.columns(width: 375, height: 667 - Self.header, photos: photos), 2)
            XCTAssertEqual(PhotoAlbumView.columns(width: 440, height: 956 - Self.header, photos: photos), 2)
        }
    }

    func testManyPhotosKeepWidthRule() {
        XCTAssertEqual(PhotoAlbumView.columns(width: 667, height: 375 - Self.header, photos: 20), 3)
        XCTAssertEqual(PhotoAlbumView.columns(width: 1376, height: 1032 - Self.header, photos: 20), PhotoAlbumView.columns(forWidth: 1376))
    }
}
