import XCTest
@testable import PhotoStudioCore

final class UpdateReleaseTests: XCTestCase {
    private func check(_ tag: String, asset: String = "old.zip", prerelease: Bool = false) throws -> UpdateRelease.Action {
        let data = try JSONSerialization.data(withJSONObject: [
            "tag_name": tag, "draft": false, "prerelease": prerelease,
            "assets": [["name": asset, "browser_download_url": "https://example.invalid/untrusted"]]
        ])
        return try JSONDecoder().decode(UpdateRelease.self, from: data).action(installed: "1.3.0")
    }

    func testOldReleaseWithoutAppcastIsNotAnError() throws {
        XCTAssertEqual(try check("v1.2.7"), .current)
        XCTAssertEqual(try check("1.3.0"), .current)
    }

    func testNewReleaseWithoutExactFeedDoesNotInstall() throws {
        XCTAssertEqual(try check("v1.10.0", asset: "appcast.xml.zip"), .missingFeed)
    }

    func testFeedAllowsSparkleToCompareBuildsEvenForSameVersion() throws {
        XCTAssertEqual(try check("v1.3.0", asset: "appcast.xml"), .checkFeed)
    }

    func testMalformedAndPrereleaseAreNotCurrent() {
        XCTAssertThrowsError(try check("v1.3.1", asset: "appcast.xml", prerelease: true))
        XCTAssertThrowsError(try check("not-a-release"))
    }
}
