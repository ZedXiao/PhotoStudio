import Foundation

public struct PhotoReview: Codable, Equatable, Sendable {
    public enum Flag: String, Codable, Sendable { case none, pick, reject }
    public var stars: Int
    public var flag: Flag
    public init(stars: Int = 0, flag: Flag = .none) {
        self.stars = stars
        self.flag = flag
    }

    public static func read(_ asset: PhotoAsset, from defaults: UserDefaults) -> Self {
        guard let data = defaults.data(forKey: "review.v1." + asset.cacheKey),
              let mark = try? JSONDecoder().decode(Self.self, from: data) else { return Self() }
        return mark
    }

    public func save(_ asset: PhotoAsset, to defaults: UserDefaults) {
        let key = "review.v1." + asset.cacheKey
        if self == Self() { defaults.removeObject(forKey: key) }
        else { defaults.set(try? JSONEncoder().encode(self), forKey: key) }
    }
}
