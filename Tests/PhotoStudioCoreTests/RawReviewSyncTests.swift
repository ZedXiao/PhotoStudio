import XCTest
@testable import PhotoStudioCore

final class RawReviewSyncTests: XCTestCase {
    private func asset(_ path: String) -> PhotoAsset {
        PhotoAsset(url: URL(fileURLWithPath: "/album/" + path))
    }

    func testSyncDefaultsOnAndPersistsIndependentlyOfDeletion() throws {
        let suite = "PhotoStudio.sync.\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let preferences = BrowsingPreferences(defaults: defaults)
        XCTAssertTrue(preferences.syncReviewsToRaw)
        XCTAssertTrue(preferences.syncReviewsFromRaw)
        XCTAssertFalse(preferences.deleteCompanionRaw)
        preferences.syncReviewsToRaw = false
        let restored = BrowsingPreferences(defaults: try XCTUnwrap(UserDefaults(suiteName: suite)))
        XCTAssertFalse(restored.syncReviewsToRaw)
        XCTAssertTrue(restored.syncReviewsFromRaw)
        restored.syncReviewsFromRaw = false
        restored.syncReviewsToRaw = true
        XCTAssertFalse(BrowsingPreferences(defaults: defaults).syncReviewsFromRaw)
        XCTAssertTrue(preferences.syncReviewsToRaw)
        XCTAssertFalse(preferences.deleteCompanionRaw)
    }

    func testHiddenRawUsesExactStemAndDirectory() {
        let jpg = asset("trip/IMG.01.JPG")
        let raw = asset("trip/IMG.01.arw")
        let other = asset("trip/IMG.01.NEF")
        let snapshot = FolderSnapshot(assets: [jpg, raw, other, asset("trip/IMG.010.ARW"),
                                               asset("other/IMG.01.ARW"), asset("trip/IMG.01.heic")])
        XCTAssertFalse(snapshot.visible(includeRaw: false).contains(raw))
        XCTAssertEqual(snapshot.reviewTargets(for: [jpg], syncToRaw: true, syncFromRaw: false), [jpg, raw, other])
        XCTAssertEqual(snapshot.reviewTargets(for: [jpg], syncToRaw: false, syncFromRaw: false), [jpg])
        XCTAssertEqual(snapshot.reviewTargets(for: [raw], syncToRaw: true, syncFromRaw: false), [raw])
    }

    func testFromRawFindsAllOrdinaryCompanionsWithoutCascading() {
        let raw = asset("trip/IMG.01.ARW")
        let ordinary = ["trip/IMG.01.JPG", "trip/IMG.01.jpeg", "trip/IMG.01.heic", "trip/IMG.01.tif"].map(asset)
        let others = ["trip/IMG.01.nef", "trip/IMG.010.JPG", "other/IMG.01.jpeg"].map(asset)
        let snapshot = FolderSnapshot(assets: [raw] + ordinary + others)
        XCTAssertEqual(snapshot.reviewTargets(for: [raw], syncToRaw: false, syncFromRaw: true), [raw] + ordinary)
        XCTAssertEqual(snapshot.reviewTargets(for: [raw], syncToRaw: true, syncFromRaw: true), [raw] + ordinary)
        XCTAssertEqual(snapshot.reviewTargets(for: [ordinary[0]], syncToRaw: false, syncFromRaw: true), [ordinary[0]])
        XCTAssertEqual(snapshot.reviewTargets(for: [ordinary[0]], syncToRaw: true, syncFromRaw: true),
                       [ordinary[0], raw, others[0]])
    }

    func testMixedBatchSyncsOnlyEnabledDirectionsAndDeduplicates() {
        let selected = ["1.jpeg", "2.RAF", "3.jpg", "3.nef"].map(asset)
        let raw = asset("1.arw"), jpeg = asset("2.JPG")
        let snapshot = FolderSnapshot(assets: selected + [raw, jpeg])
        XCTAssertEqual(snapshot.reviewTargets(for: selected, syncToRaw: false, syncFromRaw: true), selected + [jpeg])
        XCTAssertEqual(snapshot.reviewTargets(for: selected, syncToRaw: true, syncFromRaw: false), selected + [raw])
        XCTAssertEqual(snapshot.reviewTargets(for: selected, syncToRaw: true, syncFromRaw: true), selected + [raw, jpeg])
        XCTAssertEqual(snapshot.reviewTargets(for: selected, syncToRaw: false, syncFromRaw: false), selected)
    }

    func testBatchDeduplicatesExplicitAndSharedCompanions() {
        let selected = ["1.jpeg", "1.heic", "1.RAF", "2.png", "3.tif"].map(asset)
        let extra = ["1.dng", "2.cr3"].map(asset)
        let snapshot = FolderSnapshot(assets: selected + extra + [asset("4.nef")])
        XCTAssertEqual(snapshot.reviewTargets(for: selected, syncToRaw: true, syncFromRaw: false), selected + extra)
        XCTAssertEqual(snapshot.reviewTargets(for: selected, syncToRaw: false, syncFromRaw: false), selected)
    }

    func testSyncedMarksAreAvailableToExportWithoutChangingExplicitSelection() throws {
        let suite = "PhotoStudio.sync.\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let jpg = asset("photo.jpg"), raw = asset("photo.ARW")
        let snapshot = FolderSnapshot(assets: [jpg, raw])
        let source = ExportSource(folder: jpg.url.deletingLastPathComponent(), selected: [jpg], visible: [jpg],
                                  all: snapshot.assets, includeRaw: false)
        let read = { PhotoReview.read($0, from: defaults) }
        PhotoReview(stars: 5).save(raw, to: defaults)
        for asset in snapshot.reviewTargets(for: source.selected, syncToRaw: true, syncFromRaw: false) {
            var review = read(asset)
            review.flag = .pick
            review.save(asset, to: defaults)
        }
        XCTAssertEqual(read(raw), PhotoReview(stars: 5, flag: .pick))
        var rule = ExportRule()
        rule.includeRaw = true
        XCTAssertEqual(try rule.plan(from: source, review: read).assets, [jpg])
        rule.content = .picked
        XCTAssertEqual(try rule.plan(from: source, review: read).assets, [jpg, raw])
        rule.includeRaw = false
        XCTAssertEqual(try rule.plan(from: source, review: read).assets, [jpg])
    }
}
