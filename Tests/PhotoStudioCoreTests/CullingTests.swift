import XCTest
import CoreGraphics
@testable import PhotoStudioCore

final class CullingTests: XCTestCase {
    let assets = ["1.jpg", "2.jpg", "2.NEF", "3.heic", "4.jpg"].map { PhotoAsset(url: URL(fileURLWithPath: "/album/" + $0)) }

    func testIntersectFilters() {
        var filter = PhotoFilter()
        filter.format = .jpeg
        filter.rating = .three
        filter.mark = .pick
        let review = PhotoReview(stars: 4, flag: .pick)
        XCTAssertTrue(filter.matches(assets[0], review: review, advice: nil))
        XCTAssertFalse(filter.matches(assets[2], review: review, advice: nil))
        XCTAssertFalse(filter.matches(assets[3], review: review, advice: nil))
        XCTAssertFalse(filter.matches(assets[1], review: PhotoReview(stars: 5), advice: nil))
        XCTAssertFalse(filter.matches(assets[1], review: PhotoReview(stars: 2, flag: .pick), advice: nil))
        filter.rating = .unrated
        filter.mark = .unmarked
        XCTAssertTrue(filter.matches(assets[0], review: PhotoReview(), advice: nil))
        filter.suggestion = .soft
        filter.group = 2
        let soft = PhotoAdvice(sharpness: 2, aesthetic: nil, group: 2, recommended: false)
        XCTAssertTrue(filter.matches(assets[0], review: PhotoReview(), advice: soft))
        filter.group = 1
        XCTAssertFalse(filter.matches(assets[0], review: PhotoReview(), advice: soft))
    }

    func testLargeFormatFilterSkipsReviewReadsAndLimitsBatchScope() {
        let files = (0..<10_000).map { index in
            PhotoAsset(url: URL(fileURLWithPath: "/album/\(index)." + (index.isMultiple(of: 2) ? "jpg" : "NEF")))
        }
        var filter = PhotoFilter()
        filter.format = .raw
        var reads = 0
        func read() -> PhotoReview { reads += 1; return PhotoReview() }
        let visible = files.filter { filter.matches($0, review: read(), advice: nil) }
        var selection = BatchSelection()
        selection.selectAll(visible)
        XCTAssertEqual(selection.ids.count, 5000)
        XCTAssertEqual(reads, 0)
        XCTAssertFalse(selection.ids.contains(files[0].id))
    }

    func testMultiSelectionPreservesAnchorAndFocus() {
        var batch = BatchSelection()
        var focus = assets[1].id
        batch.reset(focus)
        func click(_ index: Int, shift: Bool = false, command: Bool = false) {
            focus = batch.click(index, in: assets, focus: focus, extend: shift, toggle: command)
        }
        click(4, shift: true)
        XCTAssertEqual(batch.ids, Set(assets[1...].map(\.id)))
        click(2, shift: true)
        XCTAssertEqual(batch.ids, [assets[1].id,assets[2].id])
        click(4, command: true)
        XCTAssertEqual(batch.ids.count, 3)
        click(4, command: true)
        XCTAssertTrue(batch.ids.contains(focus))
        XCTAssertFalse(batch.ids.contains(assets[4].id))
        click(3)
        XCTAssertEqual(batch.ids, [assets[3].id])
        batch.selectAll(assets.filter { !$0.isRaw })
        XCTAssertFalse(batch.ids.contains(assets[2].id))
    }

    func testBatchTrashNeverAddsHiddenRawAndContinuesOnFailure() {
        let plan = DeletePlan(primary: assets[1], additional: [assets[3], assets[4]])
        XCTAssertTrue(plan.companions.isEmpty)
        let result = TrashService.execute(plan, includeRaw: true) { url in
            if url == self.assets[1].id { throw CocoaError(.fileWriteNoPermission) }
        }
        XCTAssertEqual(result.trashed, [assets[3].id, assets[4].id])
        XCTAssertEqual(result.failures.count, 1)
    }

    func testTransferChecksSourceAndPreservesConflicts() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let out = root.appendingPathComponent("out")
        try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let source = root.appendingPathComponent("A.jpg")
        let dest = out.appendingPathComponent("A.jpg")
        try Data([1,2,3]).write(to: source)
        let files = try FolderScanner.scan(root).assets
        XCTAssertEqual(PhotoTransfer.copy.execute(files, to: out).completed.count, 1)
        try Data([4]).write(to: dest)
        XCTAssertEqual(PhotoTransfer.move.execute(files, to: out).failures.count, 1)
        XCTAssertEqual(try Data(contentsOf: dest), Data([4]))
        try Data([5]).write(to: source)
        XCTAssertThrowsError(try files.first?.validateSource())
        let plan = DeletePlan(primary: try XCTUnwrap(files.first), allAssets: files)
        let result = TrashService.move(plan, includeRaw: true, validate: true) { _ in
            XCTFail("A replaced file must not reach trash")
            return nil
        }
        XCTAssertEqual(result.failures.count, 1)
        try FileManager.default.removeItem(at: dest)
        XCTAssertTrue(PhotoTransfer.move.execute(files, to: out).completed.isEmpty)
        let fresh = try FolderScanner.scan(root).assets
        XCTAssertEqual(PhotoTransfer.move.execute(fresh, to: out).completed.count, 1)
        XCTAssertFalse(FileManager.default.fileExists(atPath: source.path))
        XCTAssertEqual(try Data(contentsOf: dest), Data([5]))
    }

    func testOnlySharpWinnerPerGroupAndNoForcedPick() {
        let values = assets.enumerated().map { i, file in
            PhotoMeasurement(id: file.id, cluster: [0,0,0,3,3][i], sharpness: [20, 1, 12, 1, 2][i],
                             aesthetic: [0.1, 0.9, 0.0, 0.8, 0.5][i], hasFeature: true)
        }
        let report = AnalysisReport(values, skipped: 1)
        XCTAssertEqual(report.groups, [1:3,2:2])
        XCTAssertEqual(report.recommended, 1)
        XCTAssertEqual(report.soft, 3)
        XCTAssertEqual(report.photos[assets[0].id]?.recommended, true)
        XCTAssertEqual(report.skipped, 1)
        let remaining = report.removing([assets[0].id])
        XCTAssertEqual(remaining.photos[assets[2].id]?.recommended, true)
        XCTAssertNil(remaining.photos[assets[0].id])
        let lastGroup = remaining.removing([assets[2].id])
        XCTAssertEqual(lastGroup.groups, [2:2])
        XCTAssertNil(lastGroup.photos[assets[1].id]?.group)
    }

    func testSharpnessDistinguishesEdgesFromSmoothAndBlankImages() throws {
        func detail(_ pixel: (Int) -> UInt8) throws -> Double? {
            let pixels = (0..<256*256).map { pixel($0 % 256) }
            let data = try XCTUnwrap(CGDataProvider(data: Data(pixels) as CFData))
            let image = try XCTUnwrap(CGImage(width: 256, height: 256, bitsPerComponent: 8, bitsPerPixel: 8,
                                              bytesPerRow: 256, space: CGColorSpaceCreateDeviceGray(),
                                              bitmapInfo: [], provider: data, decode: nil, shouldInterpolate: false,
                                              intent: .defaultIntent))
            return PhotoAnalysis.sharpness(image)
        }
        XCTAssertNil(try detail { _ in 90 })
        XCTAssertLessThan(try XCTUnwrap(detail { UInt8(120 + 65 * sin(Double($0) / 7)) }), 4)
        XCTAssertGreaterThan(try XCTUnwrap(detail { $0 % 12 < 6 ? 20 : 230 }), 4)
    }

    func testAnalysisSkipsUnreadablePhotosAndHonorsCancellation() async throws {
        let report = try await PhotoAnalysis.analyze(assets, thumbnail: { _ in nil }, progress: { _ in })
        XCTAssertEqual(report.skipped, assets.count)
        do {
            _ = try await PhotoAnalysis.analyze(assets, thumbnail: { _ in nil }, progress: { _ in
                withUnsafeCurrentTask { $0?.cancel() }
            })
            XCTFail("Expected cancellation")
        } catch is CancellationError {}
    }
}
