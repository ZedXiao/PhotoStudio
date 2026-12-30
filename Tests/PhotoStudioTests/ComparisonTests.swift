import XCTest
import AppKit
import PhotoStudioCore
@testable import PhotoStudio

@MainActor
final class ComparisonTests: XCTestCase {
    private func comparing(count: Int = 4) async throws -> BrowserStore {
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
        for number in 1...count { try png.write(to: folder.appendingPathComponent("\(number).png")) }
        let browser = BrowserStore(library: LibraryStore(defaults: defaults))
        browser.chooseDirectory(FolderLocation(rootID: UUID(), url: folder))
        for _ in 0..<500 where browser.photo == nil { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertEqual(browser.visible.count, count)
        _ = try XCTUnwrap(browser.photo)
        browser.toggleComparison()
        _ = try XCTUnwrap(browser.reference)
        return browser
    }

    func testPairAndQuadSyncSettingsAreIndependentAndPersist() async throws {
        let b = try await comparing()
        XCTAssertTrue(b.comparisonSyncEnabled)
        b.library.syncPairView = false
        XCTAssertFalse(b.comparisonSyncEnabled)
        b.toggleQuad()
        XCTAssertTrue(b.comparisonSyncEnabled)
        b.library.syncQuadView = false
        b.library.syncPairView = true
        XCTAssertFalse(b.comparisonSyncEnabled)
        let restored = LibraryStore(defaults: b.library.defaults)
        XCTAssertTrue(restored.syncPairView)
        XCTAssertFalse(restored.syncQuadView)
        b.toggleQuad()
        XCTAssertFalse(b.comparisonSyncEnabled)
        b.library.syncPairView = false
        b.library.syncQuadView = true
        let reversed = LibraryStore(defaults: b.library.defaults)
        XCTAssertFalse(reversed.syncPairView)
        XCTAssertTrue(reversed.syncQuadView)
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

    func testAdvanceSkipsBatchAndDoesNotDoubleSkipWhenFiltering() async throws {
        let b = try await comparing()
        b.toggleComparison()
        let ids = b.visible.map(\.id)
        b.select(ids[0])
        b.library.autoAdvance = true
        b.library.advanceTiming = .either
        b.rate(4)
        XCTAssertEqual(b.selection, ids[1])
        b.rate(0)
        XCTAssertEqual(b.selection, ids[1])
        var filter = PhotoFilter()
        filter.mark = .pending
        b.applyFilter(filter)
        b.flag(.pick)
        XCTAssertEqual(b.selection, ids[2])
        b.applyFilter(PhotoFilter())
        b.selectThumbnail(ids[1], modifiers: .command)
        b.flag(.reject)
        XCTAssertEqual(b.selection, ids[1])
        XCTAssertEqual(b.batch.ids.count, 2)
        b.select(ids.last)
        b.flag(.pick)
        XCTAssertEqual(b.selection, ids.last)
    }

    func testFourSelectedWithLocksAndCrossRowDrops() async throws {
        let b = try await comparing(count: 6)
        b.toggleComparison()
        let ids = b.visible.map(\.id)
        b.select(ids[0])
        for i in [2,4,5] { b.selectThumbnail(ids[i], modifiers: .command) }
        b.toggleQuad()
        XCTAssertTrue(b.isQuad)
        XCTAssertEqual(ComparisonSide.allCases.compactMap { b.item(on: $0)?.asset.id }, [ids[0],ids[2],ids[4],ids[5]])
        XCTAssertEqual(b.activeSide, .lowerRight)
        b.nextPane()
        XCTAssertEqual(b.activeSide, .left)
        b.activePreview?.isLocked = true
        XCTAssertFalse(b.dropComparisonPhoto(ids[0], session: b.comparisonID, on: .lowerLeft))
        XCTAssertTrue(b.dropComparisonPhoto(ids[2], session: b.comparisonID, on: .lowerLeft))
        XCTAssertEqual(b.activeSide, .lowerLeft)
        XCTAssertEqual(b.selection, ids[2])
        XCTAssertEqual(b.item(on: .right)?.asset.id, ids[4])
        b.selectThumbnail(ids[3], modifiers: .shift)
        XCTAssertEqual(b.activeSide, .lowerRight)
        b.rate(5)
        XCTAssertEqual(b.library.review(for: b.visible[3]).stars, 5)
        b.swapComparison()
        XCTAssertEqual(b.activeSide, .lowerLeft)
        XCTAssertEqual(b.item(on: .left)?.asset.id, ids[0])
        XCTAssertEqual(Set(ComparisonSide.allCases.compactMap { b.item(on: $0)?.asset.id }).count, 4)
        b.toggleQuad()
        XCTAssertNil(b.reference)
        XCTAssertEqual(b.selection, ids[3])
    }

    func testQuadPreservesPairAndSkipsAllOtherPanes() async throws {
        let b = try await comparing(count: 6)
        let first = b.item(on: .left)
        let second = b.item(on: .right)
        b.toggleQuad()
        XCTAssertTrue(b.isQuad)
        XCTAssertTrue(b.item(on: .left) === first)
        XCTAssertTrue(b.item(on: .right) === second)
        b.move(1)
        XCTAssertEqual(b.selection, b.visible[4].id)
        b.toggleComparison()
        XCTAssertNil(b.reference)
        XCTAssertFalse(b.isQuad)
    }

    func testFocusCyclesOnlyOnActiveAsset() async throws {
        let b = try await comparing()
        b.activate(.left)
        let target = FocusTarget(face: CGRect(x: 0, y: 0, width: 0.5, height: 1), landmarks: [])
        b.activePreview?.targets = [target]
        b.inspectFocus()
        for _ in 0..<100 where b.zoomRequest.command != .inspect(target.point) {
            try await Task.sleep(for: .milliseconds(5))
        }
        XCTAssertEqual(b.zoomRequest.command, .inspect(target.point))
        b.activate(.right)
        XCTAssertNil(b.focusStatus)
        b.activate(.left)
        b.activePreview?.targets = []
        b.inspectFocus()
        let center = ZoomCommand.inspect(CGPoint(x: 0.5, y: 0.5))
        for _ in 0..<100 where b.zoomRequest.command != center { try await Task.sleep(for: .milliseconds(5)) }
        XCTAssertEqual(b.zoomRequest.command, center)
        b.requestZoom(.fit)
        XCTAssertNil(b.focusStatus)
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
