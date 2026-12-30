import Foundation

public struct PhotoFilter: Equatable, Sendable {
    public enum Rating: Int, CaseIterable, Sendable {
        case all = -1, unrated, one, two, three, four, five
        public var title: String {
            switch self {
            case .all: "全部星级"
            case .unrated: "未评星"
            case .five: "5 星"
            default: "\(rawValue) 星及以上"
            }
        }
    }
    public enum Mark: String, CaseIterable, Sendable {
        case all = "全部标记", pick = "保留", reject = "淘汰", unmarked = "未标记", pending = "未处理", ratedOnly = "仅评星"
    }
    public enum Format: String, CaseIterable, Sendable {
        case all = "全部格式", raw = "RAW", jpeg = "JPEG", standard = "非 RAW"
    }
    public enum Suggestion: String, CaseIterable, Sendable {
        case all = "全部照片", recommended = "智能推荐", similar = "相似照片", soft = "疑似模糊"
    }
    public var rating = Rating.all
    public var mark = Mark.all
    public var format = Format.all
    public var suggestion = Suggestion.all
    public var group: Int?
    public init() {}
    public var usesReviews: Bool { rating != .all || mark != .all }
    public var summary: String {
        [rating == .all ? nil : rating.title, mark == .all ? nil : mark.rawValue,
         format == .all ? nil : format.rawValue, suggestion == .all ? nil : suggestion.rawValue,
         group.map { "相似组 \($0)" }].compactMap { $0 }.joined(separator: " · ")
    }
    public func matches(_ asset: PhotoAsset, review: @autoclosure () -> PhotoReview, advice: PhotoAdvice?) -> Bool {
        switch format {
        case .raw: guard asset.isRaw else { return false }
        case .standard: guard !asset.isRaw else { return false }
        case .jpeg: guard ["JPG","JPEG","JPE"].contains(asset.format) else { return false }
        case .all: break
        }
        if let group, advice?.group != group { return false }
        switch suggestion {
        case .recommended: guard advice?.recommended == true else { return false }
        case .similar: guard advice?.group != nil else { return false }
        case .soft: guard advice?.soft == true else { return false }
        case .all: break
        }
        guard usesReviews else { return true }
        let value = review()
        if rating == .unrated && value.stars != 0 || value.stars < rating.rawValue { return false }
        switch mark {
        case .all: return true
        case .pick: return value.flag == .pick
        case .reject: return value.flag == .reject
        case .unmarked: return value.flag == .none
        case .pending: return value == PhotoReview()
        case .ratedOnly: return value.stars > 0 && value.flag == .none
        }
    }
}

public struct BatchSelection {
    public private(set) var ids: Set<URL> = []
    private var anchor: URL?
    public init() {}
    public mutating func reset(_ focus: URL?) {
        ids = focus.map { [$0] } ?? []
        anchor = focus
    }
    public mutating func selectAll(_ assets: [PhotoAsset]) {
        ids = Set(assets.map(\.id))
    }
    public mutating func remove(_ removed: Set<URL>, focus: URL?) {
        ids.subtract(removed)
        if let anchor, removed.contains(anchor) { self.anchor = focus }
    }
    public mutating func click(_ index: Int, in assets: [PhotoAsset], focus: URL?, extend: Bool, toggle: Bool) -> URL {
        let target = assets[index].id
        if extend, let start = assets.firstIndex(where: { $0.id == anchor }) {
            if !toggle { ids.removeAll() }
            ids.formUnion(assets[min(index,start)...max(index,start)].map(\.id))
        } else if toggle {
            if ids.contains(target), ids.count > 1 {
                ids.remove(target)
                let next = focus.flatMap { ids.contains($0) ? $0 : nil } ?? ids.first ?? target
                anchor = next
                return next
            }
            ids.insert(target)
            anchor = target
        } else { reset(target) }
        return target
    }
}
