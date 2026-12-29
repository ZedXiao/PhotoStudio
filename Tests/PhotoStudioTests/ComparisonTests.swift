import XCTest
import AppKit
import PhotoStudioCore
@testable import PhotoStudio

@MainActor
final class ComparisonTests: XCTestCase {
    private func comparing() async throws -> BrowserStore {
        let key = "PhotoStudio.tests.\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: key))
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(key, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        addTeardownBlock {
            UserDefaults(suiteName: key)?.removePersistentDomain(forName: key)
            try FileManager.default.removeItem(at: folder)
        }
        let bitmap = try XCTUnwrap(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 32, pixelsHigh: 16,
            bitsPerSample: 8, samplesPerPixel: 3, hasAlpha: false, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        let png = try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
        for number in 1...4 { try png.write(to: folder.appendingPathComponent("\(number).png")) }
        let browser = BrowserStore(library: LibraryStore(defaults: defaults))
        browser.chooseDirectory(FolderLocation(rootID: UUID(), url: folder))
        for _ in 0..<500 where browser.photo == nil { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertEqual(browser.visible.count, 4)
        _ = try XCTUnwrap(browser.photo)
        browser.toggleComparison()
        _ = try XCTUnwrap(browser.reference)
        return browser
    }

    func testActivationKeepsBothImagesAndTargetsCommands() async throws {
        let b = try await comparing()
        let left = try XCTUnwrap(b.item(on: .left))
        let right = try XCTUnwrap(b.item(on: .right))
        XCTAssertEqual(b.activeSide, .right)
        b.activate(.left)
        XCTAssertTrue(b.activePreview === left)
        XCTAssertTrue(b.reference === right)
        XCTAssertEqual(b.selectedPhotos, [left.asset])
        b.rate(4)
        b.flag(.pick)
        XCTAssertEqual(b.library.review(for: left.asset), PhotoReview(stars: 4, flag: .pick))
        XCTAssertEqual(b.library.review(for: right.asset), PhotoReview())
        b.move(1)
        XCTAssertEqual(b.selection, b.visible[2].id)
        XCTAssertTrue(b.item(on: .right) === right)
        b.selectThumbnail(right.asset.id)
        XCTAssertTrue(b.activePreview === right)
        XCTAssertEqual(b.activeSide, .right)
        b.askDelete()
        XCTAssertEqual(b.deletePlan?.primary.id, right.asset.id)
    }

    func testDirectedReplacementAndSwap() async throws {
        let b = try await comparing()
        let ids = b.visible.map(\.id)
        XCTAssertTrue(b.chooseComparisonPhoto(ids[2], on: .left))
        XCTAssertEqual(b.item(on: .right)?.asset.id, ids[1])
        XCTAssertEqual(b.activeSide, .left)
        XCTAssertTrue(b.chooseComparisonPhoto(ids[3], on: .right))
        XCTAssertEqual(b.item(on: .left)?.asset.id, ids[2])
        b.swapComparison()
        XCTAssertEqual(b.item(on: .left)?.asset.id, ids[3])
        XCTAssertEqual(b.selection, ids[3])
        XCTAssertTrue(b.chooseComparisonPhoto(ids[3], on: .right))
        XCTAssertEqual(b.activeSide, .right)
        XCTAssertEqual(b.item(on: .left)?.asset.id, ids[2])
        XCTAssertEqual(b.item(on: .right)?.asset.id, ids[3])
        XCTAssertFalse(b.chooseComparisonPhoto(URL(fileURLWithPath: "/unknown"), on: .left))
    }

    func testFilteringOutReferenceKeepsActiveFileInSingleView() async throws {
        let b = try await comparing()
        b.activate(.left)
        let selected = b.selection
        b.rate(5)
        var filter = PhotoFilter()
        filter.rating = .five
        b.applyFilter(filter)
        XCTAssertNil(b.reference)
        XCTAssertEqual(b.activeSide, .right)
        XCTAssertEqual(b.selection, selected)
        XCTAssertEqual(b.item(on: .right)?.asset.id, selected)
        XCTAssertNil(b.item(on: .left))
        b.rate(0)
        XCTAssertNil(b.activePreview)
        XCTAssertFalse(b.canReview)
    }

    func testLockAndExit() async throws {
        let b = try await comparing()
        b.activate(.left)
        b.activePreview?.isLocked = true
        let first = b.selection
        b.move(1)
        b.swapComparison()
        XCTAssertFalse(b.canNext)
        XCTAssertFalse(b.chooseComparisonPhoto(b.visible[3].id, on: .left))
        XCTAssertTrue(b.chooseComparisonPhoto(b.visible[2].id, on: .right))
        XCTAssertEqual(b.item(on: .left)?.asset.id, first)
        b.activate(.left)
        b.toggleComparison()
        XCTAssertNil(b.reference)
        XCTAssertEqual(b.selection, first)
        XCTAssertTrue(b.canNext)
        XCTAssertEqual(b.activeSide, .right)
    }

    func testModifiersAndDropSession() async throws {
        let b = try await comparing()
        let ids = b.visible.map(\.id)
        let session = b.comparisonID
        b.selectThumbnail(ids[2], modifiers: .option)
        XCTAssertEqual(b.item(on: .left)?.asset.id, ids[2])
        b.selectThumbnail(ids[3], modifiers: .shift)
        XCTAssertEqual(b.item(on: .right)?.asset.id, ids[3])
        XCTAssertEqual(b.batch.ids, [ids[3]])
        XCTAssertFalse(b.dropComparisonPhoto(ids[1], session: UUID(), on: .right))
        XCTAssertTrue(b.dropComparisonPhoto(ids[0], session: session, on: .left))
        XCTAssertEqual(b.item(on: .left)?.asset.id, ids[0])
        XCTAssertEqual(b.item(on: .right)?.asset.id, ids[3])
        b.toggleComparison()
        XCTAssertFalse(b.dropComparisonPhoto(ids[1], session: session, on: .left))
        b.selectThumbnail(ids[2], modifiers: .shift)
        XCTAssertEqual(b.batch.ids, Set(ids[0...2]))
    }

    func testBothDecodesFinishAfterRapidFocusChanges() async throws {
        let b = try await comparing()
        let ids = b.visible.map(\.id)
        b.chooseComparisonPhoto(ids[2], on: .left)
        b.chooseComparisonPhoto(ids[3], on: .right)
        b.activate(.left)
        for _ in 0..<500 where b.photo == nil || b.reference?.photo == nil {
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTAssertNotNil(b.photo)
        XCTAssertNotNil(b.reference?.photo)
        XCTAssertEqual(b.selection, ids[2])
        XCTAssertEqual(b.reference?.asset.id, ids[3])
    }
}
