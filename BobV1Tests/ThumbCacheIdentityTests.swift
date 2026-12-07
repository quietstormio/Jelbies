//
//  ThumbCacheIdentityTests.swift
//  The saved picture is looked up before the model is built (StoreThumb): a second call gives the very same UIImage, and the shortcut can never answer
//  where the old code would have answered differently.
//

import XCTest
import CryptoKit
@testable import BobV1

@MainActor
final class ThumbCacheIdentityTests: XCTestCase {
    func testASecondCallReturnsTheSamePictureForEveryCatalogueItemConsumableAndSoap() {
        for it in StoreCatalog.items {
            let a = StoreThumb.image(for: it), b = StoreThumb.image(for: it)
            XCTAssertEqual(a == nil, b == nil, it.id)
            if let a, let b { XCTAssertTrue(a === b, "\(it.id): same UIImage on the second call") }
        }
        for c in Consumables.all {
            let a = StoreThumb.image(for: c), b = StoreThumb.image(for: c)
            XCTAssertEqual(a == nil, b == nil, c.id)
            if let a, let b { XCTAssertTrue(a === b, "\(c.id)") }
        }
        for s in Soap.allCases {
            let a = StoreThumb.soapImage(s), b = StoreThumb.soapImage(s)
            XCTAssertEqual(a == nil, b == nil, "soap \(s)")
            if let a, let b { XCTAssertTrue(a === b, "soap \(s)") }
        }
        for t in CafeTreatID.allCases {
            let key = "cafe-\(t.rawValue)"
            let m = DiningModels.heldPiece(Consumables.cafeFood(t), index: 0, scale: 1.25)
            let a = StoreThumb.image(key, mesh: m), b = StoreThumb.cachedImage(key)
            XCTAssertEqual(a == nil, b == nil, key)
            if let a, let b { XCTAssertTrue(a === b, key) }
        }
    }

    func testCatalogueIdsAreUnique() {
        let ids = StoreCatalog.items.map(\.id)
        XCTAssertEqual(ids.count, Set(ids).count, "the per-id memo needs one id = one item")
    }

    func testNoConsumableIdEqualsTheIdOfAStoreItemWithoutAMesh() {
        let ids = Set(Consumables.all.map(\.id))
        for it in StoreCatalog.items where it.room == nil && it.wallFrame == nil && StoreThumb.mesh(for: it) == nil {
            XCTAssertFalse(ids.contains(it.id), "\(it.id): a consumable picture would answer where an icon card is shown")
        }
    }

    func testNoPrefixedKeyCanEqualAStoreItemId() {
        let ids = Set(StoreCatalog.items.map(\.id)).union(Consumables.all.map(\.id))
        for k in ids { XCTAssertFalse(k.hasPrefix("soap-") || k.hasPrefix("cafe-") || k.hasPrefix("wallframe-") || k.hasPrefix("trophy-") || k.hasPrefix("pack-"), k) }
    }

    /// Capture aid (before / after proof): the SHA-256 of the PNG of every picture, one line each, written to THUMB_DUMP when set. Run in a fresh process on each side.
    func testDumpEveryPictureHash() throws {
        let env = ProcessInfo.processInfo.environment
        guard let path = env["THUMB_DUMP"] ?? env["TEST_RUNNER_THUMB_DUMP"], !path.isEmpty else { throw XCTSkip("capture runs only") }
        func h(_ img: UIImage?) -> String { img?.pngData().map { SHA256.hash(data: $0).map { String(format: "%02x", $0) }.joined() } ?? "NONE" }
        var out = ""
        for it in StoreCatalog.items { out += "item \(it.id) \(h(StoreThumb.image(for: it)))\n" }
        for c in Consumables.all { out += "consumable \(c.id) \(h(StoreThumb.image(for: c)))\n" }
        for s in Soap.allCases { out += "soap \(s) \(h(StoreThumb.soapImage(s)))\n" }
        for t in CafeTreatID.allCases {
            let key = "cafe-\(t.rawValue)"
            out += "cafe \(t) \(h(StoreThumb.cachedImage(key) ?? StoreThumb.image(key, mesh: DiningModels.heldPiece(Consumables.cafeFood(t), index: 0, scale: 1.25))))\n"
        }
        try out.write(toFile: path, atomically: true, encoding: .utf8)
    }
}
