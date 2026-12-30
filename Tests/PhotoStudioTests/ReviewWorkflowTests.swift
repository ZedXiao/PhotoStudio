import AppKit
import XCTest
import PhotoStudioCore
@testable import PhotoStudio

@MainActor
final class ReviewWorkflowTests: XCTestCase {
    private func library() throws -> LibraryStore {
        let key = "PhotoStudio.review.\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: key))
        addTeardownBlock { UserDefaults(suiteName: key)?.removePersistentDomain(forName: key) }
        return LibraryStore(defaults: defaults)
    }

    private func reviewBrowser() async throws -> BrowserStore {
        let library = try library()
        library.autoAdvance = true
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        addTeardownBlock { try FileManager.default.removeItem(at: folder) }
        let names = ["1.jpg", "1.arw", "1.nef", "2.jpg", "2.arw", "3.jpg"]
        // These tests use the scanner and review metadata, without waiting for image decoding.
        for name in names { try Data().write(to: folder.appendingPathComponent(name)) }
        library.setIncludeRaw(true, for: folder)
        let browser = BrowserStore(library: library)
        browser.chooseDirectory(FolderLocation(rootID: UUID(), url: folder))
        for _ in 0..<500 where browser.isScanning { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertEqual(browser.visible.map(\.name), names)
        return browser
    }

    func testBothOrdersAndSeparateSynchronizedFiles() async throws {
        let b = try await reviewBrowser()
        let files = b.visible
        b.rate(4)
        b.rate(5)
        XCTAssertEqual(b.selectedAsset, files[0])
        b.flag(.pick)
        XCTAssertEqual(b.selectedAsset, files[3])
        for file in files.prefix(3) {
            XCTAssertEqual(b.library.review(for: file), PhotoReview(stars: 5, flag: .pick))
        }
        b.flag(.reject)
        XCTAssertEqual(b.selectedAsset, files[3])
        b.rate(2)
        XCTAssertEqual(b.selectedAsset, files[5])
        XCTAssertEqual(b.library.review(for: files[4]), PhotoReview(stars: 2, flag: .reject))
        b.move(-1)
        XCTAssertEqual(b.selectedAsset, files[4])
        b.rate(3)
        XCTAssertEqual(b.selectedAsset, files[4])
        b.flag(.none)
        XCTAssertEqual(b.selectedAsset, files[4])
        b.flag(.pick)
        XCTAssertEqual(b.selectedAsset, files[5])
    }

    func testSingleActionRespectsSyncDirectionAndLastPair() async throws {
        let b = try await reviewBrowser()
        let files = b.visible
        b.library.advanceTiming = .either
        b.rate(4)
        XCTAssertEqual(b.selectedAsset, files[3])
        b.library.syncReviewsToRaw = false
        b.flag(.pick)
        XCTAssertEqual(b.selectedAsset, files[4])
        XCTAssertEqual(b.review, PhotoReview())
        b.library.syncReviewsToRaw = true
        b.select(files[3].id)
        b.rate(4)
        XCTAssertEqual(b.selectedAsset, files[5])
        var filter = PhotoFilter()
        filter.rating = .four
        b.applyFilter(filter)
        b.select(files[3].id)
        b.flag(.reject)
        XCTAssertEqual(b.selectedAsset, files[3])
        b.move(1)
        XCTAssertEqual(b.selectedAsset, files[4])
    }

    func testRatingOnlyAdvancesOnRatingEvenUnderPendingFilter() async throws {
        let b = try await reviewBrowser()
        let files = b.visible
        b.library.advanceTiming = .rating
        b.showProgress(.pending)
        b.flag(.pick)
        b.flag(.reject)
        XCTAssertEqual(b.selectedAsset, files[0])
        b.rate(4)
        XCTAssertEqual(b.selectedAsset, files[3])
        XCTAssertEqual(b.library.review(for: files[1]), PhotoReview(stars: 4, flag: .reject))
        b.rate(5)
        XCTAssertEqual(b.selectedAsset, files[5])
    }

    func testFlagOnlyAdvancesOnPickOrRejectAndSkipsSyncedRaw() async throws {
        let b = try await reviewBrowser()
        let files = b.visible
        b.library.advanceTiming = .flag
        b.rate(2)
        b.rate(5)
        XCTAssertEqual(b.selectedAsset, files[0])
        b.flag(.pick)
        XCTAssertEqual(b.selectedAsset, files[3])
        XCTAssertEqual(b.library.review(for: files[2]), PhotoReview(stars: 5, flag: .pick))
        b.flag(.reject)
        XCTAssertEqual(b.selectedAsset, files[5])
        b.select(files[0].id)
        b.flag(.pick)
        b.flag(.none)
        XCTAssertEqual(b.selectedAsset, files[0])
    }

    func testTimingUsesEditedFieldWithExistingReviews() async throws {
        let b = try await reviewBrowser()
        let files = b.visible
        b.library.autoAdvance = false
        b.rate(3)
        b.flag(.pick)
        b.library.autoAdvance = true
        b.library.advanceTiming = .rating
        b.flag(.reject)
        b.rate(3)
        b.rate(0)
        XCTAssertEqual(b.selectedAsset, files[0])
        b.rate(1)
        XCTAssertEqual(b.selectedAsset, files[3])
        b.library.advanceTiming = .flag
        b.showProgress(.pending)
        b.rate(4)
        XCTAssertEqual(b.selectedAsset, files[3])
        b.flag(.pick)
        XCTAssertEqual(b.selectedAsset, files[5])
    }

    func testExpandedStackAndPreexistingRating() async throws {
        let b = try await reviewBrowser()
        let files = b.visible
        b.library.groupRaw = true
        b.refreshGrouping()
        b.toggleStack(files[0])
        b.rate(4)
        b.move(1)
        XCTAssertEqual(b.selectedAsset, files[1])
        b.move(-1)
        b.flag(.pick)
        XCTAssertEqual(b.selectedAsset, files[3])
        b.activePreview?.isLocked = true
        b.flag(.reject)
        b.rate(1)
        XCTAssertEqual(b.selectedAsset, files[3])
    }

    func testPendingFilterWaitsForBothAndReleasesOnManualNavigation() async throws {
        let b = try await reviewBrowser()
        let files = b.visible
        b.showProgress(.pending)
        b.flag(.pick)
        XCTAssertEqual(b.selectedAsset, files[0])
        XCTAssertEqual(b.visible, [files[0]] + files.suffix(3))
        b.flag(.none)
        XCTAssertEqual(b.visible, files)
        b.rate(3)
        XCTAssertEqual(b.selectedAsset, files[0])
        b.flag(.reject)
        XCTAssertEqual(b.selectedAsset, files[3])
        b.rate(5)
        XCTAssertEqual(b.selectedAsset, files[3])
        b.move(1)
        XCTAssertEqual(b.selectedAsset, files[5])
        XCTAssertEqual(b.visible, [files[5]])
        b.flag(.pick)
        XCTAssertEqual(b.selectedAsset, files[5])
        b.rate(4)
        XCTAssertTrue(b.visible.isEmpty)
        XCTAssertNil(b.selection)
    }

    func testCountsAreExclusiveAndTrackEdits() async throws {
        let library = try library()
        let browser = BrowserStore(library: library)
        let assets = (0..<5).map { PhotoAsset(url: URL(fileURLWithPath: "/tmp/test\($0).png")) }
        browser.progress.rebuild(assets, library: library)
        library.setReview(PhotoReview(stars: 4, flag: .pick), for: assets[0])
        library.setReview(PhotoReview(stars: 1, flag: .reject), for: assets[1])
        library.setReview(PhotoReview(stars: 5), for: assets[2])
        for _ in 0..<100 where browser.progress.counts == nil { try await Task.sleep(for: .milliseconds(5)) }
        let counts = try XCTUnwrap(browser.progress.counts)
        XCTAssertEqual([counts.picked, counts.rejected, counts.ratedOnly, counts.pending], [1,1,1,2])
        library.setReview(PhotoReview(), for: assets[1])
        XCTAssertEqual(browser.progress.counts?.pending, 3)
        var filter = PhotoFilter()
        filter.mark = .pending
        XCTAssertFalse(filter.matches(assets[2], review: library.review(for: assets[2]), advice: nil))
        XCTAssertTrue(filter.matches(assets[1], review: library.review(for: assets[1]), advice: nil))
    }

    func testRawStacksPreserveOrphansAndFolderBoundaries() throws {
        let files = ["a/b.1.ARW","a/b.1.jpg","a/b.1.heic","b/b.1.NEF","a/solo.dng","a/c.jpg"]
            .map { PhotoAsset(url: URL(fileURLWithPath: "/tmp/" + $0)) }
        let snapshot = FolderSnapshot(assets: files)
        XCTAssertEqual(snapshot.grouped(expanded: []), [files[1]] + files.suffix(3))
        XCTAssertEqual(snapshot.stack(for: files[1]).count, 3)
        XCTAssertEqual(snapshot.grouped(expanded: [files[1].basePath]), files)
        XCTAssertEqual(snapshot.visible(includeRaw: false).count, 3)
    }

    func testCustomKeysPersistAndRejectConflicts() throws {
        let defaults = try library().defaults
        let keys = ShortcutStore(defaults: defaults)
        XCTAssertFalse(keys.assign(keys[.pick], to: .reject))
        XCTAssertFalse(keys.assign(KeyBinding("q", .command), to: .compare))
        XCTAssertTrue(keys.assign(KeyBinding("b", .shift), to: .pick))
        XCTAssertEqual(ShortcutStore(defaults: defaults)[.pick].title, "⇧B")
        keys.reset()
        XCTAssertEqual(ShortcutStore(defaults: defaults)[.pick].title, "P")
    }

    func testPreferencesAndOverview() throws {
        let library = try library()
        XCTAssertFalse(library.autoAdvance)
        XCTAssertEqual(library.advanceTiming, .both)
        library.advanceTiming = .either
        XCTAssertFalse(library.groupRaw)
        library.autoAdvance = true
        library.groupRaw = true
        let next = LibraryStore(defaults: library.defaults)
        XCTAssertTrue(next.autoAdvance && next.groupRaw)
        XCTAssertEqual(next.advanceTiming, .either)
    }

    func testLegacyTimingAndSavedChoices() throws {
        let defaults = try library().defaults
        defaults.set(true, forKey: "requireBothReviews")
        XCTAssertEqual(LibraryStore(defaults: defaults).advanceTiming, .both)
        defaults.set(false, forKey: "requireBothReviews")
        let migrated = LibraryStore(defaults: defaults)
        XCTAssertEqual(migrated.advanceTiming, .either)
        for choice in ReviewAdvanceTiming.allCases {
            migrated.advanceTiming = choice
            XCTAssertEqual(LibraryStore(defaults: defaults).advanceTiming, choice)
        }
    }
}
