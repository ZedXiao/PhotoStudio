import Foundation

/// The selection and visible list are frozen when the export sheet opens.
public struct ExportSource: Identifiable, Sendable {
    public let id = UUID()
    public let folder: URL
    public let selected: [PhotoAsset]
    public let visible: [PhotoAsset]
    public let all: [PhotoAsset]
    public let includeRaw: Bool

    public init(folder: URL, selected: [PhotoAsset], visible: [PhotoAsset], all: [PhotoAsset], includeRaw: Bool) {
        self.folder = folder
        self.selected = selected
        self.visible = visible
        self.all = all
        self.includeRaw = includeRaw
    }
}

public struct ExportRule: Equatable, Sendable {
    public enum Content: String, CaseIterable, Sendable {
        case selected = "当前选中", visible = "当前列表", picked = "勾选保留", stars = "按星级"
    }
    public enum Comparison: String, CaseIterable, Sendable {
        case equal = "正好", atLeast = "及以上", atMost = "及以下"
    }
    public var content = Content.selected
    public var comparison = Comparison.equal
    public var stars = 4
    public var includeUnrated = false
    public var includeRaw = false
    public var onlyVisible = false
    public var usesReviews: Bool { content == .picked || content == .stars }

    public init() {}

    public func matches(_ review: PhotoReview) -> Bool {
        switch content {
        case .selected, .visible: return true
        case .picked: return review.flag == .pick
        case .stars:
            switch comparison {
            case .equal: return review.stars == stars
            case .atLeast: return review.stars >= stars
            case .atMost: return review.stars <= stars && (includeUnrated || review.stars > 0)
            }
        }
    }

    public func plan(from source: ExportSource, review: (PhotoAsset) -> PhotoReview) throws -> ExportPlan {
        try Task.checkCancellation()
        let candidates: [PhotoAsset]
        switch content {
        case .selected: candidates = source.selected
        case .visible: candidates = source.visible
        case .picked, .stars: candidates = onlyVisible ? source.visible : source.all
        }
        var plan = ExportPlan()
        for asset in candidates {
            try Task.checkCancellation()
            if usesReviews {
                if !onlyVisible && asset.isRaw && !includeRaw { continue }
                guard matches(review(asset)) else { continue }
            }
            plan.assets.append(asset)
            plan.bytes += asset.byteSize
            if asset.isRaw { plan.rawCount += 1 }
        }
        return plan
    }
}

public struct ExportPlan: Sendable {
    public fileprivate(set) var assets: [PhotoAsset] = []
    public fileprivate(set) var bytes: Int64 = 0
    public fileprivate(set) var rawCount = 0
}
