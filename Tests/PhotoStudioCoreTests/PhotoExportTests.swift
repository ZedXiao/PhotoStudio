import XCTest
@testable import PhotoStudioCore

final class PhotoExportTests: XCTestCase {
    private let folder = URL(fileURLWithPath: "/album", isDirectory: true)
    private var source: ExportSource {
        let all = ["A.JPG", "A.ARW", "B.JPG", "C.JPG", "D.JPG"].enumerated().map { index, name in
            PhotoAsset(url: folder.appendingPathComponent(name), byteSize: Int64(index + 1))
        }
        return ExportSource(folder: folder, selected: [all[2], all[4]], visible: [all[0], all[2], all[4]],
                            all: all, includeRaw: false)
    }
    private func review(_ photo: PhotoAsset) -> PhotoReview {
        switch photo.name {
        case "A.JPG": PhotoReview(stars: 4, flag: .pick)
        case "A.ARW": PhotoReview(stars: 5)
        case "B.JPG": PhotoReview(stars: 2, flag: .reject)
        case "C.JPG": PhotoReview(stars: 4)
        default: PhotoReview(flag: .pick)
        }
    }

    func testSelectionAndListUseFrozenIDsWithoutAddingCompanions() throws {
        var rule = ExportRule()
        rule.includeRaw = true
        func noReview(_ asset: PhotoAsset) -> PhotoReview {
            XCTFail("An explicit selection should not depend on review data")
            return PhotoReview()
        }
        let selected = try rule.plan(from: source, review: noReview)
        XCTAssertEqual(selected.assets.map(\.name), ["B.JPG", "D.JPG"])
        XCTAssertEqual(selected.bytes, 8)
        rule.content = .visible
        let visible = try rule.plan(from: source, review: noReview)
        XCTAssertEqual(visible.assets.map(\.name), ["A.JPG", "B.JPG", "D.JPG"])
        XCTAssertEqual(visible.rawCount, 0)
    }

    func testPickedOnlyIncludesCheckmarks() throws {
        var rule = ExportRule()
        rule.content = .picked
        rule.includeRaw = true
        XCTAssertEqual(try rule.plan(from: source, review: review).assets.map(\.name), ["A.JPG", "D.JPG"])
    }

    func testExactStarsAndListScope() throws {
        var rule = ExportRule()
        rule.content = .stars
        XCTAssertEqual(try rule.plan(from: source, review: review).assets.map(\.name), ["A.JPG", "C.JPG"])
        rule.onlyVisible = true
        XCTAssertEqual(try rule.plan(from: source, review: review).assets.map(\.name), ["A.JPG"])
        rule.stars = 3
        XCTAssertTrue(try rule.plan(from: source, review: review).assets.isEmpty)
    }

    func testInclusiveThresholdsAndUnratedOptIn() throws {
        var rule = ExportRule()
        rule.content = .stars
        rule.comparison = .atLeast
        XCTAssertEqual(try rule.plan(from: source, review: review).assets.count, 2)
        rule.includeRaw = true
        let plan = try rule.plan(from: source, review: review)
        XCTAssertEqual(plan.assets.map(\.name), ["A.JPG", "A.ARW", "C.JPG"])
        XCTAssertEqual(plan.bytes, 7)
        XCTAssertEqual(plan.rawCount, 1)
        rule.comparison = .atMost
        XCTAssertEqual(try rule.plan(from: source, review: review).assets.map(\.name), ["A.JPG", "B.JPG", "C.JPG"])
        rule.includeUnrated = true
        XCTAssertEqual(try rule.plan(from: source, review: review).assets.map(\.name), ["A.JPG", "B.JPG", "C.JPG", "D.JPG"])
    }

    func testCopyReportsConflictsAndPreservesBothFiles() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let target = root.appendingPathComponent("export")
        try fm.createDirectory(at: target, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }
        for name in ["A.JPG", "B.ARW"] { try Data([1,2,3]).write(to: root.appendingPathComponent(name)) }
        try Data([8]).write(to: target.appendingPathComponent("A.JPG"))
        let assets = try FolderScanner.scan(root).assets
        var progress = [Int]()
        let result = PhotoTransfer.copy.execute(assets, to: target) { progress.append($0) }
        XCTAssertEqual(progress, [1,2])
        XCTAssertEqual(result.failures.map(\.name), ["A.JPG"])
        XCTAssertEqual(result.completed.map(\.name), ["B.ARW"])
        XCTAssertEqual(try Data(contentsOf: target.appendingPathComponent("A.JPG")), Data([8]))
        XCTAssertEqual(try Data(contentsOf: target.appendingPathComponent("B.ARW")), Data([1,2,3]))
        for asset in assets { XCTAssertEqual(try Data(contentsOf: asset.url), Data([1,2,3])) }
    }

    func testStopLeavesCompletedCopiesIntact() async throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let target = root.appendingPathComponent("export")
        try fm.createDirectory(at: target, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }
        for name in ["A.JPG", "B.JPG"] { try Data([1]).write(to: root.appendingPathComponent(name)) }
        let assets = try FolderScanner.scan(root).assets
        let result = await Task.detached {
            PhotoTransfer.copy.execute(assets, to: target) { _ in withUnsafeCurrentTask { $0?.cancel() } }
        }.value
        XCTAssertEqual(result.completed.count, 1)
        XCTAssertTrue(result.failures.isEmpty)
        XCTAssertEqual(try FolderScanner.scan(target).assets.map(\.name), ["A.JPG"])
        XCTAssertEqual(try FolderScanner.scan(root).assets.count, 2)
    }
}
