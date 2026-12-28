import Foundation

/// The GitHub API is only a discovery step. The installer uses the fixed, signed
/// Sparkle feed and never consumes a download URL from this response.
public struct UpdateRelease: Decodable {
    public enum Action: Equatable { case checkFeed, current, missingFeed }
    private struct Asset: Decodable { let name: String }
    private let tag_name: String
    private let draft: Bool
    private let prerelease: Bool
    private let assets: [Asset]

    public func action(installed: String) throws -> Action {
        guard !draft, !prerelease else { throw URLError(.cannotParseResponse) }
        if assets.contains(where: { $0.name == "appcast.xml" }) { return .checkFeed }
        // Releases before 1.3.0 do not have a feed. Only claim "current" for
        // a recognized version that does not exceed the installed version.
        let published = try Self.components(tag_name)
        let local = try Self.components(installed)
        return local.lexicographicallyPrecedes(published) ? .missingFeed : .current
    }

    private static func components(_ name: String) throws -> [UInt] {
        let version = name.hasPrefix("v") ? name.dropFirst() : name[...]
        let values = version.split(separator: ".", omittingEmptySubsequences: false)
        guard values.count == 3 else { throw URLError(.cannotParseResponse) }
        return try values.map {
            guard let number = UInt($0), String(number) == $0 else { throw URLError(.cannotParseResponse) }
            return number
        }
    }
}
